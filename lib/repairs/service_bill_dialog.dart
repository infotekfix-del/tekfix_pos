import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import '../auth/auth_controller.dart';
import '../firebase_options.dart';
import '../main.dart'
    show Db, ModeSelector, printInvoice, sendInvoiceWhatsApp, toast;
import '../crm/customer_crm.dart';
import '../crm/customer_models.dart' show CrmCustomer;
import '../pos/pos_models.dart';
import '../pos/daily_register_service.dart' show DailyRegisterService;
import '../pos/pos_service.dart';
import '../staff/activity_log.dart';
import '../theme/tek_tokens.dart';
import '../ui/dashboard/dashboard_tokens.dart';
import '../ui/tek_feedback.dart';
import '../utils/tek_helpers.dart';
import 'job_items.dart' show jobItemsOf;
import 'repair_models.dart';
import '../sync/shop_transaction.dart';

/// Source of the spare part.
enum SparePartSource {
  inventory,
  external,
}

/// Represents an itemized spare part (inventory-linked or custom external) on a service bill.
class ServiceSparePartItem {
  final String? itemId; // Document ID in shops/{shopId}/inventory or items
  final dynamic localItemKey; // Local Hive key if available
  final String name;
  final String model;
  final String category;
  final String barcode;
  int quantity;
  double unitPrice; // In Rupees
  double costPrice; // In Rupees
  final int availableStock; // Live stock from inventory (0 for external)
  final SparePartSource source; // inventory or external
  bool hasWarranty = false; // asked at checkout; displays / combos usually have none
  String warrantyText = ''; // period / condition typed at checkout, e.g. "3 Months"
  String get warrantyLabel => !hasWarranty
      ? 'No Warranty'
      : (warrantyText.trim().isEmpty ? 'Warranty' : warrantyText.trim());

  ServiceSparePartItem({
    this.itemId,
    this.localItemKey,
    required this.name,
    this.model = '',
    this.category = '',
    this.barcode = '',
    this.quantity = 1,
    required this.unitPrice,
    this.costPrice = 0.0,
    this.availableStock = 0,
    required this.source,
  });

  bool get isExternal => source == SparePartSource.external;
  bool get isInventory => source == SparePartSource.inventory;

  double get lineTotal => unitPrice * quantity;
  int get unitPricePaise => (unitPrice * 100).round();
  int get totalPricePaise => (lineTotal * 100).round();
  int get costPricePaise => (costPrice * 100).round();

  Map<String, dynamic> toJobSpareMap() => {
        'itemId': isInventory ? itemId : null,
        'itemName': name,
        'model': model,
        'category': category,
        'quantity': quantity,
        'unitPricePaise': unitPricePaise,
        'totalPricePaise': totalPricePaise,
        'source': isInventory ? 'INVENTORY' : 'EXTERNAL',
        'noWarranty': !hasWarranty,
        'warranty': warrantyLabel,
      };

  Map<String, dynamic> toInvoiceLineMap() => {
        'itemId': isInventory ? itemId : null,
        'name': isInventory ? '$name [INVENTORY]' : '$name [EXTERNAL SPARE]',
        'qty': quantity,
        'price': unitPrice,
        'costPrice': costPrice,
        'lineTotal': lineTotal,
        'isExternal': isExternal,
        'source': isInventory ? 'INVENTORY' : 'EXTERNAL',
        'warranty': warrantyLabel,
      };
}

/// Inventory-Linked Service Checkout / Billing Modal for TekFix ERP.
/// Integrates live inventory searching, selected spare parts table, custom external spares,
/// paise-based calculations, atomic Firestore transaction deduction, and daily sales ledger updates.
class ServiceBillDialog extends StatefulWidget {
  final dynamic jobKey;
  final Map<String, dynamic> jobData;
  final RepairJob? repairJob;
  final String? shopId;
  final String? staffId;
  final String? staffName;

  const ServiceBillDialog({
    super.key,
    this.jobKey,
    required this.jobData,
    this.repairJob,
    this.shopId,
    this.staffId,
    this.staffName,
  });

  /// Factory helper for Map-based service jobs (from main.dart / desktop view).
  static Future<bool> show(
    BuildContext context, {
    required dynamic jobKey,
    required Map<String, dynamic> job,
    String? shopId,
    String? staffId,
    String? staffName,
  }) async {
    if (job['billCreated'] == true) {
      TekFeedback.error(
          'ഈ Job-ന് ബിൽ ഇതിനകം സൃഷ്ടിച്ചിട്ടുണ്ട് (Bill already created)');
      return false;
    }

    final result = await showDialog<dynamic>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ServiceBillDialog(
        jobKey: jobKey,
        jobData: job,
        shopId: shopId,
        staffId: staffId,
        staffName: staffName,
      ),
    );

    if (result is Map<String, dynamic> && context.mounted) {
      await ServiceInvoiceReceiptDialog.show(context, result);
      return true;
    }
    return result != null && result != false;
  }

  /// Factory helper for RepairJob objects (from staff_repairs_screen.dart).
  static Future<bool> showForRepairJob(
    BuildContext context, {
    required RepairJob job,
    String? shopId,
    String? staffId,
    String? staffName,
  }) async {
    if (job.billCreated || (job.invoice != null && job.invoice!.isNotEmpty)) {
      TekFeedback.error(
          'ഈ Job-ന് ബിൽ ഇതിനകം സൃഷ്ടിച്ചിട്ടുണ്ട് (Bill already created)');
      return false;
    }

    final jobMap = <String, dynamic>{
      'jobId': job.id,
      'customerName': job.customerName,
      'phone': job.phone,
      'brandModel': job.brandModel,
      'serial': job.serial,
      'productType': job.productType,
      'complaint': job.complaint,
      'estimatedCost': job.estimatedCost,
      'advance': job.advance,
      'warrantyDays': job.warrantyDays,
      'billCreated': job.billCreated,
      'invoice': job.invoice,
      // Items added to the job before the customer came.
      'parts': job.parts,
    };

    final result = await showDialog<dynamic>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ServiceBillDialog(
        jobKey: job.key,
        jobData: jobMap,
        repairJob: job,
        shopId: shopId,
        staffId: staffId,
        staffName: staffName,
      ),
    );

    if (result is Map<String, dynamic> && context.mounted) {
      await ServiceInvoiceReceiptDialog.show(context, result);
      return true;
    }
    return result != null && result != false;
  }

  @override
  State<ServiceBillDialog> createState() => _ServiceBillDialogState();
}

class _ServiceBillDialogState extends State<ServiceBillDialog> {
  static final Set<String> _inFlightInvoices = {};

  late final TextEditingController _serviceChargeCtrl;
  late final TextEditingController _labourCtrl;
  late final TextEditingController _discountCtrl;
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  final List<ServiceSparePartItem> _selectedParts = [];
  List<ServiceSparePartItem> _searchResults = [];
  bool _isSearching = false;
  String _paymentMode = 'Cash';
  bool _isSubmitting = false;
  String? _errorMessage;

  String get _shopId {
    if (widget.shopId != null && widget.shopId!.trim().isNotEmpty)
      return widget.shopId!.trim();
    final authShop = AuthController.instance.shopId.trim();
    if (authShop.isNotEmpty) return authShop;
    final dbShop = Db.setting('shop_id', '').trim();
    if (dbShop.isNotEmpty) return dbShop;
    return 'tekfix';
  }

  String get _staffId {
    if (widget.staffId != null && widget.staffId!.trim().isNotEmpty)
      return widget.staffId!.trim();
    final authUid = AuthController.instance.uid.trim();
    if (authUid.isNotEmpty) return authUid;
    return Db.setting('active_user_id', Db.setting('active_user', 'Staff'));
  }

  String get _staffName {
    if (widget.staffName != null && widget.staffName!.trim().isNotEmpty)
      return widget.staffName!.trim();
    final authName = AuthController.instance.name.trim();
    if (authName.isNotEmpty) return authName;
    return Db.setting('active_user', 'Staff');
  }

  String get _jobId =>
      '${widget.jobData['jobId'] ?? widget.repairJob?.id ?? ''}';
  String get _customerName =>
      '${widget.jobData['customerName'] ?? widget.repairJob?.customerName ?? 'Customer'}';
  String get _customerPhone =>
      '${widget.jobData['phone'] ?? widget.repairJob?.phone ?? ''}';
  String get _brandModel =>
      '${widget.jobData['brandModel'] ?? widget.repairJob?.brandModel ?? 'Device'}';
  int get _warrantyDays =>
      (widget.jobData['warrantyDays'] as num?)?.toInt() ??
      widget.repairJob?.warrantyDays ??
      30;

