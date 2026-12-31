import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import '../main.dart'
    show Db, boxParties, boxPurchaseBills, boxPurchases, boxVendorPayments;
import '../inventory/consumables_service.dart';
import '../storage/storage_bridge.dart';
import '../storage/supabase_storage_bridge_client.dart';
import 'purchase_models.dart';
import '../spares/spare_groups.dart';
import '../auth/auth_controller.dart';
import '../sync/sync_engine.dart' show SyncEngine, cloudWrite;
import '../sync/shop_transaction.dart';

/// Stock after applying [delta], never below zero (units may already be sold).
int nonNegativeStock(int current, int delta) {
  final next = current + delta;
  return next < 0 ? 0 : next;
}

class PurchaseBillService {
  PurchaseBillService._();
  static final PurchaseBillService instance = PurchaseBillService._();

  @visibleForTesting
  static bool? ownerCheckForTesting;

  static bool isCallerOwner() {
    if (ownerCheckForTesting != null) return ownerCheckForTesting!;
    return AuthController.instance.signedIn && AuthController.instance.isOwner;
  }

  Box get _billsBox => Hive.box(boxPurchaseBills);
  Box get _paymentsBox => Hive.box(boxVendorPayments);

  // ---------------------------------------------------------------------------
  // 1. SEQUENTIAL ID GENERATION
  // ---------------------------------------------------------------------------

  Future<String> generateBillNumber() async {
    final year = DateTime.now().year;
    final key = 'purchase_bill_counter_$year';
    final current = (Db.settings.get(key) as num?)?.toInt() ?? 0;
    final next = current + 1;
    await Db.settings.put(key, next);
    return 'PB-$year-${next.toString().padLeft(4, '0')}';
  }

  Future<String> generatePaymentId() async {
    final year = DateTime.now().year;
    final key = 'vendor_payment_counter_$year';
    final current = (Db.settings.get(key) as num?)?.toInt() ?? 0;
    final next = current + 1;
    await Db.settings.put(key, next);
    return 'PAY-$year-${next.toString().padLeft(4, '0')}';
  }

  Future<String> generateReturnId() async {
    final year = DateTime.now().year;
    final key = 'vendor_return_counter_$year';
    final current = (Db.settings.get(key) as num?)?.toInt() ?? 0;
    final next = current + 1;
    await Db.settings.put(key, next);
    final micro = DateTime.now().microsecondsSinceEpoch % 10000;
    return 'PR-$year-${next.toString().padLeft(4, '0')}-$micro';
  }

  // ---------------------------------------------------------------------------
  // 2. VENDOR MANAGEMENT & DUPLICATE CHECK
  // ---------------------------------------------------------------------------

  /// Retrieves all vendors/suppliers from Db.parties
  List<Map<String, dynamic>> getVendors() {
    final list = <Map<String, dynamic>>[];
    for (final key in Db.parties.keys) {
      final raw = Db.parties.get(key);
      if (raw is! Map) continue;
      final type = raw['type']?.toString();
      if (type == 'Supplier') {
        list.add({
          'key': key,
          'id': raw['_id']?.toString() ?? '$key',
          'name': raw['name']?.toString() ?? '',
          'phone': raw['phone']?.toString() ?? '',
          'address': raw['address']?.toString() ?? '',
          'gst': raw['gst']?.toString() ?? '',
          'balance': (raw['balance'] as num?)?.toDouble() ?? 0.0,
          'notes': raw['notes']?.toString() ?? '',
        });
      }
    }
    list.sort((a, b) => (a['name'] as String)
        .toLowerCase()
        .compareTo((b['name'] as String).toLowerCase()));
    return list;
  }

  /// Calculates outstanding balance for a vendor (positive value indicates debt owed to vendor)
  double getVendorOutstandingBalance(dynamic vendorKey) {
    if (vendorKey == null) return 0.0;
    final raw = Db.parties.get(vendorKey);
    if (raw is Map) {
      final bal = (raw['balance'] as num?)?.toDouble() ?? 0.0;
      // In TekFix, supplier balance is negative when we owe money
      return bal < 0 ? -bal : 0.0;
    }
    return 0.0;
  }

  /// Signed vendor payable in integer paise, read from the local party record.
  ///
  /// The local party `balance` is the single source of truth for what we owe
  /// a vendor (SyncEngine merges it across devices as a counter). It is
  /// negative when we owe money, so this returns `-balance`:
  /// positive = we owe the vendor, negative = vendor holds our advance.
  int getVendorPayablePaise(dynamic vendorKey) {
    if (vendorKey == null || !Hive.isBoxOpen(boxParties)) return 0;
    final raw = Db.parties.get(Db.partyKey(vendorKey));
    if (raw is! Map) return 0;
    final bal = (raw['balance'] as num?)?.toDouble() ?? 0.0;
    return (-bal * 100).round();
  }

  /// Vendor outstanding balance in integer paise (what we owe, never negative).
  ///
  /// Uses the local party balance first so the purchase entry screen's
  /// "Previous Balance", the vendor ledger and the parties screen all show the
  /// same number. The Firestore `parties/{vendorKey}` mirror is only used when
  /// the vendor is not in the local party list (it can lag behind payments
  /// made from the parties screen, advance payments and bill edits).
  Future<int> fetchVendorBalancePaise(dynamic vendorKey,
      {String? shopId}) async {
    if (vendorKey == null) return 0;
    if (Hive.isBoxOpen(boxParties) && Db.parties.get(vendorKey) is Map) {
      final paise = getVendorPayablePaise(vendorKey);
      return paise > 0 ? paise : 0;
    }
    final sId = (shopId != null && shopId.isNotEmpty)
        ? shopId
        : Db.setting('shop_id', 'tekfix');
    if (Firebase.apps.isNotEmpty) {
      try {
        final docSnap = await FirebaseFirestore.instance
            .collection('shops')
            .doc(sId)
            .collection('parties')
            .doc('$vendorKey')
            .get();

        if (docSnap.exists) {
          final d = docSnap.data();
          if (d != null) {
            final paise = (d['currentBalancePaise'] as num?)?.toInt();
            if (paise != null) return paise;
            final bal = (d['balance'] as num?)?.toDouble();
            if (bal != null) return (bal < 0 ? -bal * 100 : bal * 100).round();
          }
        }
      } catch (e) {
        debugPrint('[PurchaseBillService] fetchVendorBalancePaise error: $e');
      }
    }
    // Fallback to local parties
    return (getVendorOutstandingBalance(vendorKey) * 100).round();
  }

