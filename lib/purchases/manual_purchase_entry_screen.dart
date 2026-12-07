// =============================================================================
// TEKFIX ERP — MANUAL PURCHASE ENTRY SCREEN
// Full manual purchase entry: Supplier → Invoice → Items → Charges → Payment
// Uses PurchaseCalculationEngine (shared with Upload Bill mode).
// Draft auto-saved locally; resumes after crash/back-press/restart.
// entrySource = 'manual' written to every saved bill.
// =============================================================================

import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../main.dart' show Db;
import '../ui/dashboard/dashboard_tokens.dart';
import '../ui/tek_feedback.dart';
import 'manual_purchase_draft_service.dart';
import 'purchase_bill_service.dart';
import 'purchase_calculation_engine.dart';
import 'purchase_models.dart';
import 'supplier_search_sheet.dart';
import 'purchase_bill_details_screen.dart';
import 'smart_inventory_models.dart';
import 'smart_inventory_search_engine.dart';
import 'smart_inventory_combobox.dart';
import 'bill_import/bill_import_screen.dart';

// ---------------------------------------------------------------------------
// EditablePurchaseItem — mutable wrapper used by the item table
// ---------------------------------------------------------------------------
class _EditableItem {
  final String rowId;
  dynamic itemKey;
  String name;
  String brand;
  String model;
  String sku;
  String hsnCode;
  int quantity;
  double purchaseRate;
  double mrp;
  double sellingPrice;
  double discount;
  double taxPercent;
  bool isNewProduct;
  bool isStagedReady;
  String? matchedProductId;
  String? matchedProductName;
  String? matchStatus; // null = not checked yet
  bool isMatchLoading = false;
  String? matchNotes;
  bool imeiRequired;
  String category;
  List<String> serialNumbers;
  String warrantyDuration;

  _EditableItem({
    String? rowId,
    this.itemKey,
    this.name = '',
    this.brand = '',
    this.model = '',
    String sku = '',
    this.hsnCode = '',
    this.quantity = 1,
    this.purchaseRate = 0.0,
    this.mrp = 0.0,
    this.sellingPrice = 0.0,
    this.discount = 0.0,
    this.taxPercent = 0.0,
    this.isNewProduct = false,
    this.isStagedReady = true,
    this.matchedProductId,
    this.matchedProductName,
    this.matchStatus,
    this.matchNotes,
    this.category = '',
    List<String>? serialNumbers,
    this.imeiRequired = false,
    this.warrantyDuration = 'No Warranty',
  })  : serialNumbers =
            serialNumbers != null ? List<String>.from(serialNumbers) : [],
        rowId = rowId ?? 'ROW_${DateTime.now().microsecondsSinceEpoch}',
        sku = sku.trim().isNotEmpty
            ? sku.trim()
            : 'TKF${DateTime.now().millisecondsSinceEpoch}';

  /// Converts to a PurchaseBillItem for saving/calculation
  PurchaseBillItem toItem() {
    final effectiveSku = sku.trim().isNotEmpty
        ? sku.trim()
        : 'TKF${DateTime.now().millisecondsSinceEpoch}';
    final gross = quantity * purchaseRate;
    final taxable = (gross - discount).clamp(0.0, double.infinity);
    final tax = taxable * taxPercent / 100;
    return PurchaseBillItem(
      id: rowId,
      itemKey: itemKey,
      itemId: matchedProductId,
      name: name,
      brand: brand,
      model: model,
      sku: effectiveSku,
      hsnCode: hsnCode,
      quantity: quantity,
      purchaseRate: purchaseRate,
      mrp: mrp,
      sellingPrice: sellingPrice,
      discount: discount,
      taxPercent: taxPercent,
      taxAmount: tax,
      lineTotal: taxable + tax,
      isNewProduct: isNewProduct,
      isStagedReady: isStagedReady,
      matchedProductId: matchedProductId,
      matchedProductName: matchedProductName,
      matchStatusOverride: matchStatus,
      matchNotes: matchNotes,
      imeiRequired: imeiRequired,
      category: category,
      serialNumbers: List<String>.from(serialNumbers),
      warrantyDuration: warrantyDuration,
    );
  }

  Map<String, dynamic> toMap() => toItem().toMap();
}

// ---------------------------------------------------------------------------
// ManualPurchaseEntryScreen
// ---------------------------------------------------------------------------
class ManualPurchaseEntryScreen extends StatefulWidget {
  final dynamic initialVendorKey;
  final String? initialVendorName;
  final PurchaseBill? editBill;

  /// Pre-filled from an uploaded vendor bill (see BillImportScreen).
  final ImportedPurchaseBill? importedBill;

  const ManualPurchaseEntryScreen({
    super.key,
    this.initialVendorKey,
    this.initialVendorName,
    this.editBill,
    this.importedBill,
  });

  @override
  State<ManualPurchaseEntryScreen> createState() =>
      _ManualPurchaseEntryScreenState();
}

class _ManualPurchaseEntryScreenState extends State<ManualPurchaseEntryScreen> {
  bool get _isEditing => widget.editBill != null;

  /// Opened straight from "Import Vendor Bill": never touch an older manual
  /// draft the owner may have parked.
  bool get _fromImport => widget.importedBill != null;
  String _entrySource = EntrySource.manual;
  int? _importedPrintedTotalPaise;
  // ---- Supplier ----
  dynamic _vendorKey;
  String _vendorName = '';
  String _vendorPhone = '';
  String _vendorGst = '';
  String _vendorAddress = '';
  String _vendorState = '';
  double _vendorPrevBalance = 0.0;
  bool _loadingBalance = false;

  // ---- Invoice ----
  final _invoiceNumCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  DateTime _invoiceDate = DateTime.now();
  String _placeOfSupply = '';
  PurchaseBill? _duplicateWarning;
  bool _duplicateBlocked = false;

  // ---- Items ----
  final List<_EditableItem> _items = [];
  final _productSearchCtrl = TextEditingController();
  final _productSearchFocus = FocusNode();

  Timer? _matchDebounce;
  bool _isGstEnabled = false;

  // ---- Charges & round-off ----
  final _chargesCtrl = TextEditingController(text: '0');
  double _chargesGstRate = 0.0;
  bool _applyRoundOff = true;

  // ---- Payment ----
  final _paidCtrl = TextEditingController(text: '0');
  String _paymentMethod = 'Cash';
  final _paymentRefCtrl = TextEditingController();
  final _printedTotalCtrl = TextEditingController();

  // ---- State ----
  bool _isSaving = false;
  bool _saveAttempted = false;
  final List<String> _validationErrors = [];

  // ---- Document Attachment & OCR State ----
  BillAttachment? _attachment;
  Uint8List? _attachmentBytes;
  bool _isParsingBill = false;
  String? _parsedBillBanner;

  // ---- Calculation engine ----
  PurchaseCalculationEngine _engine =
      const PurchaseCalculationEngine(isInterState: false);
  late BillCalcResult _calc;

  // ---- Draft auto-save ----
  Timer? _draftTimer;
  static const _draftDebounce = Duration(seconds: 3);

  // ---- Bill number ----
  String _billNumber = '';

  @override
  void initState() {
    super.initState();
    _calc = _recalculate();
    SmartInventorySearchEngine.instance.initialize();
    _init();
  }