  @override
  void initState() {
    super.initState();
    final estCost = (widget.jobData['estimatedCost'] as num?)?.toDouble() ??
        widget.repairJob?.estimatedCost ??
        0.0;
    _serviceChargeCtrl = TextEditingController(
      text: estCost > 0 ? estCost.toStringAsFixed(0) : '0',
    );
    _labourCtrl = TextEditingController(text: '0');
    _discountCtrl = TextEditingController(text: '0');
    _preloadJobItems();

    _searchCtrl.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _serviceChargeCtrl.dispose();
    _labourCtrl.dispose();
    _discountCtrl.dispose();
    _receivedCtrl.dispose();
    _noteCtrl.dispose();
    _splitCashCtrl.dispose();
    _splitUpiCtrl.dispose();
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Items saved on the job before billing (see job_items.dart) start in
  /// the bill. Stock / cost come from the current item record.
  int _preloadedCount = 0;
  void _preloadJobItems() {
    if (widget.jobData['billCreated'] == true) return;
    final catalog = {
      for (final it in PosService.instance.getCatalogItems()) it.id: it
    };
    for (final it in jobItemsOf(widget.jobData)) {
      dynamic localKey;
      Map? rec;
      if (it.isInventory) {
        for (final e in entriesOf(Db.items)) {
          if ('${e.value['_id'] ?? e.key}' == it.itemId ||
              '${e.key}' == it.itemId) {
            localKey = e.key;
            rec = e.value;
            break;
          }
        }
      }
      final cat = it.isInventory ? catalog[it.itemId] : null;
      _selectedParts.add(ServiceSparePartItem(
        itemId: it.itemId,
        localItemKey: localKey,
        name: it.name,
        model: it.model,
        category: it.category,
        quantity: it.quantity,
        unitPrice: it.unitPrice,
        costPrice: (rec?['costPrice'] as num?)?.toDouble() ??
            cat?.minPrice ??
            0.0,
        availableStock: it.isInventory
            ? ((rec?['stock'] as num?)?.toInt() ?? cat?.stock ?? 0)
            : 0,
        source: it.isInventory
            ? SparePartSource.inventory
            : SparePartSource.external,
      ));
    }
    _preloadedCount = _selectedParts.length;
  }

  // ---------------------------------------------------------------------------
  // 1. LIVE SEARCH: shops/{shopId}/inventory & POS Catalog & Local Cache
  // ---------------------------------------------------------------------------
  void _onSearchChanged() {
    final query = _searchCtrl.text.trim().toLowerCase();
    if (query.isEmpty) {
      if (_searchResults.isNotEmpty) {
        setState(() {
          _searchResults = [];
          _isSearching = false;
        });
      }
      return;
    }

    final results = <ServiceSparePartItem>[];
    final seenIds = <String>{};

    // 1. Search in local Hive / POS Catalog cache (Instant response)
    final catalog = PosService.instance.getCatalogItems();
    for (final it in catalog) {
      final name = it.name.toLowerCase();
      final sku = it.sku.toLowerCase();
      final barcode = it.barcode.toLowerCase();
      final cat = it.category.toLowerCase();

      if (name.contains(query) ||
          sku.contains(query) ||
          barcode.contains(query) ||
          cat.contains(query)) {
        if (!seenIds.contains(it.id)) {
          seenIds.add(it.id);
          results.add(ServiceSparePartItem(
            itemId: it.id,
            name: it.name,
            category: it.category,
            barcode: it.barcode,
            unitPrice: it.sellingPrice,
            costPrice: it.minPrice,
            availableStock: it.stock,
            source: SparePartSource.inventory,
          ));
        }
      }
    }

    // 2. Also search Db.items for full models and custom fields
    final allDbItems = entriesOf(Db.items);
    for (final e in allDbItems) {
      final m = e.value;
      final id = '${m['_id'] ?? e.key}';
      if (seenIds.contains(id)) continue;

      final name = '${m['name'] ?? ''}'.toLowerCase();
      final model = '${m['model'] ?? ''}'.toLowerCase();
      final cat = '${m['category'] ?? ''}'.toLowerCase();
      final barcode =
          '${m['barcode'] ?? m['code'] ?? m['sku'] ?? ''}'.toLowerCase();

      if (name.contains(query) ||
          model.contains(query) ||
          cat.contains(query) ||
          barcode.contains(query)) {
        seenIds.add(id);
        final price = (m['sellingPrice'] as num?)?.toDouble() ??
            (m['price'] as num?)?.toDouble() ??
            0.0;
        final cost = (m['costPrice'] as num?)?.toDouble() ?? 0.0;
        final stock = (m['stock'] as num?)?.toInt() ?? 0;

        results.add(ServiceSparePartItem(
          itemId: id,
          localItemKey: e.key,
          name: '${m['name'] ?? 'Spare Part'}',
          model: '${m['model'] ?? ''}',
          category: '${m['category'] ?? ''}',
          barcode: '${m['barcode'] ?? m['code'] ?? ''}',
          unitPrice: price > 0 ? price : cost,
          costPrice: cost,
          availableStock: stock,
          source: SparePartSource.inventory,
        ));
      }
    }

    setState(() {
      _searchResults = results.take(10).toList();
      _isSearching = true;
    });
  }

  // ---------------------------------------------------------------------------
  // 2. FINANCIAL CALCULATIONS IN PAISE & INR
  // ---------------------------------------------------------------------------
  double get _serviceCharge =>
      double.tryParse(_serviceChargeCtrl.text.trim()) ?? 0.0;
  double get _labour => double.tryParse(_labourCtrl.text.trim()) ?? 0.0;
  double get _discount => double.tryParse(_discountCtrl.text.trim()) ?? 0.0;

  double get _inventorySparesTotal => _selectedParts
      .where((p) => p.isInventory)
      .fold<double>(0.0, (sum, p) => sum + p.lineTotal);

  double get _externalSparesTotal => _selectedParts
      .where((p) => p.isExternal)
      .fold<double>(0.0, (sum, p) => sum + p.lineTotal);

  double get _allSparesTotal => _inventorySparesTotal + _externalSparesTotal;

  double get _advanceReceived {
    final adv = widget.jobData['advance'] ?? widget.repairJob?.advance ?? 0.0;
    return (adv as num?)?.toDouble() ?? double.tryParse('$adv') ?? 0.0;
  }

  // Internal paise calculations
  int get _serviceChargePaise => (_serviceCharge * 100).round();
  int get _labourChargePaise => (_labour * 100).round();
  int get _discountPaise => (_discount * 100).round();
  int get _inventorySparesPaise => (_inventorySparesTotal * 100).round();
  int get _externalSparesPaise => (_externalSparesTotal * 100).round();
  int get _allSparesPaise => _inventorySparesPaise + _externalSparesPaise;
  int get _advanceReceivedPaise => (_advanceReceived * 100).round();

  int get _grossTotalPaise {
    final gross = _allSparesPaise +
        _serviceChargePaise +
        _labourChargePaise -
        _discountPaise;
    return gross < 0 ? 0 : gross;
  }

  double get _grossTotal => _grossTotalPaise / 100.0;

  int get _advanceAppliedPaise {
    if (_advanceReceivedPaise <= 0) return 0;
    return _grossTotalPaise < _advanceReceivedPaise
        ? _grossTotalPaise
        : _advanceReceivedPaise;
  }

  double get _advanceApplied => _advanceAppliedPaise / 100.0;

  int get _netPayablePaise {
    final net = _grossTotalPaise - _advanceAppliedPaise;
    return net < 0 ? 0 : net;
  }

  double get _netPayable => _netPayablePaise / 100.0;

  /// Paid now; empty = the full amount. The rest is credit (ബാക്കി).
  final _receivedCtrl = TextEditingController();

  /// Short note printed on the customer's invoice PDF.
  final _noteCtrl = TextEditingController();
  String get _note => _noteCtrl.text.trim();
  int get _receivedPaise {
    if (_paymentMode == 'Credit') return 0; // all on the customer's account
    if (_split) {
      return (_paiseOf(_splitCashCtrl) + _paiseOf(_splitUpiCtrl))
          .clamp(0, _netPayablePaise);
    }
    final t = _receivedCtrl.text.trim();
    if (t.isEmpty) return _netPayablePaise;
    final p = ((double.tryParse(t) ?? 0) * 100).round();
    return p.clamp(0, _netPayablePaise);
  }

  int get _creditPaise => _netPayablePaise - _receivedPaise;

  /// Split: part Cash, part UPI (like a sale bill).
  final _splitCashCtrl = TextEditingController();
  final _splitUpiCtrl = TextEditingController();
  bool get _split => _paymentMode == 'Split';
  static int _paiseOf(TextEditingController c) =>
      ((double.tryParse(c.text.trim()) ?? 0) * 100).round();

  /// Amount taken in [mode] out of [paid] (the amount received now).
  double _amt(String mode, double paid) {
    if (!_split) return _paymentMode == mode ? paid : 0.0;
    if (mode == 'Cash') return _paiseOf(_splitCashCtrl) / 100.0;
    if (mode == 'UPI') return _paiseOf(_splitUpiCtrl) / 100.0;
    return 0.0;
  }

  /// Bill date; null = now. Older bills count on that day's sales.
  DateTime? _billDate;

  // ---------------------------------------------------------------------------
  // 3. SELECTION & TABLE MANIPULATION (Validations & Steppers)
  // ---------------------------------------------------------------------------
  void _addInventoryPart(ServiceSparePartItem item) {
    final existingIndex = _selectedParts
        .indexWhere((p) => p.itemId == item.itemId && p.isInventory);

    if (existingIndex >= 0) {
      final existing = _selectedParts[existingIndex];
      if (existing.quantity < item.availableStock) {
        setState(() {
          existing.quantity++;
        });
        TekFeedback.toast(
            'Incremented ${existing.name} (Qty: ${existing.quantity})');
      } else {
        TekFeedback.error(
            'Cannot add more than available stock (${item.availableStock}) for ${item.name}');
      }
    } else {
      if (item.availableStock <= 0) {
        TekFeedback.error('Warning: "${item.name}" has 0 stock in inventory.');
      }
      setState(() {
        _selectedParts.add(
          ServiceSparePartItem(
            itemId: item.itemId,
            localItemKey: item.localItemKey,
            name: item.name,
            model: item.model,
            category: item.category,
            barcode: item.barcode,
            unitPrice: item.unitPrice,
            costPrice: item.costPrice,
            quantity: 1,
            availableStock: item.availableStock,
            source: SparePartSource.inventory,
          ),
        );
      });
      TekFeedback.success('Added "${item.name}" to service bill');
    }

    _searchCtrl.clear();
    setState(() {
      _searchResults = [];
      _isSearching = false;
    });
  }

  void _updateQuantity(int index, int delta) {
    setState(() {
      final part = _selectedParts[index];
      final newQty = part.quantity + delta;

      if (newQty <= 0) {
        _selectedParts.removeAt(index);
      } else if (part.isInventory && newQty > part.availableStock) {
        TekFeedback.error(
            'Cannot exceed available stock (${part.availableStock}) for ${part.name}');
      } else {
        part.quantity = newQty;
      }
    });
  }

  void _updateUnitPrice(int index, String value) {
    final parsed = double.tryParse(value.trim());
    if (parsed != null && parsed >= 0) {
      setState(() {
        _selectedParts[index].unitPrice = parsed;
      });
    }
  }

  void _removePart(int index) {
    setState(() {
      _selectedParts.removeAt(index);
    });
  }

  // ---------------------------------------------------------------------------
  // 4. CUSTOM / EXTERNAL SPARE PARTS MODAL
  // ---------------------------------------------------------------------------
  Future<void> _showAddCustomSpareDialog() async {
    final nameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final priceCtrl = TextEditingController(text: '0');

    final added = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101846),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: DashboardColors.glassBorderHover),
        ),
        title: Row(
          children: [
            const Icon(Icons.build_circle_outlined,
                color: DashboardColors.neonOrange, size: 22),
            const SizedBox(width: 8),
            const Text(
              'Add Custom / External Spare Part',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Use this for parts purchased outside the shop. These parts will NOT deduct shop inventory.',
              style:
                  TextStyle(color: DashboardColors.textMuted, fontSize: 11.5),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Spare Part Name *',
                labelStyle: const TextStyle(color: DashboardColors.textMuted),
                hintText: 'e.g. Charging IC, Camera Lens, Back Glass',
                hintStyle: const TextStyle(color: Colors.white24, fontSize: 12),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.05),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold),
                    decoration: InputDecoration(
                      labelText: 'Quantity *',
                      labelStyle:
                          const TextStyle(color: DashboardColors.textMuted),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: priceCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold),
                    decoration: InputDecoration(
                      labelText: 'Unit Rate ₹ *',
                      labelStyle:
                          const TextStyle(color: DashboardColors.textMuted),
                      prefixText: '₹ ',
                      prefixStyle:
                          const TextStyle(color: DashboardColors.neonGreen),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel',
                style: TextStyle(color: DashboardColors.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: DashboardColors.neonOrange,
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) {
                TekFeedback.error('Please enter the spare part name');
                return;
              }
              // A price typed into the name box ("680") left the rate 0.
              if (double.tryParse(nameCtrl.text.trim()) != null) {
                TekFeedback.error('Name-ൽ part-ന്റെ പേര് എഴുതുക, '
                    'തുക Unit Rate-ൽ (eg: DISPLAY, ₹680)');
                return;
              }
              final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
              final rate = double.tryParse(priceCtrl.text.trim()) ?? -1.0;
              if (qty <= 0 || rate <= 0) {
                TekFeedback.error('Quantity-ഉം Unit Rate-ഉം നൽകുക '
                    '(Rate 0 ആകരുത്)');
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Add External Spare',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (added == true) {
      final name = nameCtrl.text.trim();
      final qty = int.tryParse(qtyCtrl.text.trim()) ?? 1;
      final rate = double.tryParse(priceCtrl.text.trim()) ?? 0.0;

      setState(() {
        _selectedParts.add(
          ServiceSparePartItem(
            itemId: null,
            name: name,
            quantity: qty,
            unitPrice: rate,
            costPrice: rate,
            availableStock: 0,
            source: SparePartSource.external,
          ),
        );
      });
      TekFeedback.success('Added External Spare: $name');
    }
  }

  // ---------------------------------------------------------------------------
  // 5. ATOMIC FIRESTORE TRANSACTION: DEDUCTION, INVOICE, JOB CARD, DAILY SALES
  // ---------------------------------------------------------------------------
  static String _fmtDay(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

  /// Same rules as a sale bill: owner any past date; staff only
  /// 'backdate_days_limit' days back, and not into a closed day.
  Future<void> _pickBillDate() async {
    final isOwner = AuthController.instance.isOwner;
    final maxDays = int.tryParse(Db.setting('backdate_days_limit', '1')) ?? 1;
    if (!isOwner && maxDays <= 0) {
      setState(() => _errorMessage =
          'മുൻകാല bill ചേർക്കാൻ ജീവനക്കാർക്ക് അനുവാദമില്ല (Staff backdating is disabled)');
      return;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _billDate ?? now,
      firstDate: isOwner
          ? DateTime(2020, 1, 1)
          : today.subtract(Duration(days: maxDays)),
      lastDate: now,
      helpText: 'Bill തീയതി തിരഞ്ഞെടുക്കുക (Select Bill Date)',
    );
    if (picked == null || !mounted) return;
    final day = DateTime(picked.year, picked.month, picked.day);
    final reg = Db.settings
        .get('daily_register_${DailyRegisterService.toDateString(day)}');
    if (!isOwner && reg is Map && reg['isClosed'] == true) {
      setState(() => _errorMessage =
          '${_fmtDay(day)} ലെ ഡേ ക്ലോസിംഗ് പൂർത്തിയായതാണ്. ഉടമയുടെ അനുമതി ആവശ്യമാണ്.');
      return;
    }
    setState(() {
      _errorMessage = null;
      // Today = now; a past day keeps the current time of day.
      _billDate = day == today
          ? null
          : DateTime(day.year, day.month, day.day, now.hour, now.minute);
    });
  }

  Future<void> _handleConfirmBill() async {
    if (_isSubmitting) return;

    if (_grossTotal < 0 || _discount < 0) {
      setState(() => _errorMessage = 'Please enter valid positive amounts.');
      return;
    }

    if (_grossTotal < _advanceReceived) {
      setState(() => _errorMessage =
          'Final bill (₹${_grossTotal.toStringAsFixed(0)}) cannot be less than advance already paid (₹${_advanceReceived.toStringAsFixed(0)}).');
      return;
    }

    // Client-side stock pre-check
    for (final part in _selectedParts) {
      if (part.isInventory && part.quantity > part.availableStock) {
        setState(() => _errorMessage =
            'Insufficient stock for "${part.name}": Available ${part.availableStock}, Required ${part.quantity}');
        return;
      }
    }

    if (_split &&
        _paiseOf(_splitCashCtrl) + _paiseOf(_splitUpiCtrl) > _netPayablePaise) {
      setState(() => _errorMessage =
          'Cash + UPI (₹${((_paiseOf(_splitCashCtrl) + _paiseOf(_splitUpiCtrl)) / 100).toStringAsFixed(0)}) bill തുകയേക്കാൾ (₹${_netPayable.toStringAsFixed(0)}) കൂടുതലാണ്.');
      return;
    }

    // Credit: the unpaid part goes on the customer's account, like a sale.
    CrmCustomer? crmCustomer;
    if (_creditPaise > 0) {
      try {
        crmCustomer = await CustomerCrm.maybeInstance
            ?.resolveForBill(phoneRaw: _customerPhone, name: _customerName);
      } catch (e) {
        setState(() => _errorMessage = e is FormatException ? e.message : '$e');
        return;
      }
      if (crmCustomer == null) {
        setState(() => _errorMessage =
            'ബാക്കി (Credit) ഇടാൻ customer-ന്റെ ഫോൺ നമ്പർ വേണം.');
        return;
      }
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final now = DateTime.now();
    final billAt = _billDate ?? now;
    final isBackdated = billAt.year != now.year ||
        billAt.month != now.month ||
        billAt.day != now.day;
    final todayStr =
        '${billAt.year}${billAt.month.toString().padLeft(2, '0')}${billAt.day.toString().padLeft(2, '0')}';
    final invoiceId =
        await PosService.instance.generateStaffInvoiceId(_shopId, _staffName);

    // Double submission in-flight memory guard
    if (_inFlightInvoices.contains(invoiceId)) {
      setState(() {
        _isSubmitting = false;
        _errorMessage = 'Duplicate invoice submission blocked. Please wait.';
      });
      return;
    }
    _inFlightInvoices.add(invoiceId);

    try {
      final due = _receivedPaise / 100.0; // collected now
      final credit = _creditPaise / 100.0; // left on the customer's account
      final appliedAdvance = _advanceApplied;

      // ATOMIC FIRESTORE TRANSACTION
      if (_shopId.isNotEmpty) {
        if (Firebase.apps.isNotEmpty && !DefaultFirebaseOptions.isUatMode && FirebaseAuth.instance.currentUser != null) {
          try {
            await runShopTransaction(FirebaseFirestore.instance, (transaction) async {
              final shopDocRef =
                  FirebaseFirestore.instance.collection('shops').doc(_shopId);

              // 1. READ PHASE: Verify live stock for all inventory items
              final itemSnapshots =
                  <String, DocumentSnapshot<Map<String, dynamic>>>{};
              for (final part in _selectedParts) {
                if (part.isInventory && part.itemId != null) {
                  // Check in shops/{shopId}/inventory first, then fallback to shops/{shopId}/items
                  DocumentReference<Map<String, dynamic>> ref =
                      shopDocRef.collection('inventory').doc(part.itemId);
                  var snap = await transaction.get(ref);

                  if (!snap.exists) {
                    ref = shopDocRef.collection('items').doc(part.itemId);
                    snap = await transaction.get(ref);
                  }

                  itemSnapshots[part.itemId!] = snap;

                  if (snap.exists) {
                    final data = snap.data();
                    final currentStock =
                        (data?['stock'] ?? data?['stockCount'] as num?)
                                ?.toInt() ??
                            0;
                    if (currentStock < part.quantity) {
                      throw Exception(
                        'ആവശ്യത്തിന് സ്റ്റോക്കില്ല: "${part.name}" (Live Available: $currentStock, Required: ${part.quantity})',
                      );
                    }
                  }
                }
              }

              // Check invoice idempotency in Firestore
              final invRef = shopDocRef.collection('sales').doc(invoiceId);
              final invSnap = await transaction.get(invRef);
              if (invSnap.exists) {
                throw Exception(
                    'Invoice $invoiceId already exists. Aborting duplicate.');
              }

              // 2. WRITE PHASE:
              // A. Stock deduction & Inventory consumption logs
              for (final part in _selectedParts) {
                if (part.isInventory && part.itemId != null) {
                  final snap = itemSnapshots[part.itemId!];
                  if (snap != null && snap.exists) {
                    // Stock itself is taken off locally below and sent once
                    // by SyncEngine; writing it here too took it off twice.

                    // Inventory Log: shops/{shopId}/inventory_logs/{logId}
                    final logRef = shopDocRef.collection('inventory_logs').doc();
                    transaction.set(logRef, {
                      'type': 'SERVICE_CONSUMPTION',
                      'itemId': part.itemId,
                      'itemName': part.name,
                      'quantity': part.quantity,
                      'jobId': _jobId,
                      'billId': invoiceId,
                      'createdAt': FieldValue.serverTimestamp(),
                      'createdBy': _staffId,
                    });

                    // Stock Movement Log
                    final moveRef = shopDocRef.collection('stockMovements').doc();
                    transaction.set(moveRef, {
                      'itemId': part.itemId,
                      'itemName': part.name,
                      'qtyChange': -part.quantity,
                      'reason': 'Service Job $_jobId Consumption',
                      'jobId': _jobId,
                      'invoiceId': invoiceId,
                      'staffId': _staffId,
                      'staffName': _staffName,
                      'timestamp': FieldValue.serverTimestamp(),
                    });
                  }
                }
              }

              // B. Service Job Card Update (shops/{shopId}/service_jobs & shops/{shopId}/services)
              final sparePartsUsedMaps =
                  _selectedParts.map((p) => p.toJobSpareMap()).toList();
              final jobPayload = {
                'billCreated': true,
                'billId': invoiceId,
                'invoice': invoiceId,
                'sparePartsUsed': sparePartsUsedMaps,
                'sparePartsTotalPaise': _allSparesPaise,
                'serviceChargePaise': _serviceChargePaise,
                'labourChargePaise': _labourChargePaise,
                'discountPaise': _discountPaise,
                'advanceReceivedPaise': _advanceReceivedPaise,
                'netPayablePaise': _netPayablePaise,
                'finalAmount': _netPayable,
                'paidAmount': due,
                'advanceApplied': appliedAdvance,
                'paymentMethod': _paymentMode,
                'paymentStatus': credit > 0 ? 'PARTIAL' : 'PAID',
                'status': 'COMPLETED',
                'deliveryStatus': 'DELIVERED',
                'deliveredAt': FieldValue.serverTimestamp(),
                'updatedAt': FieldValue.serverTimestamp(),
                'createdBy': _staffId,
              };

              if (_jobId.isNotEmpty) {
                final jobRef1 = shopDocRef.collection('service_jobs').doc(_jobId);
                transaction.set(jobRef1, jobPayload, SetOptions(merge: true));

                final jobRef2 = shopDocRef.collection('services').doc(_jobId);
                transaction.set(jobRef2, jobPayload, SetOptions(merge: true));
              }

              // C. Sales & Invoices (shops/{shopId}/sales_invoices, sales, sales_orders)
              final lineItems = <Map<String, dynamic>>[
                {
                  'name': 'Service #$_jobId • $_brandModel (Service & Labour)',
                  'qty': 1,
                  'price': _serviceCharge + _labour - _discount,
                  'costPrice': 0.0,
                  'warranty': '$_warrantyDays days',
                },
                for (final p in _selectedParts) p.toInvoiceLineMap(),
              ];

              final salesInvoiceMap = {
                'invoiceId': invoiceId,
                'invoice': invoiceId,
                'shopId': _shopId,
                'staffId': _staffId,
                'staffName': _staffName,
                'date': todayStr,
                'customerName': _customerName,
                'customerPhone': _customerPhone,
                'deviceModel': _brandModel,
                'serviceJobId': _jobId,
                'serviceBill': true,
                'items': lineItems,
                if (_note.isNotEmpty) 'note': _note,
                'sparePartsUsed': sparePartsUsedMaps,
                'serviceCharge': _serviceCharge,
                'labourCharge': _labour,
                'sparesTotal': _allSparesTotal,
                'subtotal': _grossTotal,
                'discount': _discount,
                'total': _grossTotal,
                'advanceReceived': _advanceReceived,
                'advanceApplied': appliedAdvance,
                'netPayable': _netPayable,
                'paymentMethod': _paymentMode,
                'payment': {
                  'mode': _paymentMode,
                  'cashAmount': _amt('Cash', due),
                  'upiAmount': _amt('UPI', due),
                  'cardAmount': _amt('Card', due),
                },
                'cash': _amt('Cash', due),
                'upi': _amt('UPI', due),
                'card': _amt('Card', due),
                'due': credit,
                'status': 'completed',
                'createdAt': FieldValue.serverTimestamp(),
              };

              transaction.set(
                  shopDocRef.collection('sales_invoices').doc(invoiceId),
                  salesInvoiceMap);
              transaction.set(
                  shopDocRef.collection('sales').doc(invoiceId), salesInvoiceMap);
              transaction.set(
                  shopDocRef.collection('sales_orders').doc(invoiceId),
                  salesInvoiceMap);

              // D. Accounting & Cash Registers (shops/{shopId}/accounting_cash_bank & daily_registers)
              final cashBankRef = shopDocRef
                  .collection('accounting_cash_bank')
                  .doc('TXN_$invoiceId');
              transaction.set(cashBankRef, {
                'txId': 'TXN_$invoiceId',
                'invoiceId': invoiceId,
                'jobId': _jobId,
                'type': 'SERVICE_INCOME',
                'paymentMode': _paymentMode,
                'amount': due,
                'amountPaise': _receivedPaise,
                'staffId': _staffId,
                'staffName': _staffName,
                'shopId': _shopId,
                'customerName': _customerName,
                'customerPhone': _customerPhone,
                'createdAt': FieldValue.serverTimestamp(),
              });

              final dailyRegRef =
                  shopDocRef.collection('daily_registers').doc(todayStr);
              transaction.set(
                  dailyRegRef,
                  {
                    'date': todayStr,
                    'shopId': _shopId,
                    'totalSales': FieldValue.increment(_netPayable),
                    'cashSales':
                        FieldValue.increment(_amt('Cash', due)),
                    'upiSales':
                        FieldValue.increment(_amt('UPI', due)),
                    'cardSales':
                        FieldValue.increment(_amt('Card', due)),
                    'serviceSales': FieldValue.increment(_netPayable),
                    'billCount': FieldValue.increment(1),
                    'lastUpdated': FieldValue.serverTimestamp(),
                  },
                  SetOptions(merge: true));

              // E. Daily Sales Counters & Payment Records & Daily Sales Ledger
              final counterRef =
                  shopDocRef.collection('counters').doc('daily_sales_$todayStr');
              transaction.set(
                  counterRef,
                  {
                    'totalSales': FieldValue.increment(_netPayable),
                    'cashSales':
                        FieldValue.increment(_amt('Cash', due)),
                    'upiSales':
                        FieldValue.increment(_amt('UPI', due)),
                    'cardSales':
                        FieldValue.increment(_amt('Card', due)),
                    'serviceSales': FieldValue.increment(_netPayable),
                    'billCount': FieldValue.increment(1),
                    'lastUpdated': FieldValue.serverTimestamp(),
                  },
                  SetOptions(merge: true));

              final paymentRecordMap = {
                'paymentId': invoiceId,
                'billId': invoiceId,
                'jobId': _jobId,
                'type': 'SERVICE_PAYMENT',
                'amount': due,
                'amountPaise': _receivedPaise,
                'method': _paymentMode,
                'status': 'SUCCESS',
                'shopId': _shopId,
                'staffId': _staffId,
                'staffName': _staffName,
                'customerName': _customerName,
                'customerPhone': _customerPhone,
                'createdAt': FieldValue.serverTimestamp(),
              };
              transaction.set(
                  shopDocRef.collection('payment_records').doc(invoiceId),
                  paymentRecordMap);

              final dailyLedgerRef = shopDocRef
                  .collection('daily_sales_ledger')
                  .doc('${todayStr}_$invoiceId');
              transaction.set(dailyLedgerRef, {
                'date': todayStr,
                'invoiceId': invoiceId,
                'type': 'SERVICE_SALE',
                'amount': due,
                'paymentMethod': _paymentMode,
                'staffId': _staffId,
                'staffName': _staffName,
                'customerName': _customerName,
                'createdAt': FieldValue.serverTimestamp(),
              });
            }).timeout(
              const Duration(seconds: 10),
              onTimeout: () {
                throw TimeoutException(
                    'Firestore billing transaction timed out after 10s. Please check network.');
              },
            );
          } catch (e) {
            // No net: bill locally below; SyncEngine sends it when online.
            // A stock shortfall or a rejected write still stops the bill.
            if (!PosService.isOfflineTxnError(e)) rethrow;
            debugPrint('ServiceBillDialog: offline, billing locally ($e)');
          }
        } else {
          debugPrint(
              'ServiceBillDialog: Firebase user not authenticated, completing bill locally.');
        }
      }

      // 3. Local Hive & Accounting Updates (Offline Safe)
      for (final part in _selectedParts) {
        if (part.isInventory) {
          for (final k in Db.items.keys) {
            final cur = tekM(Db.items.get(k));
            if (cur['_id'] == part.itemId ||
                '$k' == part.itemId ||
                cur['name'] == part.name) {
              final curStock = (cur['stock'] as num?)?.toInt() ?? 0;
              final newStock =
                  math.max<int>(0, curStock - (part.quantity as num).toInt());
              cur['stock'] = newStock;
              await Db.items.put(k, cur);
              await Db.stockMove(
                  k, part.name, -part.quantity, 'Service $_jobId Consumption');
              break;
            }
          }
        }
      }

      final localBill = <String, dynamic>{
        'invoice': invoiceId,
        'createdAt': now.toIso8601String(),
        'saleDate': billAt.toUtc().toIso8601String(),
        'isBackdated': isBackdated,
        'customerName': _customerName,
        'customerPhone': _customerPhone,
        'partyKey': crmCustomer?.key,
        'partyId': crmCustomer?.id,
        'items': [
          {
            'name': 'Service #$_jobId • $_brandModel',
            'qty': 1,
            'price': _serviceCharge + _labour - _discount,
            'costPrice': 0.0,
            'warranty': '$_warrantyDays days',
          },
          for (final p in _selectedParts) p.toInvoiceLineMap(),
        ],
        if (_note.isNotEmpty) 'note': _note,
        'subtotal': _grossTotal,
        'discount': _discount,
        'total': _grossTotal,
        'cash': _amt('Cash', due),
        'upi': _amt('UPI', due),
        'card': _amt('Card', due),
        'due': credit,
        'netPayable': _netPayable,
        'serviceJobId': _jobId,
        'serviceAdvanceApplied': appliedAdvance,
        'serviceBill': true,
        'sparePartsUsed': _selectedParts.map((p) => p.toJobSpareMap()).toList(),
        'status': 'SOLD',
        ...ActivityLog.stamp(),
      };

      await Db.sales.add(localBill);
      await Db.logAction(
        action: 'Service Billed',
        entity: 'Invoice',
        entityId: invoiceId,
        newValue: {'job': _jobId, 'total': due, 'paymentMode': _paymentMode},
      );

      for (final m in const ['Cash', 'UPI', 'Card']) {
        final a = _amt(m, due);
        if (a > 0) {
          await Db.moveMoney(m, a, 'Service bill $invoiceId',
              date: billAt.toUtc().toIso8601String());
        }
      }
      if (credit > 0) await Db.adjustParty(crmCustomer!.key, credit);

      // Update Service Job in Hive
      if (widget.jobKey != null && Db.services.containsKey(widget.jobKey)) {
        final existingJob = tekM(Db.services.get(widget.jobKey));
        final updatedJob = Map<String, dynamic>.from(existingJob);
        updatedJob['finalAmount'] = _netPayable;
        updatedJob['paidAmount'] = due;
        updatedJob['advanceApplied'] = appliedAdvance;
        updatedJob['billCreated'] = true;
        updatedJob['invoice'] = invoiceId;
        updatedJob['parts'] =
            _selectedParts.map((p) => p.toJobSpareMap()).toList();
        updatedJob['status'] = 'COMPLETED';
        updatedJob['deliveryStatus'] = 'DELIVERED';
        updatedJob['deliveredAt'] = now.toIso8601String();
        updatedJob['warrantyStart'] = now.toIso8601String();
        updatedJob['warrantyEnd'] =
            now.add(Duration(days: _warrantyDays)).toIso8601String();
        await Db.services.put(widget.jobKey, updatedJob);
      }

      if (mounted) {
        TekFeedback.success(
            'Service Invoice #$invoiceId created successfully!');
        Navigator.of(context).pop(localBill);
      }
    } on FirebaseException catch (fe) {
      final errorMsg =
          'Firestore [${fe.code}]: ${fe.message ?? 'Missing or insufficient permissions.'}\n\n'
          'Atomic Transaction Collections Checked:\n'
          ' • shops/$_shopId/service_jobs\n'
          ' • shops/$_shopId/sales_invoices\n'
          ' • shops/$_shopId/inventory\n'
          ' • shops/$_shopId/inventory_logs\n'
          ' • shops/$_shopId/accounting_cash_bank\n'
          ' • shops/$_shopId/daily_registers\n\n'
          'Cart items, amount, and payment method have been preserved so you can retry without re-entering.\n\n'
          'Fix: Deploy the latest rules with:\n'
          'firebase deploy --only firestore:rules';
      debugPrint('ServiceBillDialog: $errorMsg');
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage =
              'Firestore Error (${fe.code}): ${fe.message ?? 'Permission Denied'}';
        });
        await _showErrorDetailsDialog(
            context, 'Firestore Security Permission Denied', errorMsg);
      }
    } on TimeoutException catch (te) {
      final errorMsg =
          '${te.message ?? 'Connection timed out'}\nCheck your internet connectivity or Firestore access.';
      debugPrint('ServiceBillDialog: $errorMsg');
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = errorMsg;
        });
        await _showErrorDetailsDialog(context, 'Transaction Timeout', errorMsg);
      }
    } catch (e, stack) {
      debugPrint('ServiceBillDialog unexpected error: $e\n$stack');
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = 'Billing error: $e';
        });
        await _showErrorDetailsDialog(context, 'Billing Error', '$e');
      }
    } finally {
      _inFlightInvoices.remove(invoiceId);
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  Future<void> _showErrorDetailsDialog(
      BuildContext context, String title, String message) async {
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1B0B14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Colors.redAccent),
        ),
        icon: const Icon(Icons.error_outline_rounded,
            color: Colors.redAccent, size: 40),
        title: Text(
          title,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: SelectableText(
          message,
          style:
              const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Dismiss',
                style: TextStyle(
                    color: DashboardColors.neonBlue,
                    fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 6. UI PRESENTATION: TEKFIX ERP DARK THEME & RESPONSIVE LAYOUT
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    // Phones: nearly full screen so the parts list has room.
    final size = MediaQuery.sizeOf(context);
    final narrow = size.width < 600;
    return Dialog(
      backgroundColor: const Color(0xFF0C1236),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(narrow ? 16 : 20),
        side: const BorderSide(color: DashboardColors.glassBorderHover),
      ),
      insetPadding: narrow
          ? const EdgeInsets.symmetric(horizontal: 6, vertical: 12)
          : const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: Container(
        width: 860,
        height: narrow ? size.height : null,
        constraints: const BoxConstraints(maxHeight: 760),
        padding: EdgeInsets.all(narrow ? 14 : 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // DIALOG HEADER
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: DashboardColors.neonBlue.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.receipt_long_rounded,
                      color: DashboardColors.neonBlue, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Service Checkout • Job #$_jobId',
                        style: DashboardTypography.poppins(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$_customerName • $_brandModel • Phone: $_customerPhone',
                        style: const TextStyle(
                            color: DashboardColors.textMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  onPressed: () => Navigator.pop(context),
                  tooltip: 'Close',
                ),
              ],
            ),

            const SizedBox(height: 12),
            const Divider(color: Color(0x1AFFFFFF)),
            const SizedBox(height: 10),

            // MAIN BODY
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // A. SERVICE & LABOUR CHARGES ROW
                    Row(
                      children: [
                        Expanded(
                          child: _buildInputField(
                            controller: _serviceChargeCtrl,
                            label: 'Service Charge ₹',
                            icon: Icons.handyman_rounded,
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildInputField(
                            controller: _labourCtrl,
                            label: 'Labour Charge ₹',
                            icon: Icons.engineering_rounded,
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildInputField(
                            controller: _discountCtrl,
                            label: 'Discount ₹',
                            icon: Icons.local_offer_rounded,
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // B. SPARE PARTS SEARCH & ADD HEADER
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.inventory_2_rounded,
                                size: 18, color: DashboardColors.neonGreen),
                            const SizedBox(width: 8),
                            Text(
                              'Spare Parts',
                              style: DashboardTypography.poppins(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: DashboardColors.neonOrange,
                            side: const BorderSide(
                                color: DashboardColors.neonOrange),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.add_circle_outline_rounded,
                              size: 15),
                          label: const Text('+ Add Custom / External Spare',
                              style: TextStyle(fontSize: 11.5)),
                          onPressed: _showAddCustomSpareDialog,
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    // Searchable Autocomplete Bar (In-flow Column to prevent overlap)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _searchCtrl,
                          focusNode: _searchFocus,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText:
                                'Search Spare Part (Combo, Battery, Display, IC, Barcode)...',
                            hintStyle: const TextStyle(
                                color: DashboardColors.textMuted, fontSize: 12),
                            prefixIcon: const Icon(Icons.search_rounded,
                                color: DashboardColors.neonBlue, size: 20),
                            suffixIcon: _searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear_rounded,
                                        size: 18, color: Colors.white60),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() {
                                        _searchResults = [];
                                        _isSearching = false;
                                      });
                                    },
                                  )
                                : null,
                            filled: true,
                            fillColor: Colors.white.withValues(alpha: 0.05),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide:
                                  const BorderSide(color: Color(0x33FFFFFF)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                  color: DashboardColors.neonBlue, width: 1.5),
                            ),
                          ),
                        ),

                        // Suggestions Panel (Inline below search bar with distinct vertical space)
                        if (_isSearching && _searchResults.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Container(
                            constraints: const BoxConstraints(maxHeight: 220),
                            decoration: BoxDecoration(
                              color: const Color(0xFF141C48),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: DashboardColors.neonBlue
                                      .withValues(alpha: 0.5)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.4),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Available Spare Parts (${_searchResults.length})',
                                        style: const TextStyle(
                                          color: DashboardColors.neonBlue,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                          letterSpacing: 0.3,
                                        ),
                                      ),
                                      InkWell(
                                        onTap: () {
                                          setState(() {
                                            _searchResults = [];
                                            _isSearching = false;
                                          });
                                        },
                                        borderRadius: BorderRadius.circular(12),
                                        child: const Padding(
                                          padding: EdgeInsets.all(2),
                                          child: Icon(Icons.close_rounded,
                                              size: 16, color: Colors.white60),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Divider(
                                    color: Color(0x1FFFFFFF), height: 1),
                                Flexible(
                                  child: ListView.separated(
                                    shrinkWrap: true,
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 4),
                                    itemCount: _searchResults.length,
                                    separatorBuilder: (_, __) => const Divider(
                                        color: Color(0x14FFFFFF), height: 1),
                                    itemBuilder: (ctx, idx) {
                                      final it = _searchResults[idx];
                                      final inStock = it.availableStock > 0;

                                      return ListTile(
                                        dense: true,
                                        leading: CircleAvatar(
                                          radius: 14,
                                          backgroundColor: inStock
                                              ? DashboardColors.neonGreen
                                                  .withValues(alpha: 0.15)
                                              : Colors.red
                                                  .withValues(alpha: 0.15),
                                          child: Icon(
                                            inStock
                                                ? Icons.check_circle_rounded
                                                : Icons.warning_rounded,
                                            size: 16,
                                            color: inStock
                                                ? DashboardColors.neonGreen
                                                : Colors.red,
                                          ),
                                        ),
                                        title: Text(
                                          it.name,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        subtitle: Text(
                                          '${it.model.isNotEmpty ? "${it.model} • " : ""}${it.category.isNotEmpty ? "${it.category} • " : ""}Stock: ${it.availableStock}',
                                          style: TextStyle(
                                            color: inStock
                                                ? DashboardColors.neonGreen
                                                : Colors.red,
                                            fontSize: 11,
                                          ),
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '₹${it.unitPrice.toStringAsFixed(0)}',
                                              style: const TextStyle(
                                                color: DashboardColors.neonBlue,
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            ElevatedButton(
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: inStock
                                                    ? DashboardColors.neonBlue
                                                    : Colors.white24,
                                                foregroundColor: Colors.black,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 6),
                                                minimumSize: Size.zero,
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                              ),
                                              onPressed: () =>
                                                  _addInventoryPart(it),
                                              child: const Text('Add',
                                                  style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.bold)),
                                            ),
                                          ],
                                        ),
                                        onTap: () => _addInventoryPart(it),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),

                    const SizedBox(height: 18),

                    // C. SELECTED SPARE PARTS SECTION (Dedicated vertical space & distinct responsive cards)
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.03),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0x1AFFFFFF)),
                      ),
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_preloadedCount > 0)
                            Container(
                              key: const ValueKey('bill-preloaded-items'),
                              width: double.infinity,
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: DashboardColors.neonBlue
                                    .withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                    color: DashboardColors.neonBlue
                                        .withValues(alpha: 0.35)),
                              ),
                              child: Text(
                                'ജോബിൽ മുമ്പ് ചേർത്ത $_preloadedCount ഐറ്റം ബില്ലിൽ ചേർത്തു. ആവശ്യമെങ്കിൽ മാറ്റാം.',
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 12.5),
                              ),
                            ),
                          // SECTION HEADING WITH PROPER VERTICAL SPACING & BADGES
                          // (Wrap: badges move to the next line on narrow screens)
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.build_circle_outlined,
                                      size: 18,
                                      color: DashboardColors.neonBlue),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Selected Spare Parts (${_selectedParts.length})',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (_inventorySparesTotal > 0)
                                    _buildBadge(
                                        'Inventory: ₹${_inventorySparesTotal.toStringAsFixed(0)}',
                                        DashboardColors.neonBlue),
                                  if (_externalSparesTotal > 0)
                                    _buildBadge(
                                        'External: ₹${_externalSparesTotal.toStringAsFixed(0)}',
                                        DashboardColors.neonOrange),
                                  _buildBadge(
                                      'Total: ₹${_allSparesTotal.toStringAsFixed(0)}',
                                      DashboardColors.neonGreen),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          if (_selectedParts.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 22),
                              child: Center(
                                child: Column(
                                  children: const [
                                    Icon(Icons.inventory_2_outlined,
                                        size: 32, color: Colors.white24),
                                    SizedBox(height: 8),
                                    Text('No spare parts attached yet.',
                                        style: TextStyle(
                                            color: DashboardColors.textMuted,
                                            fontSize: 12.5)),
                                    SizedBox(height: 4),
                                    Text(
                                        'Search inventory above to add screens, batteries, or click "+ Add Custom / External Spare"',
                                        style: TextStyle(
                                            color: Colors.white38,
                                            fontSize: 11)),
                                  ],
                                ),
                              ),
                            )
                          else
                            ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: _selectedParts.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (ctx, idx) {
                                final part = _selectedParts[idx];
                                return Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF131B38),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: part.isInventory
                                          ? DashboardColors.neonBlue
                                              .withValues(alpha: 0.25)
                                          : DashboardColors.neonOrange
                                              .withValues(alpha: 0.25),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.25),
                                        blurRadius: 4,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      // Row 1: Product Name, Badge & Delete Action
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(6),
                                            decoration: BoxDecoration(
                                              color: part.isInventory
                                                  ? DashboardColors.neonBlue
                                                      .withValues(alpha: 0.15)
                                                  : DashboardColors.neonOrange
                                                      .withValues(alpha: 0.15),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Icon(
                                              part.isInventory
                                                  ? Icons.memory_rounded
                                                  : Icons.handyman_rounded,
                                              size: 18,
                                              color: part.isInventory
                                                  ? DashboardColors.neonBlue
                                                  : DashboardColors.neonOrange,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  part.name,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.bold,
                                                    height: 1.25,
                                                  ),
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                const SizedBox(height: 5),
                                                Row(
                                                  children: [
                                                    Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 6,
                                                          vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: part.isInventory
                                                            ? DashboardColors
                                                                .neonBlue
                                                                .withValues(
                                                                    alpha: 0.12)
                                                            : DashboardColors
                                                                .neonOrange
                                                                .withValues(
                                                                    alpha:
                                                                        0.12),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(4),
                                                        border: Border.all(
                                                          color: part
                                                                  .isInventory
                                                              ? DashboardColors
                                                                  .neonBlue
                                                                  .withValues(
                                                                      alpha:
                                                                          0.3)
                                                              : DashboardColors
                                                                  .neonOrange
                                                                  .withValues(
                                                                      alpha:
                                                                          0.3),
                                                        ),
                                                      ),
                                                      child: Text(
                                                        part.isInventory
                                                            ? 'INVENTORY • Stock: ${part.availableStock}'
                                                            : 'EXTERNAL VENDOR PART',
                                                        style: TextStyle(
                                                          color: part
                                                                  .isInventory
                                                              ? DashboardColors
                                                                  .neonBlue
                                                              : DashboardColors
                                                                  .neonOrange,
                                                          fontSize: 9.5,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                        ),
                                                      ),
                                                    ),
                                                    if (part
                                                        .model.isNotEmpty) ...[
                                                      const SizedBox(width: 8),
                                                      Flexible(
                                                        child: Text(
                                                          part.model,
                                                          style: const TextStyle(
                                                              color:
                                                                  DashboardColors
                                                                      .textMuted,
                                                              fontSize: 11),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            icon: const Icon(
                                                Icons.delete_outline_rounded,
                                                size: 20,
                                                color: Colors.redAccent),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                                minWidth: 32, minHeight: 32),
                                            tooltip: 'Remove spare part',
                                            onPressed: () => _removePart(idx),
                                          ),
                                        ],
                                      ),

                                      const SizedBox(height: 10),
                                      const Divider(
                                          color: Color(0x14FFFFFF), height: 1),
                                      const SizedBox(height: 10),

                                      // Row 2: Quantity Controls, Editable Rate, Line Total
                                      Wrap(
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: 10,
                                        runSpacing: 8,
                                        children: [
                                          // Quantity Stepper
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Text(
                                                'Qty: ',
                                                style: TextStyle(
                                                    color: DashboardColors
                                                        .textMuted,
                                                    fontSize: 11.5,
                                                    fontWeight:
                                                        FontWeight.w600),
                                              ),
                                              Container(
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withValues(alpha: 0.35),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  border: Border.all(
                                                      color: const Color(
                                                          0x2EFFFFFF)),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    IconButton(
                                                      padding: EdgeInsets.zero,
                                                      constraints:
                                                          const BoxConstraints(
                                                              minWidth: 26,
                                                              minHeight: 26),
                                                      icon: const Icon(
                                                          Icons.remove_rounded,
                                                          size: 14,
                                                          color:
                                                              Colors.white70),
                                                      onPressed: () =>
                                                          _updateQuantity(
                                                              idx, -1),
                                                    ),
                                                    Padding(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 6),
                                                      child: Text(
                                                        '${part.quantity}',
                                                        style: const TextStyle(
                                                            color: Colors.white,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            fontSize: 12),
                                                      ),
                                                    ),
                                                    IconButton(
                                                      padding: EdgeInsets.zero,
                                                      constraints:
                                                          const BoxConstraints(
                                                              minWidth: 26,
                                                              minHeight: 26),
                                                      icon: const Icon(
                                                          Icons.add_rounded,
                                                          size: 14,
                                                          color: DashboardColors
                                                              .neonGreen),
                                                      onPressed: () =>
                                                          _updateQuantity(
                                                              idx, 1),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),

                                          // Editable Unit Rate
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Text(
                                                'Rate: ₹',
                                                style: TextStyle(
                                                    color: DashboardColors
                                                        .textMuted,
                                                    fontSize: 11.5,
                                                    fontWeight:
                                                        FontWeight.w600),
                                              ),
                                              SizedBox(
                                                width: 72,
                                                height: 28,
                                                child: TextFormField(
                                                  initialValue: part.unitPrice
                                                      .toStringAsFixed(0),
                                                  keyboardType:
                                                      TextInputType.number,
                                                  textAlign: TextAlign.right,
                                                  style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.bold),
                                                  decoration: InputDecoration(
                                                    isDense: true,
                                                    contentPadding:
                                                        const EdgeInsets
                                                            .symmetric(
                                                            horizontal: 6,
                                                            vertical: 5),
                                                    border: OutlineInputBorder(
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6)),
                                                    filled: true,
                                                    fillColor: Colors.black
                                                        .withValues(alpha: 0.3),
                                                  ),
                                                  onChanged: (v) =>
                                                      _updateUnitPrice(idx, v),
                                                ),
                                              ),
                                            ],
                                          ),

                                          // Line Total
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Text(
                                                'Total: ',
                                                style: TextStyle(
                                                    color: DashboardColors
                                                        .textMuted,
                                                    fontSize: 11.5,
                                                    fontWeight:
                                                        FontWeight.w600),
                                              ),
                                              Text(
                                                '₹${part.lineTotal.toStringAsFixed(0)}',
                                                style: const TextStyle(
                                                  color:
                                                      DashboardColors.neonGreen,
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
                                          ),

                                          FilterChip(
                                            key: ValueKey('bill-warranty-$idx'),
                                            label: Text(
                                                part.hasWarranty
                                                    ? 'വാറന്റി ഉണ്ട് (Warranty)'
                                                    : 'വാറന്റി ഉണ്ടോ? ടിക്ക് ചെയ്യുക',
                                                style: const TextStyle(fontSize: 11)),
                                            selected: part.hasWarranty,
                                            visualDensity: VisualDensity.compact,
                                            onSelected: (v) => setState(
                                                () => part.hasWarranty = v),
                                          ),
                                          if (part.hasWarranty)
                                            SizedBox(
                                              width: 280,
                                              child: TextFormField(
                                                key: ObjectKey(part),
                                                initialValue: part.warrantyText,
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 12),
                                                decoration: const InputDecoration(
                                                  isDense: true,
                                                  labelText:
                                                      'Warranty / condition (eg: 3 Months, touch only)',
                                                  labelStyle: TextStyle(fontSize: 11),
                                                  border: OutlineInputBorder(),
                                                ),
                                                onChanged: (v) =>
                                                    part.warrantyText = v,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // D. SUMMARY BREAKDOWN CARD
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141C48),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: DashboardColors.neonBlue
                                .withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        children: [
                          _buildSummaryRow('Inventory Spares Total:',
                              '₹${_inventorySparesTotal.toStringAsFixed(0)}'),
                          if (_externalSparesTotal > 0) ...[
                            const SizedBox(height: 4),
                            _buildSummaryRow('External Spares Total:',
                                '₹${_externalSparesTotal.toStringAsFixed(0)}',
                                color: DashboardColors.neonOrange),
                          ],
                          const SizedBox(height: 4),
                          _buildSummaryRow('Service Charge:',
                              '₹${_serviceCharge.toStringAsFixed(0)}'),
                          if (_labour > 0) ...[
                            const SizedBox(height: 4),
                            _buildSummaryRow('Labour Charge:',
                                '₹${_labour.toStringAsFixed(0)}'),
                          ],
                          if (_discount > 0) ...[
                            const SizedBox(height: 4),
                            _buildSummaryRow('Discount:',
                                '-₹${_discount.toStringAsFixed(0)}',
                                color: Colors.orangeAccent),
                          ],
                          const Divider(color: Color(0x26FFFFFF), height: 14),
                          _buildSummaryRow(
                            'Gross Total:',
                            '₹${_grossTotal.toStringAsFixed(0)}',
                            bold: true,
                            fontSize: 14,
                            color: Colors.white,
                          ),
                          if (_advanceReceived > 0) ...[
                            const SizedBox(height: 4),
                            _buildSummaryRow(
                              'Advance Paid by Customer:',
                              '-₹${_advanceReceived.toStringAsFixed(0)}',
                              color: DashboardColors.neonGreen,
                            ),
                          ],
                          const Divider(color: Color(0x33FFFFFF), height: 14),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'NET PAYABLE:',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: Colors.white),
                              ),
                              Text(
                                '₹${_netPayable.toStringAsFixed(0)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 19,
                                  color: DashboardColors.neonGreen,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // E. PAYMENT METHOD
                    const Text(
                      'Payment Method:',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: ModeSelector(
                        value: _paymentMode,
                        options: const ['Cash', 'UPI', 'Card', 'Split', 'Credit'],
                        onChanged: (v) => setState(() => _paymentMode = v),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_split)
                      Row(
                        children: [
                          Expanded(
                            child: KeyedSubtree(
                              key: const ValueKey('bill-split-cash'),
                              child: _buildInputField(
                                controller: _splitCashCtrl,
                                label: 'Cash ₹',
                                icon: Icons.money_rounded,
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: KeyedSubtree(
                              key: const ValueKey('bill-split-upi'),
                              child: _buildInputField(
                                controller: _splitUpiCtrl,
                                label: 'UPI ₹',
                                icon: Icons.qr_code_rounded,
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          ),
                        ],
                      )
                    else if (_paymentMode != 'Credit')
                    KeyedSubtree(
                      key: const ValueKey('bill-received'),
                      child: _buildInputField(
                      controller: _receivedCtrl,
                      label:
                          'ഇപ്പോൾ കിട്ടിയത് (Received now) · ഒഴിച്ചിട്ടാൽ മുഴുവൻ ₹${_netPayable.toStringAsFixed(0)}',
                      icon: Icons.payments_rounded,
                      onChanged: (_) => setState(() {}),
                    )),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.event_rounded,
                            size: 16, color: DashboardColors.textMuted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Bill date: ${_fmtDay(_billDate ?? DateTime.now())}${_billDate == null ? ' (ഇന്ന്)' : ''}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 12.5),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('bill-date'),
                          onPressed: _pickBillDate,
                          child: const Text('തീയതി മാറ്റുക'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    KeyedSubtree(
                      key: const ValueKey('bill-note'),
                      child: _buildInputField(
                        controller: _noteCtrl,
                        label: 'Note - bill-ൽ വരും, English-ൽ എഴുതുക (eg: No warranty for display)',
                        icon: Icons.sticky_note_2_outlined,
                        onChanged: (_) {},
                      ),
                    ),
                    if (_creditPaise > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        'ബാക്കി (Credit): ₹${(_creditPaise / 100).toStringAsFixed(0)} · $_customerName-ന്റെ കണക്കിൽ ചേർക്കും',
                        style: const TextStyle(
                            color: Colors.orangeAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                    ],

                    if (_errorMessage != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: Colors.red.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline_rounded,
                                color: Colors.redAccent, size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: const TextStyle(
                                    color: Colors.redAccent, fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 14),
            const Divider(color: Color(0x1AFFFFFF)),
            const SizedBox(height: 8),

            // DIALOG ACTIONS
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel',
                      style: TextStyle(color: DashboardColors.textMuted)),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: ElevatedButton.icon(
                  key: const ValueKey('bill-confirm'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: DashboardColors.neonGreen,
                    foregroundColor: Colors.black,
                    padding: EdgeInsets.symmetric(
                        horizontal: narrow ? 14 : 24, vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.black),
                        )
                      : const Icon(Icons.check_circle_rounded, size: 18),
                  label: Text(
                    _isSubmitting
                        ? 'Creating Bill...'
                        : narrow
                            ? 'ബിൽ ചെയ്യുക ₹${_netPayable.toStringAsFixed(0)}'
                            : 'Confirm & Create Bill (₹${_netPayable.toStringAsFixed(0)})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  onPressed: _isSubmitting ? null : _handleConfirmBill,
                ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: TextStyle(
            color: color, fontSize: 10.5, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required ValueChanged<String> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
              color: DashboardColors.textMuted,
              fontSize: 11.5,
              fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: Icon(icon, size: 18, color: DashboardColors.neonBlue),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.05),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide:
                  const BorderSide(color: DashboardColors.neonBlue, width: 1.5),
            ),
          ),
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildSummaryRow(
    String label,
    String value, {
    bool bold = false,
    double fontSize = 12.5,
    Color color = Colors.white70,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontWeight: bold ? FontWeight.bold : FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Modal dialog showing the generated Service Invoice / Receipt with options:
/// 1. Print Thermal Bill (80mm)
/// 2. Print A4 Bill
/// 3. Share via WhatsApp
/// 4. Done / Close
class ServiceInvoiceReceiptDialog extends StatelessWidget {
  final Map<String, dynamic> invoice;

  const ServiceInvoiceReceiptDialog({super.key, required this.invoice});

  static Future<void> show(
      BuildContext context, Map<String, dynamic> invoice) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => ServiceInvoiceReceiptDialog(invoice: invoice),
    );
  }

  @override
  Widget build(BuildContext context) {
    final invoiceId = '${invoice['invoice'] ?? ''}';
    final customerName = '${invoice['customerName'] ?? 'Customer'}';
    final customerPhone = '${invoice['customerPhone'] ?? ''}';
    final total = (invoice['total'] as num?)?.toDouble() ?? 0.0;
    final due = (invoice['due'] as num?)?.toDouble() ?? 0.0;
    final items = (invoice['items'] as List?) ?? [];

    return Dialog(
      backgroundColor: const Color(0xFF0C1236),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: DashboardColors.glassBorderHover),
      ),
      child: Container(
        width: 500,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Success header icon
            Center(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: DashboardColors.neonGreen.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check_circle_rounded,
                    color: DashboardColors.neonGreen, size: 48),
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: Text(
                'Service Bill Created Successfully',
                style: DashboardTypography.poppins(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 4),
            Center(
              child: Text(
                'Invoice #$invoiceId',
                style: const TextStyle(
                  color: DashboardColors.neonBlue,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Summary Card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF141C48),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: DashboardColors.neonBlue.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Customer:',
                          style: TextStyle(
                              color: DashboardColors.textMuted, fontSize: 13)),
                      Text(customerName,
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13)),
                    ],
                  ),
                  if (customerPhone.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Phone:',
                            style: TextStyle(
                                color: DashboardColors.textMuted,
                                fontSize: 13)),
                        Text(customerPhone,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 13)),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Items Billed:',
                          style: TextStyle(
                              color: DashboardColors.textMuted, fontSize: 13)),
                      Text('${items.length} item(s)',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13)),
                    ],
                  ),
                  const Divider(color: Color(0x26FFFFFF), height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total Amount:',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14)),
                      Text(
                        '₹${total.toStringAsFixed(0)}',
                        style: const TextStyle(
                            color: DashboardColors.neonGreen,
                            fontWeight: FontWeight.w900,
                            fontSize: 17),
                      ),
                    ],
                  ),
                  if (due > 0) ...[
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Balance Due:',
                            style: TextStyle(
                                color: Colors.orangeAccent, fontSize: 13)),
                        Text('₹${due.toStringAsFixed(0)}',
                            style: const TextStyle(
                                color: Colors.orangeAccent,
                                fontWeight: FontWeight.bold,
                                fontSize: 13)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 4 ACTION BUTTONS
            // Row 1: Thermal & A4 print buttons
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1A2350),
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: DashboardColors.neonBlue),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.receipt_long_rounded,
                        color: DashboardColors.neonBlue, size: 18),
                    label: const Text('Thermal Bill (80mm)',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: () => printInvoice(context, invoice, a4: false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1A2350),
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: DashboardColors.neonBlue),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.print_rounded,
                        color: DashboardColors.neonBlue, size: 18),
                    label: const Text('Print A4 Bill',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold)),
                    onPressed: () => printInvoice(context, invoice, a4: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Row 2: WhatsApp & Close
            Row(
              children: [
                if (customerPhone.trim().isNotEmpty) ...[
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF128C7E),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.chat_bubble_rounded, size: 18),
                      label: const Text('Share via WhatsApp',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold)),
                      onPressed: () => sendInvoiceWhatsApp(context, invoice),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: const BorderSide(color: Color(0x33FFFFFF)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Done / Close',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