  /// Normalizes product name for robust case-insensitive, symbol-agnostic matching.
  static String normalizeProductName(String name) {
    return name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '').trim();
  }

  /// Searches Cloud Firestore products collection by Barcode, SKU, Model, or Normalized Name.
  /// Categorizes match into GREEN (Matched), AMBER (New), or RED (Review Required).
  /// Falls back to local catalog for instant offline responsiveness.
  Future<Map<String, dynamic>?> matchProductInFirestore({
    String? barcode,
    String? sku,
    String? model,
    String? brand,
    double? purchaseRate,
    int? quantity,
    required String name,
    String? shopId,
  }) async {
    final normName = normalizeProductName(name);
    final trimmedModel = model?.trim();

    try {
      if (Firebase.apps.isNotEmpty) {
        final sId = (shopId != null && shopId.isNotEmpty)
            ? shopId
            : Db.setting('shop_id', 'tekfix');
        final fs = FirebaseFirestore.instance;

        // 1. Try Barcode match in products collection
        if (barcode != null && barcode.trim().isNotEmpty) {
          final bSnap = await fs
              .collection('shops')
              .doc(sId)
              .collection('products')
              .where('barcode', isEqualTo: barcode.trim())
              .limit(1)
              .get();
          if (bSnap.docs.isNotEmpty) {
            final d = bSnap.docs.first;
            final pData = d.data();
            final sellingPrice =
                (pData['sellingPrice'] as num?)?.toDouble() ?? 0.0;
            final isRateAnomaly = purchaseRate != null &&
                purchaseRate > 0 &&
                sellingPrice > 0 &&
                purchaseRate > sellingPrice;
            return {
              'id': d.id,
              'name': pData['name'] ?? name,
              'data': pData,
              'matchType': 'EXACT_BARCODE',
              'status': isRateAnomaly
                  ? ProductMatchStatus.reviewRequired
                  : ProductMatchStatus.matched,
              'notes': isRateAnomaly
                  ? 'Purchase rate (₹$purchaseRate) exceeds current selling price (₹$sellingPrice)'
                  : null,
            };
          }
        }

        // 2. Try SKU match
        if (sku != null && sku.trim().isNotEmpty) {
          final sSnap = await fs
              .collection('shops')
              .doc(sId)
              .collection('products')
              .where('sku', isEqualTo: sku.trim())
              .limit(1)
              .get();
          if (sSnap.docs.isNotEmpty) {
            final d = sSnap.docs.first;
            final pData = d.data();
            final sellingPrice =
                (pData['sellingPrice'] as num?)?.toDouble() ?? 0.0;
            final isRateAnomaly = purchaseRate != null &&
                purchaseRate > 0 &&
                sellingPrice > 0 &&
                purchaseRate > sellingPrice;
            return {
              'id': d.id,
              'name': pData['name'] ?? name,
              'data': pData,
              'matchType': 'EXACT_SKU',
              'status': isRateAnomaly
                  ? ProductMatchStatus.reviewRequired
                  : ProductMatchStatus.matched,
              'notes': isRateAnomaly
                  ? 'Purchase rate (₹$purchaseRate) exceeds current selling price (₹$sellingPrice)'
                  : null,
            };
          }
        }

        // 3. Try Exact Model / Part Number match
        if (trimmedModel != null && trimmedModel.isNotEmpty) {
          final mSnap = await fs
              .collection('shops')
              .doc(sId)
              .collection('products')
              .where('model', isEqualTo: trimmedModel)
              .limit(2)
              .get();
          if (mSnap.docs.isNotEmpty) {
            if (mSnap.docs.length > 1) {
              final d = mSnap.docs.first;
              return {
                'id': d.id,
                'name': d.data()['name'] ?? name,
                'data': d.data(),
                'matchType': 'MODEL_COLLISION',
                'status': ProductMatchStatus.reviewRequired,
                'notes':
                    'Multiple products share model "$trimmedModel". Please verify variant.',
              };
            }
            final d = mSnap.docs.first;
            return {
              'id': d.id,
              'name': d.data()['name'] ?? name,
              'data': d.data(),
              'matchType': 'EXACT_MODEL',
              'status': ProductMatchStatus.matched,
            };
          }
        }

        // 4. Try Normalized Name match
        if (normName.isNotEmpty) {
          final nSnap = await fs
              .collection('shops')
              .doc(sId)
              .collection('products')
              .where('normalizedName', isEqualTo: normName)
              .limit(2)
              .get();
          if (nSnap.docs.isNotEmpty) {
            final d = nSnap.docs.first;
            final pData = d.data();
            final existingModel = pData['model']?.toString().trim();
            final isModelMismatch = trimmedModel != null &&
                trimmedModel.isNotEmpty &&
                existingModel != null &&
                existingModel.isNotEmpty &&
                trimmedModel.toLowerCase() != existingModel.toLowerCase();

            return {
              'id': d.id,
              'name': pData['name'] ?? name,
              'data': pData,
              'matchType': 'NORMALIZED_NAME',
              'status': isModelMismatch
                  ? ProductMatchStatus.reviewRequired
                  : ProductMatchStatus.matched,
              'notes': isModelMismatch
                  ? 'Name matched but invoice model "$trimmedModel" differs from catalog model "$existingModel"'
                  : null,
            };
          }
        }

        // Also check root products collection (safe fallback for legacy docs)
        if (barcode != null && barcode.trim().isNotEmpty) {
          try {
            final rootSnap = await fs
                .collection('products')
                .where('barcode', isEqualTo: barcode.trim())
                .limit(1)
                .get();
            if (rootSnap.docs.isNotEmpty) {
              final d = rootSnap.docs.first;
              return {
                'id': d.id,
                'name': d.data()['name'] ?? name,
                'data': d.data(),
                'matchType': 'EXACT_BARCODE',
                'status': ProductMatchStatus.matched,
              };
            }
          } catch (_) {}
        }
      }
    } catch (e) {
      debugPrint('[PurchaseBillService] Firestore product search error: $e');
    }

    // 5. Local Catalog fallback: Search Db.items
    for (final k in Db.items.keys) {
      final raw = Db.items.get(k);
      if (raw is! Map) continue;
      final existingBarcode = raw['barcode']?.toString().trim();
      final existingCode = raw['code']?.toString().trim();
      final existingSku = raw['sku']?.toString().trim();
      final existingModel = raw['model']?.toString().trim();
      final existingName = raw['name']?.toString() ?? '';
      final existingNorm = normalizeProductName(existingName);

      final isBarcodeMatch = barcode != null &&
          barcode.trim().isNotEmpty &&
          (existingBarcode == barcode.trim() || existingCode == barcode.trim());
      final isSkuMatch =
          sku != null && sku.trim().isNotEmpty && existingSku == sku.trim();
      final isModelMatch = trimmedModel != null &&
          trimmedModel.isNotEmpty &&
          existingModel == trimmedModel;
      final isNameMatch = normName.isNotEmpty && existingNorm == normName;

      if (isBarcodeMatch || isSkuMatch || isModelMatch || isNameMatch) {
        return {
          'id': raw['_id']?.toString() ?? '$k',
          'itemKey': k,
          'name': existingName,
          'data': raw,
          'matchType': isBarcodeMatch
              ? 'EXACT_BARCODE'
              : (isSkuMatch
                  ? 'EXACT_SKU'
                  : (isModelMatch ? 'EXACT_MODEL' : 'NORMALIZED_NAME')),
          'status': ProductMatchStatus.matched,
        };
      }
    }

    return null;
  }

  /// Verifies whether any of the given IMEIs are already IN_STOCK in Cloud Firestore stock_units.
  Future<List<String>> checkDuplicateImeisInStock(List<String> imeis,
      {String? shopId}) async {
    final duplicates = <String>[];
    if (imeis.isEmpty) return duplicates;
    final sId = (shopId != null && shopId.isNotEmpty)
        ? shopId
        : Db.setting('shop_id', 'tekfix');

    // Extract both primary and secondary IMEIs if dual-IMEI pairs exist
    final individualImeis = <String>{};
    for (final imei in imeis) {
      individualImeis.addAll(ImeiValidator.extractImeisFromUnit(imei));
    }

    if (Firebase.apps.isNotEmpty) {
      final fs = FirebaseFirestore.instance;
      for (final cleanImei in individualImeis) {
        if (cleanImei.isEmpty) continue;
        try {
          final snap = await fs
              .collection('shops')
              .doc(sId)
              .collection('stock_units')
              .doc(cleanImei)
              .get();
          if (snap.exists && snap.data()?['status'] == 'IN_STOCK') {
            duplicates.add(cleanImei);
          }
        } catch (_) {}
      }
    }

    return duplicates;
  }

  /// Adds a new vendor to Db.parties, preventing duplicate names or phones
  Future<Map<String, dynamic>> addNewVendor({
    required String name,
    required String phone,
    String? address,
    String? gst,
    String? notes,
  }) async {
    final trimmedName = name.trim();
    final trimmedPhone = phone.trim();

    if (trimmedName.isEmpty) {
      throw Exception('Vendor name cannot be empty');
    }

    // Check for existing vendor with same name or phone
    for (final key in Db.parties.keys) {
      final raw = Db.parties.get(key);
      if (raw is Map && raw['type'] == 'Supplier') {
        final existingName = raw['name']?.toString().toLowerCase().trim();
        final existingPhone = raw['phone']?.toString().trim();
        if (existingName == trimmedName.toLowerCase()) {
          throw Exception(
              'A vendor with the name "$trimmedName" already exists');
        }
        if (trimmedPhone.isNotEmpty && existingPhone == trimmedPhone) {
          throw Exception(
              'A vendor with phone number "$trimmedPhone" already exists (${raw['name']})');
        }
      }
    }

    final newParty = <String, dynamic>{
      'name': trimmedName,
      'phone': trimmedPhone,
      'address': address?.trim() ?? '',
      'gst': gst?.trim() ?? '',
      'notes': notes?.trim() ?? '',
      'type': 'Supplier',
      'balance': 0.0,
      'createdAt': DateTime.now().toIso8601String(),
    };

    final key = await Db.parties.add(newParty);
    if (Db.audit.isOpen) {
      await Db.audit.add({
        'action': 'Vendor Created',
        'entity': 'Supplier',
        'entityId': '$key',
        'timestamp': DateTime.now().toIso8601String(),
        'details': newParty,
      });
    }

    return {
      'key': key,
      'id': '$key',
      ...newParty,
    };
  }

  /// Checks if a vendor invoice number already exists for this vendor
  PurchaseBill? checkDuplicateInvoice(
      String vendorInvoiceNumber, dynamic vendorKey) {
    if (vendorKey == null) return null;
    return findDuplicateBill(
        vendorInvoiceNumber: vendorInvoiceNumber, vendorKey: vendorKey);
  }

  /// "INV 0012", "inv-0012" and "INV/0012" are the same bill number.
  static String normalizeInvoiceNo(String s) =>
      s.trim().toUpperCase().replaceAll(RegExp(r'[\s\-_/\\.]'), '');

  static String _normName(String s) =>
      s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// A saved (not draft, not voided) bill with the same supplier bill number
  /// from the same supplier (same vendor record or same name). The bill being
  /// edited is excluded via [excludeKey] / [excludeBillNumber].
  PurchaseBill? findDuplicateBill({
    required String vendorInvoiceNumber,
    dynamic vendorKey,
    String vendorName = '',
    dynamic excludeKey,
    String? excludeBillNumber,
  }) {
    final inv = normalizeInvoiceNo(vendorInvoiceNumber);
    if (inv.isEmpty || !_billsBox.isOpen) return null;
    final name = _normName(vendorName);
    for (final k in _billsBox.keys) {
      final raw = _billsBox.get(k);
      if (raw is! Map) continue;
      if (raw['isVoided'] == true ||
          '${raw['paymentStatus'] ?? ''}'.toLowerCase() == 'voided' ||
          raw['isDraft'] == true ||
          '${raw['paymentStatus'] ?? ''}'.toLowerCase() == 'draft') {
        continue;
      }
      if (excludeKey != null && (k == excludeKey || '$k' == '$excludeKey')) {
        continue;
      }
      if (excludeBillNumber != null &&
          excludeBillNumber.isNotEmpty &&
          '${raw['billNumber'] ?? ''}' == excludeBillNumber) {
        continue;
      }
      if (normalizeInvoiceNo('${raw['vendorInvoiceNumber'] ?? ''}') != inv) {
        continue;
      }
      final vKey = raw['vendorKey'];
      final sameVendor = (vendorKey == null && name.isEmpty) ||
          (vendorKey != null && vKey != null && '$vKey' == '$vendorKey') ||
          (name.isNotEmpty && _normName('${raw['vendorName'] ?? ''}') == name);
      if (sameVendor) return PurchaseBill.fromMap(raw, k);
    }
    return null;
  }

  /// Throws when the same supplier bill is already saved (no double entry).
  void assertNotDuplicateBill({
    required String vendorInvoiceNumber,
    dynamic vendorKey,
    String vendorName = '',
    dynamic excludeKey,
    String? excludeBillNumber,
  }) {
    final dup = findDuplicateBill(
      vendorInvoiceNumber: vendorInvoiceNumber,
      vendorKey: vendorKey,
      vendorName: vendorName,
      excludeKey: excludeKey,
      excludeBillNumber: excludeBillNumber,
    );
    if (dup != null) {
      throw DuplicatePurchaseBillException(
        'ഈ ബിൽ നമ്പർ "${vendorInvoiceNumber.trim()}" '
        '${dup.vendorName} -ന്റെ പേരിൽ ഇതിനകം ചേർത്തിട്ടുണ്ട് '
        '(${dup.billNumber}). ഡബിൾ എൻട്രി അനുവദിക്കില്ല.\n'
        '(This supplier bill is already entered as ${dup.billNumber}.)',
        dup,
      );
    }
  }

  /// Bills being saved right now (stops a double tap saving twice).
  final Set<String> _savingInvoices = {};

  String _savingKey(String inv, dynamic vendorKey, String vendorName) =>
      '${vendorKey ?? _normName(vendorName)}|${normalizeInvoiceNo(inv)}';

  // ---------------------------------------------------------------------------
  // 3. WARRANTY DURATION CALCULATOR
  // ---------------------------------------------------------------------------

  DateTime? calculateItemWarrantyExpiry(
    DateTime purchaseDate,
    String duration, {
    int? customDays,
    int? customMonths,
  }) {
    final d = duration.trim().toLowerCase();
    if (d == ItemWarrantyDuration.noWarranty.toLowerCase() ||
        d.isEmpty ||
        d == 'none') {
      return null;
    }

    if (d.contains('3 month') || d == '3m') {
      return DateTime(
          purchaseDate.year, purchaseDate.month + 3, purchaseDate.day);
    } else if (d.contains('6 month') || d == '6m') {
      return DateTime(
          purchaseDate.year, purchaseDate.month + 6, purchaseDate.day);
    } else if (d.contains('12 month') || d.contains('1 year') || d == '1y') {
      return DateTime(
          purchaseDate.year + 1, purchaseDate.month, purchaseDate.day);
    } else if (d.contains('24 month') || d.contains('2 year') || d == '2y') {
      return DateTime(
          purchaseDate.year + 2, purchaseDate.month, purchaseDate.day);
    } else if (customMonths != null && customMonths > 0) {
      return DateTime(purchaseDate.year, purchaseDate.month + customMonths,
          purchaseDate.day);
    } else if (customDays != null && customDays > 0) {
      return purchaseDate.add(Duration(days: customDays));
    } else {
      // Fallback: extract digits
      final match = RegExp(r'\d+').firstMatch(d);
      final count = match != null ? int.tryParse(match.group(0)!) ?? 0 : 0;
      if (count > 0) {
        if (d.contains('year') || d.contains('yr')) {
          return DateTime(
              purchaseDate.year + count, purchaseDate.month, purchaseDate.day);
        }
        return DateTime(
            purchaseDate.year, purchaseDate.month + count, purchaseDate.day);
      }
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // 4. ATOMIC CONFIRMATION & STOCK SYNC (Strict Reads-Before-Writes on Firestore)
  // ---------------------------------------------------------------------------

  Future<PurchaseBill> confirmPurchaseBill({
    required String billNumber,
    required String vendorInvoiceNumber,
    required dynamic vendorKey,
    required String vendorName,
    required String vendorPhone,
    String? vendorGst,
    String? vendorAddress,
    required DateTime purchaseDate,
    required List<PurchaseBillItem> items,
    double otherCharges = 0.0,
    double initialPaidAmount = 0.0,
    String initialPaymentMethod = 'Cash',
    String? initialPaymentReference,
    BillAttachment? attachment,
    Uint8List? attachmentBytes,
    required String staffId,
    required String staffName,
    String? notes,
    double? invoiceExtractedTotal,
    String? shopId,
    String entrySource = 'bill_upload',
  }) async {
    assertNotDuplicateBill(
      vendorInvoiceNumber: vendorInvoiceNumber,
      vendorKey: vendorKey,
      vendorName: vendorName,
      excludeBillNumber: billNumber,
    );
    final lock = _savingKey(vendorInvoiceNumber, vendorKey, vendorName);
    if (vendorInvoiceNumber.trim().isNotEmpty && !_savingInvoices.add(lock)) {
      throw DuplicatePurchaseBillException(
          'ഈ ബിൽ ഇപ്പോൾ സേവ് ചെയ്തുകൊണ്ടിരിക്കുന്നു (already saving).', null);
    }
    try {
      return await _confirmPurchaseBillImpl(
        billNumber: billNumber,
        vendorInvoiceNumber: vendorInvoiceNumber,
        vendorKey: vendorKey,
        vendorName: vendorName,
        vendorPhone: vendorPhone,
        vendorGst: vendorGst,
        vendorAddress: vendorAddress,
        purchaseDate: purchaseDate,
        items: items,
        otherCharges: otherCharges,
        initialPaidAmount: initialPaidAmount,
        initialPaymentMethod: initialPaymentMethod,
        initialPaymentReference: initialPaymentReference,
        attachment: attachment,
        attachmentBytes: attachmentBytes,
        staffId: staffId,
        staffName: staffName,
        notes: notes,
        invoiceExtractedTotal: invoiceExtractedTotal,
        shopId: shopId,
        entrySource: entrySource,
      );
    } finally {
      _savingInvoices.remove(lock);
    }
  }

  Future<PurchaseBill> _confirmPurchaseBillImpl({
    required String billNumber,
    required String vendorInvoiceNumber,
    required dynamic vendorKey,
    required String vendorName,
    required String vendorPhone,
    String? vendorGst,
    String? vendorAddress,
    required DateTime purchaseDate,
    required List<PurchaseBillItem> items,
    double otherCharges = 0.0,
    double initialPaidAmount = 0.0,
    String initialPaymentMethod = 'Cash',
    String? initialPaymentReference,
    BillAttachment? attachment,
    Uint8List? attachmentBytes,
    required String staffId,
    required String staffName,
    String? notes,
    double? invoiceExtractedTotal,
    String? shopId,
    String entrySource = 'bill_upload',
  }) async {
    // 1. Pre-validation checks
    if (items.isEmpty) {
      throw Exception('Purchase bill must have at least one item');
    }

    for (int i = 0; i < items.length; i++) {
      final it = items[i];
      if (it.isNewProduct && !it.isStagedReady) {
        throw Exception(
            'Item "${it.name}" (Row ${i + 1}) is marked as new and must be registered first.');
      }
      if (it.imeiRequired) {
        if (it.serialNumbers.length != it.quantity) {
          throw Exception(
            'Item "${it.name}" requires exactly ${it.quantity} IMEIs, but ${it.serialNumbers.length} were entered.',
          );
        }
        final uniqueCheck =
            it.serialNumbers.map((s) => s.trim().toUpperCase()).toSet();
        if (uniqueCheck.length != it.serialNumbers.length) {
          throw Exception(
              'Item "${it.name}" contains duplicate IMEIs in the entered list.');
        }
      }
    }

    final sId = (shopId != null && shopId.isNotEmpty)
        ? shopId
        : Db.setting('shop_id', 'tekfix');
    final now = DateTime.now();
    final billId = billNumber.replaceAll('/', '_');

    // 2. Heavy work OUTSIDE transaction: Upload bill document to Firebase Storage
    String? storagePath;
    if (attachment != null) {
      storagePath = attachment.filePath;
      if (attachmentBytes != null ||
          (attachment.bytesBase64 != null &&
              attachment.bytesBase64!.isNotEmpty)) {
        try {
          final bytes =
              attachmentBytes ?? base64Decode(attachment.bytesBase64!);
          storagePath = await StorageBridge.uploadFinancialDocument(
            shopId: sId,
            category: StorageCategory.purchaseInvoices,
            documentId: billId,
            originalFileName: attachment.fileName,
            bytes: bytes,
            mimeType: attachment.fileType.isNotEmpty ? attachment.fileType : 'application/pdf',
          );
        } catch (e) {
          debugPrint(
              '[PurchaseBillService] Firebase Storage upload notice: $e');
        }
      }
    }

    // Integer paise calculations
    int subtotalPaise = 0;
    int totalQty = 0;
    int totalDiscountPaise = 0;
    int totalTaxPaise = 0;
    final int otherChargesPaise = (otherCharges * 100).round();

    for (final it in items) {
      subtotalPaise += (it.quantity * it.purchaseRatePaise);
      totalQty += it.quantity;
      totalDiscountPaise += it.discountPaise;
      totalTaxPaise += it.taxAmountPaise;
    }

    final int grandTotalPaise =
        (subtotalPaise - totalDiscountPaise + totalTaxPaise + otherChargesPaise)
            .clamp(0, 1 << 62);
    final int paidAmountPaise =
        (initialPaidAmount * 100).round().clamp(0, grandTotalPaise);
    final int balanceDuePaise =
        (grandTotalPaise - paidAmountPaise).clamp(0, grandTotalPaise);

    final String paymentStatus = BillPaymentStatus.computeStatus(
      grandTotalPaise: grandTotalPaise,
      paidAmountPaise: paidAmountPaise,
    );

    // =========================================================================
    // STEP 1: PERSIST LOCALLY FIRST (Offline-First Guarantee)
    // Guarantees data persistence, inventory increment, and ledger updates
    // even without active internet or if Cloud Firestore encounters network delays.
    // =========================================================================
    final paymentsList = <VendorPaymentRecord>[];
    if (paidAmountPaise > 0) {
      paymentsList.add(VendorPaymentRecord(
        paymentId: 'PAY_${DateTime.now().millisecondsSinceEpoch}',
        billNumber: billNumber,
        vendorKey: vendorKey,
        vendorName: vendorName,
        amount: paidAmountPaise / 100.0,
        paymentDate: purchaseDate,
        paymentMethod: initialPaymentMethod,
        transactionReference:
            initialPaymentReference ?? 'Payment for $billNumber',
        notes: 'Payment recorded during purchase bill entry',
        recordedById: staffId,
        recordedByName: staffName,
      ));
    }

    final confirmedBill = PurchaseBill(
      key: billId,
      billNumber: billNumber,
      vendorInvoiceNumber: vendorInvoiceNumber.trim(),
      vendorKey: vendorKey,
      vendorName: vendorName,
      vendorPhone: vendorPhone,
      vendorGst: vendorGst,
      vendorAddress: vendorAddress,
      purchaseDate: purchaseDate,
      uploadTimestamp: now,
      items: items,
      subtotal: subtotalPaise / 100.0,
      totalQuantity: totalQty,
      totalDiscount: totalDiscountPaise / 100.0,
      totalTax: totalTaxPaise / 100.0,
      otherCharges: otherChargesPaise / 100.0,
      grandTotal: grandTotalPaise / 100.0,
      paidAmount: paidAmountPaise / 100.0,
      balanceDue: balanceDuePaise / 100.0,
      paymentStatus: paymentStatus,
      payments: paymentsList,
      attachment: attachment,
      storagePath: storagePath ?? attachment?.filePath,
      invoiceExtractedTotal: invoiceExtractedTotal,
      createdById: staffId,
      createdByName: staffName,
      notes: notes,
      isDraft: false,
      createdAt: now,
      updatedAt: now,
      entrySource: entrySource,
    );

    // Write to Hive _billsBox immediately so dashboard and queries update
    if (_billsBox.isOpen) {
      await _billsBox.put(billId, confirmedBill.toMap());
    }
    for (final p in paymentsList) {
      if (_paymentsBox.isOpen) {
        await _paymentsBox.add(p.toMap()..['billKey'] = billId);
      }
    }

    // Update local stock in Db.items & record Db.stockMove (Single-Step Inventory Update)
    if (Db.items.isOpen) {
      for (final line in items) {
        dynamic matchedKey = line.itemKey;
        if (matchedKey == null || !Db.items.containsKey(matchedKey)) {
          if (line.matchedProductId != null &&
              Db.items.containsKey(line.matchedProductId)) {
            matchedKey = line.matchedProductId;
          } else {
            final lineNorm = normalizeProductName(line.name);
            for (final k in Db.items.keys) {
              final raw = Db.items.get(k);
              if (raw is! Map) continue;
              final b = raw['barcode']?.toString().trim();
              final c = raw['code']?.toString().trim();
              final s = raw['sku']?.toString().trim();
              final n = normalizeProductName(raw['name']?.toString() ?? '');
              final isSkuMatch = line.sku.isNotEmpty &&
                  (line.sku == b || line.sku == c || line.sku == s);
              final isNameMatch = lineNorm.isNotEmpty && lineNorm == n;
              if (isSkuMatch || isNameMatch) {
                matchedKey = k;
                break;
              }
            }
          }
        }

        if (matchedKey != null && Db.items.containsKey(matchedKey)) {
          final existing = Db.items.get(matchedKey);
          if (existing is Map) {
            final m = Map<String, dynamic>.from(existing);
            final oldStock = (m['stock'] as num?)?.toInt() ?? 0;
            final baseQty = line.isMultiUnit
                ? (line.quantity * line.conversionFactor)
                : line.quantity;
            m['stock'] = oldStock + baseQty;
            m['costPrice'] = line.purchaseRate;
            if (line.sellingPrice > 0) m['sellingPrice'] = line.sellingPrice;
            if (line.mrp > 0) m['mrp'] = line.mrp;
            await Db.items.put(matchedKey, m);

            final moveDesc =
                'Purchase Bill $billNumber (+${line.quantity} ${line.purchaseUnit})';
            await Db.stockMove(matchedKey, line.name, baseQty, moveDesc);
          }
        } else {
          final autoBarcode = line.sku.isNotEmpty
              ? line.sku
              : 'TKF${DateTime.now().millisecondsSinceEpoch}${items.indexOf(line)}';
          final newItem = <String, dynamic>{
            ...spareGroupFor(vendorKey),
            'name': line.name,
            'category': line.category.isNotEmpty ? line.category : 'General',
            'brand': line.brand,
            'model': line.model,
            'sku': autoBarcode,
            'barcode': autoBarcode,
            'stock': line.baseQuantity,
            'costPrice': line.purchaseRate,
            'sellingPrice': line.sellingPrice > 0
                ? line.sellingPrice
                : (line.mrp > 0 ? line.mrp : 0.0),
            'mrp': line.mrp > 0
                ? line.mrp
                : (line.sellingPrice > 0 ? line.sellingPrice : 0.0),
            'minStock': 3,
            'warranty': line.warrantyDuration,
            'isMultiUnit': line.isMultiUnit,
            if (line.isMultiUnit) 'conversionFactor': line.conversionFactor,
          };
          final newKey = await Db.items.add(newItem);
          await Db.stockMove(
              newKey, line.name, line.baseQuantity, 'Purchase Bill $billNumber');
        }
      }
    }

    // Mirror to legacy Db.purchases for 100% backward compatibility
    if (Db.purchases.isOpen) {
      for (final line in items) {
        await Db.purchases.add({
          'createdAt': purchaseDate.toIso8601String(),
          'supplierKey': vendorKey,
          'supplierName': vendorName,
          'supplierPhone': vendorPhone,
          'itemKey': line.itemKey,
          'itemName': line.name,
          'qty': line.quantity,
          'unitCost': line.purchaseRate,
          'total': line.lineTotal,
          'mode': initialPaymentMethod,
          'invoiceNumber': vendorInvoiceNumber.trim(),
          'purchaseBillNumber': billNumber,
          'warranty': line.warrantyDuration,
          'warrantyExpiry': line.warrantyExpiryDate?.toIso8601String(),
          'imei': line.imeiOrSerial,
        });
      }
    }

    // Vendor payable BEFORE this bill. Captured here (before the local adjust)
    // so the cloud mirror below never counts this bill twice.
    final int vendorPayableBeforePaise = getVendorPayablePaise(vendorKey);
    if (vendorKey != null && balanceDuePaise > 0) {
      await Db.adjustParty(vendorKey, -(balanceDuePaise / 100.0));
    }
    if (paidAmountPaise > 0) {
      await Db.moveMoney(initialPaymentMethod, -(paidAmountPaise / 100.0),
          'Purchase Bill $billNumber payment', category: 'vendor');
    }

    if (Db.audit.isOpen) {
      await Db.audit.add({
        'action': 'Purchase Bill Confirmed',
        'entity': 'PurchaseBill',
        'entityId': billId,
        'billNumber': billNumber,
        'actorId': staffId,
        'actorName': staffName,
        'vendorName': vendorName,
        'grandTotal': grandTotalPaise / 100.0,
        'paidAmount': paidAmountPaise / 100.0,
        'balanceDue': balanceDuePaise / 100.0,
        'timestamp': now.toIso8601String(),
      });
    }

    // =========================================================================
    // STEP 2: CLOUD FIRESTORE SYNCHRONIZATION (Non-Blocking / Resilient)
    // Attempts real-time cloud sync, queuing locally if offline or network delays.
    // =========================================================================
    if (Firebase.apps.isNotEmpty) {
      try {
        final firestore = FirebaseFirestore.instance;
        String? storagePath;
        String? downloadUrl;

        if (attachment != null) {
          storagePath = attachment.filePath;
          if (attachmentBytes != null ||
              (attachment.bytesBase64 != null &&
                  attachment.bytesBase64!.isNotEmpty)) {
            try {
              final bytes =
                  attachmentBytes ?? base64Decode(attachment.bytesBase64!);
              storagePath = await StorageBridge.uploadFinancialDocument(
                shopId: sId,
                category: StorageCategory.purchaseInvoices,
                documentId: billId,
                originalFileName: attachment.fileName,
                bytes: bytes,
                mimeType: attachment.fileType.isNotEmpty ? attachment.fileType : 'application/pdf',
              );
              downloadUrl = await StorageBridge.resolveDownloadUrl(
                shopId: sId,
                rawUrlOrPath: storagePath,
              );
            } catch (e) {
              debugPrint(
                  '[PurchaseBillService] Firebase Storage upload notice: $e');
            }
          }
        }

        final billRef = firestore
            .collection('shops')
            .doc(sId)
            .collection('purchase_bills')
            .doc(billId);

        final vDocId =
            vendorKey?.toString() ?? 'VENDOR_${now.millisecondsSinceEpoch}';
        final vendorRef = firestore
            .collection('shops')
            .doc(sId)
            .collection('parties')
            .doc(vDocId);

        // Collect all unique IMEIs across items:
        final allImeis = <String, PurchaseBillItem>{};
        for (final it in items) {
          for (final sn in it.serialNumbers) {
            final individualImeis = ImeiValidator.extractImeisFromUnit(sn);
            for (final imei in individualImeis) {
              if (imei.isNotEmpty) {
                allImeis[imei] = it;
              }
            }
          }
        }

        // Prepare product doc refs for reading
        final existingProductRefs =
            <String, DocumentReference<Map<String, dynamic>>>{};
        for (final it in items) {
          if (!it.isNewProduct &&
              it.matchedProductId != null &&
              it.matchedProductId!.isNotEmpty) {
            final pRef = firestore
                .collection('shops')
                .doc(sId)
                .collection('items')
                .doc(it.matchedProductId);
            existingProductRefs[it.matchedProductId!] = pRef;
          }
        }

        // Prepare stock_units doc refs for all IMEIs
        final stockUnitRefs =
            <String, DocumentReference<Map<String, dynamic>>>{};
        for (final imei in allImeis.keys) {
          stockUnitRefs[imei] = firestore
              .collection('shops')
              .doc(sId)
              .collection('stock_units')
              .doc(imei);
        }

        await runShopTransaction(firestore, (transaction) async {
          // READ PHASE
          // Vendor balance comes from the local party (source of truth). The
          // old code re-read it here AFTER the local adjust (double counting
          // the new bill) or from a cloud mirror that missed other payments.
          final int vendorBalancePaise = vendorPayableBeforePaise;

          final productSnapshots =
              <String, DocumentSnapshot<Map<String, dynamic>>>{};
          for (final entry in existingProductRefs.entries) {
            try {
              final snap = await transaction.get(entry.value);
              productSnapshots[entry.key] = snap;
            } catch (_) {}
          }

          // WRITE PHASE
          // Items and their stock are NOT written here: they are saved
          // locally and SyncEngine uploads them once. Writing them here as
          // well added every purchase to the cloud stock twice, and new
          // products got a second cloud copy that phones showed as an extra
          // item with stock.
          final resolvedItemMap = <PurchaseBillItem, String>{
            for (final it in items)
              if (!it.isNewProduct &&
                  it.matchedProductId != null &&
                  it.matchedProductId!.isNotEmpty)
                it: it.matchedProductId!,
          };

          // Stock Units
          for (final entry in allImeis.entries) {
            final imei = entry.key;
            final it = entry.value;
            final pId = resolvedItemMap[it] ?? it.matchedProductId ?? 'PROD';
            final suRef = stockUnitRefs[imei]!;

            final suData = <String, dynamic>{
              'imei': imei,
              'productId': pId,
              'productName': it.name,
              'billId': billId,
              'billNumber': billNumber,
              'vendorId': vDocId,
              'vendorName': vendorName,
              'purchaseRatePaise': it.purchaseRatePaise,
              'status': 'IN_STOCK',
              'purchaseDate': purchaseDate.toIso8601String(),
              'warrantyDuration': it.warrantyDuration,
              'warrantyExpiryDate': it.warrantyExpiryDate?.toIso8601String(),
              'createdAt': FieldValue.serverTimestamp(),
            };

            transaction.set(suRef, suData);
          }

          // Bill document
          final billPayload = <String, dynamic>{
            'billId': billId,
            'billNumber': billNumber,
            'vendorInvoiceNumber': vendorInvoiceNumber.trim(),
            'vendorKey': vDocId,
            'vendorId': vDocId,
            'vendorName': vendorName.trim(),
            'vendorPhone': vendorPhone.trim(),
            'vendorGst': vendorGst?.trim(),
            'vendorAddress': vendorAddress?.trim(),
            'purchaseDate': purchaseDate.toIso8601String(),
            'uploadTimestamp': now.toIso8601String(),
            'subtotalPaise': subtotalPaise,
            'subtotal': subtotalPaise / 100.0,
            'totalQuantity': totalQty,
            'totalDiscountPaise': totalDiscountPaise,
            'totalDiscount': totalDiscountPaise / 100.0,
            'totalTaxPaise': totalTaxPaise,
            'totalTax': totalTaxPaise / 100.0,
            'otherChargesPaise': otherChargesPaise,
            'otherCharges': otherChargesPaise / 100.0,
            'grandTotalPaise': grandTotalPaise,
            'grandTotal': grandTotalPaise / 100.0,
            'paidAmountPaise': paidAmountPaise,
            'paidAmount': paidAmountPaise / 100.0,
            'balanceDuePaise': balanceDuePaise,
            'balanceDue': balanceDuePaise / 100.0,
            'paymentStatus': paymentStatus,
            'paymentMethod': initialPaymentMethod,
            'paymentRef': initialPaymentReference?.trim(),
            'status': 'CONFIRMED',
            'isDraft': false,
            'storagePath': storagePath,
            'downloadUrl': downloadUrl,
            'invoiceExtractedTotal': invoiceExtractedTotal,
            'createdById': staffId,
            'createdByName': staffName,
            'notes': notes?.trim(),
            'entrySource': entrySource,
            'createdAt': FieldValue.serverTimestamp(),
            'confirmedAt': FieldValue.serverTimestamp(),
          };

          transaction.set(billRef, billPayload);

          for (final it in items) {
            final pId = resolvedItemMap[it] ?? it.id;
            final itemDocRef = billRef.collection('items').doc(pId);
            final itemMap = it.toMap()
              ..['productId'] = pId
              ..['purchaseRatePaise'] = it.purchaseRatePaise
              ..['lineTotalPaise'] = it.lineTotalPaise;
            transaction.set(itemDocRef, itemMap);
          }

          // Vendor balance & Ledger
          final int newVendorBalancePaise =
              vendorBalancePaise + balanceDuePaise;

          transaction.set(
              vendorRef,
              {
                'name': vendorName,
                'phone': vendorPhone,
                if (vendorGst != null && vendorGst.isNotEmpty) 'gst': vendorGst,
                if (vendorAddress != null && vendorAddress.isNotEmpty)
                  'address': vendorAddress,
                'type': 'Supplier',
                'currentBalancePaise': newVendorBalancePaise,
                'balance': newVendorBalancePaise / 100.0,
                'updatedAt': FieldValue.serverTimestamp(),
              },
              SetOptions(merge: true));

          final ledgerBillRef = firestore
              .collection('shops')
              .doc(sId)
              .collection('vendor_ledger')
              .doc('VL_${billId}_BILL');
          final ledgerBillData = <String, dynamic>{
            'id': 'VL_${billId}_BILL',
            'vendorId': vDocId,
            'vendorName': vendorName,
            'date': purchaseDate.toIso8601String(),
            'type': 'Purchase Bill',
            'reference': billNumber,
            'vendorInvoiceNumber': vendorInvoiceNumber,
            'debitPaise': grandTotalPaise,
            'debit': grandTotalPaise / 100.0,
            'creditPaise': 0,
            'credit': 0.0,
            'runningBalancePaise': vendorBalancePaise + grandTotalPaise,
            'runningBalance': (vendorBalancePaise + grandTotalPaise) / 100.0,
            'notes': 'Purchase Bill ($totalQty items)',
            'createdAt': FieldValue.serverTimestamp(),
          };
          transaction.set(ledgerBillRef, ledgerBillData);

          if (paidAmountPaise > 0) {
            final payDocId = paymentsList.isNotEmpty
                ? paymentsList.first.paymentId
                : 'PAY_${now.millisecondsSinceEpoch}';
            final billPayRef = billRef.collection('payments').doc(payDocId);
            final billPayData = <String, dynamic>{
              'id': payDocId,
              'paymentId': payDocId,
              'billNumber': billNumber,
              'billId': billId,
              'vendorKey': vDocId,
              'vendorName': vendorName,
              'amount': paidAmountPaise / 100.0,
              'amountPaise': paidAmountPaise,
              'paymentDate': purchaseDate.toIso8601String(),
              'paymentMethod': initialPaymentMethod,
              'transactionReference':
                  initialPaymentReference?.isNotEmpty == true
                      ? initialPaymentReference
                      : 'Payment for $billNumber',
              'notes': 'Payment recorded during purchase bill entry',
              'recordedById': staffId,
              'recordedByName': staffName,
              'createdAt': FieldValue.serverTimestamp(),
            };
            transaction.set(billPayRef, billPayData);

            final ledgerPayRef = firestore
                .collection('shops')
                .doc(sId)
                .collection('vendor_ledger')
                .doc('VL_${billId}_PAY');
            final ledgerPayData = <String, dynamic>{
              'id': 'VL_${billId}_PAY',
              'vendorId': vDocId,
              'vendorName': vendorName,
              'date': purchaseDate.toIso8601String(),
              'type': 'Bill Payment',
              'reference': initialPaymentReference?.isNotEmpty == true
                  ? initialPaymentReference
                  : billNumber,
              'vendorInvoiceNumber': vendorInvoiceNumber,
              'debitPaise': 0,
              'debit': 0.0,
              'creditPaise': paidAmountPaise,
              'credit': paidAmountPaise / 100.0,
              'runningBalancePaise': newVendorBalancePaise,
              'runningBalance': newVendorBalancePaise / 100.0,
              'notes': 'Payment via $initialPaymentMethod ($billNumber)',
              'createdAt': FieldValue.serverTimestamp(),
            };
            transaction.set(ledgerPayRef, ledgerPayData);

            final cashBankRef = firestore
                .collection('shops')
                .doc(sId)
                .collection('accounting_cash_bank')
                .doc('CB_$billId');
            final cashBankData = <String, dynamic>{
              'id': 'CB_$billId',
              'entryType': 'CREDIT',
              'mode': initialPaymentMethod,
              'amountPaise': paidAmountPaise,
              'amount': paidAmountPaise / 100.0,
              'category': 'PURCHASE_BILL_PAYMENT',
              'referenceId': billId,
              'billNumber': billNumber,
              'vendorId': vDocId,
              'vendorName': vendorName,
              'staffId': staffId,
              'staffName': staffName,
              'date': purchaseDate.toIso8601String(),
              'createdAt': FieldValue.serverTimestamp(),
            };
            transaction.set(cashBankRef, cashBankData);
          }

          final auditRef = firestore
              .collection('shops')
              .doc(sId)
              .collection('audit_logs')
              .doc('AUDIT_BILL_$billId');
          final auditData = <String, dynamic>{
            'id': 'AUDIT_BILL_$billId',
            'action': 'CONFIRM_PURCHASE_BILL',
            'entity': 'PurchaseBill',
            'entityId': billId,
            'billNumber': billNumber,
            'vendorInvoiceNumber': vendorInvoiceNumber.trim(),
            'vendorId': vDocId,
            'vendorName': vendorName,
            'grandTotalPaise': grandTotalPaise,
            'grandTotal': grandTotalPaise / 100.0,
            'paidAmountPaise': paidAmountPaise,
            'paidAmount': paidAmountPaise / 100.0,
            'balanceDuePaise': balanceDuePaise,
            'balanceDue': balanceDuePaise / 100.0,
            'itemCount': items.length,
            'totalQuantity': totalQty,
            'paymentMethod': initialPaymentMethod,
            'staffId': staffId,
            'staffName': staffName,
            'createdAt': FieldValue.serverTimestamp(),
          };
          transaction.set(auditRef, auditData);
        });
      } catch (e) {
        debugPrint('[PurchaseBillService] Cloud sync deferred/offline: $e');
        if (Db.syncQueue.isOpen) {
          try {
            await Db.syncQueue.add({
              'type': 'confirm_purchase_bill',
              'billId': billId,
              'timestamp': now.toIso8601String(),
            });
          } catch (_) {}
        }
      }
    }

    return confirmedBill;
  }

  // ---------------------------------------------------------------------------
  // 4B. EDIT & RECONCILE CONFIRMED PURCHASE BILL (Line-Item Diffs & Stock Sync)
  // ---------------------------------------------------------------------------

  Future<PurchaseBill> updateConfirmedPurchaseBill({
    required PurchaseBill originalBill,
    required String vendorInvoiceNumber,
    required dynamic vendorKey,
    required String vendorName,
    required String vendorPhone,
    String? vendorGst,
    String? vendorAddress,
    required DateTime purchaseDate,
    required List<PurchaseBillItem> items,
    double otherCharges = 0.0,
    double? paidAmount,
    String paymentMethod = 'Cash',
    String? paymentReference,
    required String staffId,
    required String staffName,
    String? notes,
    String? shopId,
  }) async {
    if (items.isEmpty) {
      throw Exception('Purchase bill must have at least one item');
    }
    assertNotDuplicateBill(
      vendorInvoiceNumber: vendorInvoiceNumber,
      vendorKey: vendorKey,
      vendorName: vendorName,
      excludeKey: originalBill.key,
      excludeBillNumber: originalBill.billNumber,
    );

    final billNumber = originalBill.billNumber;
    final billId =
        originalBill.key?.toString() ?? billNumber.replaceAll('/', '_');
    final sId = (shopId != null && shopId.isNotEmpty)
        ? shopId
        : Db.setting('shop_id', 'tekfix');
    final now = DateTime.now();

    // Recalculate warrantyExpiryDate and line totals for any item that has been updated
    final processedItems = <PurchaseBillItem>[];
    for (final it in items) {
      DateTime? expiry = it.warrantyExpiryDate;
      if (it.warrantyDuration.isNotEmpty &&
          it.warrantyDuration != ItemWarrantyDuration.noWarranty) {
        expiry = calculateItemWarrantyExpiry(purchaseDate, it.warrantyDuration,
            customDays: it.customWarrantyDays);
      } else {
        expiry = null;
      }
      final gross = it.quantity * it.purchaseRate;
      final taxable = (gross - it.discount).clamp(0.0, double.infinity);
      final tax =
          it.taxPercent > 0 ? (taxable * it.taxPercent / 100.0) : it.taxAmount;
      final total = taxable + tax;

      processedItems.add(it.copyWith(
        taxAmount: tax,
        lineTotal: total,
        warrantyExpiryDate: expiry,
        warrantyAvailable: it.warrantyDuration.isNotEmpty &&
            it.warrantyDuration != ItemWarrantyDuration.noWarranty,
      ));
    }

    // Integer paise calculations
    int subtotalPaise = 0;
    int totalQty = 0;
    int totalDiscountPaise = 0;
    int totalTaxPaise = 0;
    final int otherChargesPaise = (otherCharges * 100).round();

    for (final it in processedItems) {
      subtotalPaise += (it.quantity * it.purchaseRatePaise);
      totalQty += it.quantity;
      totalDiscountPaise += it.discountPaise;
      totalTaxPaise += it.taxAmountPaise;
    }

    final int grandTotalPaise =
        (subtotalPaise - totalDiscountPaise + totalTaxPaise + otherChargesPaise)
            .clamp(0, 1 << 62);
    // Money already paid on this bill. NOT clamped to the new total: if the
    // edit lowers the total below what was paid, the excess becomes vendor
    // credit instead of silently disappearing.
    final int originalPaidAmountPaise =
        originalBill.paidAmountPaise < 0 ? 0 : originalBill.paidAmountPaise;
    final int requestedPaidPaise = paidAmount != null
        ? (paidAmount * 100).round().clamp(0, grandTotalPaise)
        : originalPaidAmountPaise;
    // An edit cannot "un-pay" money that already left cash/bank (there is no
    // refund flow here), so the total paid never goes below the original.
    final int totalPaidPaise = requestedPaidPaise < originalPaidAmountPaise
        ? originalPaidAmountPaise
        : requestedPaidPaise;
    final int paidAmountPaise =
        totalPaidPaise > grandTotalPaise ? grandTotalPaise : totalPaidPaise;
    final int balanceDuePaise =
        (grandTotalPaise - paidAmountPaise).clamp(0, grandTotalPaise);
    // What this bill contributes to the vendor payable, before and after.
    // Can be negative (overpaid → vendor credit).
    final int oldPayablePaise =
        originalBill.grandTotalPaise - originalPaidAmountPaise;
    final int newPayablePaise = grandTotalPaise - totalPaidPaise;

    final String paymentStatus = BillPaymentStatus.computeStatus(
      grandTotalPaise: grandTotalPaise,
      paidAmountPaise: paidAmountPaise,
    );

    // -------------------------------------------------------------------------
    // INVENTORY RECONCILIATION VIA LINE-ITEM DIFFS
    // -------------------------------------------------------------------------
    if (Db.items.isOpen) {
      // 1. Group previous quantities by item identifier
      final oldQtyMap = <String, int>{};
      final oldItemMap = <String, PurchaseBillItem>{};
      for (final oldIt in originalBill.items) {
        final idKey =
            (oldIt.itemKey ?? oldIt.itemId ?? normalizeProductName(oldIt.name))
                .toString();
        oldQtyMap[idKey] = (oldQtyMap[idKey] ?? 0) + oldIt.baseQuantity;
        oldItemMap[idKey] = oldIt;
      }

      // 2. Group new quantities by item identifier
      final newQtyMap = <String, int>{};
      final newItemMap = <String, PurchaseBillItem>{};
      for (final newIt in processedItems) {
        final idKey =
            (newIt.itemKey ?? newIt.itemId ?? normalizeProductName(newIt.name))
                .toString();
        newQtyMap[idKey] = (newQtyMap[idKey] ?? 0) + newIt.baseQuantity;
        newItemMap[idKey] = newIt;
      }

      // 3. Compute union of all product identifiers
      final allKeys = {...oldQtyMap.keys, ...newQtyMap.keys};

      for (final k in allKeys) {
        final oldQty = oldQtyMap[k] ?? 0;
        final newQty = newQtyMap[k] ?? 0;
        final diffQty = newQty - oldQty;
        final lineItem = newItemMap[k] ?? oldItemMap[k]!;

        // Locate in Db.items
        dynamic matchedKey = lineItem.itemKey;
        if (matchedKey == null || !Db.items.containsKey(matchedKey)) {
          if (lineItem.matchedProductId != null &&
              Db.items.containsKey(lineItem.matchedProductId)) {
            matchedKey = lineItem.matchedProductId;
          } else {
            final lineNorm = normalizeProductName(lineItem.name);
            for (final dk in Db.items.keys) {
              final raw = Db.items.get(dk);
              if (raw is! Map) continue;
              final b = raw['barcode']?.toString().trim();
              final c = raw['code']?.toString().trim();
              final s = raw['sku']?.toString().trim();
              final n = normalizeProductName(raw['name']?.toString() ?? '');
              final isSkuMatch = lineItem.sku.isNotEmpty &&
                  (lineItem.sku == b || lineItem.sku == c || lineItem.sku == s);
              final isNameMatch = lineNorm.isNotEmpty && lineNorm == n;
              if (isSkuMatch || isNameMatch) {
                matchedKey = dk;
                break;
              }
            }
          }
        }

        if (matchedKey != null && Db.items.containsKey(matchedKey)) {
          final existing = Db.items.get(matchedKey);
          if (existing is Map) {
            final m = Map<String, dynamic>.from(existing);
            final currentStock = (m['stock'] as num?)?.toInt() ?? 0;
            // Apply diffQty
            if (diffQty != 0) {
              // Never below zero (units already sold); log the real change.
              final newStock = nonNegativeStock(currentStock, diffQty);
              final moved = newStock - currentStock;
              m['stock'] = newStock;
              final sign = moved > 0 ? '+$moved' : '$moved';
              if (moved != 0) {
                await Db.stockMove(matchedKey, lineItem.name, moved,
                    'Purchase Bill $billNumber edit ($sign)');
              }
            }
            // Update prices and warranty if updated in new bill
            if (newQty > 0 && newItemMap.containsKey(k)) {
              final fresh = newItemMap[k]!;
              m['costPrice'] = fresh.purchaseRate;
              if (fresh.sellingPrice > 0) {
                m['sellingPrice'] = fresh.sellingPrice;
              }
              if (fresh.mrp > 0) m['mrp'] = fresh.mrp;
              if (fresh.warrantyDuration.isNotEmpty) {
                m['warranty'] = fresh.warrantyDuration;
              }
            }
            await Db.items.put(matchedKey, m);
          }
        } else if (newQty > 0 && newItemMap.containsKey(k)) {
          // Brand new item added during bill edit
          final fresh = newItemMap[k]!;
          final newItem = <String, dynamic>{
            ...spareGroupFor(vendorKey),
            'name': fresh.name,
            'category': fresh.category.isNotEmpty ? fresh.category : 'General',
            'brand': fresh.brand,
            'model': fresh.model,
            'sku': fresh.sku.isNotEmpty
                ? fresh.sku
                : 'SKU_${DateTime.now().millisecondsSinceEpoch}',
            'barcode': fresh.sku.isNotEmpty ? fresh.sku : '',
            'stock': fresh.baseQuantity,
            'costPrice': fresh.purchaseRate,
            'sellingPrice': fresh.sellingPrice > 0
                ? fresh.sellingPrice
                : (fresh.mrp > 0 ? fresh.mrp : 0.0),
            'mrp': fresh.mrp > 0
                ? fresh.mrp
                : (fresh.sellingPrice > 0 ? fresh.sellingPrice : 0.0),
            'minStock': 3,
            'warranty': fresh.warrantyDuration,
            'isMultiUnit': fresh.isMultiUnit,
            if (fresh.isMultiUnit) 'conversionFactor': fresh.conversionFactor,
          };
          final newKey = await Db.items.add(newItem);
          await Db.stockMove(newKey, fresh.name, fresh.baseQuantity,
              'Purchase Bill $billNumber (added on edit)');
        }
      }
    }

    // -------------------------------------------------------------------------
    // VENDOR LEDGER RECONCILIATION
    // -------------------------------------------------------------------------
    final int balanceDiffPaise = newPayablePaise - oldPayablePaise;
    final double balanceDiff = balanceDiffPaise / 100.0;
    final bool vendorChanged = originalBill.vendorKey != vendorKey &&
        '${originalBill.vendorKey}' != '$vendorKey';

    if (!vendorChanged) {
      if (vendorKey != null && balanceDiffPaise != 0) {
        // More debt owed -> negative adjustment
        await Db.adjustParty(vendorKey, -balanceDiff);
      }
    } else {
      // Vendor was changed: the whole bill (and its payments) moves over.
      if (originalBill.vendorKey != null && oldPayablePaise != 0) {
        await Db.adjustParty(originalBill.vendorKey, oldPayablePaise / 100.0);
      }
      if (vendorKey != null && newPayablePaise != 0) {
        await Db.adjustParty(vendorKey, -(newPayablePaise / 100.0));
      }
    }

    // -------------------------------------------------------------------------
    // VENDOR PAYMENT DIFFS & RECORDING
    // -------------------------------------------------------------------------
    final paymentsList = <VendorPaymentRecord>[
      for (final p in originalBill.payments)
        vendorChanged
            ? VendorPaymentRecord.fromMap(p.toMap()
              ..['vendorKey'] = vendorKey
              ..['vendorName'] = vendorName)
            : p,
    ];
    if (vendorChanged && _paymentsBox.isOpen) {
      // Re-point this bill's stored payments to the new vendor so both
      // vendor ledgers stay equal to their party balances.
      for (final pk in _paymentsBox.keys.toList()) {
        final raw = _paymentsBox.get(pk);
        if (raw is! Map) continue;
        final sameBill = '${raw['billKey']}' == billId ||
            raw['billNumber']?.toString() == billNumber;
        if (!sameBill || raw['isAdvance'] == true) continue;
        await _paymentsBox.put(pk, Map<String, dynamic>.from(raw)
          ..['vendorKey'] = vendorKey
          ..['vendorName'] = vendorName);
      }
    }
    VendorPaymentRecord? newPayment;
    final int deltaPaidPaise = totalPaidPaise - originalPaidAmountPaise;
    if (deltaPaidPaise > 0) {
      final payId = 'PAY_${now.millisecondsSinceEpoch}';
      newPayment = VendorPaymentRecord(
        paymentId: payId,
        billNumber: billNumber,
        vendorKey: vendorKey,
        vendorName: vendorName,
        amount: deltaPaidPaise / 100.0,
        paymentDate: now,
        paymentMethod: paymentMethod,
        transactionReference: paymentReference?.trim().isNotEmpty == true
            ? paymentReference!.trim()
            : 'Payment on edit for $billNumber',
        notes: 'Payment recorded during purchase bill update',
        recordedById: staffId,
        recordedByName: staffName,
      );
      paymentsList.add(newPayment);

      if (_paymentsBox.isOpen) {
        await _paymentsBox.add(newPayment.toMap()..['billKey'] = billId);
      }
      await Db.moveMoney(paymentMethod, -(deltaPaidPaise / 100.0),
          'Purchase Bill $billNumber payment', category: 'vendor');
    }

    // -------------------------------------------------------------------------
    // CONSTRUCT UPDATED BILL & PERSIST
    // -------------------------------------------------------------------------
    final updatedBill = PurchaseBill(
      key: billId,
      billNumber: billNumber,
      vendorInvoiceNumber: vendorInvoiceNumber.trim(),
      vendorKey: vendorKey,
      vendorName: vendorName,
      vendorPhone: vendorPhone,
      vendorGst: vendorGst,
      vendorAddress: vendorAddress,
      purchaseDate: purchaseDate,
      uploadTimestamp: originalBill.uploadTimestamp,
      items: processedItems,
      subtotal: subtotalPaise / 100.0,
      totalQuantity: totalQty,
      totalDiscount: totalDiscountPaise / 100.0,
      totalTax: totalTaxPaise / 100.0,
      otherCharges: otherChargesPaise / 100.0,
      grandTotal: grandTotalPaise / 100.0,
      paidAmount: paidAmountPaise / 100.0,
      balanceDue: balanceDuePaise / 100.0,
      paymentStatus: paymentStatus,
      payments: paymentsList,
      attachment: originalBill.attachment,
      storagePath: originalBill.storagePath,
      invoiceExtractedTotal: originalBill.invoiceExtractedTotal,
      createdById: originalBill.createdById,
      createdByName: originalBill.createdByName,
      notes: notes,
      isDraft: false,
      createdAt: originalBill.createdAt,
      updatedAt: now,
      entrySource: originalBill.entrySource,
    );

    if (_billsBox.isOpen) {
      await _billsBox.put(billId, updatedBill.toMap());
    }

    if (Db.audit.isOpen) {
      await Db.audit.add({
        'action': 'Purchase Bill Updated',
        'entity': 'PurchaseBill',
        'entityId': billId,
        'billNumber': billNumber,
        'actorId': staffId,
        'actorName': staffName,
        'vendorName': vendorName,
        'oldGrandTotal': originalBill.grandTotal,
        'newGrandTotal': grandTotalPaise / 100.0,
        'balanceDiff': balanceDiff,
        'timestamp': now.toIso8601String(),
      });
    }

    // -------------------------------------------------------------------------
    // FIRESTORE SYNC (Non-blocking)
    // -------------------------------------------------------------------------
    if (Firebase.apps.isNotEmpty) {
      try {
        final firestore = FirebaseFirestore.instance;
        final docRef = firestore
            .collection('shops')
            .doc(sId)
            .collection('purchase_bills')
            .doc(billId);
        final billMap = updatedBill.toMap();
        await cloudWrite(docRef.set(billMap, SetOptions(merge: true)));

        final itemsCol = docRef.collection('items');
        for (final item in processedItems) {
          final itemId = item.id.isNotEmpty
              ? item.id
              : 'item_${processedItems.indexOf(item)}';
          await cloudWrite(itemsCol.doc(itemId).set(item.toMap(), SetOptions(merge: true)));
        }

        if (newPayment != null) {
          final payMap = newPayment.toMap();
          await cloudWrite(docRef
              .collection('payments')
              .doc(newPayment.paymentId)
              .set(payMap, SetOptions(merge: true)));

          final ledgerPayRef = firestore
              .collection('shops')
              .doc(sId)
              .collection('vendor_ledger')
              .doc('VL_${billId}_${newPayment.paymentId}');
          final ledgerPayData = <String, dynamic>{
            'id': 'VL_${billId}_${newPayment.paymentId}',
            'vendorId': vendorKey?.toString() ?? '',
            'vendorName': vendorName,
            'date': now.toIso8601String(),
            'type': 'Bill Payment',
            'reference': newPayment.transactionReference,
            'vendorInvoiceNumber': vendorInvoiceNumber,
            'debitPaise': 0,
            'debit': 0.0,
            'creditPaise': deltaPaidPaise,
            'credit': deltaPaidPaise / 100.0,
            // Vendor running balance (not this bill's balance due).
            'runningBalancePaise': getVendorPayablePaise(vendorKey),
            'runningBalance': getVendorPayablePaise(vendorKey) / 100.0,
            'notes': 'Payment via $paymentMethod ($billNumber)',
            'createdAt': FieldValue.serverTimestamp(),
          };
          await cloudWrite(ledgerPayRef.set(ledgerPayData, SetOptions(merge: true)));

          final cashBankRef = firestore
              .collection('shops')
              .doc(sId)
              .collection('accounting_cash_bank')
              .doc('CB_${billId}_${newPayment.paymentId}');
          final cashBankData = <String, dynamic>{
            'id': 'CB_${billId}_${newPayment.paymentId}',
            'entryType': 'CREDIT',
            'mode': paymentMethod,
            'amountPaise': deltaPaidPaise,
            'amount': deltaPaidPaise / 100.0,
            'category': 'PURCHASE_BILL_PAYMENT',
            'referenceId': billId,
            'billNumber': billNumber,
            'vendorId': vendorKey?.toString() ?? '',
            'vendorName': vendorName,
            'staffId': staffId,
            'staffName': staffName,
            'date': now.toIso8601String(),
            'createdAt': FieldValue.serverTimestamp(),
          };
          await cloudWrite(cashBankRef.set(cashBankData, SetOptions(merge: true)));
        }

        // Mirror the vendor payable to the same `parties` doc that bill
        // confirm and bill payment write (the old code incremented a
        // separate `vendors` doc, so the cloud balance never saw edits).
        // Written as the absolute local value so it cannot drift.
        for (final vk in {
          if (vendorKey != null) '$vendorKey': vendorKey,
          if (vendorChanged && originalBill.vendorKey != null)
            '${originalBill.vendorKey}': originalBill.vendorKey,
        }.entries) {
          final payable = getVendorPayablePaise(vk.value);
          final update = <String, dynamic>{
            'currentBalancePaise': payable,
            'balance': payable / 100.0,
            'updatedAt': FieldValue.serverTimestamp(),
          };
          for (final col in const ['parties', 'vendors']) {
            await cloudWrite(firestore
                .collection('shops')
                .doc(sId)
                .collection(col)
                .doc(vk.key)
                .set(update, SetOptions(merge: true)));
          }
        }
      } catch (e) {
        debugPrint(
            '[PurchaseBillService] Cloud Firestore update sync notice: $e');
      }
    }

    return updatedBill;
  }

  // ---------------------------------------------------------------------------
  // 5. SAVE DRAFT PURCHASE BILL
  // ---------------------------------------------------------------------------

  Future<PurchaseBill> savePurchaseBill({
    dynamic key,
    String? billNumber,
    required String vendorInvoiceNumber,
    required dynamic vendorKey,
    required String vendorName,
    required String vendorPhone,
    String? vendorGst,
    String? vendorAddress,
    required DateTime purchaseDate,
    required List<PurchaseBillItem> items,
    double otherCharges = 0.0,
    double initialPaidAmount = 0.0,
    String initialPaymentMethod = 'Cash',
    String? initialPaymentReference,
    BillAttachment? attachment,
    required String staffId,
    required String staffName,
    String? notes,
    bool isDraft = false,
  }) async {
    if (vendorKey == null && vendorName.trim().isEmpty) {
      throw Exception('Please select or create a vendor');
    }
    if (items.isEmpty) {
      throw Exception('Purchase bill must have at least one item');
    }
    if (!isDraft) {
      assertNotDuplicateBill(
        vendorInvoiceNumber: vendorInvoiceNumber,
        vendorKey: vendorKey,
        vendorName: vendorName,
        excludeKey: key,
        excludeBillNumber: billNumber,
      );
    }

    final now = DateTime.now();
    final finalBillNum = billNumber ?? await generateBillNumber();

    // 1. Calculate totals accurately
    double subtotal = 0.0;
    int totalQty = 0;
    double totalDiscount = 0.0;
    double totalTax = 0.0;

    for (final it in items) {
      subtotal += (it.quantity * it.purchaseRate);
      totalQty += it.quantity;
      totalDiscount += it.discount;
      totalTax += it.taxAmount;
    }

    final double grandTotal =
        (subtotal - totalDiscount + totalTax + otherCharges);
    final double safePaid = initialPaidAmount.clamp(0.0, grandTotal);
    final double balanceDue = (grandTotal - safePaid).clamp(0.0, grandTotal);

    final String paymentStatus = BillPaymentStatus.computeStatus(
      grandTotalPaise: (grandTotal * 100).round(),
      paidAmountPaise: (safePaid * 100).round(),
      isDraft: isDraft,
    );

    final paymentsList = <VendorPaymentRecord>[];
    if (safePaid > 0) {
      final payId = await generatePaymentId();
      final payRecord = VendorPaymentRecord(
        paymentId: payId,
        billNumber: finalBillNum,
        vendorKey: vendorKey,
        vendorName: vendorName,
        amount: safePaid,
        paymentDate: purchaseDate,
        paymentMethod: initialPaymentMethod,
        transactionReference: initialPaymentReference?.trim().isNotEmpty == true
            ? initialPaymentReference!.trim()
            : 'Initial Payment for $finalBillNum',
        notes: 'Initial payment recorded during purchase bill entry',
        recordedById: staffId,
        recordedByName: staffName,
      );
      paymentsList.add(payRecord);
    }

    final bill = PurchaseBill(
      key: key,
      billNumber: finalBillNum,
      vendorInvoiceNumber: vendorInvoiceNumber.trim(),
      vendorKey: vendorKey,
      vendorName: vendorName.trim(),
      vendorPhone: vendorPhone.trim(),
      vendorGst: vendorGst?.trim(),
      vendorAddress: vendorAddress?.trim(),
      purchaseDate: purchaseDate,
      uploadTimestamp: now,
      items: items,
      subtotal: subtotal,
      totalQuantity: totalQty,
      totalDiscount: totalDiscount,
      totalTax: totalTax,
      otherCharges: otherCharges,
      grandTotal: grandTotal,
      paidAmount: safePaid,
      balanceDue: balanceDue,
      paymentStatus: paymentStatus,
      payments: paymentsList,
      attachment: attachment,
      createdById: staffId,
      createdByName: staffName,
      notes: notes?.trim(),
      isDraft: isDraft,
      createdAt: now,
      updatedAt: now,
    );

    // Save to Hive purchaseBills box
    dynamic savedKey;
    if (key != null) {
      await _billsBox.put(key, bill.toMap());
      savedKey = key;
    } else {
      savedKey = await _billsBox.add(bill.toMap());
    }

    // Save initial payment to vendorPayments box if any. A draft moves no
    // money and no vendor balance, so its payment must not reach the vendor
    // ledger yet (it is recorded when the draft is confirmed).
    if (!isDraft) {
      for (final p in paymentsList) {
        await _paymentsBox.add(p.toMap()..['billKey'] = savedKey);
      }
    }

    // 2. If NOT draft, execute inventory stock increments & financial mutations atomically
    if (!isDraft) {
      // 2a. Update Inventory in Db.items & log stock movement
      for (final line in items) {
        dynamic targetKey = line.itemKey;
        if (targetKey == null) {
          // Attempt match by item name
          for (final k in Db.items.keys) {
            final existing = Db.items.get(k);
            if (existing is Map &&
                (existing['name']?.toString().toLowerCase() ==
                    line.name.toLowerCase())) {
              targetKey = k;
              break;
            }
          }
        }

        if (targetKey != null && Db.items.containsKey(targetKey)) {
          final cur = Db.items.get(targetKey);
          if (cur is Map) {
            final curMap = Map<String, dynamic>.from(cur);
            final oldStock = (curMap['stock'] as num?)?.toInt() ?? 0;
            final isMultiUnit =
                line.isMultiUnit || (curMap['isMultiUnit'] == true);
            if (isMultiUnit) {
              final factor = line.conversionFactor > 0
                  ? line.conversionFactor
                  : ((curMap['conversionFactor'] as num?)?.toInt() ?? 500);
              final addBaseQty = line.quantity * factor;
              final oldCost = (curMap['costPrice'] as num?)?.toDouble() ?? 0.0;

              // Dynamic Weighted Average Cost (WAC) per base unit for multi-unit consumables
              final newWacCost = ConsumablesService.calculateWAC(
                oldStockBase: oldStock,
                oldUnitCostBase: oldCost,
                newQuantityPurchase: line.quantity,
                newRatePurchase: line.purchaseRate,
                conversionFactor: factor,
              );

              curMap['stock'] = oldStock + addBaseQty;
              curMap['costPrice'] = newWacCost;
              curMap['isMultiUnit'] = true;
              curMap['itemType'] = 'Consumable / Raw Material';
              curMap['purchaseUnit'] = line.purchaseUnit;
              curMap['baseUnit'] = line.baseUnit;
              curMap['conversionFactor'] = factor;
              curMap['purchaseRate'] = line.purchaseRate;
              curMap['warranty'] = line.warrantyDuration;
              if (line.brand.isNotEmpty) curMap['brand'] = line.brand;
              if (line.model.isNotEmpty) curMap['model'] = line.model;
              await Db.items.put(targetKey, curMap);

              final moveDesc =
                  'Purchase Bill $finalBillNum (+${line.quantity} ${line.purchaseUnit} = +$addBaseQty ${line.baseUnit} @ ₹$newWacCost/${line.baseUnit})';
              await Db.stockMove(targetKey, line.name, addBaseQty, moveDesc);
            } else {
              // Standard retail product: update stock and latest purchase rate
              curMap['stock'] = oldStock + line.quantity;
              curMap['costPrice'] = line.purchaseRate;
              curMap['warranty'] = line.warrantyDuration;
              if (line.brand.isNotEmpty) curMap['brand'] = line.brand;
              if (line.model.isNotEmpty) curMap['model'] = line.model;
              await Db.items.put(targetKey, curMap);
              await Db.stockMove(targetKey, line.name, line.quantity,
                  'Purchase Bill $finalBillNum');
            }
          }
        } else {
          // Create new item in Db.items if not present
          final isMulti = line.isMultiUnit;
          if (isMulti) {
            final factor =
                line.conversionFactor > 0 ? line.conversionFactor : 500;
            final baseQty = line.quantity * factor;
            final effCost = line.purchaseRate / factor;

            final newItem = <String, dynamic>{
            ...spareGroupFor(vendorKey),
              'name': line.name,
              'category': line.category.isNotEmpty
                  ? line.category
                  : 'Consumable / Raw Material',
              'brand': line.brand,
              'model': line.model,
              'sku': line.sku,
              'stock': baseQty,
              'costPrice': double.parse(effCost.toStringAsFixed(4)),
              'sellingPrice': 0.0,
              'minStock': 200,
              'warranty': line.warrantyDuration,
              'isMultiUnit': true,
              'itemType': 'Consumable / Raw Material',
              'purchaseUnit': line.purchaseUnit,
              'baseUnit': line.baseUnit,
              'conversionFactor': factor,
              'purchaseRate': line.purchaseRate,
            };
            final newKey = await Db.items.add(newItem);
            final moveDesc =
                'Purchase Bill $finalBillNum (+${line.quantity} ${line.purchaseUnit} = +$baseQty ${line.baseUnit})';
            await Db.stockMove(newKey, line.name, baseQty, moveDesc);
          } else {
            final autoBarcode = line.sku.isNotEmpty
                ? line.sku
                : 'TKF${DateTime.now().millisecondsSinceEpoch}';
            final newItem = <String, dynamic>{
            ...spareGroupFor(vendorKey),
              'name': line.name,
              'category': line.category.isNotEmpty ? line.category : 'General',
              'brand': line.brand,
              'model': line.model,
              'sku': autoBarcode,
              'barcode': autoBarcode,
              'stock': line.quantity,
              'costPrice': line.purchaseRate,
              'sellingPrice': 0.0,
              'minStock': 3,
              'warranty': line.warrantyDuration,
              'isMultiUnit': false,
            };
            final newKey = await Db.items.add(newItem);
            await Db.stockMove(newKey, line.name, line.quantity,
                'Purchase Bill $finalBillNum');
          }
        }
      }

      // 2b. Financial adjustments
      // In TekFix, supplier balance is negative when we owe money:
      // When bill is created, unpaid balance increases debt: delta = -balanceDue
      if (vendorKey != null && balanceDue > 0) {
        await Db.adjustParty(vendorKey, -balanceDue);
      }

      // 2c. Bank/Cash movement for amount paid
      if (safePaid > 0) {
        await Db.moveMoney(initialPaymentMethod, -safePaid,
            'Purchase Bill $finalBillNum payment', category: 'vendor');
      }

      // 2d. Mirror in legacy Db.purchases for 100% backward compatibility
      if (Db.purchases.isOpen) {
        for (final line in items) {
          await Db.purchases.add({
            'createdAt': purchaseDate.toIso8601String(),
            'supplierKey': vendorKey,
            'supplierName': vendorName,
            'supplierPhone': vendorPhone,
            'itemKey': line.itemKey,
            'itemName': line.name,
            'qty': line.quantity,
            'unitCost': line.purchaseRate,
            'total': line.lineTotal,
            'mode': initialPaymentMethod,
            'invoiceNumber': vendorInvoiceNumber.trim(),
            'purchaseBillNumber': finalBillNum,
            'warranty': line.warrantyDuration,
            'warrantyExpiry': line.warrantyExpiryDate?.toIso8601String(),
            'imei': line.imeiOrSerial,
          });
        }
      }

      // 2e. Audit log
      if (Db.audit.isOpen) {
        await Db.audit.add({
          'action': 'Purchase Bill Confirmed',
          'entity': 'PurchaseBill',
          'entityId': finalBillNum,
          'actorId': staffId,
          'actorName': staffName,
          'timestamp': now.toIso8601String(),
          'details': {
            'vendor': vendorName,
            'total': grandTotal,
            'paid': safePaid,
            'balance': balanceDue,
            'itemCount': items.length,
          },
        });
      }
    }

    return bill.copyWith(key: savedKey);
  }

  // ---------------------------------------------------------------------------
  // 5. RECORD VENDOR PAYMENT ON A BILL
  // ---------------------------------------------------------------------------

  /// Undoes bill payment [paymentId]: the bill owes the amount again, the
  /// money goes back to cash/bank and the payment record is removed.
  /// [partyCredited]: the vendor balance was reduced when it was paid.
  /// [refundMoney]: false when the money was already put back.
  /// Returns false when the payment or its bill is not found.
  Future<bool> reverseBillPayment(String paymentId,
      {bool partyCredited = true,
      bool refundMoney = true,
      String reason = ''}) async {
    dynamic payKey;
    for (final k in _paymentsBox.keys) {
      final v = _paymentsBox.get(k);
      if (v is Map && v['paymentId'] == paymentId) payKey = k;
    }
    if (payKey == null) return false;
    final billKey = (_paymentsBox.get(payKey) as Map)['billKey'];
    final raw = billKey == null ? null : _billsBox.get(billKey);
    if (raw is! Map) return false;
    final bill = PurchaseBill.fromMap(raw, billKey);
    final pays = bill.payments.where((p) => p.paymentId == paymentId).toList();
    if (pays.isEmpty) return false;
    final pay = pays.first;
    final newPaidPaise = bill.paidAmountPaise - pay.amountPaise;
    await _billsBox.put(
        billKey,
        bill
            .copyWith(
              paidAmount: newPaidPaise / 100.0,
              balanceDue: (bill.balanceDuePaise + pay.amountPaise) / 100.0,
              paymentStatus: BillPaymentStatus.computeStatus(
                grandTotalPaise: bill.grandTotalPaise,
                paidAmountPaise: newPaidPaise,
                isDraft: bill.isDraft,
              ),
              payments: bill.payments
                  .where((p) => p.paymentId != paymentId)
                  .toList(),
              updatedAt: DateTime.now(),
            )
            .toMap());
    await _paymentsBox.delete(payKey);
    if (partyCredited && bill.vendorKey != null) {
      await Db.adjustParty(bill.vendorKey, -pay.amountPaise / 100.0);
    }
    if (refundMoney) {
      await Db.moveMoney(pay.paymentMethod, pay.amountPaise / 100.0,
          'Reversed Vendor Payment ${bill.billNumber} ($paymentId)',
          category: 'vendor');
    }
    await Db.logAction(
        action: 'Vendor Payment Reversed',
        entity: 'Payment',
        entityId: paymentId,
        newValue: {
          'bill': bill.billNumber,
          'vendor': bill.vendorName,
          'amount': pay.amountPaise / 100.0,
          'reason': reason,
        });
    return true;
  }

  /// One-time fix (shop PC): on 17 Dec 2026 ₹500 was paid twice on
  /// PB-2026-0026 (G NEXT VENGARA) because the vendor balance did not move
  /// (text vendor key, fixed in Db.partyKey). Keeps PAY-2026-0067 and moves
  /// the vendor balance for it; undoes PAY-2026-0068.
  /// Runs once sync is live: an edit made before that is undone by the
  /// cloud copy (v1.0.97 put the cash and vendor balance right, but the bill
  /// and the payment record came back from the cloud).
  /// Items bought on a spare vendor's bills are spare parts: in Spares,
  /// not "Mobile Phones", no IMEI. Bill import used to file a combo whose
  /// name has a phone brand ("iPhone XS Max combo") as a phone. Returns the
  /// number of items changed.
  Future<int> fixSpareVendorItems() async {
    var n = 0;
    for (final raw in _billsBox.values) {
      if (raw is! Map) continue;
      final v = Db.parties.get(Db.partyKey(raw['vendorKey']));
      if (v is! Map || !isSpareVendor(v)) continue;
      for (final line in (raw['items'] as List? ?? const [])) {
        if (line is! Map) continue;
        final k = line['itemKey'];
        final item = k == null ? null : Db.items.get(k);
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final g = '${m['itemGroup'] ?? ''}';
        if (g.isNotEmpty && g != kItemGroupSpare) continue; // owner chose
        final phone = m['category'] == 'Mobile Phones';
        if (g == kItemGroupSpare && !phone) continue;
        m['itemGroup'] = kItemGroupSpare;
        if (phone) {
          m['category'] = 'General';
          m['imeiRequired'] = false;
        }
        await Db.items.put(k, m);
        n++;
      }
    }
    return n;
  }

  /// One-time [fixSpareVendorItems] on the shop PC, once sync is live.
  Future<void> repairSpareVendorItemsOnce() async {
    const flag = 'fix_spare_vendor_items_20261218';
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    if (Db.settings.get(flag) == true) return;
    for (var i = 0; i < 90 && !SyncEngine.instance.live; i++) {
      await Future.delayed(const Duration(seconds: 10));
    }
    if (!SyncEngine.instance.live) return; // next start
    await Future.delayed(const Duration(seconds: 30)); // first cloud pull
    if (Db.settings.get(flag) == true) return;
    await Db.settings.put(flag, true);
    final n = await fixSpareVendorItems();
    debugPrint('[TekFix] spare vendor items moved to Spares: $n');
  }

  /// INV-UNAIS-1083 (Samsung M32 display, ₹1,900): the spare was entered
  /// as an external part named "680" at ₹0. It was the shop's own A32 4G
  /// combo (item 457, cost ₹680): bill it from stock, total unchanged.
  Future<bool> fixM32DisplayBill() async {
    const inv = 'INV-UNAIS-1083', job = 'SRV-20261220-M003';
    const itemId = 'u3jrUSMpYP0QyVNIYSMw';
    final itemKey = Db.items.keys.firstWhere(
        (k) => (Db.items.get(k) as Map?)?['_id'] == itemId,
        orElse: () => null);
    final saleKey = Db.sales.keys.firstWhere(
        (k) => (Db.sales.get(k) as Map?)?['invoice'] == inv,
        orElse: () => null);
    if (itemKey == null || saleKey == null) return false;
    final item = Map<String, dynamic>.from(Db.items.get(itemKey) as Map);
    final sale = Map<String, dynamic>.from(Db.sales.get(saleKey) as Map);
    final lines = [
      for (final l in (sale['items'] as List)) Map<String, dynamic>.from(l)
    ];
    final ext = lines.indexWhere((l) => l['name'] == '680 [EXTERNAL SPARE]');
    if (ext < 0) return false; // already fixed
    final total = (sale['total'] as num).toDouble();
    final cost = (item['costPrice'] as num).toDouble();
    final price = (item['sellingPrice'] as num).toDouble().clamp(0, total);
    final name = '${item['name']}';
    lines[ext] = {
      'itemId': itemId,
      'name': '$name [INVENTORY]',
      'qty': 1,
      'price': price,
      'costPrice': cost,
      'lineTotal': price,
      'isExternal': false,
      'source': 'INVENTORY',
      'warranty': 'No Warranty',
    };
    lines[0]['price'] = total - price; // service charge
    sale['items'] = lines;
    if (sale['profit'] is num) sale['profit'] = total - cost;
    await Db.sales.put(saleKey, sale);

    for (final k in Db.services.keys) {
      final j = Db.services.get(k);
      if (j is! Map || j['jobId'] != job) continue;
      final m = Map<String, dynamic>.from(j);
      m['parts'] = [
        {
          'itemId': itemId,
          'itemName': name,
          'model': '',
          'category': '${item['category'] ?? ''}',
          'quantity': 1,
          'unitPricePaise': (price * 100).round(),
          'totalPricePaise': (price * 100).round(),
          'source': 'INVENTORY',
          'noWarranty': true,
          'warranty': 'No Warranty',
        }
      ];
      await Db.services.put(k, m);
    }
    final stock = (item['stock'] as num?)?.toInt() ?? 0;
    item['stock'] = stock > 0 ? stock - 1 : 0;
    await Db.items.put(itemKey, item);
    await Db.stockMove(itemKey, name, -1, 'Service $job Consumption');
    await Db.logAction(
        action: 'Service Bill Corrected',
        entity: 'Invoice',
        entityId: inv,
        newValue: 'External "680" ₹0 → $name from stock (cost ₹$cost)');
    return true;
  }

  /// One-time [fixM32DisplayBill] on the shop PC, once sync is live.
  Future<void> repairM32DisplayBillOnce() async {
    const flag = 'fix_m32_display_bill_20261221';
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    if (Db.settings.get(flag) == true) return;
    for (var i = 0; i < 90 && !SyncEngine.instance.live; i++) {
      await Future.delayed(const Duration(seconds: 10));
    }
    if (!SyncEngine.instance.live) return; // next start
    await Future.delayed(const Duration(seconds: 30)); // first cloud pull
    if (Db.settings.get(flag) == true) return;
    await Db.settings.put(flag, true);
    debugPrint('[TekFix] M32 bill fixed: ${await fixM32DisplayBill()}');
  }

  Future<void> repairGnextDuplicatePayment() async {
    const moneyFlag = 'fix_gnext_dup_payment_20261217'; // cash + party done
    const flag = 'fix_gnext_dup_payment_20261217_b';
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    if (Db.settings.get(flag) == true) return;
    for (var i = 0; i < 90 && !SyncEngine.instance.live; i++) {
      await Future.delayed(const Duration(seconds: 10));
    }
    if (!SyncEngine.instance.live) return; // next start
    await Future.delayed(const Duration(seconds: 30)); // first cloud pull
    if (!Hive.isBoxOpen(boxVendorPayments) || !Hive.isBoxOpen(boxPurchaseBills)) {
      return;
    }
    if (Db.settings.get(flag) == true) return;
    final moneyDone = Db.settings.get(moneyFlag) == true;
    await Db.settings.put(flag, true); // never twice, even if a step fails
    await Db.settings.put(moneyFlag, true);
    final reversed = await reverseBillPayment('PAY-2026-0068',
        partyCredited: false,
        refundMoney: !moneyDone,
        reason: 'Duplicate of PAY-2026-0067');
    if (!reversed || moneyDone) return;
    final kept = _paymentsBox.values.any(
        (v) => v is Map && v['paymentId'] == 'PAY-2026-0067');
    if (kept) await Db.adjustParty(47, 500);
  }

  Future<PurchaseBill> recordBillPayment({
    required dynamic billKey,
    required double amount,
    required DateTime paymentDate,
    required String paymentMethod,
    required String transactionReference,
    String? notes,
    required String staffId,
    required String staffName,
    String? shopId,
  }) async {
    final raw = _billsBox.get(billKey);
    if (raw is! Map) throw Exception('Purchase bill not found');
    final bill = PurchaseBill.fromMap(raw, billKey);

    final int amountPaise = (amount * 100).round();
    if (amountPaise <= 0) {
      throw Exception('Payment amount must be greater than zero');
    }

    if (bill.balanceDuePaise <= 0) {
      throw Exception('This purchase bill is already fully settled.');
    }

    if (amountPaise > bill.balanceDuePaise) {
      throw Exception(
        'Payment (₹${(amountPaise / 100).toStringAsFixed(2)}) exceeds bill balance due (₹${(bill.balanceDuePaise / 100).toStringAsFixed(2)}). Use Advance Payment for excess amounts.',
      );
    }

    final payId = await generatePaymentId();
    final payment = VendorPaymentRecord(
      paymentId: payId,
      billKey: billKey,
      billNumber: bill.billNumber,
      vendorKey: bill.vendorKey,
      vendorName: bill.vendorName,
      amount: amountPaise / 100.0,
      paymentDate: paymentDate,
      paymentMethod: paymentMethod,
      transactionReference: transactionReference.trim(),
      notes: notes?.trim(),
      recordedById: staffId,
      recordedByName: staffName,
    );

    final int newPaidPaise = bill.paidAmountPaise + amountPaise;
    final int newBalancePaise =
        (bill.grandTotalPaise - newPaidPaise).clamp(0, bill.grandTotalPaise);
    final String newStatus = BillPaymentStatus.computeStatus(
      grandTotalPaise: bill.grandTotalPaise,
      paidAmountPaise: newPaidPaise,
      isDraft: bill.isDraft,
    );

    final sId = (shopId != null && shopId.isNotEmpty)
        ? shopId
        : Db.setting('shop_id', 'tekfix');
    final billId =
        bill.key?.toString() ?? bill.billNumber.replaceAll('/', '_');
    final vDocId = bill.vendorKey?.toString() ??
        'VENDOR_${bill.vendorName.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_')}';

    // -------------------------------------------------------------------------
    // FIRESTORE ATOMIC TRANSACTION (Reads Before Writes)
    // -------------------------------------------------------------------------
    if (Firebase.apps.isNotEmpty) {
      try {
        final firestore = FirebaseFirestore.instance;
        final billRef = firestore
            .collection('shops')
            .doc(sId)
            .collection('purchase_bills')
            .doc(billId);
        final partyRef = firestore
            .collection('shops')
            .doc(sId)
            .collection('parties')
            .doc(vDocId);
        final vendorRef = firestore
            .collection('shops')
            .doc(sId)
            .collection('vendors')
            .doc(vDocId);

        await runShopTransaction(firestore, (transaction) async {
          // READ PHASE
          final billSnap = await transaction.get(billRef);
          DocumentSnapshot<Map<String, dynamic>>? partySnap;
          try {
            partySnap = await transaction.get(partyRef);
          } catch (_) {}

          int remoteGrandPaise = bill.grandTotalPaise;
          int remotePaidPaise = bill.paidAmountPaise;

          if (billSnap.exists && billSnap.data() != null) {
            final bData = billSnap.data()!;
            remoteGrandPaise = (bData['grandTotalPaise'] as num?)?.toInt() ??
                (((bData['grandTotal'] as num?)?.toDouble() ??
                            bill.grandTotal) *
                        100)
                    .round();
            remotePaidPaise = (bData['paidAmountPaise'] as num?)?.toInt() ??
                (((bData['paidAmount'] as num?)?.toDouble() ??
                            bill.paidAmount) *
                        100)
                    .round();
          }

          final remoteBalPaise =
              (remoteGrandPaise - remotePaidPaise).clamp(0, remoteGrandPaise);
          if (amountPaise > remoteBalPaise) {
            throw Exception(
              'Payment (₹${(amountPaise / 100).toStringAsFixed(2)}) exceeds live balance due (₹${(remoteBalPaise / 100).toStringAsFixed(2)}).',
            );
          }

          // Vendor balance before this payment, from the local party (the
          // local adjust runs after this transaction). The cloud mirror can
          // miss parties-screen / advance payments and bill edits.
          final int vendorBalPaise = bill.vendorKey != null
              ? getVendorPayablePaise(bill.vendorKey)
              : (((partySnap?.data()?['currentBalancePaise']) as num?)
                      ?.toInt() ??
                  0);

          final finalPaidPaise = remotePaidPaise + amountPaise;
          final finalBalPaise =
              (remoteGrandPaise - finalPaidPaise).clamp(0, remoteGrandPaise);
          final finalStatus = BillPaymentStatus.computeStatus(
            grandTotalPaise: remoteGrandPaise,
            paidAmountPaise: finalPaidPaise,
            isDraft: bill.isDraft,
          );
          final newVendorBalPaise = vendorBalPaise - amountPaise;

          // WRITE PHASE
          // 1. Payment subcollection
          final billPayRef = billRef.collection('payments').doc(payId);
          transaction.set(billPayRef, payment.toMap());

          // 2. Bill document updates
          final billUpdates = <String, dynamic>{
            'paidAmountPaise': finalPaidPaise,
            'paidAmount': finalPaidPaise / 100.0,
            'balanceDuePaise': finalBalPaise,
            'balanceDue': finalBalPaise / 100.0,
            'paymentStatus': finalStatus,
            'lastUpdatedById': staffId,
            'lastUpdatedByName': staffName,
            'updatedAt': FieldValue.serverTimestamp(),
          };
          transaction.set(billRef, billUpdates, SetOptions(merge: true));

          // 3. Vendor current balance updates
          final vendorUpdates = <String, dynamic>{
            'currentBalancePaise': newVendorBalPaise,
            'balance': newVendorBalPaise / 100.0,
            'updatedAt': FieldValue.serverTimestamp(),
          };
          transaction.set(partyRef, vendorUpdates, SetOptions(merge: true));
          transaction.set(vendorRef, vendorUpdates, SetOptions(merge: true));

          // 4. Vendor Ledger entry
          final ledgerPayRef = firestore
              .collection('shops')
              .doc(sId)
              .collection('vendor_ledger')
              .doc('VL_$payId');
          final ledgerPayData = <String, dynamic>{
            'id': 'VL_$payId',
            'paymentId': payId,
            'vendorId': vDocId,
            'vendorName': bill.vendorName,
            'date': paymentDate.toIso8601String(),
            'type': 'Payment',
            'reference': transactionReference.trim().isNotEmpty
                ? transactionReference.trim()
                : bill.billNumber,
            'vendorInvoiceNumber': bill.vendorInvoiceNumber,
            'debitPaise': 0,
            'debit': 0.0,
            'creditPaise': amountPaise,
            'credit': amountPaise / 100.0,
            'runningBalancePaise': newVendorBalPaise,
            'runningBalance': newVendorBalPaise / 100.0,
            'notes': notes?.trim().isNotEmpty == true
                ? notes!.trim()
                : 'Payment via $paymentMethod for ${bill.billNumber}',
            'createdAt': FieldValue.serverTimestamp(),
          };
          transaction.set(ledgerPayRef, ledgerPayData);

          // 5. Accounting Cash/Bank entry
          final cashBankRef = firestore
              .collection('shops')
              .doc(sId)
              .collection('accounting_cash_bank')
              .doc('CB_$payId');
          final cashBankData = <String, dynamic>{
            'id': 'CB_$payId',
            'paymentId': payId,
            'entryType': 'CREDIT',
            'mode': paymentMethod,
            'amountPaise': amountPaise,
            'amount': amountPaise / 100.0,
            'category': 'PURCHASE_BILL_PAYMENT',
            'referenceId': billId,
            'billNumber': bill.billNumber,
            'vendorId': vDocId,
            'vendorName': bill.vendorName,
            'staffId': staffId,
            'staffName': staffName,
            'date': paymentDate.toIso8601String(),
            'notes': notes?.trim(),
            'createdAt': FieldValue.serverTimestamp(),
          };
          transaction.set(cashBankRef, cashBankData);
        });
      } catch (e) {
        debugPrint(
            '[PurchaseBillService] Cloud Firestore payment transaction notice: $e');
      }
    }

    // -------------------------------------------------------------------------
    // LOCAL STATE & HIVE STORAGE UPDATES
    // -------------------------------------------------------------------------
    final updatedPayments = List<VendorPaymentRecord>.from(bill.payments)
      ..add(payment);

    final updatedBill = bill.copyWith(
      paidAmount: newPaidPaise / 100.0,
      balanceDue: newBalancePaise / 100.0,
      paymentStatus: newStatus,
      payments: updatedPayments,
      lastUpdatedById: staffId,
      lastUpdatedByName: staffName,
      updatedAt: DateTime.now(),
    );

    await _billsBox.put(billKey, updatedBill.toMap());
    await _paymentsBox.add(payment.toMap()..['billKey'] = billKey);

    // Financial adjustments:
    // Paying reduces debt owed to supplier (moves balance towards 0)
    if (bill.vendorKey != null) {
      await Db.adjustParty(bill.vendorKey, amountPaise / 100.0);
    }
    // Moves money out of cash/bank
    await Db.moveMoney(
        paymentMethod, -(amountPaise / 100.0), 'Vendor Payment ${bill.billNumber}', category: 'vendor');

    // Audit log
    if (Db.audit.isOpen) {
      await Db.audit.add({
        'action': 'Vendor Payment Recorded',
        'entity': 'Payment',
        'entityId': payId,
        'actorId': staffId,
        'actorName': staffName,
        'timestamp': DateTime.now().toIso8601String(),
        'details': {
          'billNumber': bill.billNumber,
          'vendor': bill.vendorName,
          'amount': amountPaise / 100.0,
          'amountPaise': amountPaise,
          'method': paymentMethod,
          'ref': transactionReference,
          'newPaymentStatus': newStatus,
          'newBalanceDuePaise': newBalancePaise,
        },
      });
    }

    return updatedBill;
  }

  /// One-time migration & reconciliation utility.
  /// Scans all local Hive bills and Cloud Firestore purchase bills,
  /// recomputes balanceDue and paymentStatus using integer paise,
  /// and updates any mismatched records.
  Future<int> reconcileExistingBillsPaymentStatus({String? shopId}) async {
    int updatedCount = 0;
    final sId = (shopId != null && shopId.isNotEmpty)
        ? shopId
        : Db.setting('shop_id', 'tekfix');

    // 1. Reconcile local Hive bills
    if (_billsBox.isOpen) {
      for (final key in _billsBox.keys) {
        final raw = _billsBox.get(key);
        if (raw is! Map) continue;
        final bill = PurchaseBill.fromMap(raw, key);
        final calculatedBalPaise =
            (bill.grandTotalPaise - bill.paidAmountPaise).clamp(0, bill.grandTotalPaise);
        final calculatedStatus = BillPaymentStatus.computeStatus(
          grandTotalPaise: bill.grandTotalPaise,
          paidAmountPaise: bill.paidAmountPaise,
          isDraft: bill.isDraft,
        );

        final storedStatus = raw['paymentStatus']?.toString();
        final storedBalPaise = (raw['balanceDuePaise'] as num?)?.toInt();

        if (storedStatus != calculatedStatus || storedBalPaise != calculatedBalPaise) {
          final updatedBill = bill.copyWith(
            balanceDue: calculatedBalPaise / 100.0,
            paymentStatus: calculatedStatus,
          );
          await _billsBox.put(key, updatedBill.toMap());
          updatedCount++;
        }
      }
    }

    // 2. Reconcile Cloud Firestore bills
    if (Firebase.apps.isNotEmpty) {
      try {
        final firestore = FirebaseFirestore.instance;
        final snap = await firestore
            .collection('shops')
            .doc(sId)
            .collection('purchase_bills')
            .get();

        final batch = firestore.batch();
        int batchOps = 0;

        for (final doc in snap.docs) {
          final data = doc.data();
          final grandPaise = (data['grandTotalPaise'] as num?)?.toInt() ??
              (((data['grandTotal'] as num?)?.toDouble() ?? 0.0) * 100).round();
          final paidPaise = (data['paidAmountPaise'] as num?)?.toInt() ??
              (((data['paidAmount'] as num?)?.toDouble() ?? 0.0) * 100).round();
          final isDraft = data['isDraft'] == true;

          final calculatedBalPaise =
              (grandPaise - paidPaise).clamp(0, grandPaise);
          final calculatedStatus = BillPaymentStatus.computeStatus(
            grandTotalPaise: grandPaise,
            paidAmountPaise: paidPaise,
            isDraft: isDraft,
          );

          final storedStatus = data['paymentStatus']?.toString();
          final storedBalPaise = (data['balanceDuePaise'] as num?)?.toInt();

          if (storedStatus != calculatedStatus || storedBalPaise != calculatedBalPaise) {
            batch.update(doc.reference, {
              'balanceDuePaise': calculatedBalPaise,
              'balanceDue': calculatedBalPaise / 100.0,
              'paymentStatus': calculatedStatus,
              'reconciledAt': FieldValue.serverTimestamp(),
            });
            batchOps++;
            if (batchOps >= 450) {
              await cloudWrite(batch.commit());
              batchOps = 0;
            }
          }
        }
        if (batchOps > 0) {
          await cloudWrite(batch.commit());
        }
      } catch (e) {
        debugPrint(
            '[PurchaseBillService] Cloud Firestore reconciliation notice: $e');
      }
    }

    return updatedCount;
  }

  // ---------------------------------------------------------------------------
  // 6. RECORD VENDOR ADVANCE PAYMENT
  // ---------------------------------------------------------------------------

  Future<VendorPaymentRecord> recordAdvancePayment({
    required dynamic vendorKey,
    required String vendorName,
    required double amount,
    DateTime? paymentDate,
    required String paymentMethod,
    required String transactionReference,
    String? notes,
    required String staffId,
    required String staffName,
  }) async {
    if (amount <= 0) {
      throw Exception('Advance amount must be greater than zero');
    }
    if (vendorKey == null) {
      throw Exception('Please select a vendor for advance payment');
    }

    final effectiveDate = paymentDate ?? DateTime.now();
    final payId = await generatePaymentId();
    final payment = VendorPaymentRecord(
      paymentId: payId,
      billNumber: 'ADVANCE',
      vendorKey: vendorKey,
      vendorName: vendorName,
      amount: amount,
      paymentDate: effectiveDate,
      paymentMethod: paymentMethod,
      transactionReference: transactionReference.trim(),
      notes: notes?.trim() ?? 'Advance payment to vendor',
      recordedById: staffId,
      recordedByName: staffName,
      isAdvance: true,
    );

    await _paymentsBox.add(payment.toMap());

    // Advance payment gives us credit with the supplier:
    await Db.adjustParty(vendorKey, amount);
    await Db.moveMoney(
        paymentMethod, -amount, 'Vendor Advance Payment: $vendorName', category: 'vendor');

    if (Db.audit.isOpen) {
      await Db.audit.add({
        'action': 'Vendor Advance Recorded',
        'entity': 'Payment',
        'entityId': payId,
        'actorId': staffId,
        'actorName': staffName,
        'timestamp': DateTime.now().toIso8601String(),
        'details': {
          'vendor': vendorName,
          'amount': amount,
          'method': paymentMethod,
        },
      });
    }

    return payment;
  }

  /// Records a purchase return (credit note / refund from vendor).
  /// Vendor balance = bills − returns − payments.
  /// Atomically adjusts the vendor's party balance in integer paise,
  /// reverses local item stock if items are returned, and logs the return.
  Future<VendorPaymentRecord> recordPurchaseReturn({
    required dynamic vendorKey,
    required String vendorName,
    required String staffId,
    required String staffName,
    double? amount,
    int? returnAmountPaise,
    DateTime? returnDate,
    String? billNumber,
    dynamic billKey,
    String paymentMethod = 'Credit Note',
    String? returnType,
    String? returnReference,
    String? reason,
    String? notes,
    List<PurchaseBillItem> items = const [],
    List<Map<String, dynamic>> returnedItems = const [],
  }) async {
    // 1. Strict Owner-only permission check
    if (!isCallerOwner()) {
      throw StateError(
          'Owner permission required (ഉടമസ്ഥന്റെ അനുമതി ആവശ്യമാണ്)');
    }

    final int amountPaise = returnAmountPaise ??
        (amount != null ? (amount * 100).round() : 0);
    if (amountPaise <= 0) {
      throw ArgumentError('Return amount must be positive');
    }
    final now = DateTime.now();
    final date = returnDate ?? now;
    final retId = returnReference ?? await generateReturnId();
    final effectiveMethod = (returnType == 'cash_refund')
        ? 'Cash'
        : (returnType == 'credit_note' ? 'Credit Note' : paymentMethod);
    final effectiveNotes = reason ?? notes ?? 'Purchase Return';

    // 2. Idempotency check: if this return ID was already recorded, skip re-saving!
    if (_paymentsBox.isOpen) {
      for (final pk in _paymentsBox.keys) {
        final pRaw = _paymentsBox.get(pk);
        if (pRaw is Map &&
            (pRaw['paymentId'] == retId ||
                pRaw['transactionReference'] == retId)) {
          return VendorPaymentRecord.fromMap(pRaw);
        }
      }
    }

    // 3. Return limit check: all returns against a bill must not exceed bill.grandTotalPaise
    if (billKey != null || (billNumber != null && billNumber.isNotEmpty)) {
      PurchaseBill? bill;
      if (billKey != null && _billsBox.isOpen) {
        final raw = _billsBox.get(billKey);
        if (raw is Map) bill = PurchaseBill.fromMap(raw, billKey);
      }
      if (bill == null && billNumber != null && _billsBox.isOpen) {
        for (final bk in _billsBox.keys) {
          final raw = _billsBox.get(bk);
          if (raw is Map && raw['billNumber'] == billNumber) {
            bill = PurchaseBill.fromMap(raw, bk);
            break;
          }
        }
      }

      if (bill != null) {
        int existingReturnsPaise = 0;
        if (_paymentsBox.isOpen) {
          for (final pk in _paymentsBox.keys) {
            final pRaw = _paymentsBox.get(pk);
            if (pRaw is Map) {
              final isRet = pRaw['isReturn'] == true ||
                  pRaw['paymentMethod'] == 'Credit Note' ||
                  pRaw['paymentMethod'] == 'Purchase Return';
              final bKeyMatch = billKey != null &&
                  (pRaw['billKey'] == billKey ||
                      '${pRaw['billKey']}' == '$billKey');
              final bNumMatch = pRaw['billNumber'] == bill.billNumber;
              if (isRet && (bKeyMatch || bNumMatch)) {
                final amt = (pRaw['amount'] as num?)?.toDouble();
                final amtPaise = (pRaw['amountPaise'] as num?)?.toInt();
                existingReturnsPaise += amtPaise ??
                    (amt != null ? (amt * 100).round() : 0);
              }
            }
          }
        }

        if (existingReturnsPaise + amountPaise > bill.grandTotalPaise) {
          throw ArgumentError(
              'Return exceeds bill (റിട്ടേൺ ബില്ലിനേക്കാൾ കൂടുതലാണ്)');
        }
      }
    }

    // 4. If items were returned, deduct their stock from Db.items and log stock movement
    if (items.isNotEmpty && Db.items.isOpen) {
      for (final item in items) {
        dynamic matchedKey = item.itemKey;
        if (matchedKey != null && Db.items.containsKey(matchedKey)) {
          final existing = Db.items.get(matchedKey);
          if (existing is Map) {
            final m = Map<String, dynamic>.from(existing);
            final oldStock = (m['stock'] as num?)?.toInt() ?? 0;
            final baseQty = item.isMultiUnit
                ? (item.quantity * item.conversionFactor)
                : item.quantity;
            final newStock = nonNegativeStock(oldStock, -baseQty);
            m['stock'] = newStock;
            await Db.items.put(matchedKey, m);
            await Db.stockMove(
              matchedKey,
              item.name,
              newStock - oldStock,
              'Purchase Return $retId (-${item.quantity} ${item.purchaseUnit})',
            );
          }
        }
      }
    }
    if (returnedItems.isNotEmpty && Db.items.isOpen) {
      for (final it in returnedItems) {
        dynamic matchedKey = it['itemId'] ?? it['itemKey'] ?? it['id'];
        final qty = (it['quantity'] as num?)?.toInt() ?? 1;
        if (matchedKey != null && Db.items.containsKey(matchedKey)) {
          final existing = Db.items.get(matchedKey);
          if (existing is Map) {
            final m = Map<String, dynamic>.from(existing);
            final oldStock = (m['stock'] as num?)?.toInt() ?? 0;
            final newStock = nonNegativeStock(oldStock, -qty);
            m['stock'] = newStock;
            await Db.items.put(matchedKey, m);
            await Db.stockMove(
              matchedKey,
              m['name']?.toString() ?? 'Item',
              newStock - oldStock,
              'Purchase Return $retId (-$qty)',
            );
          }
        }
      }
    }

    // 5. Adjust vendor balance in Db.parties atomically
    // TekFix convention: supplier balance is negative when we owe money.
    // A purchase return reduces what we owe, so we add +amount to the party balance.
    if (effectiveMethod == 'Credit Note' ||
        effectiveMethod == 'On Account' ||
        effectiveMethod == 'Purchase Return') {
      await Db.adjustParty(vendorKey, amountPaise / 100.0);
    } else if (effectiveMethod == 'Cash') {
      // If vendor gave cash refund directly to shop drawer:
      await Db.moveMoney('Cash', amountPaise / 100.0,
          'Purchase Return $retId cash from $vendorName', category: 'vendor');
    } else if (effectiveMethod == 'Bank Transfer' || effectiveMethod == 'UPI') {
      await Db.moveMoney('Bank', amountPaise / 100.0,
          'Purchase Return $retId refund from $vendorName');
    }

    // 6. Record in _paymentsBox as a return credit
    final record = VendorPaymentRecord(
      paymentId: retId,
      billKey: billKey,
      billNumber: billNumber ?? retId,
      vendorKey: vendorKey,
      vendorName: vendorName,
      amount: amountPaise / 100.0,
      paymentDate: date,
      paymentMethod: effectiveMethod,
      transactionReference: retId,
      notes: effectiveNotes,
      recordedById: staffId,
      recordedByName: staffName,
      isAdvance: false,
      isReturn: true,
    );

    if (_paymentsBox.isOpen) {
      await _paymentsBox.add(record.toMap());
    }

    // 7. If linked to a specific bill, reduce bill's balance due if applicable
    if (billKey != null && _billsBox.isOpen) {
      final raw = _billsBox.get(billKey);
      if (raw is Map) {
        final b = PurchaseBill.fromMap(raw, billKey);
        if (effectiveMethod == 'Credit Note' ||
            effectiveMethod == 'On Account' ||
            effectiveMethod == 'Purchase Return') {
          final newBalDuePaise = (b.balanceDuePaise - amountPaise) < 0
              ? 0
              : (b.balanceDuePaise - amountPaise);
          final updatedBill = b.copyWith(
            balanceDue: newBalDuePaise / 100.0,
            updatedAt: now,
          );
          await _billsBox.put(billKey, updatedBill.toMap());
        }
      }
    }

    // 8. Audit log
    if (Db.audit.isOpen) {
      await Db.audit.add({
        'action': 'Purchase Return Recorded',
        'entity': 'PurchaseReturn',
        'entityId': retId,
        'vendorName': vendorName,
        'amount': amountPaise / 100.0,
        'paymentMethod': effectiveMethod,
        'actorId': staffId,
        'actorName': staffName,
        'timestamp': now.toIso8601String(),
        'reason': effectiveNotes,
      });
    }

    return record;
  }

  /// Deletes a draft bill OR voids a confirmed purchase bill.
  /// Owner-only operation.
  /// Vendor balance = bills − returns − payments.
  /// For confirmed bills:
  /// - Idempotent: if already voided, skips adjusting balance or stock.
  /// - Sets bill status to 'voided', stores voidReason, voidedBy, voidedAt in Hive and Firestore.
  /// - Deducts purchased items from local inventory stock
  /// - Keeps existing payments in vendor ledger as advance payments on-account
  /// - Atomically lowers vendor payable by bill.grandTotalPaise once
  /// - Excluded from vendor ledger and payable calculations.
  Future<void> deletePurchaseBill(
    dynamic billKey, {
    String? reason,
    String? staffId,
    String? staffName,
  }) async {
    // 1. Strict Owner-only check
    if (!isCallerOwner()) {
      throw StateError(
          'Owner permission required (ഉടമസ്ഥന്റെ അനുമതി ആവശ്യമാണ്)');
    }

    if (billKey == null || !_billsBox.isOpen) return;
    final raw = _billsBox.get(billKey);
    if (raw is! Map) return;

    final bill = PurchaseBill.fromMap(raw, billKey);

    // If it's a draft, just hard delete it from _billsBox
    if (bill.isDraft) {
      await _billsBox.delete(billKey);
      return;
    }

    // 2. Idempotency check: if already voided, do NOT adjust balance or stock again!
    if (bill.isVoided ||
        raw['isVoided'] == true ||
        raw['paymentStatus'] == 'voided') {
      return;
    }

    final now = DateTime.now();

    // 3. Mark bill as VOIDED in Hive _billsBox
    final voidedBill = bill.copyWith(
      paymentStatus: 'voided',
      isVoided: true,
      voidReason: reason ?? 'Voided by owner',
      voidedBy: staffName ?? staffId ?? 'Owner',
      voidedAt: now,
      updatedAt: now,
    );
    await _billsBox.put(billKey, voidedBill.toMap());

    // 4. Stock reversal: deduct bill items from Db.items
    if (Db.items.isOpen) {
      for (final line in bill.items) {
        dynamic matchedKey = line.itemKey;
        if (matchedKey != null && Db.items.containsKey(matchedKey)) {
          final existing = Db.items.get(matchedKey);
          if (existing is Map) {
            final m = Map<String, dynamic>.from(existing);
            final oldStock = (m['stock'] as num?)?.toInt() ?? 0;
            final baseQty = line.isMultiUnit
                ? (line.quantity * line.conversionFactor)
                : line.quantity;
            final newStock = nonNegativeStock(oldStock, -baseQty);
            m['stock'] = newStock;
            await Db.items.put(matchedKey, m);
            await Db.stockMove(
              matchedKey,
              line.name,
              newStock - oldStock,
              'Purchase Bill ${bill.billNumber} voided (-$baseQty)',
            );
          }
        }
      }
    }

    // 5. Payments: Any payments recorded against this bill in _paymentsBox
    // must NOT disappear (money was paid from drawer/bank). Convert them to
    // advance payments on-account so they remain credited to the vendor.
    if (_paymentsBox.isOpen) {
      for (final pk in _paymentsBox.keys) {
        final pRaw = _paymentsBox.get(pk);
        if (pRaw is Map &&
            (pRaw['billKey'] == billKey ||
                '${pRaw['billKey']}' == '$billKey' ||
                pRaw['billNumber'] == bill.billNumber)) {
          final pMap = Map<String, dynamic>.from(pRaw);
          pMap['isAdvance'] = true;
          pMap['notes'] =
              (pMap['notes'] != null && '${pMap['notes']}'.isNotEmpty)
                  ? '${pMap['notes']} (from voided bill ${bill.billNumber})'
                  : 'Advance (from voided bill ${bill.billNumber})';
          await _paymentsBox.put(pk, pMap);
        }
      }
    }

    // 6. Atomically adjust vendor balance in Db.parties
    // When the bill was confirmed, the vendor was credited with bill.grandTotalPaise.
    // Voiding the bill reduces what we owe by bill.grandTotalPaise:
    if (bill.vendorKey != null && Hive.isBoxOpen(boxParties)) {
      await Db.adjustParty(bill.vendorKey, bill.grandTotalPaise / 100.0);
    }

    // 7. Remove mirrored rows from legacy Db.purchases
    if (Db.purchases.isOpen) {
      final keysToRemove = <dynamic>[];
      for (final pk in Db.purchases.keys) {
        final p = Db.purchases.get(pk);
        if (p is Map && p['purchaseBillNumber'] == bill.billNumber) {
          keysToRemove.add(pk);
        }
      }
      for (final pk in keysToRemove) {
        await Db.purchases.delete(pk);
      }
    }

    // 8. Dual-write VOID update to Firestore (shop sub-collection and root)
    if (Firebase.apps.isNotEmpty) {
      try {
        final sId = Db.setting('shop_id', 'tekfix');
        final billId = billKey.toString().isNotEmpty
            ? billKey.toString()
            : bill.billNumber.replaceAll('/', '_');
        final firestore = FirebaseFirestore.instance;
        final docRef = firestore
            .collection('shops')
            .doc(sId)
            .collection('purchase_bills')
            .doc(billId);
        final voidUpdate = {
          'isVoided': true,
          'paymentStatus': 'voided',
          'status': 'voided',
          'voidReason': reason ?? 'Voided by owner',
          'voidedBy': staffName ?? staffId ?? 'Owner',
          'voidedAt': now.toIso8601String(),
          'updatedAt': now.toIso8601String(),
        };
        await cloudWrite(docRef.set(voidUpdate, SetOptions(merge: true)));
      } catch (e) {
        debugPrint('[PurchaseBillService] Firestore void update notice: $e');
      }
    }

    // 9. Audit log
    if (Db.audit.isOpen) {
      await Db.audit.add({
        'action': 'Purchase Bill Voided',
        'entity': 'PurchaseBill',
        'entityId': bill.billNumber,
        'vendorKey': bill.vendorKey,
        'vendorName': bill.vendorName,
        'grandTotal': bill.grandTotal,
        'paidAmount': bill.paidAmount,
        'balanceDue': bill.balanceDue,
        'actorId': staffId ?? 'Owner',
        'actorName': staffName ?? 'Owner',
        'timestamp': now.toIso8601String(),
        'reason': reason ?? 'Voided by owner',
      });
    }
  }

  // ---------------------------------------------------------------------------
  // 7. VENDOR ACCOUNT LEDGER
  // ---------------------------------------------------------------------------

  List<VendorLedgerEntry> getVendorLedger(dynamic vendorKey) {
    if (vendorKey == null) return [];
    final entries = <VendorLedgerEntry>[];
    // Payments saved against draft bills by older app versions moved no
    // money and no vendor balance, so they must not appear in the ledger.
    final draftBillNumbers = <String>{};

    // 1. Collect all purchase bills for this vendor
    for (final k in _billsBox.keys) {
      final raw = _billsBox.get(k);
      if (raw is Map) {
        final bVendor = raw['vendorKey'];
        if (bVendor == vendorKey || '$bVendor' == '$vendorKey') {
          final bill = PurchaseBill.fromMap(raw, k);
          if (bill.isDraft || bill.isVoided) {
            draftBillNumbers.add(bill.billNumber);
            continue;
          }
          entries.add(VendorLedgerEntry(
            id: 'BILL_${bill.billNumber}',
            date: bill.purchaseDate,
            type: 'Purchase Bill',
            reference: bill.billNumber,
            vendorInvoiceNumber: bill.vendorInvoiceNumber,
            debit: bill.grandTotal, // What we owe for this purchase
            credit: 0.0,
            runningBalance: 0.0,
            notes: 'Purchase Bill: ${bill.items.length} items',
          ));
        }
      }
    }

    // 2. Collect all payments for this vendor
    for (final pk in _paymentsBox.keys) {
      final raw = _paymentsBox.get(pk);
      if (raw is Map) {
        final pVendor = raw['vendorKey'];
        if (pVendor == vendorKey || '$pVendor' == '$vendorKey') {
          final pay = VendorPaymentRecord.fromMap(raw);
          if (!pay.isAdvance &&
              !pay.isReturn &&
              draftBillNumbers.contains(pay.billNumber)) {
            continue;
          }
          final entryType = pay.isReturn
              ? 'Purchase Return'
              : (pay.isAdvance ? 'Advance Payment' : 'Bill Payment');
          final notes = pay.isReturn
              ? (pay.notes != null && pay.notes!.isNotEmpty
                  ? pay.notes!
                  : 'Purchase Return (Ref: ${pay.transactionReference})')
              : '${pay.paymentMethod} (Ref: ${pay.transactionReference}) - ${pay.billNumber}';
          entries.add(VendorLedgerEntry(
            id: 'PAY_${pay.paymentId}',
            date: pay.paymentDate,
            type: entryType,
            reference: pay.paymentId,
            vendorInvoiceNumber: null,
            debit: 0.0,
            credit: pay.amount, // Payments and returns reduce what we owe
            runningBalance: 0.0,
            notes: notes,
          ));
          // Returned goods paid back in cash / bank: the money we got back
          // undoes that credit (the vendor balance does not change).
          if (isCashBackReturn(pay)) {
            entries.add(VendorLedgerEntry(
              id: 'REFUND_${pay.paymentId}',
              date: pay.paymentDate,
              type: 'Refund Received',
              reference: pay.paymentId,
              vendorInvoiceNumber: null,
              debit: pay.amount,
              credit: 0.0,
              runningBalance: 0.0,
              notes: 'Refund received (${pay.paymentMethod})',
            ));
          }
        }
      }
    }

    // 3. Quick "Credit" purchases from the old Purchases screen raise the
    // vendor balance too. Rows mirrored from a purchase bill carry
    // `purchaseBillNumber` and are already counted above.
    if (Hive.isBoxOpen(boxPurchases)) {
      for (final pk in Db.purchases.keys) {
        final raw = Db.purchases.get(pk);
        if (raw is! Map) continue;
        final sKey = raw['supplierKey'];
        if (sKey != vendorKey && '$sKey' != '$vendorKey') continue;
        if (raw['mode'] != 'Credit') continue;
        final pbn = raw['purchaseBillNumber']?.toString() ?? '';
        if (pbn.isNotEmpty) continue;
        entries.add(VendorLedgerEntry(
          id: 'PUR_$pk',
          date: DateTime.tryParse('${raw['createdAt']}') ?? DateTime(2000),
          type: 'Purchase (Credit)',
          reference: raw['invoiceNumber']?.toString() ?? 'PUR-$pk',
          vendorInvoiceNumber: raw['invoiceNumber']?.toString(),
          debit: (raw['total'] as num?)?.toDouble() ?? 0.0,
          credit: 0.0,
          runningBalance: 0.0,
          notes: 'Credit purchase: ${raw['itemName'] ?? ''} x${raw['qty'] ?? ''}',
        ));
      }
    }

    // Sort chronologically ascending; on the same date a bill comes before
    // its payment so the running balance never dips below zero mid-day.
    entries.sort((a, b) {
      final c = a.date.compareTo(b.date);
      if (c != 0) return c;
      return b.debitPaise.compareTo(a.debitPaise);
    });

    // 4. Opening balance: whatever the party balance holds that no bill or
    // payment explains (balance entered when the vendor was created, payments
    // made from the Parties screen by older versions, legacy data). Without
    // this the ledger started from ₹0 and its closing balance did not match
    // the vendor balance shown everywhere else.
    int txnNetPaise = 0;
    for (final e in entries) {
      txnNetPaise += e.debitPaise - e.creditPaise;
    }
    if (Hive.isBoxOpen(boxParties) && Db.parties.get(vendorKey) is Map) {
      final openingPaise = getVendorPayablePaise(vendorKey) - txnNetPaise;
      if (openingPaise != 0) {
        entries.insert(
            0,
            VendorLedgerEntry(
              id: 'OPENING_$vendorKey',
              date: entries.isEmpty
                  ? DateTime.now()
                  : entries.first.date.subtract(const Duration(seconds: 1)),
              type: 'Opening Balance',
              reference: 'Opening',
              vendorInvoiceNumber: null,
              debit: openingPaise > 0 ? openingPaise / 100.0 : 0.0,
              credit: openingPaise < 0 ? -openingPaise / 100.0 : 0.0,
              runningBalance: 0.0,
              notes: 'Opening / carried-forward balance',
            ));
      }
    }

    // Calculate running balance in integer paise
    // (Debit increases balance, Credit reduces balance)
    int runningPaise = 0;
    final calculated = <VendorLedgerEntry>[];
    for (final e in entries) {
      runningPaise += e.debitPaise - e.creditPaise;
      final running = runningPaise / 100.0;
      calculated.add(VendorLedgerEntry(
        id: e.id,
        date: e.date,
        type: e.type,
        reference: e.reference,
        vendorInvoiceNumber: e.vendorInvoiceNumber,
        debit: e.debit,
        credit: e.credit,
        runningBalance: running,
        notes: e.notes,
      ));
    }

    return calculated.reversed.toList(); // Most recent first for display
  }

  /// Retrieves all recorded payments for a specific vendor
  List<VendorPaymentRecord> getPaymentsForVendor(dynamic vendorKey) {
    final list = <VendorPaymentRecord>[];
    if (!_paymentsBox.isOpen) return list;
    for (final pk in _paymentsBox.keys) {
      final raw = _paymentsBox.get(pk);
      if (raw is Map) {
        final pVendor = raw['vendorKey'];
        if (pVendor == vendorKey || '$pVendor' == '$vendorKey') {
          list.add(VendorPaymentRecord.fromMap(raw));
        }
      }
    }
    list.sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
    return list;
  }

  /// A purchase return the vendor settled by paying cash / bank back (not a
  /// credit note), so it does not change what we owe.
  static bool isCashBackReturn(VendorPaymentRecord p) =>
      p.isReturn &&
      const {'Cash', 'Bank Transfer', 'UPI'}.contains(p.paymentMethod);

  /// What kind of money movement a payment record is, for the payment list.
  static String paymentKind(VendorPaymentRecord p) {
    if (p.isReturn) return 'റിട്ടേൺ (Return)';
    if (p.isAdvance) return 'അഡ്വാൻസ് / വേറെ (Advance)';
    if ((p.notes ?? '').contains('during purchase bill entry')) {
      return 'ബിൽ ചേർത്തപ്പോൾ (At bill entry)';
    }
    return 'ബില്ലിന് പിന്നീട് (Bill payment)';
  }

  /// Every payment made to a vendor — paid while entering a purchase bill,
  /// paid later against a bill, or paid on account / advance — plus returns,
  /// newest first, with totals that match the vendor ledger:
  /// opening + purchases − paid − returns = balance.
  Map<String, dynamic> getVendorPaymentStatement(dynamic vendorKey) {
    // Same rules as getVendorLedger: payments tied to a draft bill (older app
    // versions) moved no money. Payments of deleted bills became advances.
    final inactiveBills = <String>{};
    int purchasesPaise = 0;
    for (final k in _billsBox.keys) {
      final raw = _billsBox.get(k);
      if (raw is! Map) continue;
      final v = raw['vendorKey'];
      if (v != vendorKey && '$v' != '$vendorKey') continue;
      final bill = PurchaseBill.fromMap(raw, k);
      if (bill.isDraft || bill.isVoided) {
        inactiveBills.add(bill.billNumber);
      } else {
        purchasesPaise += bill.grandTotalPaise;
      }
    }
    if (Hive.isBoxOpen(boxPurchases)) {
      for (final pk in Db.purchases.keys) {
        final raw = Db.purchases.get(pk);
        if (raw is! Map || raw['mode'] != 'Credit') continue;
        final s = raw['supplierKey'];
        if (s != vendorKey && '$s' != '$vendorKey') continue;
        if ((raw['purchaseBillNumber']?.toString() ?? '').isNotEmpty) continue;
        purchasesPaise += (((raw['total'] as num?)?.toDouble() ?? 0) * 100).round();
      }
    }

    final payments = getPaymentsForVendor(vendorKey)
        .where((p) =>
            p.isAdvance || p.isReturn || !inactiveBills.contains(p.billNumber))
        .toList();
    int paidPaise = 0, returnsPaise = 0;
    for (final p in payments) {
      if (p.isReturn) {
        returnsPaise += p.amountPaise;
        // Money the vendor paid back for returned goods counts against paid.
        if (isCashBackReturn(p)) paidPaise -= p.amountPaise;
      } else {
        paidPaise += p.amountPaise;
      }
    }
    final hasParty =
        Hive.isBoxOpen(boxParties) && Db.parties.get(vendorKey) is Map;
    final balancePaise = hasParty
        ? getVendorPayablePaise(vendorKey)
        : purchasesPaise - paidPaise - returnsPaise;
    return {
      'payments': payments,
      'totalPurchases': purchasesPaise / 100.0,
      'totalPaid': paidPaise / 100.0,
      'totalReturns': returnsPaise / 100.0,
      // Balance entered at vendor creation / older Parties-screen payments.
      'opening': (balancePaise - purchasesPaise + paidPaise + returnsPaise) / 100.0,
      // Negative means we paid more than we owe (advance with the vendor).
      'balance': balancePaise / 100.0,
    };
  }

  /// Active (not draft / deleted) bills of a vendor that still have a balance,
  /// oldest first.
  List<PurchaseBill> getUnpaidBills(dynamic vendorKey) {
    final list = <PurchaseBill>[];
    for (final k in _billsBox.keys) {
      final raw = _billsBox.get(k);
      if (raw is! Map) continue;
      final v = raw['vendorKey'];
      if (v != vendorKey && '$v' != '$vendorKey') continue;
      final b = PurchaseBill.fromMap(raw, k);
      if (b.isDraft || b.isVoided || b.balanceDuePaise <= 0) continue;
      list.add(b);
    }
    list.sort((a, b) => a.purchaseDate.compareTo(b.purchaseDate));
    return list;
  }

  /// Pays a supplier in one go. With [billKey] the money goes to that bill;
  /// otherwise to the oldest unpaid bills first. Whatever is left over (or
  /// everything, with [advanceOnly]) is kept as an advance / on-account
  /// payment, which still reduces what we owe. Returns bill number -> amount
  /// ('ADVANCE' for the remainder).
  Future<Map<String, double>> payVendor({
    required dynamic vendorKey,
    required String vendorName,
    required double amount,
    required DateTime paymentDate,
    required String paymentMethod,
    String transactionReference = '',
    String? notes,
    required String staffId,
    required String staffName,
    dynamic billKey,
    bool advanceOnly = false,
  }) async {
    int leftPaise = (amount * 100).round();
    if (leftPaise <= 0) throw Exception('Amount must be greater than zero');
    final done = <String, double>{};
    if (!advanceOnly) {
      final bills = getUnpaidBills(vendorKey)
          .where((b) => billKey == null || '${b.key}' == '$billKey');
      for (final b in bills) {
        if (leftPaise <= 0) break;
        final payPaise =
            leftPaise < b.balanceDuePaise ? leftPaise : b.balanceDuePaise;
        await recordBillPayment(
          billKey: b.key,
          amount: payPaise / 100.0,
          paymentDate: paymentDate,
          paymentMethod: paymentMethod,
          transactionReference: transactionReference,
          notes: notes,
          staffId: staffId,
          staffName: staffName,
        );
        done[b.billNumber] = payPaise / 100.0;
        leftPaise -= payPaise;
      }
    }
    if (leftPaise > 0) {
      await recordAdvancePayment(
        vendorKey: vendorKey,
        vendorName: vendorName,
        amount: leftPaise / 100.0,
        paymentDate: paymentDate,
        paymentMethod: paymentMethod,
        transactionReference: transactionReference,
        notes: (notes ?? '').trim().isEmpty ? null : notes,
        staffId: staffId,
        staffName: staffName,
      );
      done['ADVANCE'] = leftPaise / 100.0;
    }
    return done;
  }

  /// Computes summary metrics for a specific vendor: total bills, total purchases, total paid, and balance due
  Map<String, dynamic> getVendorSummary(dynamic vendorKey) {
    int billsCount = 0;
    double totalPurchases = 0.0;
    double totalPaid = 0.0;
    double totalOutstanding = 0.0;

    if (_billsBox.isOpen) {
      for (final bk in _billsBox.keys) {
        final raw = _billsBox.get(bk);
        if (raw is Map) {
          final bVendor = raw['vendorKey'];
          if (bVendor == vendorKey || '$bVendor' == '$vendorKey') {
            // Drafts and voided bills are not active purchases: no stock, no vendor balance.
            if (raw['isDraft'] == true ||
                raw['isVoided'] == true ||
                raw['paymentStatus'] == 'voided') {
              continue;
            }
            billsCount++;
            totalPurchases += (raw['grandTotal'] as num?)?.toDouble() ??
                (((raw['grandTotalPaise'] as num?)?.toInt() ?? 0) / 100.0);
            totalPaid += (raw['paidAmount'] as num?)?.toDouble() ??
                (((raw['paidAmountPaise'] as num?)?.toInt() ?? 0) / 100.0);
            totalOutstanding += (raw['balanceDue'] as num?)?.toDouble() ??
                (((raw['balanceDuePaise'] as num?)?.toInt() ?? 0) / 100.0);
          }
        }
      }
    }

    // "Balance Due" must be the vendor's real payable (same number as the
    // vendor ledger closing balance and the purchase screen's Previous
    // Balance), which also includes opening balance, on-account / advance
    // payments and old credit purchases — not just the sum of bill dues.
    final billsOutstanding = totalOutstanding;
    if (Hive.isBoxOpen(boxParties) && Db.parties.get(vendorKey) is Map) {
      final payablePaise = getVendorPayablePaise(vendorKey);
      totalOutstanding = payablePaise > 0 ? payablePaise / 100.0 : 0.0;
    }

    return {
      'billsCount': billsCount,
      'totalPurchases': totalPurchases,
      // All money paid to the vendor, not only what was paid inside bills.
      'totalPaid': getVendorPaymentStatement(vendorKey)['totalPaid'],
      'billsPaid': totalPaid,
      'totalOutstanding': totalOutstanding,
      'billsOutstanding': billsOutstanding,
    };
  }

  // ---------------------------------------------------------------------------
  // 8. DASHBOARD METRICS & FILTERING
  // ---------------------------------------------------------------------------

  List<PurchaseBill> getAllPurchaseBills() {
    final list = <PurchaseBill>[];
    for (final k in _billsBox.keys) {
      final raw = _billsBox.get(k);
      if (raw is Map) {
        list.add(PurchaseBill.fromMap(raw, k));
      }
    }
    list.sort((a, b) => b.purchaseDate.compareTo(a.purchaseDate));
    return list;
  }

  PurchaseBill? getPurchaseBill(dynamic key) {
    if (key == null || !_billsBox.isOpen) return null;
    final raw = _billsBox.get(key);
    if (raw is Map) return PurchaseBill.fromMap(raw, key);
    return null;
  }

  Map<String, dynamic> computeDashboardMetrics() {
    final bills = getAllPurchaseBills().where((b) => !b.isDraft).toList();
    final now = DateTime.now();

    int totalBills = bills.length;
    double totalPurchaseValue = 0.0;
    double totalPaid = 0.0;
    double totalOutstanding = 0.0;
    int fullyPaidCount = 0;
    int partiallyPaidCount = 0;
    int unpaidCount = 0;
    int uploadedToday = 0;
    double purchasesThisMonth = 0.0;

    for (final b in bills) {
      totalPurchaseValue += b.grandTotal;
      totalPaid += b.paidAmount;
      totalOutstanding += b.balanceDue;

      if (BillPaymentStatus.isPaid(b.paymentStatus)) {
        fullyPaidCount++;
      } else if (BillPaymentStatus.isPartial(b.paymentStatus)) {
        partiallyPaidCount++;
      } else {
        unpaidCount++;
      }

      if (b.uploadTimestamp.year == now.year &&
          b.uploadTimestamp.month == now.month &&
          b.uploadTimestamp.day == now.day) {
        uploadedToday++;
      }

      if (b.purchaseDate.year == now.year &&
          b.purchaseDate.month == now.month) {
        purchasesThisMonth += b.grandTotal;
      }
    }

    return {
      'totalBills': totalBills,
      'totalPurchaseValue': totalPurchaseValue,
      'totalPaid': totalPaid,
      'totalOutstanding': totalOutstanding,
      'fullyPaidBills': fullyPaidCount,
      'partiallyPaidBills': partiallyPaidCount,
      'unpaidBills': unpaidCount,
      'fullyPaidCount': fullyPaidCount,
      'partiallyPaidCount': partiallyPaidCount,
      'unpaidCount': unpaidCount,
      'billsUploadedToday': uploadedToday,
      'uploadedToday': uploadedToday,
      'purchasesThisMonth': purchasesThisMonth,
    };
  }

  Map<String, dynamic> getDashboardMetrics() => computeDashboardMetrics();

  List<PurchaseBill> searchPurchaseBills({
    String query = '',
    dynamic vendorKey,
    String? status,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    String? vendorName;
    if (vendorKey != null && Db.parties.isOpen) {
      final v = Db.parties.get(vendorKey);
      if (v is Map) vendorName = v['name']?.toString();
    }
    return searchAndFilter(
      query: query,
      vendorKey: vendorKey,
      vendorFilter: vendorName,
      paymentStatusFilter: (status == null || status == 'All') ? null : status,
      startDate: startDate,
      endDate: endDate,
    );
  }

  List<PurchaseBill> searchAndFilter({
    String query = '',
    dynamic vendorKey,
    String? vendorFilter,
    String? paymentStatusFilter,
    String? staffFilter,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    final all = getAllPurchaseBills();
    final q = query.trim().toLowerCase();

    return all.where((b) {
      if (q.isNotEmpty) {
        final matches = b.billNumber.toLowerCase().contains(q) ||
            b.vendorInvoiceNumber.toLowerCase().contains(q) ||
            b.vendorName.toLowerCase().contains(q) ||
            b.vendorPhone.contains(q) ||
            (b.vendorGst != null && b.vendorGst!.toLowerCase().contains(q)) ||
            b.createdByName.toLowerCase().contains(q) ||
            b.items.any((it) =>
                it.name.toLowerCase().contains(q) ||
                it.brand.toLowerCase().contains(q) ||
                it.sku.toLowerCase().contains(q) ||
                it.imeiOrSerial.toLowerCase().contains(q));
        if (!matches) return false;
      }

      if (vendorKey != null) {
        if (b.vendorKey != vendorKey && '${b.vendorKey}' != '$vendorKey') {
          return false;
        }
      }

      if (vendorFilter != null &&
          vendorFilter != 'All Vendors' &&
          vendorFilter.isNotEmpty) {
        if (b.vendorName.toLowerCase() != vendorFilter.toLowerCase()) {
          return false;
        }
      }

      if (paymentStatusFilter != null &&
          paymentStatusFilter != 'All Statuses' &&
          paymentStatusFilter != 'All' &&
          paymentStatusFilter.isNotEmpty) {
        if (paymentStatusFilter.toLowerCase() == 'partial' ||
            paymentStatusFilter.toLowerCase() == 'partially paid') {
          if (!BillPaymentStatus.isPartial(b.paymentStatus)) return false;
        } else if (b.paymentStatus.toLowerCase() !=
            paymentStatusFilter.toLowerCase()) {
          return false;
        }
      }

      if (staffFilter != null &&
          staffFilter != 'All Staff' &&
          staffFilter.isNotEmpty) {
        if (b.createdByName != staffFilter) return false;
      }

      if (startDate != null && b.purchaseDate.isBefore(startDate)) return false;
      if (endDate != null &&
          b.purchaseDate.isAfter(endDate.add(const Duration(days: 1)))) {
        return false;
      }

      return true;
    }).toList();
  }
}

/// Thrown when the same supplier bill would be entered twice.
class DuplicatePurchaseBillException implements Exception {
  final String message;
  final PurchaseBill? existing;
  DuplicatePurchaseBillException(this.message, this.existing);
  @override
  String toString() => message;
}