  Future<void> _init() async {
    if (_isEditing) {
      final b = widget.editBill!;
      _billNumber = b.billNumber;
      _vendorKey = b.vendorKey;
      _vendorName = b.vendorName;
      _vendorPhone = b.vendorPhone;
      _vendorGst = b.vendorGst ?? '';
      _vendorAddress = b.vendorAddress ?? '';
      _invoiceNumCtrl.text = b.vendorInvoiceNumber;
      _invoiceDate = b.purchaseDate;
      _notesCtrl.text = b.notes ?? '';
      _chargesCtrl.text =
          b.otherCharges > 0 ? b.otherCharges.toStringAsFixed(2) : '0';
      _paidCtrl.text = b.paidAmount > 0 ? b.paidAmount.toStringAsFixed(2) : '0';
      _paymentMethod =
          b.payments.isNotEmpty ? b.payments.first.paymentMethod : 'Cash';
      _attachment = b.attachment;

      _items.clear();
      for (final it in b.items) {
        _items.add(_EditableItem(
          rowId: it.id.isNotEmpty
              ? it.id
              : 'ROW_${DateTime.now().microsecondsSinceEpoch}_${_items.length}',
          itemKey: it.itemKey,
          name: it.name,
          brand: it.brand,
          model: it.model,
          sku: it.sku,
          hsnCode: it.hsnCode,
          quantity: it.quantity,
          purchaseRate: it.purchaseRate,
          mrp: it.mrp,
          sellingPrice: it.sellingPrice,
          discount: it.discount,
          taxPercent: it.taxPercent,
          isNewProduct: it.isNewProduct,
          isStagedReady: true,
          matchedProductId:
              it.itemId.isNotEmpty ? it.itemId : it.matchedProductId,
          matchedProductName: it.matchedProductName ?? it.name,
          matchStatus: it.matchStatusOverride ?? ProductMatchStatus.matched,
          category: it.category,
          serialNumbers: List<String>.from(it.serialNumbers),
          imeiRequired: it.imeiRequired &&
              !ImeiValidator.isAccessoryOrSpare(it.name, it.category),
          warrantyDuration: it.warrantyDuration.isNotEmpty
              ? it.warrantyDuration
              : ItemWarrantyDuration.noWarranty,
        ));
      }
      _recalcState();
      if (mounted) setState(() {});
      return;
    }

    _billNumber = await PurchaseBillService.instance.generateBillNumber();
    if (mounted) setState(() {});

    if (_fromImport) {
      if (mounted) await _applyImportedBill(widget.importedBill!);
      return;
    }

    // Check for initial vendor from caller
    if (widget.initialVendorKey != null) {
      final vendors = PurchaseBillService.instance.getVendors();
      final v = vendors.cast<Map<String, dynamic>?>().firstWhere(
            (e) =>
                e?['key'] == widget.initialVendorKey ||
                '${e?['key']}' == '${widget.initialVendorKey}',
            orElse: () => null,
          );
      if (v != null) {
        await _applyVendorMap(v);
      } else if (widget.initialVendorName != null && mounted) {
        setState(() => _vendorName = widget.initialVendorName!);
      }
    }

    // Check for existing draft if no initial vendor
    final draft = ManualPurchaseDraftService.instance.load();
    if (draft != null &&
        draft.hasData &&
        mounted &&
        widget.initialVendorKey == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final resume = await _showResumeDraftDialog(draft);
        if (resume == true && mounted) {
          _restoreDraft(draft);
        } else {
          // If dismissed, cancelled, or discarded, delete the draft so we don't prompt in a loop!
          await ManualPurchaseDraftService.instance.delete();
        }
      });
    } else if (draft != null && !draft.hasData) {
      await ManualPurchaseDraftService.instance.delete();
    }
  }

  Future<bool?> _showResumeDraftDialog(ManualPurchaseDraft draft) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1030),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(children: [
          const Icon(Icons.restore_rounded,
              color: DashboardColors.neonGreen, size: 22),
          const SizedBox(width: 10),
          Text('Resume Draft?',
              style: DashboardTypography.poppins(
                  fontSize: 17, fontWeight: FontWeight.w700)),
        ]),
        content: Text(
          'You have an unsaved purchase draft${draft.vendorName.isNotEmpty ? " for ${draft.vendorName}" : ""} '
          'with ${draft.itemMaps.length} item(s). Resume it?',
          style: const TextStyle(color: DashboardColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () {
              ManualPurchaseDraftService.instance.delete();
              Navigator.pop(ctx, false);
            },
            child: const Text('Discard',
                style: TextStyle(color: DashboardColors.alertRed)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: DashboardColors.neonGreen,
                foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Resume',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _restoreDraft(ManualPurchaseDraft draft) {
    setState(() {
      _vendorKey = draft.vendorKey;
      _vendorName = draft.vendorName;
      _vendorPhone = draft.vendorPhone;
      _vendorGst = draft.vendorGst;
      _vendorAddress = draft.vendorAddress;
      _vendorState = draft.vendorState;
      _invoiceNumCtrl.text = draft.vendorInvoiceNumber;
      _notesCtrl.text = draft.notes;
      _invoiceDate = draft.purchaseDate;
      _placeOfSupply = draft.placeOfSupply;
      _chargesCtrl.text = draft.otherCharges.toStringAsFixed(0);
      _chargesGstRate = draft.otherChargesGstRate;
      _paidCtrl.text = draft.paidAmount.toStringAsFixed(0);
      _paymentMethod = draft.paymentMethod;
      _paymentRefCtrl.text = draft.paymentRef;
      _applyRoundOff = draft.applyRoundOff;

      _items.clear();
      for (final m in draft.itemMaps) {
        final item = PurchaseBillItem.fromMap(m);
        _items.add(_EditableItem(
          rowId: item.id,
          name: item.name,
          brand: item.brand,
          model: item.model,
          sku: item.sku,
          hsnCode: item.hsnCode,
          quantity: item.quantity,
          purchaseRate: item.purchaseRate,
          mrp: item.mrp,
          sellingPrice: item.sellingPrice,
          discount: item.discount,
          taxPercent: item.taxPercent,
          isNewProduct: item.isNewProduct,
          isStagedReady: item.isStagedReady,
          matchedProductId: item.matchedProductId,
          matchedProductName: item.matchedProductName,
          matchStatus: item.matchStatusOverride,
          matchNotes: item.matchNotes,
          imeiRequired: item.imeiRequired &&
              !ImeiValidator.isAccessoryOrSpare(item.name, item.category),
          warrantyDuration: item.warrantyDuration,
        ));
      }
    });
    _updateEngine();
    _recalcState();
  }

  void _updateEngine() {
    _engine = PurchaseCalculationEngine(
      isInterState: PurchaseCalculationEngine.deriveInterState(
        _vendorGst,
        Db.setting('store_state_code', '32'),
      ),
    );
  }

  BillCalcResult _recalculate() {
    final items = _items.map((e) => e.toItem()).toList();
    final charges = <BillCharge>[];
    final chargeAmt = double.tryParse(_chargesCtrl.text) ?? 0.0;
    if (chargeAmt > 0) {
      charges.add(BillCharge(
        label: 'Other Charges',
        amount: chargeAmt,
        gstRate: _chargesGstRate,
      ));
    }
    final printed = _printedTotalCtrl.text.trim().isNotEmpty
        ? ((double.tryParse(_printedTotalCtrl.text) ?? 0.0) * 100).round()
        : null;

    return _engine.calculate(
      items: items,
      paidAmountPaise: ((double.tryParse(_paidCtrl.text) ?? 0.0) * 100).round(),
      charges: charges,
      applyRoundOff: _applyRoundOff,
      printedTotalPaise: printed,
    );
  }

  void _recalcState() {
    setState(() => _calc = _recalculate());
  }

  void _scheduleDraftSave() {
    if (_isEditing || _fromImport) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(_draftDebounce, _saveDraft);
  }

  void _saveDraft() {
    if (_isSaving || !mounted || _isEditing) return;
    if (_items.isEmpty && _vendorName.isEmpty && _invoiceNumCtrl.text.isEmpty) {
      ManualPurchaseDraftService.instance.delete();
      return;
    }
    final draft = ManualPurchaseDraft(
      vendorKey: _vendorKey,
      vendorName: _vendorName,
      vendorPhone: _vendorPhone,
      vendorGst: _vendorGst,
      vendorAddress: _vendorAddress,
      vendorState: _vendorState,
      vendorInvoiceNumber: _invoiceNumCtrl.text,
      purchaseDate: _invoiceDate,
      placeOfSupply: _placeOfSupply,
      notes: _notesCtrl.text,
      itemMaps: _items.map((e) => e.toMap()).toList(),
      otherCharges: double.tryParse(_chargesCtrl.text) ?? 0.0,
      otherChargesGstRate: _chargesGstRate,
      paidAmount: double.tryParse(_paidCtrl.text) ?? 0.0,
      paymentMethod: _paymentMethod,
      paymentRef: _paymentRefCtrl.text,
      applyRoundOff: _applyRoundOff,
    );
    ManualPurchaseDraftService.instance.save(draft);
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _matchDebounce?.cancel();
    _invoiceNumCtrl.dispose();
    _notesCtrl.dispose();
    _productSearchCtrl.dispose();
    _productSearchFocus.dispose();
    _chargesCtrl.dispose();
    _paidCtrl.dispose();
    _paymentRefCtrl.dispose();
    _printedTotalCtrl.dispose();
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // VENDOR SELECTION
  // -------------------------------------------------------------------------
  Future<void> _applyVendorMap(Map<String, dynamic> result) async {
    setState(() {
      _vendorKey = result['key'];
      _vendorName = result['name']?.toString() ?? '';
      _vendorPhone = result['phone']?.toString() ?? '';
      _vendorGst = result['gst']?.toString() ?? '';
      _vendorAddress = result['address']?.toString() ?? '';
      _loadingBalance = true;
    });

    _updateEngine();
    _recalcState();
    _scheduleDraftSave();

    // Derive state from GSTIN
    final gstin = _vendorGst.trim().toUpperCase();
    if (gstin.length >= 2) {
      setState(() => _vendorState = gstin.substring(0, 2));
      setState(() =>
          _placeOfSupply = _vendorState == '32' ? 'Kerala' : _vendorState);
    }

    // Fetch real-time balance
    final balPaise =
        await PurchaseBillService.instance.fetchVendorBalancePaise(_vendorKey);
    if (mounted) {
      setState(() {
        _vendorPrevBalance = balPaise / 100.0;
        _loadingBalance = false;
      });
    }
  }

  Future<void> _selectVendor() async {
    final result = await SupplierSearchSheet.show(context);
    if (result == null || !mounted) return;
    await _applyVendorMap(result);
  }

  // -------------------------------------------------------------------------
  // AUTOMATED BILL EXTRACTION (OCR / PDF / IMAGE PARSER)
  // -------------------------------------------------------------------------
  Future<void> _pickAndAutoParseBill() async {
    // Upload → review (match / add new items) → come back pre-filled.
    final result = await Navigator.of(context).push<ImportedPurchaseBill>(
      MaterialPageRoute(
          builder: (_) => const BillImportScreen(returnResult: true)),
    );
    if (result == null || !mounted) return;
    await _applyImportedBill(result);
  }

  /// Fills the form from a reviewed vendor bill. Saving then follows the
  /// normal manual path (same stock, ledger and payment updates).
  Future<void> _applyImportedBill(ImportedPurchaseBill b) async {
    if (b.vendorKey != null) {
      final v = PurchaseBillService.instance
          .getVendors()
          .cast<Map<String, dynamic>?>()
          .firstWhere((e) => '${e?['key']}' == '${b.vendorKey}',
              orElse: () => null);
      if (v != null) await _applyVendorMap(v);
    } else if (b.vendorName.isNotEmpty && _vendorKey == null) {
      setState(() {
        _vendorName = b.vendorName;
        _vendorPhone = b.vendorPhone;
        _vendorGst = b.vendorGst;
        _vendorAddress = b.vendorAddress;
      });
      _updateEngine();
    }
    if (!mounted) return;
    setState(() {
      if (b.invoiceNumber.isNotEmpty) _invoiceNumCtrl.text = b.invoiceNumber;
      if (b.invoiceDate != null) _invoiceDate = b.invoiceDate!;
      _importedPrintedTotalPaise = b.printedTotalPaise;
      if (b.printedTotalPaise != null) {
        _printedTotalCtrl.text = (b.printedTotalPaise! / 100).toStringAsFixed(2);
      }
      if (b.otherChargesPaise > 0) {
        _chargesCtrl.text = (b.otherChargesPaise / 100).toStringAsFixed(2);
      }
      if (b.attachment != null) {
        _attachment = b.attachment;
        _attachmentBytes = b.attachmentBytes;
      }
      _isGstEnabled = b.gstEnabled;
      // Follow the vendor: no extra round-off when the bill isn't rounded
      // (₹2,250.60 must stay ₹2,250.60, not become ₹2,251).
      if (b.printedTotalPaise != null) {
        _applyRoundOff = b.printedTotalPaise! % 100 == 0;
      }
      _entrySource = EntrySource.billUpload;
      _items.clear();
      for (final it in b.items) {
        _items.add(_EditableItem(
          rowId: it.id,
          itemKey: it.itemKey,
          name: it.name,
          brand: it.brand,
          model: it.model,
          sku: it.sku,
          hsnCode: it.hsnCode,
          quantity: it.quantity,
          purchaseRate: it.purchaseRate,
          mrp: it.mrp,
          sellingPrice: it.sellingPrice,
          discount: it.discount,
          taxPercent: it.taxPercent,
          isNewProduct: it.isNewProduct,
          isStagedReady: true,
          matchedProductId: it.matchedProductId,
          matchedProductName: it.matchedProductName,
          matchStatus: it.matchStatusOverride,
          matchNotes: it.matchNotes,
          category: it.category,
          serialNumbers: it.serialNumbers,
          imeiRequired: it.imeiRequired &&
              !ImeiValidator.isAccessoryOrSpare(it.name, it.category),
          warrantyDuration: it.warrantyDuration,
        ));
      }
      _parsedBillBanner = '${b.sourceNote}: ${b.items.length} items. '
          'Check payment and save. (${b.items.length} ഐറ്റങ്ങൾ ഇംപോർട്ട് '
          'ചെയ്തു — പേയ്‌മെന്റ് നോക്കി സേവ് ചെയ്യുക)';
    });
    _checkDuplicateInvoice();
    _recalcState();
    _scheduleDraftSave();
  }

  // -------------------------------------------------------------------------
  // DUPLICATE INVOICE CHECK
  // -------------------------------------------------------------------------
  void _checkDuplicateInvoice() {
    if (_invoiceNumCtrl.text.trim().isEmpty || _vendorKey == null) {
      setState(() {
        _duplicateWarning = null;
        _duplicateBlocked = false;
      });
      return;
    }
    final dup = PurchaseBillService.instance
        .checkDuplicateInvoice(_invoiceNumCtrl.text.trim(), _vendorKey);
    setState(() {
      _duplicateWarning = dup;
      _duplicateBlocked = dup != null;
    });
  }

  // -------------------------------------------------------------------------
  // -------------------------------------------------------------------------
  // SMART INVENTORY COMBOBOX HANDLERS
  // -------------------------------------------------------------------------
  void _onProductSelectedFromCombobox(InventorySearchItem item) {
    // 1. Smart Duplicate Prevention (Requirement 7)
    int existingIndex = -1;
    for (int i = 0; i < _items.length; i++) {
      final it = _items[i];
      final sameId = (it.matchedProductId != null &&
              it.matchedProductId == item.productId) ||
          (it.itemKey != null && it.itemKey == item.itemKey);
      final sameSku = it.sku.isNotEmpty &&
          item.sku.isNotEmpty &&
          it.sku.toLowerCase() == item.sku.toLowerCase();
      final sameBarcode = it.sku.isNotEmpty &&
          item.barcode.isNotEmpty &&
          it.sku.toLowerCase() == item.barcode.toLowerCase();
      final sameName =
          it.name.trim().toLowerCase() == item.name.trim().toLowerCase();

      if (sameId || sameSku || sameBarcode || sameName) {
        existingIndex = i;
        break;
      }
    }

    if (existingIndex >= 0) {
      final existing = _items[existingIndex];
      setState(() {
        existing.quantity += 1;
        existing.isStagedReady = true;
      });
      TekFeedback.success(
          'Updated quantity for "${existing.name}" to ${existing.quantity}');
      if (existing.imeiRequired) {
        _showImeiSerialEntryDialog(existingIndex);
      }
    } else {
      final newRow = _EditableItem(
        name: item.name,
        brand: item.brand,
        model: item.model,
        sku: item.sku.isNotEmpty
            ? item.sku
            : (item.barcode.isNotEmpty
                ? item.barcode
                : 'TKF${DateTime.now().millisecondsSinceEpoch}'),
        category: item.category,
        hsnCode: item.hsn,
        quantity: 1,
        purchaseRate: item.lastPurchaseRate,
        sellingPrice: item.sellingPrice,
        mrp: item.mrp,
        discount: 0.0,
        taxPercent: _isGstEnabled ? item.gst : 0.0,
        warrantyDuration: item.warranty.isNotEmpty
            ? item.warranty
            : ItemWarrantyDuration.noWarranty,
        imeiRequired: item.trackImei &&
            !ImeiValidator.isAccessoryOrSpare(item.name, item.category),
        isNewProduct: false,
        isStagedReady: true,
        matchedProductId: item.productId,
        matchedProductName: item.name,
        itemKey: item.itemKey,
        matchStatus: ProductMatchStatus.matched,
      );

      setState(() {
        _items.add(newRow);
      });
      TekFeedback.success('Added "${item.name}" to bill');

      if (newRow.imeiRequired) {
        _showImeiSerialEntryDialog(_items.length - 1);
      }
    }

    _recalcState();
    _scheduleDraftSave();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _productSearchFocus.canRequestFocus) {
        _productSearchFocus.requestFocus();
      }
    });
  }

  Future<void> _onAddNewItemFromCombobox(String query) async {
    await _showSingleStepItemDialog(prefillName: query.trim());
    await SmartInventorySearchEngine.instance.refresh();
  }

  void _showImeiSerialEntryDialog(int index) {
    if (index < 0 || index >= _items.length) return;
    final item = _items[index];

    final imeiCtrl = TextEditingController();
    final entered = List<String>.from(item.serialNumbers);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setDialogState) {
          final isComplete = entered.length == item.quantity;

          return AlertDialog(
            backgroundColor: const Color(0xFF0B1030),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(
                  color: DashboardColors.neonBlue.withValues(alpha: 0.4)),
            ),
            title: Row(
              children: [
                const Icon(Icons.pin_rounded,
                    color: DashboardColors.neonBlue, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'IMEI / Serial Numbers — ${item.name}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: isComplete
                          ? DashboardColors.neonGreen.withValues(alpha: 0.12)
                          : DashboardColors.neonOrange.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isComplete
                            ? DashboardColors.neonGreen.withValues(alpha: 0.3)
                            : DashboardColors.neonOrange.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      'Quantity: ${item.quantity}  |  Entered: ${entered.length} / ${item.quantity}',
                      style: TextStyle(
                        color: isComplete
                            ? DashboardColors.neonGreen
                            : DashboardColors.neonOrange,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: imeiCtrl,
                          style: const TextStyle(
                              color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Enter 15-digit IMEI or scan barcode...',
                            hintStyle: const TextStyle(
                                color: DashboardColors.textMuted, fontSize: 12),
                            filled: true,
                            fillColor: Colors.white.withValues(alpha: 0.05),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(8)),
                          ),
                          keyboardType: TextInputType.text,
                          onSubmitted: (val) {
                            final clean = val.trim().toUpperCase();
                            if (clean.isEmpty) return;
                            if (entered.contains(clean)) {
                              TekFeedback.error(
                                  'IMEI/Serial already added to this item');
                            } else if (entered.length >= item.quantity) {
                              TekFeedback.toast(
                                  'Maximum ${item.quantity} IMEIs already entered');
                            } else {
                              final cat =
                                  ImeiValidator.categorizeIdentifier(clean);
                              if (cat == 'INVALID_LUHN_IMEI') {
                                TekFeedback.toast(
                                    'Warning: 15-digit IMEI check digit is invalid');
                              }
                              setDialogState(() {
                                entered.add(clean);
                                imeiCtrl.clear();
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: DashboardColors.neonBlue,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                        ),
                        onPressed: () {
                          final clean = imeiCtrl.text.trim().toUpperCase();
                          if (clean.isEmpty) return;
                          if (entered.contains(clean)) {
                            TekFeedback.error(
                                'IMEI/Serial already added to this item');
                          } else if (entered.length >= item.quantity) {
                            TekFeedback.toast(
                                'Maximum ${item.quantity} IMEIs already entered');
                          } else {
                            final cat =
                                ImeiValidator.categorizeIdentifier(clean);
                            if (cat == 'INVALID_LUHN_IMEI') {
                              TekFeedback.toast(
                                  'Warning: 15-digit IMEI check digit is invalid');
                            }
                            setDialogState(() {
                              entered.add(clean);
                              imeiCtrl.clear();
                            });
                          }
                        },
                        child: const Text('Add',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (entered.isNotEmpty)
                    Container(
                      constraints: const BoxConstraints(maxHeight: 180),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white12),
                      ),
                      // Measurable inside AlertDialog (see note above).
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < entered.length; i++) ...[
                              if (i > 0)
                                const Divider(color: Colors.white10, height: 1),
                              Row(
                                children: [
                                  Text('#${i + 1}',
                                      style: const TextStyle(
                                          color: DashboardColors.textMuted,
                                          fontSize: 11)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      entered[i],
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontFamily: 'monospace',
                                          fontSize: 12),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                        Icons.remove_circle_outline,
                                        color: DashboardColors.alertRed,
                                        size: 16),
                                    onPressed: () {
                                      setDialogState(() => entered.removeAt(i));
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    item.imeiRequired = false;
                    item.serialNumbers.clear();
                    _validationErrors.removeWhere(
                      (e) =>
                          e.contains('Row ${index + 1}') &&
                          e.contains('IMEI/Serial'),
                    );
                  });
                  _scheduleDraftSave();
                  Navigator.pop(ctx);
                },
                icon: const Icon(Icons.block_rounded,
                    size: 14, color: DashboardColors.alertRed),
                label: const Text("Don't Track IMEI (ആവശ്യമില്ല)",
                    style: TextStyle(
                        color: DashboardColors.alertRed, fontSize: 12)),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel',
                    style: TextStyle(color: DashboardColors.textMuted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: DashboardColors.neonGreen,
                  foregroundColor: Colors.black,
                ),
                onPressed: () {
                  setState(() {
                    item.serialNumbers = entered;
                  });
                  Navigator.pop(ctx);
                  _scheduleDraftSave();
                },
                child: const Text('Done',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Single-Step Item Addition & Edit Dialog (Vyapar-like fast flow)
  /// Configures all item fields (Name, Barcode/SKU, Qty, Rate, GST %, Selling Price, MRP, Warranty)
  /// in one single dialog and links immediately to the bill.
  Future<void> _showSingleStepItemDialog({
    int? editIndex,
    String? prefillName,
    String? prefillBarcode,
  }) async {
    final isEditing = editIndex != null;
    final row = isEditing ? _items[editIndex] : null;

    final nameCtrl = TextEditingController(
        text: row != null ? row.name : (prefillName ?? ''));
    final barcodeCtrl = TextEditingController(
      text: row != null
          ? row.sku
          : (prefillBarcode?.isNotEmpty == true
              ? prefillBarcode
              : 'TKF${DateTime.now().millisecondsSinceEpoch}'),
    );
    final qtyCtrl = TextEditingController(
      text: row != null ? row.quantity.toString() : '1',
    );
    final rateCtrl = TextEditingController(
      text: row != null ? row.purchaseRate.toStringAsFixed(2) : '0.00',
    );
    final discCtrl = TextEditingController(
      text: row != null ? row.discount.toStringAsFixed(2) : '0.00',
    );
    final mrpCtrl = TextEditingController(
      text: row != null ? row.mrp.toStringAsFixed(0) : '0.00',
    );
    final spCtrl = TextEditingController(
      text: row != null ? row.sellingPrice.toStringAsFixed(0) : '0.00',
    );
    final hsnCtrl = TextEditingController(
      text: row != null ? row.hsnCode : '',
    );
    double taxPct = row != null ? row.taxPercent : (_isGstEnabled ? 18.0 : 0.0);
    String selectedWarranty = row != null && row.warrantyDuration.isNotEmpty
        ? row.warrantyDuration
        : ItemWarrantyDuration.noWarranty;
    if (!ItemWarrantyDuration.options.contains(selectedWarranty)) {
      selectedWarranty = ItemWarrantyDuration.noWarranty;
    }

    String? matchedProductId = row?.matchedProductId;
    dynamic matchedItemKey = row?.itemKey;
    bool isExistingProduct = row != null && !row.isNewProduct;
    List<InventorySearchItem> suggestions = [];
    bool showSuggestions = false;

    // Auto-fill from catalog if matching existing product
    if (!isEditing && Db.items.isOpen) {
      final searchKey = (prefillName ?? '').trim().toLowerCase();
      final barcodeKey = (prefillBarcode ?? '').trim();
      for (final k in Db.items.keys) {
        final p = Db.items.get(k);
        if (p is Map) {
          final pName = (p['name'] ?? '').toString().trim().toLowerCase();
          final pBarcode =
              (p['barcode'] ?? p['sku'] ?? p['code'] ?? '').toString().trim();
          if ((barcodeKey.isNotEmpty && pBarcode == barcodeKey) ||
              (searchKey.isNotEmpty && pName == searchKey)) {
            if (pBarcode.isNotEmpty) {
              barcodeCtrl.text = pBarcode;
            }
            if (p['cost'] != null || p['purchaseRate'] != null) {
              rateCtrl.text = ((p['cost'] ?? p['purchaseRate']) as num)
                  .toDouble()
                  .toStringAsFixed(2);
            }
            if (p['price'] != null || p['sellingPrice'] != null) {
              spCtrl.text = ((p['price'] ?? p['sellingPrice']) as num)
                  .toDouble()
                  .toStringAsFixed(0);
            }
            if (p['mrp'] != null) {
              mrpCtrl.text = (p['mrp'] as num).toDouble().toStringAsFixed(0);
            }
            if (p['hsn'] != null) {
              hsnCtrl.text = p['hsn'].toString();
            }
            if (_isGstEnabled && p['gstRate'] != null) {
              taxPct = (p['gstRate'] as num).toDouble();
            }
            matchedProductId = (p['_id'] ?? k).toString();
            matchedItemKey = k;
            isExistingProduct = true;
            if (p['warranty'] != null &&
                ItemWarrantyDuration.options
                    .contains(p['warranty'].toString())) {
              selectedWarranty = p['warranty'].toString();
            }
            break;
          }
        }
      }
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setLocal) => AlertDialog(
          backgroundColor: const Color(0xFF0B1030),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Row(
            children: [
              Icon(
                isEditing
                    ? Icons.edit_note_rounded
                    : Icons.add_shopping_cart_rounded,
                color: isEditing
                    ? DashboardColors.neonOrange
                    : DashboardColors.neonGreen,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isEditing
                      ? 'Edit Item: ${row?.name}'
                      : 'Add Item to Purchase Bill',
                  style: DashboardTypography.poppins(
                      fontSize: 16, fontWeight: FontWeight.w700),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  onChanged: (val) {
                    final q = val.trim();
                    if (q.length >= 2) {
                      final matches =
                          SmartInventorySearchEngine.instance.search(q);
                      setLocal(() {
                        suggestions = matches.take(5).toList();
                        showSuggestions = suggestions.isNotEmpty;
                      });
                    } else {
                      setLocal(() {
                        suggestions = [];
                        showSuggestions = false;
                      });
                    }
                  },
                  decoration: InputDecoration(
                    labelText: 'Product Name *',
                    labelStyle: const TextStyle(
                        color: DashboardColors.textMuted, fontSize: 12),
                    hintText: 'Type to search existing items or enter new...',
                    hintStyle:
                        const TextStyle(color: Colors.white30, fontSize: 12),
                    prefixIcon: const Icon(Icons.search_rounded,
                        color: DashboardColors.neonBlue, size: 18),
                    suffixIcon: isExistingProduct
                        ? const Tooltip(
                            message: 'Linked to existing inventory',
                            child: Icon(Icons.link_rounded,
                                color: DashboardColors.neonGreen, size: 18),
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.04),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide:
                          const BorderSide(color: DashboardColors.glassBorder),
                    ),
                  ),
                ),
                if (showSuggestions && suggestions.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    constraints: const BoxConstraints(maxHeight: 180),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F1738),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color:
                              DashboardColors.neonBlue.withValues(alpha: 0.5)),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withValues(alpha: 0.5),
                            blurRadius: 10,
                            offset: const Offset(0, 4)),
                      ],
                    ),
                    // AlertDialog measures its content's intrinsic size; a
                    // shrinkWrap ListView cannot be measured, which broke this
                    // dialog into a blank blue box while typing. A scrollable
                    // Column (max 5 rows) can be measured.
                    child: Material(
                      type: MaterialType.transparency,
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var idx = 0;
                                idx < suggestions.length;
                                idx++) ...[
                              if (idx > 0)
                                const Divider(color: Colors.white10, height: 1),
                              Builder(builder: (ctx3) {
                                final s = suggestions[idx];
                                return ListTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  title: Text(
                                    s.name,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12),
                                  ),
                                  subtitle: Text(
                                    'SKU: ${s.sku.isNotEmpty ? s.sku : s.barcode}  |  Stock: ${s.stock}  |  Rate: ₹${s.lastPurchaseRate.toStringAsFixed(0)}',
                                    style: const TextStyle(
                                        color: DashboardColors.textMuted,
                                        fontSize: 11),
                                  ),
                                  trailing: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: DashboardColors.neonBlue,
                                      foregroundColor: Colors.black,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 4),
                                      minimumSize: const Size(0, 26),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(6)),
                                    ),
                                    onPressed: () {
                                      setLocal(() {
                                        nameCtrl.text = s.name;
                                        barcodeCtrl.text = s.sku.isNotEmpty
                                            ? s.sku
                                            : s.barcode;
                                        if (s.lastPurchaseRate > 0)
                                          rateCtrl.text = s.lastPurchaseRate
                                              .toStringAsFixed(2);
                                        if (s.sellingPrice > 0)
                                          spCtrl.text =
                                              s.sellingPrice.toStringAsFixed(0);
                                        if (s.mrp > 0)
                                          mrpCtrl.text =
                                              s.mrp.toStringAsFixed(0);
                                        if (s.hsn.isNotEmpty)
                                          hsnCtrl.text = s.hsn;
                                        if (_isGstEnabled && s.gst > 0)
                                          taxPct = s.gst;
                                        if (s.warranty.isNotEmpty &&
                                            ItemWarrantyDuration.options
                                                .contains(s.warranty)) {
                                          selectedWarranty = s.warranty;
                                        }
                                        matchedProductId = s.productId;
                                        matchedItemKey = s.itemKey;
                                        isExistingProduct = true;
                                        showSuggestions = false;
                                      });
                                    },
                                    child: const Text('Select',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11)),
                                  ),
                                );
                              }),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                if (isExistingProduct) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: DashboardColors.neonGreen.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color:
                              DashboardColors.neonGreen.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_rounded,
                            color: DashboardColors.neonGreen, size: 15),
                        const SizedBox(width: 6),
                        const Expanded(
                          child: Text(
                            'Linked to existing inventory (details auto-populated)',
                            style: TextStyle(
                                color: DashboardColors.neonGreen,
                                fontSize: 11,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        InkWell(
                          onTap: () {
                            setLocal(() {
                              isExistingProduct = false;
                              matchedProductId = null;
                              matchedItemKey = null;
                            });
                          },
                          child: const Text('Unlink',
                              style: TextStyle(
                                  color: DashboardColors.textMuted,
                                  fontSize: 11,
                                  decoration: TextDecoration.underline)),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _dialogField(
                    barcodeCtrl,
                    'Barcode / SKU (auto-generated if blank)',
                    TextInputType.text),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _dialogField(qtyCtrl, 'Qty *', TextInputType.number),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _dialogField(
                      rateCtrl,
                      'Purchase Rate (₹) *',
                      const TextInputType.numberWithOptions(decimal: true),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _dialogField(
                      discCtrl,
                      'Discount (₹)',
                      const TextInputType.numberWithOptions(decimal: true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<double>(
                      value: taxPct,
                      dropdownColor: const Color(0xFF0B1030),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'GST %',
                        labelStyle: const TextStyle(
                            color: DashboardColors.textMuted, fontSize: 12),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.04),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(
                                color: DashboardColors.glassBorder)),
                        isDense: true,
                      ),
                      items: [0.0, 3.0, 5.0, 12.0, 18.0, 28.0]
                          .map((r) => DropdownMenuItem(
                              value: r,
                              child: Text('${r.toStringAsFixed(0)}%')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setLocal(() => taxPct = v);
                      },
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: _dialogField(
                      mrpCtrl,
                      'MRP (₹)',
                      const TextInputType.numberWithOptions(decimal: true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _dialogField(
                      spCtrl,
                      'Selling Price (₹)',
                      const TextInputType.numberWithOptions(decimal: true),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                _dialogField(hsnCtrl, 'HSN Code', TextInputType.number),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: selectedWarranty,
                  dropdownColor: const Color(0xFF0B1030),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Warranty Term',
                    labelStyle: const TextStyle(
                        color: DashboardColors.textMuted, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.04),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(
                            color: DashboardColors.glassBorder)),
                    isDense: true,
                  ),
                  items: ItemWarrantyDuration.options
                      .map((w) => DropdownMenuItem(value: w, child: Text(w)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedWarranty = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel',
                  style: TextStyle(color: DashboardColors.textMuted)),
            ),
            ElevatedButton.icon(
              icon: Icon(
                  isEditing
                      ? Icons.check_rounded
                      : Icons.add_shopping_cart_rounded,
                  size: 16),
              style: ElevatedButton.styleFrom(
                backgroundColor: isEditing
                    ? DashboardColors.neonOrange
                    : DashboardColors.neonGreen,
                foregroundColor: Colors.black,
              ),
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Please enter a product name.')),
                  );
                  return;
                }
                final qty = int.tryParse(qtyCtrl.text) ?? 1;
                final rate = double.tryParse(rateCtrl.text) ?? 0.0;
                final disc = double.tryParse(discCtrl.text) ?? 0.0;
                final mrp = double.tryParse(mrpCtrl.text) ?? 0.0;
                final sp = double.tryParse(spCtrl.text) ?? 0.0;
                final hsn = hsnCtrl.text.trim();
                final barcode = barcodeCtrl.text.trim().isNotEmpty
                    ? barcodeCtrl.text.trim()
                    : (isEditing && row!.sku.isNotEmpty
                        ? row.sku
                        : 'TKF${DateTime.now().millisecondsSinceEpoch}');

                if (isEditing) {
                  setState(() {
                    row!.name = name;
                    row.quantity = qty > 0 ? qty : 1;
                    row.purchaseRate = rate >= 0 ? rate : 0.0;
                    row.discount = disc;
                    row.taxPercent = taxPct;
                    row.mrp = mrp;
                    row.sellingPrice = sp;
                    row.hsnCode = hsn;
                    row.sku = barcode;
                    row.warrantyDuration = selectedWarranty;
                    row.isStagedReady = true;
                  });
                  TekFeedback.success('Updated "${row!.name}"');
                } else {
                  final newRow = _EditableItem(
                    name: name,
                    sku: barcode,
                    quantity: qty > 0 ? qty : 1,
                    purchaseRate: rate >= 0 ? rate : 0.0,
                    discount: disc,
                    taxPercent: taxPct,
                    mrp: mrp,
                    sellingPrice: sp,
                    hsnCode: hsn,
                    warrantyDuration: selectedWarranty,
                    isNewProduct: !isExistingProduct,
                    matchedProductId: matchedProductId,
                    itemKey: matchedItemKey,
                    isStagedReady: true,
                    matchStatus: ProductMatchStatus.matched,
                  );

                  setState(() {
                    _items.add(newRow);
                    _productSearchCtrl.clear();
                  });
                  TekFeedback.success('Added "${newRow.name}" to bill');
                }

                _recalcState();
                _scheduleDraftSave();
                Navigator.pop(ctx);

                // Re-focus product search for fast continuous entry
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _productSearchFocus.canRequestFocus) {
                    _productSearchFocus.requestFocus();
                  }
                });
              },
              label: Text(
                isEditing ? 'Update' : 'Add to Bill',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    barcodeCtrl.dispose();
    qtyCtrl.dispose();
    rateCtrl.dispose();
    discCtrl.dispose();
    mrpCtrl.dispose();
    spCtrl.dispose();
    hsnCtrl.dispose();
  }

  void _toggleGst(bool enable) {
    setState(() {
      _isGstEnabled = enable;
      for (final item in _items) {
        if (!enable) {
          item.taxPercent = 0.0;
        } else {
          if (item.taxPercent == 0.0) {
            item.taxPercent = 18.0;
          }
        }
      }
    });
    _recalcState();
    _scheduleDraftSave();
    TekFeedback.toast(enable ? 'GST enabled (18%)' : 'GST disabled (0%)');
  }

  Future<void> _confirmDeleteItem(int index) async {
    if (index < 0 || index >= _items.length) return;
    final item = _items[index];
    final name = item.name.isNotEmpty ? item.name : 'Unnamed Item';

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
              color: DashboardColors.alertRed.withValues(alpha: 0.4)),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: DashboardColors.alertRed.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.delete_outline_rounded,
                  color: DashboardColors.alertRed, size: 22),
            ),
            const SizedBox(width: 12),
            const Text(
              'Remove Item?',
              style: TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        content: Text(
          'Remove "$name" from this purchase draft?\n(This will not delete the product from master inventory).',
          style: const TextStyle(color: Colors.white70, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel',
                style: TextStyle(color: DashboardColors.textMuted)),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: DashboardColors.alertRed,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            label: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      _removeItem(index);
    }
  }

  void _removeItem(int index) {
    if (index < 0 || index >= _items.length) return;
    final removedItem = _items[index];
    final removedIndex = index;
    final name = removedItem.name.isNotEmpty ? removedItem.name : 'Item';

    setState(() {
      _items.removeAt(index);
      _calc = _recalculate();
    });
    _scheduleDraftSave();

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Removed "$name" from draft'),
        action: SnackBarAction(
          label: 'UNDO',
          textColor: DashboardColors.neonGreen,
          onPressed: () {
            if (!mounted) return;
            setState(() {
              final insertAt = removedIndex.clamp(0, _items.length);
              _items.insert(insertAt, removedItem);
              _calc = _recalculate();
            });
            _scheduleDraftSave();
          },
        ),
        duration: const Duration(seconds: 4),
        persist: false,
        backgroundColor: const Color(0xFF1E293B),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // -------------------------------------------------------------------------
  // VALIDATION
  // -------------------------------------------------------------------------
  List<String> _validate() {
    final errors = <String>[];
    if (_vendorKey == null || _vendorName.isEmpty) {
      errors.add('Please select a supplier.');
    }
    if (_invoiceNumCtrl.text.trim().isEmpty) {
      errors.add('Invoice/Bill number is required.');
    }
    if (_duplicateBlocked) {
      errors
          .add('This invoice number already exists for the selected supplier.');
    }
    if (_items.isEmpty) {
      errors.add('Add at least one item.');
    }
    for (int i = 0; i < _items.length; i++) {
      final it = _items[i];
      if (it.name.isEmpty) errors.add('Row ${i + 1}: Product name is missing.');
      if (it.quantity <= 0) errors.add('Row ${i + 1}: Quantity must be > 0.');
      if (it.purchaseRate < 0)
        errors.add('Row ${i + 1}: Purchase rate cannot be negative.');
      if (it.imeiRequired && it.serialNumbers.length != it.quantity) {
        if (ImeiValidator.isAccessoryOrSpare(it.name, it.category)) {
          // Auto-resolve accessories and spare parts so they never block purchase entry
          it.imeiRequired = false;
        } else {
          errors.add(
              'Row ${i + 1} ("${it.name}"): Requires ${it.quantity} IMEI/Serial numbers, but ${it.serialNumbers.length} entered.');
        }
      }
    }
    final paid = double.tryParse(_paidCtrl.text) ?? 0.0;
    if (paid < 0) errors.add('Paid amount cannot be negative.');
    return errors;
  }

  void _solveAutomaticImeiErrors() {
    int count = 0;
    setState(() {
      for (final it in _items) {
        if (it.imeiRequired && it.serialNumbers.length != it.quantity) {
          it.imeiRequired = false;
          it.serialNumbers.clear();
          count++;
        }
      }
      _validationErrors.removeWhere(
          (e) => e.contains('Requires') && e.contains('IMEI/Serial'));
    });
    _scheduleDraftSave();
    TekFeedback.toast(
      '$count items auto-resolved (IMEI tracking removed). Click Review & Save.',
    );
  }

  // -------------------------------------------------------------------------
  // SAVE
  // -------------------------------------------------------------------------
  Future<void> _save() async {
    setState(() => _saveAttempted = true);
    final errors = _validate();
    if (errors.isNotEmpty) {
      setState(() => _validationErrors
        ..clear()
        ..addAll(errors));
      return;
    }

    // Mismatch acknowledgement if needed
    if (_calc.hasMismatch) {
      final ack = await _showMismatchDialog();
      if (ack != true || !mounted) return;
    }

    // Confirm dialog
    final confirmed = await _showConfirmDialog();
    if (confirmed != true || !mounted) return;

    setState(() => _isSaving = true);
    _draftTimer?.cancel();
    _draftTimer = null;
    if (!_fromImport) await ManualPurchaseDraftService.instance.delete();
    if (!mounted) return;

    try {
      final auth = Provider.of<AuthController>(context, listen: false);

      if (_isEditing) {
        final updatedBill =
            await PurchaseBillService.instance.updateConfirmedPurchaseBill(
          originalBill: widget.editBill!,
          vendorInvoiceNumber: _invoiceNumCtrl.text.trim(),
          vendorKey: _vendorKey,
          vendorName: _vendorName,
          vendorPhone: _vendorPhone,
          vendorGst: _vendorGst,
          vendorAddress: _vendorAddress,
          purchaseDate: _invoiceDate,
          items: _items.map((e) => e.toItem()).toList(),
          otherCharges: double.tryParse(_chargesCtrl.text) ?? 0.0,
          paidAmount: double.tryParse(_paidCtrl.text) ?? 0.0,
          paymentMethod: _paymentMethod,
          paymentReference: _paymentRefCtrl.text.trim(),
          staffId: auth.uid,
          staffName: auth.name.isNotEmpty ? auth.name : 'Owner',
          notes: _notesCtrl.text.trim(),
        );

        if (mounted) {
          TekFeedback.success(
              'Purchase bill ${updatedBill.billNumber} updated!');
          Navigator.of(context).pop(updatedBill);
        }
        return;
      }

      final confirmedBill =
          await PurchaseBillService.instance.confirmPurchaseBill(
        billNumber: _billNumber,
        vendorInvoiceNumber: _invoiceNumCtrl.text.trim(),
        vendorKey: _vendorKey,
        vendorName: _vendorName,
        vendorPhone: _vendorPhone,
        vendorGst: _vendorGst,
        vendorAddress: _vendorAddress,
        purchaseDate: _invoiceDate,
        items: _items.map((e) => e.toItem()).toList(),
        otherCharges: double.tryParse(_chargesCtrl.text) ?? 0.0,
        initialPaidAmount: double.tryParse(_paidCtrl.text) ?? 0.0,
        initialPaymentMethod: _paymentMethod,
        initialPaymentReference: _paymentRefCtrl.text.trim(),
        attachment: _attachment,
        attachmentBytes: _attachmentBytes,
        staffId: auth.uid,
        staffName: auth.name.isNotEmpty ? auth.name : 'Owner',
        notes: _notesCtrl.text.trim(),
        invoiceExtractedTotal: _importedPrintedTotalPaise == null
            ? null
            : _importedPrintedTotalPaise! / 100.0,
        entrySource: _entrySource,
      );

      // Delete draft on success
      if (!_fromImport) await ManualPurchaseDraftService.instance.delete();

      if (mounted) {
        TekFeedback.success('Purchase bill ${confirmedBill.billNumber} saved!');
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => PurchaseBillDetailsScreen(
              bill: confirmedBill,
              billKey: confirmedBill.key,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        TekFeedback.error(
            'Save failed: ${e.toString().replaceFirst('Exception: ', '')}');
      }
    }
  }

  Future<void> _discardDraftAndReset() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1030),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Reset Form?',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: const Text(
          'This will discard all entered items and clear the active draft state.',
          style: TextStyle(color: DashboardColors.textMuted),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: DashboardColors.alertRed),
            onPressed: () => Navigator.pop(ctx, true),
            child:
                const Text('Reset All', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    _draftTimer?.cancel();
    await ManualPurchaseDraftService.instance.delete();

    setState(() {
      _vendorKey = null;
      _vendorName = '';
      _vendorPhone = '';
      _vendorGst = '';
      _vendorAddress = '';
      _invoiceNumCtrl.clear();
      _notesCtrl.clear();
      _items.clear();
      _chargesCtrl.clear();
      _paidCtrl.clear();
      _paymentRefCtrl.clear();
      _attachment = null;
      _attachmentBytes = null;
      _parsedBillBanner = null;
      _validationErrors.clear();
      _saveAttempted = false;
    });
    _recalcState();
    TekFeedback.toast('Draft cleared and form reset');
  }

  Future<bool?> _showMismatchDialog() {
    final diff = (_calc.mismatchPaise ?? 0).abs() / 100.0;
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1030),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(children: [
          const Icon(Icons.warning_amber_rounded,
              color: DashboardColors.neonOrange, size: 22),
          const SizedBox(width: 10),
          Text('Total Mismatch',
              style: DashboardTypography.poppins(
                  fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: Text(
          'Your computed total (₹${_calc.grandTotal.toStringAsFixed(2)}) differs from '
          'the printed total by ₹${diff.toStringAsFixed(2)}. '
          'Please review before saving.',
          style: const TextStyle(color: DashboardColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Review',
                style: TextStyle(color: DashboardColors.neonBlue)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: DashboardColors.neonOrange,
                foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Acknowledge & Save',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showConfirmDialog() {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0B1030),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(children: [
          const Icon(Icons.receipt_long_rounded,
              color: DashboardColors.neonGreen, size: 22),
          const SizedBox(width: 10),
          Text('Confirm Purchase',
              style: DashboardTypography.poppins(
                  fontSize: 16, fontWeight: FontWeight.w700)),
        ]),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _confirmRow('Supplier', _vendorName),
            _confirmRow('Invoice No.', _invoiceNumCtrl.text.trim()),
            _confirmRow('Items',
                '${_items.length} item(s), ${_calc.lines.fold(0, (s, l) => s + l.quantity)} unit(s)'),
            _confirmRow('Grand Total',
                '₹${NumberFormat('#,##0.00', 'en_IN').format(_calc.grandTotal)}'),
            _confirmRow('Paid Now',
                '₹${NumberFormat('#,##0.00', 'en_IN').format(_calc.paidAmount)}'),
            _confirmRow('Balance Due',
                '₹${NumberFormat('#,##0.00', 'en_IN').format(_calc.balanceDue)}'),
            _confirmRow('New Vendor Outstanding',
                '₹${NumberFormat('#,##0.00', 'en_IN').format(_vendorPrevBalance + _calc.balanceDue)}'),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DashboardColors.neonGreen.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Stock and vendor ledger will be updated atomically. This cannot be undone.',
                style:
                    TextStyle(color: DashboardColors.textMuted, fontSize: 12),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel',
                style: TextStyle(color: DashboardColors.textMuted)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
                backgroundColor: DashboardColors.neonGreen,
                foregroundColor: Colors.black),
            icon: const Icon(Icons.check_circle_rounded, size: 18),
            label: const Text('Confirm & Save',
                style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
  }

  Widget _confirmRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label,
                style: const TextStyle(
                    color: DashboardColors.textMuted, fontSize: 13)),
            Text(value,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      );

  // =========================================================================
  // BUILD
  // =========================================================================
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.of(context).size.width;
        final isWide = screenWidth >= 900;
        final isCompact = screenWidth < 600;
        final isVeryNarrow = screenWidth < 500;

        return Scaffold(
          backgroundColor: DashboardColors.bgDarkNavyStart,
          appBar: AppBar(
            backgroundColor: const Color(0xFF0B1030),
            foregroundColor: Colors.white,
            elevation: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isEditing ? 'Edit Purchase Bill' : 'Manual Purchase Entry',
                  style: DashboardTypography.poppins(
                      fontSize: 17, fontWeight: FontWeight.w700),
                ),
                if (_billNumber.isNotEmpty)
                  Text(_billNumber,
                      style: const TextStyle(
                          color: DashboardColors.textMuted, fontSize: 11)),
              ],
            ),
            actions: [
              // Auto-Extract from Bill (OCR) button
              if (_isParsingBill)
                Container(
                  margin:
                      const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: DashboardColors.neonGreen.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: DashboardColors.neonGreen),
                  ),
                  child: const Row(
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: DashboardColors.neonGreen,
                        ),
                      ),
                      SizedBox(width: 8),
                      Text('Parsing OCR...',
                          style: TextStyle(
                              color: DashboardColors.neonGreen,
                              fontSize: 12,
                              fontWeight: FontWeight.w700)),
                    ],
                  ),
                )
              else if (_attachment != null)
                Container(
                  margin:
                      const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: DashboardColors.neonBlue.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                        color: DashboardColors.neonBlue.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.attach_file_rounded,
                          color: DashboardColors.neonBlue, size: 14),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 80),
                        child: Text(
                          _attachment!.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () {
                          setState(() {
                            _attachment = null;
                            _attachmentBytes = null;
                            _parsedBillBanner = null;
                          });
                          TekFeedback.toast('Bill detached');
                        },
                        child: const Icon(Icons.close_rounded,
                            color: DashboardColors.textMuted, size: 14),
                      ),
                    ],
                  ),
                )
              else if (isCompact)
                IconButton(
                  tooltip: 'Auto-Extract Bill (OCR)',
                  icon: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: DashboardColors.neonGreen.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: DashboardColors.neonGreen),
                    ),
                    child: const Icon(Icons.document_scanner_rounded,
                        size: 18, color: DashboardColors.neonGreen),
                  ),
                  onPressed: _pickAndAutoParseBill,
                )
              else
                Container(
                  margin:
                      const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: DashboardColors.neonGreen,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      elevation: 2,
                    ),
                    icon: const Icon(Icons.document_scanner_rounded,
                        size: 16, color: Colors.black),
                    label: const Text('Auto-Extract Bill (OCR)',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.black)),
                    onPressed: _pickAndAutoParseBill,
                  ),
                ),

              // Reset / Discard form button
              IconButton(
                icon: const Icon(Icons.restart_alt_rounded,
                    size: 20, color: DashboardColors.textMuted),
                tooltip: 'Reset / Clear Form',
                onPressed: _discardDraftAndReset,
              ),

              // Source chip (shown on screens >= 500)
              if (!isVeryNarrow)
                Container(
                  margin: const EdgeInsets.only(right: 12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: DashboardColors.neonBlue.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: DashboardColors.neonBlue.withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.edit_note_rounded,
                          color: DashboardColors.neonBlue, size: 14),
                      SizedBox(width: 5),
                      Text('Manual Entry',
                          style: TextStyle(
                              color: DashboardColors.neonBlue,
                              fontSize: 11,
                              fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
            ],
          ),
          body: isWide ? _buildWideLayout() : _buildNarrowLayout(),
          bottomNavigationBar: isWide ? null : _buildStickyBottom(),
        );
      },
    );
  }

  // ---- Wide (tablet/desktop) layout: two-pane ----
  Widget _buildWideLayout() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left pane: entry form
        Expanded(
          flex: 7,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              children: [
                _buildExtractionBanner(),
                _buildValidationErrors(),
                _buildSupplierSection(),
                const SizedBox(height: 16),
                _buildInvoiceSection(),
                const SizedBox(height: 16),
                _buildItemsSection(),
                const SizedBox(height: 16),
                _buildChargesSection(),
              ],
            ),
          ),
        ),
        // Right pane: summary + payment + save
        Container(
          width: 360,
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height - kToolbarHeight - 50,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(0, 22, 22, 22),
            child: Column(
              children: [
                _buildTaxSummaryCard(),
                const SizedBox(height: 16),
                _buildPaymentSection(),
                const SizedBox(height: 16),
                _buildSaveButton(),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---- Narrow (phone) layout: single column with sticky bottom ----
  Widget _buildNarrowLayout() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
      child: Column(
        children: [
          _buildExtractionBanner(),
          _buildValidationErrors(),
          _buildSupplierSection(),
          const SizedBox(height: 14),
          _buildInvoiceSection(),
          const SizedBox(height: 14),
          _buildItemsSection(),
          const SizedBox(height: 14),
          _buildChargesSection(),
          const SizedBox(height: 14),
          _buildTaxSummaryCard(),
          const SizedBox(height: 14),
          _buildPaymentSection(),
        ],
      ),
    );
  }

  Widget _buildExtractionBanner() {
    if (_parsedBillBanner == null) return const SizedBox();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DashboardColors.neonGreen.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border:
            Border.all(color: DashboardColors.neonGreen.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle_outline_rounded,
              color: DashboardColors.neonGreen, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _parsedBillBanner!,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded,
                color: DashboardColors.textMuted, size: 16),
            onPressed: () => setState(() => _parsedBillBanner = null),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
          ),
        ],
      ),
    );
  }

  Widget _buildStickyBottom() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: const BoxDecoration(
        color: Color(0xFF0D1428),
        border: Border(top: BorderSide(color: DashboardColors.glassBorder)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${_items.length} item(s)',
                    style: const TextStyle(
                        color: DashboardColors.textMuted, fontSize: 11)),
                Text(
                    '₹${NumberFormat('#,##0.00', 'en_IN').format(_calc.grandTotal)}',
                    style: DashboardTypography.poppins(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: DashboardColors.neonGreen)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: _buildSaveButton()),
        ],
      ),
    );
  }

  // =========================================================================
  // SECTION BUILDERS
  // =========================================================================

  Widget _buildValidationErrors() {
    if (!_saveAttempted || _validationErrors.isEmpty) return const SizedBox();
    final hasImeiErrors = _validationErrors.any(
        (e) => e.contains('Requires') && e.contains('IMEI/Serial numbers'));

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DashboardColors.alertRed.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border:
            Border.all(color: DashboardColors.alertRed.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline_rounded,
                  color: DashboardColors.alertRed, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Please fix the following:',
                    style: TextStyle(
                        color: DashboardColors.alertRed,
                        fontWeight: FontWeight.w700)),
              ),
              if (hasImeiErrors) ...[
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _solveAutomaticImeiErrors,
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                  label: const Text(
                    'Solve Automatic (ഓട്ടോ-ഫിക്സ്)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: DashboardColors.neonGreen,
                    foregroundColor: Colors.black,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          ..._validationErrors.map((e) => Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('• ',
                        style: TextStyle(color: DashboardColors.alertRed)),
                    Expanded(
                        child: Text(e,
                            style: const TextStyle(
                                color: DashboardColors.alertRed,
                                fontSize: 13))),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  // ---- A. SUPPLIER ----
  Widget _buildSupplierSection() {
    return _sectionCard(
      icon: Icons.business_rounded,
      iconColor: DashboardColors.neonBlue,
      title: 'Supplier',
      child: _vendorKey == null ? _buildSupplierPrompt() : _buildSupplierCard(),
    );
  }

  Widget _buildSupplierPrompt() {
    final hasError = _saveAttempted && _vendorKey == null;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        side: BorderSide(
            color:
                hasError ? DashboardColors.alertRed : DashboardColors.neonBlue,
            width: hasError ? 1.5 : 1),
        foregroundColor: DashboardColors.neonBlue,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: const Icon(Icons.search_rounded, size: 18),
      label: const Text('Search or Add Supplier',
          style: TextStyle(fontWeight: FontWeight.w600)),
      onPressed: _selectVendor,
    );
  }

  Widget _buildSupplierCard() {
    return GestureDetector(
      onTap: _selectVendor,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: DashboardColors.neonBlue.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                gradient: DashboardColors.activePillGradient,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text(
                  _vendorName.isNotEmpty ? _vendorName[0].toUpperCase() : 'S',
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 18),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_vendorName,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 15)),
                  if (_vendorPhone.isNotEmpty)
                    Text(_vendorPhone,
                        style: const TextStyle(
                            color: DashboardColors.textMuted, fontSize: 12)),
                  if (_vendorGst.isNotEmpty)
                    Text('GSTIN: $_vendorGst',
                        style: const TextStyle(
                            color: DashboardColors.neonBlue, fontSize: 11)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text('Previous Balance',
                    style: TextStyle(
                        color: DashboardColors.textMuted, fontSize: 10)),
                if (_loadingBalance)
                  const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: DashboardColors.neonOrange))
                else
                  Text(
                    '₹${NumberFormat('#,##0.00', 'en_IN').format(_vendorPrevBalance)}',
                    style: TextStyle(
                        color: _vendorPrevBalance > 0
                            ? DashboardColors.neonOrange
                            : DashboardColors.neonGreen,
                        fontWeight: FontWeight.w800,
                        fontSize: 13),
                  ),
                TextButton(
                  style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 0),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  onPressed: _selectVendor,
                  child: const Text('Change',
                      style: TextStyle(
                          color: DashboardColors.textMuted, fontSize: 11)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---- B. INVOICE ----
  Widget _buildInvoiceSection() {
    return _sectionCard(
      icon: Icons.receipt_rounded,
      iconColor: DashboardColors.neonPurple,
      title: 'Invoice Details',
      child: Column(
        children: [
          // Invoice number + date row
          Row(children: [
            Expanded(
              child: _textField(
                _invoiceNumCtrl,
                'Invoice / Bill No. *',
                Icons.tag_rounded,
                onChanged: (_) {
                  _checkDuplicateInvoice();
                  _scheduleDraftSave();
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _pickInvoiceDate,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: DashboardColors.glassBorder),
                  ),
                  child: Row(children: [
                    const Icon(Icons.calendar_today_rounded,
                        color: DashboardColors.neonBlue, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Invoice Date',
                              style: TextStyle(
                                  color: DashboardColors.textMuted,
                                  fontSize: 10),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          Text(
                            DateFormat('dd MMM yyyy').format(_invoiceDate),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ]),

          // Duplicate warning
          if (_duplicateWarning != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DashboardColors.alertRed.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: DashboardColors.alertRed.withValues(alpha: 0.3)),
              ),
              child: Row(children: [
                const Icon(Icons.warning_rounded,
                    color: DashboardColors.alertRed, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Duplicate! Invoice "${_invoiceNumCtrl.text.trim()}" already exists '
                    'for $_vendorName (Bill: ${_duplicateWarning!.billNumber}). '
                    'Change the invoice number or open the existing purchase.',
                    style: const TextStyle(
                        color: DashboardColors.alertRed, fontSize: 12),
                  ),
                ),
              ]),
            ),
          ],

          const SizedBox(height: 12),
          _textField(
              _notesCtrl, 'Notes / Remarks (optional)', Icons.notes_rounded,
              maxLines: 2, onChanged: (_) => _scheduleDraftSave()),
        ],
      ),
    );
  }

  Future<void> _pickInvoiceDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _invoiceDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 7)),
      builder: (ctx, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: DashboardColors.neonBlue,
            surface: Color(0xFF101846),
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _invoiceDate = picked);
      _scheduleDraftSave();
    }
  }

  // ---- C. ITEMS ----
  Widget _buildGstToggle() {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => _toggleGst(!_isGstEnabled),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: _isGstEnabled
              ? DashboardColors.neonPurple.withValues(alpha: 0.15)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _isGstEnabled
                ? DashboardColors.neonPurple.withValues(alpha: 0.5)
                : DashboardColors.glassBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _isGstEnabled ? Icons.percent_rounded : Icons.money_off_rounded,
              size: 13,
              color: _isGstEnabled
                  ? DashboardColors.neonPurple
                  : DashboardColors.textMuted,
            ),
            const SizedBox(width: 5),
            Text(
              _isGstEnabled ? 'GST: ON' : 'GST: OFF (0%)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: _isGstEnabled ? Colors.white : DashboardColors.textMuted,
              ),
            ),
            const SizedBox(width: 4),
            SizedBox(
              height: 18,
              width: 30,
              child: Switch(
                value: _isGstEnabled,
                activeColor: DashboardColors.neonPurple,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: _toggleGst,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemsSection() {
    return _sectionCard(
      icon: Icons.inventory_2_rounded,
      iconColor: DashboardColors.neonGreen,
      title: 'Items (${_items.length})',
      trailing: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          _buildGstToggle(),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: DashboardColors.neonGreen,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 32),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('+ Custom / New Item',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
            onPressed: () => _showSingleStepItemDialog(),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // SMART INVENTORY COMBOBOX (Always accessible search bar)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SmartInventoryCombobox(
              controller: _productSearchCtrl,
              focusNode: _productSearchFocus,
              isGstEnabled: _isGstEnabled,
              onProductSelected: _onProductSelectedFromCombobox,
              onAddNewItem: _onAddNewItemFromCombobox,
              onBarcodeScannerPressed: () {
                _productSearchFocus.requestFocus();
              },
            ),
          ),

          if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(
                children: [
                  const Icon(Icons.shopping_bag_outlined,
                      color: DashboardColors.textMuted, size: 42),
                  const SizedBox(height: 8),
                  const Text(
                      'Search inventory above to add items or add a new product',
                      style: TextStyle(
                          color: DashboardColors.textMuted, fontSize: 13)),
                ],
              ),
            )
          else
            // Items list
            ...List.generate(_items.length, (i) => _buildItemRow(i)),
        ],
      ),
    );
  }

  Widget _buildItemRow(int i) {
    final row = _items[i];
    final statusColor = row.matchStatus != null
        ? ProductMatchStatus.getColor(row.matchStatus!)
        : DashboardColors.textMuted;

    return Dismissible(
      key: Key(row.rowId),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: DashboardColors.alertRed.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete_outline_rounded,
            color: DashboardColors.alertRed, size: 24),
      ),
      onDismissed: (_) => _removeItem(i),
      child: GestureDetector(
        onTap: () => _showSingleStepItemDialog(editIndex: i),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: statusColor.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: DashboardColors.neonBlue.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color:
                              DashboardColors.neonBlue.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      '#${i + 1}',
                      style: const TextStyle(
                        color: DashboardColors.neonBlue,
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      row.name.isNotEmpty ? row.name : 'Unnamed Item',
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 14),
                    ),
                  ),
                  // Match status badge
                  if (row.isMatchLoading)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: DashboardColors.neonBlue),
                    )
                  else if (row.matchStatus != null)
                    _matchBadge(row.matchStatus!, row),

                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.edit_rounded,
                        color: DashboardColors.textMuted, size: 16),
                    tooltip: 'Edit item',
                    onPressed: () => _showSingleStepItemDialog(editIndex: i),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 10),
                  IconButton(
                    icon: const Icon(Icons.delete_outline_rounded,
                        color: DashboardColors.alertRed, size: 18),
                    tooltip: 'Remove from draft',
                    onPressed: () => _confirmDeleteItem(i),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(children: [
                _itemChip('Qty: ${row.quantity}', DashboardColors.neonBlue),
                const SizedBox(width: 6),
                _itemChip('₹${row.purchaseRate.toStringAsFixed(0)}',
                    DashboardColors.textMuted),
                const SizedBox(width: 6),
                _itemChip('GST: ${row.taxPercent.toStringAsFixed(0)}%',
                    DashboardColors.neonPurple),
                if (row.warrantyDuration.isNotEmpty &&
                    row.warrantyDuration !=
                        ItemWarrantyDuration.noWarranty) ...[
                  const SizedBox(width: 6),
                  _itemChip(row.warrantyDuration, DashboardColors.neonGreen),
                ],
                const Spacer(),
                Text(
                  '₹${NumberFormat('#,##0.00', 'en_IN').format((row.quantity * row.purchaseRate * (1 + row.taxPercent / 100)) - row.discount)}',
                  style: const TextStyle(
                      color: DashboardColors.neonGreen,
                      fontWeight: FontWeight.w800,
                      fontSize: 14),
                ),
              ]),

              // IMEI / Serial Number Action Button
              if (row.imeiRequired) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    InkWell(
                      onTap: () => _showImeiSerialEntryDialog(i),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: row.serialNumbers.length == row.quantity
                              ? DashboardColors.neonGreen.withValues(alpha: 0.12)
                              : DashboardColors.neonOrange.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: row.serialNumbers.length == row.quantity
                                ? DashboardColors.neonGreen.withValues(alpha: 0.4)
                                : DashboardColors.neonOrange.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.qr_code_2_rounded,
                              size: 14,
                              color: row.serialNumbers.length == row.quantity
                                  ? DashboardColors.neonGreen
                                  : DashboardColors.neonOrange,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              row.serialNumbers.isEmpty
                                  ? '[ ENTER IMEI / SERIAL ]'
                                  : 'IMEI: ${row.serialNumbers.length} / ${row.quantity} entered',
                              style: TextStyle(
                                color: row.serialNumbers.length == row.quantity
                                    ? DashboardColors.neonGreen
                                    : DashboardColors.neonOrange,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.edit_rounded,
                              size: 12,
                              color: row.serialNumbers.length == row.quantity
                                  ? DashboardColors.neonGreen
                                  : DashboardColors.neonOrange,
                            ),
                          ],
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        setState(() {
                          row.imeiRequired = false;
                          row.serialNumbers.clear();
                          _validationErrors.removeWhere(
                            (e) =>
                                e.contains('Row ${i + 1}') &&
                                e.contains('IMEI/Serial'),
                          );
                        });
                        _scheduleDraftSave();
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.close_rounded,
                                size: 13, color: DashboardColors.textMuted),
                            SizedBox(width: 4),
                            Text(
                              "Don't Track IMEI (IMEI ഒഴിവാക്കുക)",
                              style: TextStyle(
                                color: DashboardColors.textLight,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              // Duplicate / review warning
              if (row.matchNotes != null &&
                  row.matchStatus == ProductMatchStatus.reviewRequired) ...[
                const SizedBox(height: 6),
                Row(children: [
                  const Icon(Icons.warning_amber_rounded,
                      color: DashboardColors.alertRed, size: 14),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(row.matchNotes!,
                        style: const TextStyle(
                            color: DashboardColors.alertRed, fontSize: 11)),
                  ),
                ]),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _matchBadge(String status, _EditableItem row) {
    final color = ProductMatchStatus.getColor(status);
    final icon = status == ProductMatchStatus.matched
        ? Icons.check_circle_rounded
        : status == ProductMatchStatus.quickRegister
            ? Icons.add_circle_outline_rounded
            : Icons.warning_rounded;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 12),
        const SizedBox(width: 4),
        Text(
          status == ProductMatchStatus.matched
              ? (row.matchedProductName ?? 'Matched')
              : status == ProductMatchStatus.quickRegister
                  ? 'New'
                  : 'Review',
          style: TextStyle(
              color: color, fontSize: 10, fontWeight: FontWeight.w700),
        ),
      ]),
    );
  }

  Widget _itemChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }

  Widget _dialogField(
      TextEditingController ctrl, String label, TextInputType keyboardType) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      style: const TextStyle(color: Colors.white, fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        labelStyle:
            const TextStyle(color: DashboardColors.textMuted, fontSize: 12),
        isDense: true,
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.04),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: DashboardColors.glassBorder),
        ),
      ),
    );
  }

  // ---- D. CHARGES ----
  Widget _buildChargesSection() {
    return _sectionCard(
      icon: Icons.local_shipping_rounded,
      iconColor: DashboardColors.neonOrange,
      title: 'Additional Charges',
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: _textField(
                  _chargesCtrl,
                  'Other Charges (₹)',
                  Icons.attach_money_rounded,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) {
                    _recalcState();
                    _scheduleDraftSave();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<double>(
                  value: _chargesGstRate,
                  dropdownColor: const Color(0xFF0B1030),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'GST Rate',
                    labelStyle: const TextStyle(
                        color: DashboardColors.textMuted, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.04),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 12),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                            color: DashboardColors.glassBorder)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                            color: DashboardColors.glassBorder)),
                  ),
                  items: [0.0, 5.0, 12.0, 18.0, 28.0]
                      .map((r) => DropdownMenuItem(
                          value: r,
                          child: Text(r == 0
                              ? 'None (0%)'
                              : '${r.toStringAsFixed(0)}%')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _chargesGstRate = v);
                      _recalcState();
                      _scheduleDraftSave();
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: DashboardColors.glassBorder),
            ),
            child: Row(
              children: [
                const Icon(Icons.auto_fix_high_rounded,
                    color: DashboardColors.neonGreen, size: 18),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Round-off to nearest Rupee',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13)),
                      Text('Automatically adjusts fraction paise to ₹0.00',
                          style: TextStyle(
                              color: DashboardColors.textMuted, fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Switch(
                  value: _applyRoundOff,
                  activeColor: DashboardColors.neonGreen,
                  onChanged: (v) {
                    setState(() => _applyRoundOff = v);
                    _recalcState();
                    _scheduleDraftSave();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- E. TAX SUMMARY ----
  Widget _buildTaxSummaryCard() {
    final fmt = NumberFormat('#,##0.00', 'en_IN');
    return _sectionCard(
      icon: Icons.calculate_rounded,
      iconColor: DashboardColors.neonPurple,
      title: 'Bill Summary',
      child: Column(
        children: [
          _summaryRow('Subtotal (Gross)', fmt.format(_calc.subtotal),
              color: Colors.white),
          _summaryRow('Total Discount', '- ₹${fmt.format(_calc.totalDiscount)}',
              color: DashboardColors.neonOrange),
          _summaryRow('Taxable Value', '₹${fmt.format(_calc.taxableValue)}',
              color: Colors.white),
          const Divider(color: DashboardColors.glassBorder, height: 16),
          // GST slabs
          if (_calc.gstSlabs.isNotEmpty) ...[
            for (final slab in _calc.gstSlabs) ...[
              _summaryRow(
                'GST ${slab.rate.toStringAsFixed(0)}% on ₹${fmt.format(slab.taxable)}',
                '₹${fmt.format(slab.totalGst)}',
                color: DashboardColors.neonPurple,
                small: true,
              ),
              if (!_engine.isInterState) ...[
                _summaryRow('  CGST ${(slab.rate / 2).toStringAsFixed(1)}%',
                    '₹${fmt.format(slab.cgst)}',
                    color: DashboardColors.textMuted, small: true),
                _summaryRow('  SGST ${(slab.rate / 2).toStringAsFixed(1)}%',
                    '₹${fmt.format(slab.sgst)}',
                    color: DashboardColors.textMuted, small: true),
              ] else
                _summaryRow('  IGST ${slab.rate.toStringAsFixed(0)}%',
                    '₹${fmt.format(slab.igst)}',
                    color: DashboardColors.textMuted, small: true),
            ],
            const Divider(color: DashboardColors.glassBorder, height: 16),
          ],
          if (_calc.chargesTotal > 0)
            _summaryRow('Other Charges', '₹${fmt.format(_calc.chargesTotal)}',
                color: DashboardColors.neonOrange),
          if (_calc.roundOffPaise != 0)
            _summaryRow('Round Off',
                '${_calc.roundOff >= 0 ? '+' : ''}₹${fmt.format(_calc.roundOff.abs())}',
                color: DashboardColors.textMuted),
          const Divider(color: DashboardColors.glassBorder, height: 16),
          _summaryRow('Grand Total', '₹${fmt.format(_calc.grandTotal)}',
              color: DashboardColors.neonGreen, bold: true, large: true),

          // Mismatch warning
          if (_calc.hasMismatch) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DashboardColors.neonOrange.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: DashboardColors.neonOrange.withValues(alpha: 0.3)),
              ),
              child: Row(children: [
                const Icon(Icons.warning_amber_rounded,
                    color: DashboardColors.neonOrange, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Computed total differs from printed bill by '
                    '₹${((_calc.mismatchPaise ?? 0).abs() / 100).toStringAsFixed(2)}',
                    style: const TextStyle(
                        color: DashboardColors.neonOrange, fontSize: 12),
                  ),
                ),
              ]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _summaryRow(
    String label,
    String value, {
    Color color = Colors.white,
    bool bold = false,
    bool small = false,
    bool large = false,
  }) {
    final fontSize = large ? 16.0 : (small ? 11.5 : 13.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Expanded(
          child: Text(label,
              style: TextStyle(
                  color: small
                      ? DashboardColors.textMuted
                      : DashboardColors.textLight,
                  fontSize: fontSize - (small ? 0 : 0))),
        ),
        Text(value,
            style: TextStyle(
                color: color,
                fontSize: fontSize,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
      ]),
    );
  }

  // ---- F. PAYMENT ----
  Widget _buildPaymentSection() {
    final fmt = NumberFormat('#,##0.00', 'en_IN');
    return _sectionCard(
      icon: Icons.payments_rounded,
      iconColor: DashboardColors.neonGreen,
      title: 'Payment',
      child: Column(
        children: [
          // Invoice balance lines
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: DashboardColors.glassBorder),
            ),
            child: Column(children: [
              _summaryRow('Invoice Total', '₹${fmt.format(_calc.grandTotal)}'),
              _summaryRow('Paid Now', '- ₹${fmt.format(_calc.paidAmount)}',
                  color: DashboardColors.neonGreen),
              const Divider(color: DashboardColors.glassBorder, height: 12),
              _summaryRow(
                  'Invoice Balance Due', '₹${fmt.format(_calc.balanceDue)}',
                  color: _calc.balanceDue > 0
                      ? DashboardColors.alertRed
                      : DashboardColors.neonGreen,
                  bold: true),
              const SizedBox(height: 8),
              _summaryRow('Previous Vendor Balance',
                  '₹${fmt.format(_vendorPrevBalance)}',
                  color: DashboardColors.textMuted, small: true),
              _summaryRow('New Vendor Outstanding',
                  '₹${fmt.format(_vendorPrevBalance + _calc.balanceDue)}',
                  color: (_vendorPrevBalance + _calc.balanceDue) > 0
                      ? DashboardColors.neonOrange
                      : DashboardColors.neonGreen,
                  bold: true),
            ]),
          ),
          const SizedBox(height: 14),

          // Paid amount field
          _textField(
            _paidCtrl,
            'Amount Paid Now (₹)',
            Icons.currency_rupee_rounded,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) {
              _recalcState();
              _scheduleDraftSave();
            },
          ),
          const SizedBox(height: 12),

          // Payment method
          DropdownButtonFormField<String>(
            value: _paymentMethod,
            dropdownColor: const Color(0xFF0B1030),
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              labelText: 'Payment Method',
              labelStyle: const TextStyle(
                  color: DashboardColors.textMuted, fontSize: 12),
              prefixIcon: const Icon(Icons.payment_rounded,
                  color: DashboardColors.neonBlue, size: 18),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.04),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      const BorderSide(color: DashboardColors.glassBorder)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide:
                      const BorderSide(color: DashboardColors.glassBorder)),
            ),
            items: ['Cash', 'UPI', 'Bank Transfer', 'Card', 'Cheque', 'Other']
                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                .toList(),
            onChanged: (v) {
              if (v != null) {
                setState(() => _paymentMethod = v);
                _scheduleDraftSave();
              }
            },
          ),
          const SizedBox(height: 12),

          _textField(
            _paymentRefCtrl,
            'Transaction Ref / UPI ID (optional)',
            Icons.tag_rounded,
            onChanged: (_) => _scheduleDraftSave(),
          ),
          const SizedBox(height: 12),

          _textField(
            _printedTotalCtrl,
            'Printed Bill Total (optional, for mismatch check)',
            Icons.receipt_outlined,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => _recalcState(),
          ),
        ],
      ),
    );
  }

  // ---- G. SAVE BUTTON ----
  Widget _buildSaveButton() {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: DashboardColors.neonGreen,
          foregroundColor: Colors.black,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          disabledBackgroundColor:
              DashboardColors.neonGreen.withValues(alpha: 0.4),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 4,
        ),
        icon: _isSaving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.black))
            : const Icon(Icons.check_circle_rounded, size: 20),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _isSaving
                ? 'Saving...'
                : (_isEditing ? 'Save Changes' : 'Review & Save'),
            style: DashboardTypography.poppins(
                fontSize: 14, fontWeight: FontWeight.w800),
          ),
        ),
        onPressed: (_isSaving || _items.isEmpty) ? null : _save,
      ),
    );
  }

  // =========================================================================
  // SHARED CARD WRAPPER
  // =========================================================================
  Widget _sectionCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: DashboardColors.glassCard(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Section header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 0),
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final isNarrow = constraints.maxWidth < 460;
                if (isNarrow && trailing != null) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Icon(icon, color: iconColor, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(title,
                              style: DashboardTypography.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white)),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      trailing,
                    ],
                  );
                }
                return Row(children: [
                  Icon(icon, color: iconColor, size: 18),
                  const SizedBox(width: 10),
                  Text(title,
                      style: DashboardTypography.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                  const Spacer(),
                  if (trailing != null) Flexible(child: trailing),
                ]);
              },
            ),
          ),
          const SizedBox(height: 10),
          const Divider(
              height: 1,
              color: DashboardColors.glassBorder,
              indent: 16,
              endIndent: 16),
          Padding(
            padding: const EdgeInsets.all(16),
            child: child,
          ),
        ],
      ),
    );
  }

  Widget _textField(
    TextEditingController ctrl,
    String label,
    IconData icon, {
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
    void Function(String)? onChanged,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      maxLines: maxLines,
      style: const TextStyle(color: Colors.white, fontSize: 13),
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        labelStyle:
            const TextStyle(color: DashboardColors.textMuted, fontSize: 12),
        prefixIcon: Icon(icon, color: DashboardColors.neonBlue, size: 18),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.04),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: DashboardColors.glassBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: DashboardColors.glassBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide:
              const BorderSide(color: DashboardColors.neonBlue, width: 1.5),
        ),
      ),
    );
  }
}
