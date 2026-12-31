import 'package:tekfix_erp_pos/theme/tek_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../main.dart' show Db;
import '../purchases/purchase_models.dart';
import '../ui/dashboard/dashboard_tokens.dart';
import '../ui/tek_feedback.dart';
import '../utils/tek_helpers.dart';
import 'barcode_label_service.dart';

/// Modal dialog to configure, preview, and print barcode labels on TVS LP 46 Lite / LP 44 Lite.
/// Standardized for 50 mm × 25 mm stickers with 3 mm die-cut gap at 203 DPI (TSPL RAW).
class BarcodePrintDialog extends StatefulWidget {
  final List<BarcodeLabelItem> initialItems;
  final String title;

  const BarcodePrintDialog({
    super.key,
    required this.initialItems,
    this.title = 'Print Barcode Labels (TVS LP 46 Lite)',
  });

  /// Factory helper to build dialog items directly from a PurchaseBill.
  static Future<void> showForPurchaseBill(
    BuildContext context,
    PurchaseBill bill,
  ) async {
    final service = BarcodeLabelService.instance;
    final labelItems = <BarcodeLabelItem>[];
    final existingBarcodes = service.getAllExistingBarcodes();

    for (final it in bill.items) {
      // The item's own barcode always wins; the bill line SKU is only a
      // suggestion for an item that has none yet.
      double? sellingPrice;
      double? mrp;
      if (it.itemKey != null && Db.items.containsKey(it.itemKey)) {
        final rec = tekM(Db.items.get(it.itemKey));
        sellingPrice = (rec['sellingPrice'] as num?)?.toDouble() ??
            (rec['price'] as num?)?.toDouble();
        mrp = (rec['mrp'] as num?)?.toDouble();
      }
      sellingPrice ??= (it.sellingPrice > 0 ? it.sellingPrice : null);
      mrp ??= (it.mrp > 0 ? it.mrp : null);
      final barcode = await service.ensureItemHasBarcode(
        it.itemKey,
        defaultBarcode: it.sku.isNotEmpty ? it.sku : null,
        sellingPrice: sellingPrice,
        mrp: mrp,
        existingBarcodes: existingBarcodes,
      );

      labelItems.add(
        BarcodeLabelItem(
          itemKey: it.itemKey,
          itemId: it.itemId,
          name: it.name,
          model: it.model,
          brand: it.brand,
          barcode: barcode,
          sellingPrice: sellingPrice,
          mrp: mrp,
          quantity: it.quantity > 0 ? it.quantity : 1,
        ),
      );
    }

    if (context.mounted) {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => BarcodePrintDialog(
          initialItems: labelItems,
          title: 'Print Barcode Labels — Bill #${bill.billNumber}',
        ),
      );
    }
  }

  /// Factory helper for a single product from inventory.
  static Future<void> showForSingleProduct(
    BuildContext context, {
    required dynamic itemKey,
    required String name,
    String model = '',
    String brand = '',
    String? existingBarcode,
    double? sellingPrice,
    double? mrp,
    int initialQuantity = 1,
  }) async {
    final service = BarcodeLabelService.instance;

    // Look up from DB if not supplied
    double? effectiveSellingPrice = sellingPrice;
    double? effectiveMrp = mrp;
    if (itemKey != null && Db.items.containsKey(itemKey)) {
      final rec = tekM(Db.items.get(itemKey));
      effectiveSellingPrice ??= (rec['sellingPrice'] as num?)?.toDouble() ??
          (rec['price'] as num?)?.toDouble();
      effectiveMrp ??= (rec['mrp'] as num?)?.toDouble();
    }

    // A saved item prints its own barcode; [existingBarcode] is only used
    // when it has none yet (or the item is not saved).
    final barcode = await service.ensureItemHasBarcode(
      itemKey,
      defaultBarcode: existingBarcode,
      sellingPrice: effectiveSellingPrice,
      mrp: effectiveMrp,
    );

    final item = BarcodeLabelItem(
      itemKey: itemKey,
      name: name,
      model: model,
      brand: brand,
      barcode: barcode,
      sellingPrice: effectiveSellingPrice,
      mrp: effectiveMrp,
      quantity: initialQuantity > 0 ? initialQuantity : 1,
    );

    if (context.mounted) {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => BarcodePrintDialog(
          initialItems: [item],
          title: 'Print Barcode Labels — $name',
        ),
      );
    }
  }

  /// Factory helper for multiple products from inventory (batch print).
  static Future<void> showForMultipleProducts(
    BuildContext context,
    List<Map<String, dynamic>> items, {
    String title = 'Batch Print Barcode Labels',
  }) async {
    final service = BarcodeLabelService.instance;
    final labelItems = <BarcodeLabelItem>[];

    for (final it in items) {
      final itemKey = it['itemKey'] ?? it['key'];
      final name = '${it['name'] ?? ''}';
      final model = '${it['model'] ?? ''}';
      final brand = '${it['brand'] ?? ''}';
      double? sellingPrice = (it['sellingPrice'] as num?)?.toDouble() ??
          (it['price'] as num?)?.toDouble();
      double? mrp = (it['mrp'] as num?)?.toDouble();
      int quantity = (it['stock'] as num?)?.toInt() ?? 1;
      if (quantity <= 0) quantity = 1;

      final barcode = await service.ensureItemHasBarcode(
        itemKey,
        defaultBarcode: BarcodeLabelService.itemBarcodeOf(it),
        sellingPrice: sellingPrice,
        mrp: mrp,
      );

      labelItems.add(
        BarcodeLabelItem(
          itemKey: itemKey,
          name: name,
          model: model,
          brand: brand,
          barcode: barcode,
          sellingPrice: sellingPrice,
          mrp: mrp,
          quantity: quantity,
        ),
      );
    }

    if (context.mounted && labelItems.isNotEmpty) {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => BarcodePrintDialog(
          initialItems: labelItems,
          title: title,
        ),
      );
    }
  }

  @override
  State<BarcodePrintDialog> createState() => _BarcodePrintDialogState();
}

class _BarcodePrintDialogState extends State<BarcodePrintDialog> {
  final BarcodeLabelService _service = BarcodeLabelService.instance;
  late List<BarcodeLabelItem> _items;
  bool _showPrice = true;
  bool _isPrinting = false;
  bool _isCalibrating = false;
  int _selectedPreviewIndex = 0;
  late TextEditingController _customWidthController;
  late TextEditingController _customHeightController;

  @override
  void initState() {
    super.initState();
    _items = widget.initialItems.map((e) => e.copyWith()).toList();
    _customWidthController = TextEditingController(
      text: _service.config.widthMm.toStringAsFixed(0),
    );
    _customHeightController = TextEditingController(
      text: _service.config.heightMm.toStringAsFixed(0),
    );
    _service.addListener(_onServiceChanged);
    _service.initialize();
  }

  @override
  void dispose() {
    _customWidthController.dispose();
    _customHeightController.dispose();
    _service.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) setState(() {});
  }

  int get _totalLabelsCount =>
      _items.fold<int>(0, (sum, it) => sum + it.quantity);

  Future<void> _handlePrint() async {
    final validItems = _items.where((it) => it.quantity > 0).toList();
    if (validItems.isEmpty) {
      TekFeedback.showError(context, 'No labels to print (Quantities are 0)');
      return;
    }

    setState(() => _isPrinting = true);
    try {
      // 1. An item without a barcode keeps the one printed on its label.
      for (final it in validItems) {
        await _service.saveItemBarcode(it.itemKey, it.barcode.trim());
      }

      // 2. Dispatch direct TSPL print job to TVS LP 46 Lite
      final result = await _service.printLabels(
        items: validItems,
        showPrice: _showPrice,
      );

      if (mounted) {
        if (result.success) {
          TekFeedback.showSuccess(context, 
            result.message.isNotEmpty
                ? result.message
                : 'Sent $_totalLabelsCount labels to TVS LP 46 Lite.',
          );
          Navigator.of(context).pop();
        } else {
          TekFeedback.showError(context, result.message);
        }
      }
    } catch (e) {
      if (mounted) TekFeedback.showError(context, 'Print Error: $e');
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  Future<void> _handleCalibrate() async {
    setState(() => _isCalibrating = true);
    try {
      final res = await _service.calibratePrinter();
      if (mounted) {
        if (res.success) {
          TekFeedback.showSuccess(context, 
              'TVS LP 46 Lite Gap Sensor calibrated (GAPDETECT).');
        } else {
          TekFeedback.showError(context, res.message);
        }
      }
    } catch (e) {
      if (mounted) TekFeedback.showError(context, 'Calibration error: $e');
    } finally {
      if (mounted) setState(() => _isCalibrating = false);
    }
  }

  Future<void> _handleTestPrint() async {
    final preview = _items.isNotEmpty
        ? _items[_selectedPreviewIndex.clamp(0, _items.length - 1)]
        : null;
    if (preview == null) return;

    setState(() => _isPrinting = true);
    try {
      final testItem = preview.copyWith(quantity: 1);
      final res = await _service.printLabels(
        items: [testItem],
        showPrice: _showPrice,
      );
      if (mounted) {
        if (res.success) {
          TekFeedback.showSuccess(context, 
              'Test label printed on ${_service.config.profile.shortName} sticker.');
        } else {
          TekFeedback.showError(context, res.message);
        }
      }
    } catch (e) {
      if (mounted) TekFeedback.showError(context, 'Test print failed: $e');
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  Future<void> _handleBorderTest() async {
    setState(() => _isPrinting = true);
    try {
      final res = await _service.printBorderTest();
      if (mounted) {
        if (res.success) {
          TekFeedback.showSuccess(context, 
              'Border Test sent to printer. Verify even border on all 4 sides.');
        } else {
          TekFeedback.showError(context, res.message);
        }
      }
    } catch (e) {
      if (mounted) TekFeedback.showError(context, 'Border test failed: $e');
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  void _showTsplCodeDialog() {
    final validItems = _items.where((it) => it.quantity > 0).toList();
    final tspl = _service.generateTsplCommands(
      items: validItems,
      showPrice: _showPrice,
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFF3EEE8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: const BorderSide(color: DashboardColors.borderHover),
        ),
        title: const Row(
          children: [
            Icon(Icons.code_rounded, color: DashboardColors.accent),
            SizedBox(width: 8),
            Text(
              'TVS LP 46 Lite Native TSPL Commands',
              style: TextStyle(color: TekColors.textPrimary, fontSize: 16),
            ),
          ],
        ),
        content: Container(
          width: 540,
          height: 340,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: TekColors.border),
          ),
          child: SelectableText(
            tspl,
            style: const TextStyle(
              color: DashboardColors.positive,
              fontFamily: 'Courier',
              fontSize: 12,
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy to Clipboard'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: tspl));
              TekFeedback.toast('TSPL commands copied');
            },
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: DashboardColors.primaryBlue,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previewItem = _items.isNotEmpty
        ? _items[_selectedPreviewIndex.clamp(0, _items.length - 1)]
        : null;

    final isPrinterConnected = _service.isConnected;
    final activePrinterName = _service.config.printerName;

    return Dialog(
      backgroundColor: const Color(0xFFFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: const BorderSide(color: DashboardColors.borderHover),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Container(
        width: 900,
        constraints: const BoxConstraints(maxHeight: 720),
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: DashboardColors.accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Icon(Icons.print_rounded,
                      color: DashboardColors.accent, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: DashboardTypography.poppins(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: TekColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          _buildBadge(
                            'TVS LP 46 Lite / LP 44 Lite',
                            DashboardColors.positive,
                            Icons.check_circle_outline_rounded,
                          ),
                          _buildBadge(
                            '${_service.config.profile.name} (3 mm Gap)',
                            DashboardColors.accent,
                            Icons.aspect_ratio_rounded,
                          ),
                          _buildBadge(
                            '203 DPI • TSPL RAW',
                            DashboardColors.accentSoft,
                            Icons.speed_rounded,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: TekColors.textSecondary),
                  tooltip: 'Close',
                ),
              ],
            ),

            const SizedBox(height: 14),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: isPrinterConnected
                      ? DashboardColors.positive.withValues(alpha: 0.3)
                      : DashboardColors.caution.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isPrinterConnected
                          ? DashboardColors.positive
                          : DashboardColors.caution,
                    ),
                  ),
                  const SizedBox(width: 10),

                  Text(
                    isPrinterConnected
                        ? 'Printer Connected:'
                        : 'Target Printer:',
                    style: TextStyle(
                      color: isPrinterConnected
                          ? DashboardColors.positive
                          : DashboardColors.textMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),

                  Expanded(
                    child: _service.availablePrinters.isEmpty
                        ? Text(
                            activePrinterName.isNotEmpty
                                ? activePrinterName
                                : 'No printers detected. Click refresh to scan.',
                            style: const TextStyle(
                                color: TekColors.textSecondary, fontSize: 12),
                          )
                        : DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: _service.availablePrinters
                                      .any((p) => p.name == activePrinterName)
                                  ? activePrinterName
                                  : (_service.availablePrinters.isNotEmpty
                                      ? _service.availablePrinters.first.name
                                      : null),
                              isDense: true,
                              dropdownColor: const Color(0xFFF3EEE8),
                              style: const TextStyle(
                                color: TekColors.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              items: _service.availablePrinters.map((p) {
                                final isTvs = p.isTargetTvs;
                                return DropdownMenuItem<String>(
                                  value: p.name,
                                  child: Row(
                                    children: [
                                      Text(
                                        p.name,
                                        style: TextStyle(
                                          color: isTvs
                                              ? DashboardColors.positive
                                              : TekColors.textPrimary,
                                          fontWeight: isTvs
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                        ),
                                      ),
                                      if (isTvs) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: DashboardColors.positive
                                                .withValues(alpha: 0.15),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: const Text(
                                            'TVS Recommended',
                                            style: TextStyle(
                                              color: DashboardColors.positive,
                                              fontSize: 10,
                                            ),
                                          ),
                                        ),
                                      ],
                                      if (p.port.isNotEmpty) ...[
                                        const SizedBox(width: 6),
                                        Text(
                                          '(${p.port})',
                                          style: const TextStyle(
                                            color: DashboardColors.textMuted,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  _service.selectPrinter(val);
                                }
                              },
                            ),
                          ),
                  ),

                  IconButton(
                    icon: const Icon(Icons.sync_rounded,
                        size: 18, color: DashboardColors.accent),
                    tooltip: 'Rescan Printers',
                    onPressed: () => _service.refreshPrinters(),
                  ),

                  const SizedBox(width: 6),

                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: DashboardColors.accentSoft,
                      side: const BorderSide(color: DashboardColors.accentSoft),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                    ),
                    icon: _isCalibrating
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: DashboardColors.accentSoft,
                            ),
                          )
                        : const Icon(Icons.tune_rounded, size: 14),
                    label: const Text('Calibrate Gap',
                        style: TextStyle(fontSize: 12)),
                    onPressed:
                        _isCalibrating || _isPrinting ? null : _handleCalibrate,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // 3. MAIN BODY (Items list on left, sticker preview & settings on right)
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Items to Print (${_items.length})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: DashboardTypography.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: TekColors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 3),
                              decoration: BoxDecoration(
                                color: DashboardColors.positive
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                    color: DashboardColors.positive
                                        .withValues(alpha: 0.3)),
                              ),
                              child: Text(
                                'Total Stickers: $_totalLabelsCount',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: DashboardColors.positive,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.03),
                              borderRadius: BorderRadius.circular(4),
                              border:
                                  Border.all(color: const Color(0x14000000)),
                            ),
                            child: ListView.separated(
                              padding: const EdgeInsets.all(8),
                              itemCount: _items.length,
                              separatorBuilder: (_, __) => const Divider(
                                  color: Color(0x0D000000), height: 12),
                              itemBuilder: (ctx, idx) {
                                final it = _items[idx];
                                final isSelected = _selectedPreviewIndex == idx;

                                return InkWell(
                                  onTap: () => setState(
                                      () => _selectedPreviewIndex = idx),
                                  borderRadius: BorderRadius.circular(4),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? DashboardColors.accent
                                              .withValues(alpha: 0.12)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: isSelected
                                            ? DashboardColors.accent
                                                .withValues(alpha: 0.4)
                                            : Colors.transparent,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          isSelected
                                              ? Icons
                                                  .radio_button_checked_rounded
                                              : Icons.radio_button_off_rounded,
                                          size: 16,
                                          color: isSelected
                                              ? DashboardColors.accent
                                              : DashboardColors.textMuted,
                                        ),
                                        const SizedBox(width: 8),

                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                it.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: TekColors.textPrimary,
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 13,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Row(
                                                children: [
                                                  if (it.model.isNotEmpty) ...[
                                                    Text(
                                                      'Model: ${it.model}',
                                                      style: const TextStyle(
                                                        color: DashboardColors
                                                            .textMuted,
                                                        fontSize: 11,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                  ],
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 6,
                                                        vertical: 1.5),
                                                    decoration: BoxDecoration(
                                                      color: Colors.white
                                                          .withValues(
                                                              alpha: 0.08),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                    ),
                                                    child: Text(
                                                      it.barcode,
                                                      style: const TextStyle(
                                                        color: DashboardColors
                                                            .accentSoft,
                                                        fontSize: 10.5,
                                                        fontFamily: 'Courier',
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),

                                        if (it.sellingPrice != null &&
                                            it.sellingPrice! > 0) ...[
                                          Text(
                                            '₹${it.sellingPrice!.toStringAsFixed(0)}',
                                            style: const TextStyle(
                                              color: DashboardColors.textLight,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                        ],

                                        Container(
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(alpha: 0.05),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            border: Border.all(
                                                color: const Color(0x1F000000)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              IconButton(
                                                padding: EdgeInsets.zero,
                                                constraints:
                                                    const BoxConstraints(
                                                        minWidth: 26,
                                                        minHeight: 26),
                                                icon: const Icon(
                                                    Icons.remove_rounded,
                                                    size: 15,
                                                    color: TekColors.textSecondary),
                                                onPressed: () {
                                                  if (it.quantity > 0) {
                                                    setState(
                                                        () => it.quantity--);
                                                  }
                                                },
                                              ),
                                              Container(
                                                width: 30,
                                                alignment: Alignment.center,
                                                child: Text(
                                                  '${it.quantity}',
                                                  style: const TextStyle(
                                                    color: TekColors.textPrimary,
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12,
                                                  ),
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
                                                    size: 15,
                                                    color: DashboardColors
                                                        .positive),
                                                onPressed: () {
                                                  setState(() => it.quantity++);
                                                },
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 18),

                  // Right Column: Physical Sticker Preview & Settings (1-up only)
                  Expanded(
                    flex: 2,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Flexible(
                                child: Text(
                                  'Preview (1-up Roll)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: TekColors.textPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      color: DashboardColors.accent
                                          .withValues(alpha: 0.5)),
                                ),
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<LabelPreset>(
                                    value: _service.config.preset,
                                    isDense: true,
                                    dropdownColor: const Color(0xFFF3EEE8),
                                    style: const TextStyle(
                                      color: DashboardColors.accent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    icon: const Icon(Icons.arrow_drop_down,
                                        color: DashboardColors.accent,
                                        size: 16),
                                    items: LabelPreset.values.map((prof) {
                                      return DropdownMenuItem<LabelPreset>(
                                        value: prof,
                                        child: Text(prof.shortName),
                                      );
                                    }).toList(),
                                    onChanged: (newProf) {
                                      if (newProf != null) {
                                        _service.setPreset(newProf);
                                      }
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_service.config.preset == LabelPreset.custom) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _customWidthController,
                                    keyboardType: TextInputType.number,
                                    style: const TextStyle(
                                        color: TekColors.textPrimary, fontSize: 11),
                                    decoration: const InputDecoration(
                                      labelText: 'Width (mm)',
                                      labelStyle: TextStyle(
                                          color: DashboardColors.textMuted,
                                          fontSize: 10),
                                      isDense: true,
                                    ),
                                    onChanged: (val) {
                                      final w = double.tryParse(val);
                                      if (w != null && w > 10) {
                                        _service.setPreset(LabelPreset.custom,
                                            customWidth: w);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _customHeightController,
                                    keyboardType: TextInputType.number,
                                    style: const TextStyle(
                                        color: TekColors.textPrimary, fontSize: 11),
                                    decoration: const InputDecoration(
                                      labelText: 'Height (mm)',
                                      labelStyle: TextStyle(
                                          color: DashboardColors.textMuted,
                                          fontSize: 10),
                                      isDense: true,
                                    ),
                                    onChanged: (val) {
                                      final h = double.tryParse(val);
                                      if (h != null && h > 10) {
                                        _service.setPreset(LabelPreset.custom,
                                            customHeight: h);
                                      }
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 8),

                          // Physical Sticker Simulation Card (304x200 dots, 16-dot margin)
                          Center(
                            child: Builder(
                              builder: (context) {
                                final is38x25 = _service.config.preset ==
                                    LabelPreset.preset38x25;
                                final previewWidth = is38x25 ? 240.0 : 280.0;
                                final previewHeight = is38x25 ? 158.0 : 140.0;

                                return Container(
                                  width: previewWidth,
                                  height: previewHeight,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: Colors.white, border: Border.all(color: TekColors.border),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: previewItem != null
                                      ? Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            Text(
                                              _service.config.storeName
                                                  .toUpperCase(),
                                              maxLines: 1,
                                              style: const TextStyle(
                                                color: Colors.black,
                                                fontSize: 9.0,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),

                                            Text(
                                              previewItem.name.replaceAll(
                                                  RegExp(r'\s+'), ' '),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                color: Colors.black,
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.bold,
                                                height: 1.1,
                                              ),
                                            ),

                                            // 3. Simulated Code 128 Barcode graphic (Height ~60 dots)
                                            _buildSimulatedBarcode(
                                              previewItem.barcode,
                                              maxWidth: is38x25 ? 180 : 220,
                                            ),

                                            // 4. Barcode Primary Code Only (TKF... / IMEI) - no ITEM_... line
                                            Text(
                                              previewItem.barcode,
                                              maxLines: 1,
                                              style: const TextStyle(
                                                color: Colors.black,
                                                fontSize: 8.5,
                                                fontFamily: 'Courier',
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),

                                            if (_showPrice &&
                                                previewItem.hasValidPrice) ...[
                                              Text(
                                                'MRP: ₹${previewItem.effectivePrice!.toStringAsFixed(2)}',
                                                maxLines: 1,
                                                style: const TextStyle(
                                                  color: Colors.black,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              if (previewItem.salePrice != null)
                                                Text(
                                                  'SALE: ₹${previewItem.salePrice!.toStringAsFixed(2)}',
                                                  maxLines: 1,
                                                  style: const TextStyle(
                                                    color: Colors.black,
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                            ] else if (_showPrice) ...[
                                              const Text(
                                                'MRP NOT SET',
                                                style: TextStyle(
                                                  color: const Color(0xFFB93A33),
                                                  fontSize: 8.5,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ] else ...[
                                              const SizedBox(height: 12),
                                            ],
                                          ],
                                        )
                                      : const Center(
                                          child: Text(
                                            'No Item Selected',
                                            style: TextStyle(
                                                color: Colors.black54),
                                          ),
                                        ),
                                );
                              },
                            ),
                          ),

                          // Validation warning if price is missing/0
                          if (previewItem != null &&
                              _showPrice &&
                              !previewItem.hasValidPrice) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF7D6200).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                    color:
                                        const Color(0xFF7D6200).withValues(alpha: 0.4)),
                              ),
                              child: const Row(
                                children: [
                                  Icon(Icons.warning_amber_rounded,
                                      color: const Color(0xFF7D6200), size: 16),
                                  SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'MRP is missing or ₹0. Price will not be printed on sticker.',
                                      style: TextStyle(
                                          color: const Color(0xFF7D6200),
                                          fontSize: 11),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          const SizedBox(height: 10),

                          // Settings Card (MRP toggle, Density 1-15, X/Y Offset)
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.04),
                              borderRadius: BorderRadius.circular(4),
                              border:
                                  Border.all(color: const Color(0x14000000)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Material(
                                  color: Colors.transparent,
                                  child: SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    title: const Text(
                                      'Print MRP',
                                      style: TextStyle(
                                          color: TekColors.textPrimary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600),
                                    ),
                                    subtitle: const Text(
                                      'Prints "MRP: Rs..." on sticker footer',
                                      style: TextStyle(
                                          color: DashboardColors.textMuted,
                                          fontSize: 10),
                                    ),
                                    activeTrackColor: DashboardColors.positive
                                        .withAlpha(128),
                                    activeThumbColor: DashboardColors.positive,
                                    value: _showPrice,
                                    onChanged: (v) =>
                                        setState(() => _showPrice = v),
                                  ),
                                ),
                                const Divider(
                                    color: Color(0x14000000), height: 12),

                                // DENSITY Setting (1-15, default 8)
                                Row(
                                  children: [
                                    Text(
                                      'Density: ${_service.config.darkness}',
                                      style: const TextStyle(
                                          color: TekColors.textSecondary, fontSize: 11),
                                    ),
                                    Expanded(
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          thumbShape:
                                              const RoundSliderThumbShape(
                                                  enabledThumbRadius: 6),
                                          overlayShape:
                                              const RoundSliderOverlayShape(
                                                  overlayRadius: 10),
                                        ),
                                        child: Slider(
                                          min: 1,
                                          max: 15,
                                          divisions: 14,
                                          value: _service.config.darkness
                                              .toDouble(),
                                          activeColor: DashboardColors.accent,
                                          onChanged: (val) {
                                            _service.setDarkness(val.round());
                                          },
                                        ),
                                      ),
                                    ),
                                  ],
                                ),

                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'X Offset: ${_service.config.xOffsetMm.toStringAsFixed(1)} mm',
                                      style: const TextStyle(
                                          color: TekColors.textSecondary, fontSize: 11),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: const Icon(
                                              Icons.remove_circle_outline,
                                              size: 16,
                                              color: DashboardColors.accent),
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          onPressed: () {
                                            _service.setOffset(
                                                xOffsetMm:
                                                    (_service.config.xOffsetMm -
                                                            0.5)
                                                        .clamp(-10.0, 10.0));
                                          },
                                        ),
                                        const SizedBox(width: 8),
                                        IconButton(
                                          icon: const Icon(
                                              Icons.add_circle_outline,
                                              size: 16,
                                              color: DashboardColors.accent),
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          onPressed: () {
                                            _service.setOffset(
                                                xOffsetMm:
                                                    (_service.config.xOffsetMm +
                                                            0.5)
                                                        .clamp(-10.0, 10.0));
                                          },
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Y Offset: ${_service.config.yOffsetMm.toStringAsFixed(1)} mm',
                                      style: const TextStyle(
                                          color: TekColors.textSecondary, fontSize: 11),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: const Icon(
                                              Icons.remove_circle_outline,
                                              size: 16,
                                              color: DashboardColors.accent),
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          onPressed: () {
                                            _service.setOffset(
                                                yOffsetMm:
                                                    (_service.config.yOffsetMm -
                                                            0.5)
                                                        .clamp(-10.0, 10.0));
                                          },
                                        ),
                                        const SizedBox(width: 8),
                                        IconButton(
                                          icon: const Icon(
                                              Icons.add_circle_outline,
                                              size: 16,
                                              color: DashboardColors.accent),
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          onPressed: () {
                                            _service.setOffset(
                                                yOffsetMm:
                                                    (_service.config.yOffsetMm +
                                                            0.5)
                                                        .clamp(-10.0, 10.0));
                                          },
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 8),

                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              icon: const Icon(Icons.code_rounded, size: 14),
                              label: const Text(
                                'View TSPL Commands (Direct Thermal)',
                                style: TextStyle(fontSize: 11),
                              ),
                              onPressed: _showTsplCodeDialog,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),
            const Divider(color: Color(0x14000000)),
            const SizedBox(height: 8),

            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel',
                      style: TextStyle(color: DashboardColors.textMuted)),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DashboardColors.accentSoft,
                        side:
                            const BorderSide(color: DashboardColors.accentSoft),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4)),
                      ),
                      icon: const Icon(Icons.crop_square_rounded, size: 15),
                      label: const Text('Print Border Test',
                          style: TextStyle(fontSize: 12)),
                      onPressed: _isPrinting ? null : _handleBorderTest,
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DashboardColors.caution,
                        side:
                            const BorderSide(color: DashboardColors.caution),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4)),
                      ),
                      icon: const Icon(Icons.print_outlined, size: 15),
                      label: const Text('Test Print (1 Label)',
                          style: TextStyle(fontSize: 12)),
                      onPressed: _isPrinting ? null : _handleTestPrint,
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DashboardColors.accent,
                        side: const BorderSide(color: DashboardColors.accent),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4)),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 15),
                      label:
                          const Text('Reset', style: TextStyle(fontSize: 12)),
                      onPressed: () {
                        setState(() {
                          _items = widget.initialItems
                              .map((e) => e.copyWith())
                              .toList();
                        });
                      },
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: DashboardColors.positive,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4)),
                      ),
                      icon: _isPrinting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.print_rounded, size: 16),
                      label: Text(
                        _isPrinting
                            ? 'Sending...'
                            : 'Print $_totalLabelsCount Labels',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                      onPressed: _isPrinting ? null : _handlePrint,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBadge(String text, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 12),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSimulatedBarcode(String code, {double maxWidth = 200}) {
    return Container(
      height: 34,
      width: maxWidth,
      decoration: const BoxDecoration(
        color: Colors.transparent,
      ),
      child: CustomPaint(
        painter: _BarcodePainter(code),
      ),
    );
  }
}

class _BarcodePainter extends CustomPainter {
  final String text;
  _BarcodePainter(this.text);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;

    final int hash = text.hashCode.abs();
    final double step = size.width / 46.0;

    for (int i = 0; i < 46; i++) {
      final bool bar = ((hash >> (i % 30)) & 1) == 1 || (i % 3 != 0);
      if (bar) {
        final double barWidth = (i % 5 == 0) ? step * 1.6 : step * 0.85;
        canvas.drawRect(
          Rect.fromLTWH(i * step, 0, barWidth, size.height),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarcodePainter oldDelegate) =>
      oldDelegate.text != text;
}
