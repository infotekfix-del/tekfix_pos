import 'package:tekfix_erp_pos/theme/tek_tokens.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../auth/auth_controller.dart';
import '../main.dart' show Db, boxPurchaseBills, toast;
import '../ui/dashboard/dashboard_tokens.dart';
import 'purchase_models.dart';
import 'purchase_bill_service.dart';
import 'vendor_ledger_screen.dart';
import '../barcode/barcode_print_dialog.dart';
import 'manual_purchase_entry_screen.dart';

/// Detailed view of a single Purchase Bill.
/// Displays bill metadata, items table, warranty settings, payment status,
/// complete payment history trail, and bill attachment preview.
class PurchaseBillDetailsScreen extends StatefulWidget {
  final dynamic billKey;
  final PurchaseBill? bill;

  PurchaseBillDetailsScreen({
    super.key,
    dynamic billKey,
    this.bill,
  }) : billKey = billKey ?? bill?.key;

  @override
  State<PurchaseBillDetailsScreen> createState() =>
      _PurchaseBillDetailsScreenState();
}

class _PurchaseBillDetailsScreenState extends State<PurchaseBillDetailsScreen> {
  final _dateFormat = DateFormat('dd MMM yyyy, hh:mm a');
  final _shortDateFormat = DateFormat('dd MMM yyyy');
  PurchaseBill? _currentBill;
  // The bill comes from Hive (kept current by SyncEngine). It used to
  // follow the cloud doc purchase_bills/<billNumber>, a copy written
  // without its items, so the screen showed "Purchased Items (0)" and had
  // nothing to print barcodes for.
  @override
  void initState() {
    super.initState();
    _currentBill = widget.bill;
  }

  Future<void> _editBill(PurchaseBill bill) async {
    final updated = await Navigator.push<PurchaseBill>(
      context,
      MaterialPageRoute(
        builder: (_) => ManualPurchaseEntryScreen(editBill: bill),
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        _currentBill = updated;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: widget.billKey != null
          ? Hive.box(boxPurchaseBills).listenable(keys: [widget.billKey])
          : Hive.box(boxPurchaseBills).listenable(),
      builder: (context, Box box, _) {
        final hiveBill = widget.billKey != null
            ? PurchaseBillService.instance.getPurchaseBill(widget.billKey)
            : null;
        PurchaseBill? bill = hiveBill;
        if (bill == null ||
            (_currentBill != null &&
                (_currentBill!.updatedAt.isAfter(bill.updatedAt) ||
                    _currentBill!.paidAmount > bill.paidAmount))) {
          bill = _currentBill ?? bill ?? widget.bill;
        }
        if (bill == null) {
          return Scaffold(
            backgroundColor: DashboardColors.bg,
            appBar: AppBar(backgroundColor: const Color(0xFFFFFFFF)),
            body: const Center(
              child: Text('Purchase bill not found',
                  style: TextStyle(color: TekColors.textPrimary)),
            ),
          );
        }

        final auth = context.watch<AuthController>();
        final statusColor = BillPaymentStatus.getColor(bill.paymentStatus);
        final statusIcon = BillPaymentStatus.getIcon(bill.paymentStatus);

        return Scaffold(
          backgroundColor: DashboardColors.bg,
          appBar: _buildAppBar(bill, auth),
          body: Container(
            decoration: const BoxDecoration(
                color: DashboardColors.bg),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeaderCard(bill, statusColor, statusIcon),

                  const SizedBox(height: 20),

                  _buildActionBar(bill, auth),

                  const SizedBox(height: 20),

                  // 3. Main Content: Items Table & Attachment Preview
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildItemsTable(bill),
                            const SizedBox(height: 20),
                            _buildPaymentHistorySection(bill),
                          ],
                        ),
                      ),

                      const SizedBox(width: 20),

                      Expanded(
                        flex: 2,
                        child: Column(
                          children: [
                            _buildFinancialSummaryCard(bill),
                            const SizedBox(height: 16),
                            _buildAttachmentPreviewCard(bill),
                            const SizedBox(height: 16),
                            _buildAuditMetadataCard(bill),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // APP BAR

  PreferredSizeWidget _buildAppBar(PurchaseBill bill, AuthController auth) {
    return AppBar(
      backgroundColor: const Color(0xFFFFFFFF),
      elevation: 0,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: DashboardColors.primaryBlue,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              bill.billNumber,
              style: DashboardTypography.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: TekColors.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            'Vendor: ${bill.vendorName}',
            style: DashboardTypography.poppins(
                fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ],
      ),
      actions: [
        Container(
          margin: const EdgeInsets.only(right: 12),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: bill.entrySource == EntrySource.manual
                ? DashboardColors.positive.withValues(alpha: 0.15)
                : DashboardColors.accentSoft.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: bill.entrySource == EntrySource.manual
                ? DashboardColors.positive.withValues(alpha: 0.4)
                : DashboardColors.accentSoft.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                bill.entrySource == EntrySource.manual
                    ? Icons.edit_note_rounded
                    : Icons.document_scanner_rounded,
                size: 13,
                color: bill.entrySource == EntrySource.manual
                    ? DashboardColors.positive
                    : DashboardColors.accentSoft,
              ),
              const SizedBox(width: 4),
              Text(
                bill.entrySource == EntrySource.manual
                    ? 'Manual Entry'
                    : 'Auto / Bill Upload',
                style: DashboardTypography.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: bill.entrySource == EntrySource.manual
                      ? DashboardColors.positive
                      : DashboardColors.accentSoft,
                ),
              ),
            ],
          ),
        ),
        if (bill.isDraft)
          Container(
            margin: const EdgeInsets.only(right: 16),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0x338A6D00),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0x668A6D00)),
            ),
            child: Text(
              'Draft Bill',
              style: DashboardTypography.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: DashboardColors.caution),
            ),
          ),
        if (bill.isVoided)
          Container(
            margin: const EdgeInsets.only(right: 16),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0x33C23B34),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0x66C23B34)),
            ),
            child: Text(
              'Voided Bill',
              style: DashboardTypography.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: DashboardColors.alertRed),
            ),
          ),
        if (!bill.isVoided)
          IconButton(
            icon: const Icon(Icons.edit_note_rounded,
                color: DashboardColors.caution),
            tooltip: 'Edit Purchase Bill',
            onPressed: () => _editBill(bill),
          ),
        if (auth.isOwner && !bill.isVoided)
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded,
                color: DashboardColors.alertRed),
            tooltip: 'Delete Purchase Bill (പർച്ചേസ് ബിൽ ഒഴിവാക്കുക)',
            onPressed: () => _confirmDeleteBill(bill, auth),
          ),
        const SizedBox(width: 8),
      ],
    );
  }

  // HEADER CARD

  Widget _buildHeaderCard(
      PurchaseBill bill, Color statusColor, IconData statusIcon) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: DashboardColors.panel(
        borderColor: statusColor.withValues(alpha: 0.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          bill.vendorName,
                          style: DashboardTypography.poppins(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: TekColors.textPrimary),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0x262B62C4),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0x4D2B62C4)),
                          ),
                          child: Text(
                            'Vendor Inv: ${bill.vendorInvoiceNumber}',
                            style: DashboardTypography.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: DashboardColors.accent),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Phone: ${bill.vendorPhone}  •  Purchase Date: ${_dateFormat.format(bill.purchaseDate)}  •  Uploaded: ${_dateFormat.format(bill.uploadTimestamp)}',
                      style: DashboardTypography.inter(
                          fontSize: 12.5, color: DashboardColors.textLight),
                    ),
                    if (bill.notes != null && bill.notes!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Notes: ${bill.notes}',
                        style: DashboardTypography.inter(
                            fontSize: 12, color: DashboardColors.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                      color: statusColor.withValues(alpha: 0.6), width: 1.2),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, color: statusColor, size: 18),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bill.paymentStatus,
                          style: DashboardTypography.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: statusColor,
                          ),
                        ),
                        Text(
                          bill.balanceDue > 0
                              ? 'Due: ₹${bill.balanceDue.toStringAsFixed(2)}'
                              : 'Settled in Full',
                          style: DashboardTypography.inter(
                              fontSize: 10.5, color: TekColors.textSecondary),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ACTION BAR

  Widget _buildActionBar(PurchaseBill bill, AuthController auth) {
    final bool isPaid = bill.balanceDuePaise <= 0 ||
        BillPaymentStatus.isPaid(bill.paymentStatus);
    final bool isPartial = !isPaid && bill.paidAmountPaise > 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: DashboardColors.panel(),
      child: Row(
        children: [
          if (isPaid) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0x262A7A45),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0x662A7A45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.check_circle_rounded,
                      color: DashboardColors.positive, size: 16),
                  const SizedBox(width: 6),
                  Text(
                    'Bill Paid in Full',
                    style: DashboardTypography.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: DashboardColors.positive,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
          ] else if (isPartial) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: DashboardColors.primaryBlue,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
              onPressed: () => _showAddPaymentDialog(bill, auth),
              icon: const Icon(Icons.payment_rounded, size: 16),
              label: Text(
                'Record Payment (Bal: ₹${bill.balanceDue.toStringAsFixed(2)})',
                style: DashboardTypography.poppins(color: TekColors.onPrimary,
                    fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 10),
          ] else ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: DashboardColors.primaryBlue,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
              onPressed: () => _showAddPaymentDialog(bill, auth),
              icon: const Icon(Icons.payment_rounded, size: 16),
              label: Text('Record Payment',
                  style: DashboardTypography.poppins(color: TekColors.onPrimary,
                      fontSize: 12, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 10),
          ],

          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: DashboardColors.accent,
              side: const BorderSide(color: DashboardColors.accent),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => VendorLedgerScreen(
                    vendorKey: bill.vendorKey,
                    vendorName: bill.vendorName,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.account_balance_wallet_rounded, size: 16),
            label: Text('View Vendor Ledger',
                style: DashboardTypography.inter(
                    fontSize: 12, fontWeight: FontWeight.w600)),
          ),

          const SizedBox(width: 10),

          if (bill.attachment != null) ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: DashboardColors.accentSoft,
                side: const BorderSide(color: DashboardColors.accentSoft),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              onPressed: () => _showAttachmentViewerDialog(bill),
              icon: const Icon(Icons.receipt_long_rounded, size: 16),
              label: Text('View Bill Attachment',
                  style: DashboardTypography.inter(
                      fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 10),
          ],

          // 4. Print Barcode Labels (TVS LP 46 Lite - 38 x 25 mm)
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: DashboardColors.positive,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            onPressed: () =>
                BarcodePrintDialog.showForPurchaseBill(context, bill),
            icon: const Icon(Icons.qr_code_2_rounded,
                size: 16, color: Colors.white),
            label: Text(
              'Print Barcode Labels (38×25mm)',
              style: DashboardTypography.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.white),
            ),
          ),

          const SizedBox(width: 10),

          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: DashboardColors.caution,
              side: const BorderSide(color: DashboardColors.caution),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            onPressed: () => _editBill(bill),
            icon: const Icon(Icons.edit_note_rounded, size: 16),
            label: Text('Edit Bill',
                style: DashboardTypography.poppins(
                    fontSize: 12, fontWeight: FontWeight.bold)),
          ),

          const SizedBox(width: 10),

          // 6. Purchase Return (Owner only, not voided)
          if (auth.isOwner && !bill.isVoided) ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: DashboardColors.caution,
                side: const BorderSide(color: DashboardColors.caution),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              onPressed: () => _showRecordReturnDialog(bill, auth),
              icon: const Icon(Icons.assignment_return_rounded, size: 16),
              label: Text('Purchase Return',
                  style: DashboardTypography.poppins(
                      fontSize: 12, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 10),
          ],

          // 7. Delete Bill (Owner only, not voided)
          if (auth.isOwner && !bill.isVoided) ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: DashboardColors.alertRed,
                side: const BorderSide(color: DashboardColors.alertRed),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              onPressed: () => _confirmDeleteBill(bill, auth),
              icon: const Icon(Icons.delete_outline_rounded, size: 16),
              label: Text('Delete Bill',
                  style: DashboardTypography.poppins(
                      fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ],
      ),
    );
  }

  // ITEMS TABLE

  Widget _buildItemsTable(PurchaseBill bill) {
    return Container(
      decoration: DashboardColors.panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Row(
              children: [
                const Icon(Icons.inventory_2_rounded,
                    color: DashboardColors.accent, size: 18),
                const SizedBox(width: 8),
                Text(
                  'Purchased Items (${bill.items.length})',
                  style: DashboardTypography.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: TekColors.textPrimary),
                ),
              ],
            ),
          ),
          ClipRRect(
            borderRadius:
                const BorderRadius.vertical(bottom: Radius.circular(4)),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                horizontalMargin: 20,
                columnSpacing: 20,
                headingRowHeight: 44,
                dataRowMaxHeight: 60,
                headingRowColor:
                    WidgetStateProperty.all(const Color(0xFFFFFFFF)),
                columns: [
                  DataColumn(label: Text('ITEM NAME', style: _colHeaderStyle)),
                  DataColumn(
                      label: Text('SERIAL / IMEI', style: _colHeaderStyle)),
                  DataColumn(label: Text('QTY', style: _colHeaderStyle)),
                  DataColumn(
                      label: Text('PURCHASE RATE', style: _colHeaderStyle)),
                  DataColumn(label: Text('DISCOUNT', style: _colHeaderStyle)),
                  DataColumn(label: Text('TAX', style: _colHeaderStyle)),
                  DataColumn(label: Text('LINE TOTAL', style: _colHeaderStyle)),
                  DataColumn(
                      label: Text('WARRANTY TERM', style: _colHeaderStyle)),
                  DataColumn(
                      label: Text('WARRANTY EXPIRY', style: _colHeaderStyle)),
                  DataColumn(label: Text('BARCODE', style: _colHeaderStyle)),
                ],
                rows: bill.items.map((it) {
                  return DataRow(
                    cells: [
                      DataCell(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(it.name,
                                style: DashboardTypography.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: TekColors.textPrimary)),
                            if (it.brand.isNotEmpty || it.model.isNotEmpty)
                              Text('${it.brand} ${it.model}'.trim(),
                                  style: DashboardTypography.inter(
                                      fontSize: 11,
                                      color: DashboardColors.textMuted)),
                          ],
                        ),
                      ),

                      DataCell(
                        Text(
                          it.imeiOrSerial.isNotEmpty ? it.imeiOrSerial : '—',
                          style: DashboardTypography.inter(
                            fontSize: 12,
                            fontWeight: it.imeiOrSerial.isNotEmpty
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: it.imeiOrSerial.isNotEmpty
                                ? DashboardColors.accent
                                : DashboardColors.textMuted,
                          ),
                        ),
                      ),

                      DataCell(Text('${it.quantity}',
                          style: DashboardTypography.inter(
                              fontSize: 13, color: TekColors.textPrimary))),

                      DataCell(Text('₹${it.purchaseRate.toStringAsFixed(2)}',
                          style: DashboardTypography.inter(
                              fontSize: 12.5, color: TekColors.textPrimary))),

                      DataCell(Text(
                          it.discount > 0
                              ? '₹${it.discount.toStringAsFixed(2)}'
                              : '—',
                          style: DashboardTypography.inter(
                              fontSize: 12, color: DashboardColors.textMuted))),

                      DataCell(Text(
                          it.taxAmount > 0
                              ? '₹${it.taxAmount.toStringAsFixed(2)} (${it.taxPercent}%)'
                              : '—',
                          style: DashboardTypography.inter(
                              fontSize: 12, color: DashboardColors.textMuted))),

                      DataCell(Text('₹${it.lineTotal.toStringAsFixed(2)}',
                          style: DashboardTypography.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: TekColors.textPrimary))),

                      DataCell(
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: it.warrantyAvailable
                                ? const Color(0x262A7A45)
                                : const Color(0x14000000),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: it.warrantyAvailable
                                  ? const Color(0x662A7A45)
                                  : const Color(0x1A000000),
                            ),
                          ),
                          child: Text(
                            it.warrantyDuration,
                            style: DashboardTypography.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: it.warrantyAvailable
                                  ? DashboardColors.positive
                                  : DashboardColors.textMuted,
                            ),
                          ),
                        ),
                      ),

                      DataCell(
                        Text(
                          it.warrantyExpiryDate != null
                              ? _shortDateFormat.format(it.warrantyExpiryDate!)
                              : 'No Expiry',
                          style: DashboardTypography.inter(
                              fontSize: 12, color: DashboardColors.textLight),
                        ),
                      ),

                      DataCell(
                        IconButton(
                          icon: const Icon(Icons.qr_code_2_rounded,
                              color: DashboardColors.positive, size: 20),
                          tooltip:
                              'Print ${it.quantity} Barcode Stickers (38×25mm)',
                          onPressed: () {
                            BarcodePrintDialog.showForSingleProduct(
                              context,
                              itemKey: it.itemKey,
                              name: it.name,
                              model: it.model,
                              brand: it.brand,
                              existingBarcode:
                                  it.sku.isNotEmpty ? it.sku : null,
                              // Bill lines can lack itemKey; use the line's own prices.
                              sellingPrice:
                                  it.sellingPrice > 0 ? it.sellingPrice : null,
                              mrp: it.mrp > 0 ? it.mrp : null,
                              initialQuantity: it.quantity,
                            );
                          },
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // PAYMENT HISTORY TABLE

  Widget _buildPaymentHistorySection(PurchaseBill bill) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: DashboardColors.panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.history_edu_rounded,
                      color: DashboardColors.accentSoft, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Bill Payment History (${bill.payments.length})',
                    style: DashboardTypography.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: TekColors.textPrimary),
                  ),
                ],
              ),
              if (bill.balanceDue > 0)
                Text(
                  'Remaining Balance Due: ₹${bill.balanceDue.toStringAsFixed(2)}',
                  style: DashboardTypography.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: DashboardColors.alertOrange),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (bill.payments.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No payments recorded yet against this purchase bill.',
                  style: DashboardTypography.inter(
                      fontSize: 13, color: DashboardColors.textMuted),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: bill.payments.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 16, color: Color(0x0F000000)),
              itemBuilder: (context, idx) {
                final p = bill.payments[idx];
                return Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0x1F2A7A45),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Icon(Icons.check_rounded,
                          color: DashboardColors.positive, size: 16),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                p.paymentMethod,
                                style: DashboardTypography.poppins(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: TekColors.textPrimary),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '•  Ref: ${p.transactionReference}',
                                style: DashboardTypography.inter(
                                    fontSize: 11.5,
                                    color: DashboardColors.accent),
                              ),
                            ],
                          ),
                          Text(
                            '${_dateFormat.format(p.paymentDate)}  •  Recorded by: ${p.recordedByName}',
                            style: DashboardTypography.inter(
                                fontSize: 11, color: DashboardColors.textMuted),
                          ),
                          if (p.notes != null && p.notes!.isNotEmpty)
                            Text('Note: ${p.notes}',
                                style: DashboardTypography.inter(
                                    fontSize: 11,
                                    color: DashboardColors.textLight)),
                        ],
                      ),
                    ),
                    Text(
                      '₹${p.amount.toStringAsFixed(2)}',
                      style: DashboardTypography.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: DashboardColors.positive,
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  // FINANCIAL SUMMARY CARD

  Widget _buildFinancialSummaryCard(PurchaseBill bill) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: DashboardColors.panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Purchase Bill Financials',
            style: DashboardTypography.poppins(
                fontSize: 14, fontWeight: FontWeight.bold, color: TekColors.textPrimary),
          ),
          const SizedBox(height: 14),
          _buildSummaryLine('Subtotal', '₹${bill.subtotal.toStringAsFixed(2)}'),
          _buildSummaryLine('Total Quantity', '${bill.totalQuantity} items'),
          if (bill.totalDiscount > 0)
            _buildSummaryLine(
                'Total Discount', '-₹${bill.totalDiscount.toStringAsFixed(2)}',
                color: DashboardColors.positive),
          if (bill.totalTax > 0)
            _buildSummaryLine(
                'Tax / GST', '+₹${bill.totalTax.toStringAsFixed(2)}'),
          if (bill.otherCharges > 0)
            _buildSummaryLine(
                'Other Charges', '+₹${bill.otherCharges.toStringAsFixed(2)}'),
          const Divider(height: 18, color: Color(0x1A000000)),
          _buildSummaryLine(
              'Grand Total Purchase', '₹${bill.grandTotal.toStringAsFixed(2)}',
              highlight: true, fontSize: 16),
          _buildSummaryLine(
              'Amount Paid', '₹${bill.paidAmount.toStringAsFixed(2)}',
              color: DashboardColors.positive),
          _buildSummaryLine(
            'Remaining Balance Due',
            '₹${bill.balanceDue.toStringAsFixed(2)}',
            color: bill.balanceDue > 0
                ? DashboardColors.alertOrange
                : DashboardColors.positive,
            highlight: true,
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryLine(
    String label,
    String value, {
    Color? color,
    bool highlight = false,
    double fontSize = 13,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: DashboardTypography.inter(
              fontSize: fontSize,
              fontWeight: highlight ? FontWeight.bold : FontWeight.normal,
              color: highlight ? TekColors.textPrimary : DashboardColors.textLight,
            ),
          ),
          Text(
            value,
            style: DashboardTypography.poppins(
              fontSize: fontSize,
              fontWeight: highlight ? FontWeight.w700 : FontWeight.w600,
              color: color ?? TekColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  // ATTACHMENT PREVIEW CARD

  Widget _buildAttachmentPreviewCard(PurchaseBill bill) {
    final att = bill.attachment;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: DashboardColors.panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Bill Document Attachment',
                style: DashboardTypography.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: TekColors.textPrimary),
              ),
              if (att != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0x332B62C4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    att.fileType.toUpperCase(),
                    style: DashboardTypography.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: DashboardColors.accent),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (att == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Column(
                  children: [
                    const Icon(Icons.attachment_rounded,
                        size: 36, color: DashboardColors.textMuted),
                    const SizedBox(height: 8),
                    Text(
                      'No bill image or PDF attached to this record.',
                      style: DashboardTypography.inter(
                          fontSize: 12, color: DashboardColors.textMuted),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            InkWell(
              onTap: () => _showAttachmentViewerDialog(bill),
              borderRadius: BorderRadius.circular(4),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0x1FF3EEE8),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: const Color(0x24000000)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: att.fileType == 'pdf'
                            ? const Color(0x33C23B34)
                            : const Color(0x332B62C4),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Icon(
                        att.fileType == 'pdf'
                            ? Icons.picture_as_pdf_rounded
                            : Icons.image_rounded,
                        color: att.fileType == 'pdf'
                            ? const Color(0xFFC23B34)
                            : DashboardColors.accent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            att.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DashboardTypography.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: TekColors.textPrimary),
                          ),
                          Text(
                            'Uploaded ${_dateFormat.format(att.uploadedAt)}',
                            style: DashboardTypography.inter(
                                fontSize: 11, color: DashboardColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.visibility_rounded,
                        color: DashboardColors.accent, size: 20),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // AUDIT METADATA CARD

  Widget _buildAuditMetadataCard(PurchaseBill bill) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: DashboardColors.panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Audit Information',
              style: DashboardTypography.poppins(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: DashboardColors.textLight)),
          const SizedBox(height: 8),
          _buildAuditRow('Created By', bill.createdByName),
          _buildAuditRow('Created At', _dateFormat.format(bill.createdAt)),
          if (bill.lastUpdatedByName != null)
            _buildAuditRow('Last Updated By', bill.lastUpdatedByName!),
          _buildAuditRow('Last Modified', _dateFormat.format(bill.updatedAt)),
        ],
      ),
    );
  }

  Widget _buildAuditRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: DashboardTypography.inter(
                  fontSize: 11, color: DashboardColors.textMuted)),
          Text(value,
              style: DashboardTypography.inter(
                  fontSize: 11.5, color: TekColors.textSecondary)),
        ],
      ),
    );
  }

  TextStyle get _colHeaderStyle => DashboardTypography.poppins(
      fontSize: 11,
      fontWeight: FontWeight.bold,
      color: DashboardColors.textLight);

  // DIALOGS: ADD PAYMENT & ATTACHMENT VIEWER

  void _showAddPaymentDialog(PurchaseBill bill, AuthController auth) {
    final amountCtrl =
        // Exact paise: 278.50 must not show as 279 (an overpayment).
        TextEditingController(text: (bill.balanceDuePaise / 100.0).toStringAsFixed(2));
    final refCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String method = 'UPI';
    DateTime payDate = DateTime.now();
    bool submitting = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: const Color(0xFFFFFFFF),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          title: Row(
            children: [
              const Icon(Icons.payment_rounded,
                  color: DashboardColors.positive),
              const SizedBox(width: 10),
              Text(
                'Record Payment for ${bill.billNumber}',
                style: DashboardTypography.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: TekColors.textPrimary),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Outstanding Bill Balance: ₹${bill.balanceDue.toStringAsFixed(2)}',
                  style: DashboardTypography.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: DashboardColors.alertOrange),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(
                      color: TekColors.textPrimary, fontWeight: FontWeight.bold),
                  decoration: const InputDecoration(
                    labelText: 'Amount (₹) *',
                    labelStyle: TextStyle(color: TekColors.textSecondary),
                    prefixText: '₹ ',
                    prefixStyle: TextStyle(
                        color: DashboardColors.positive,
                        fontWeight: FontWeight.bold),
                    filled: true,
                    fillColor: Color(0x0A000000),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Payment Method *',
                    style: DashboardTypography.inter(
                        fontSize: 12, color: DashboardColors.textLight)),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: const Color(0x0A000000),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0x24000000)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      dropdownColor: const Color(0xFFF3EEE8),
                      value: method,
                      items: [
                        'Cash',
                        'UPI',
                        'Bank Transfer',
                        'Card',
                        'Cheque',
                        'Other'
                      ].map((m) {
                        return DropdownMenuItem(
                            value: m,
                            child: Text(m,
                                style: const TextStyle(color: TekColors.textPrimary)));
                      }).toList(),
                      onChanged: (val) => setD(() => method = val ?? 'UPI'),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: refCtrl,
                  style: const TextStyle(color: TekColors.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'Transaction Reference / UTR # *',
                    labelStyle: TextStyle(color: TekColors.textSecondary),
                    filled: true,
                    fillColor: Color(0x0A000000),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: notesCtrl,
                  style: const TextStyle(color: TekColors.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'Notes',
                    labelStyle: TextStyle(color: TekColors.textSecondary),
                    filled: true,
                    fillColor: Color(0x0A000000),
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx),
              child: Text('Cancel',
                  style: DashboardTypography.inter(color: TekColors.textSecondary)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(foregroundColor: Colors.white, 
                  backgroundColor: TekColors.successFill),
              onPressed: submitting
                  ? null
                  : () async {
                      final amt =
                          double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                      if (amt <= 0) {
                        toast(context, 'Enter a valid amount',
                            error: true);
                        return;
                      }
                      if (refCtrl.text.trim().isEmpty) {
                        toast(
                            context, 'Enter transaction reference / UTR',
                            error: true);
                        return;
                      }

                      setD(() => submitting = true);
                      try {
                        final updated =
                            await PurchaseBillService.instance.recordBillPayment(
                          billKey: bill.key ?? widget.billKey,
                          amount: amt,
                          paymentDate: payDate,
                          paymentMethod: method,
                          transactionReference: refCtrl.text.trim(),
                          notes: notesCtrl.text.trim().isNotEmpty
                              ? notesCtrl.text.trim()
                              : null,
                          staffId: auth.uid,
                          staffName:
                              auth.name.isNotEmpty ? auth.name : 'Staff User',
                        );
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                        }
                        if (mounted) {
                          toast(context, 'Payment of ₹$amt saved');
                          setState(() {
                            _currentBill = updated;
                          });
                        }
                      } catch (e) {
                        setD(() => submitting = false);
                        if (mounted) {
                          toast(context, 'Failed: $e', error: true);
                        }
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : Text('Confirm Payment',
                      style: DashboardTypography.inter(
                          fontWeight: FontWeight.bold, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  void _showAttachmentViewerDialog(PurchaseBill bill) {
    final att = bill.attachment;
    if (att == null) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFFFFF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(att.fileName,
                style: DashboardTypography.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: TekColors.textPrimary)),
            IconButton(
              icon: const Icon(Icons.close_rounded, color: TekColors.textSecondary),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
        content: SizedBox(
          width: 600,
          height: 480,
          child: att.bytesBase64 != null
              ? Center(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Image.memory(
                      base64Decode(att.bytesBase64!),
                      fit: BoxFit.contain,
                    ),
                  ),
                )
              : Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        att.fileType == 'pdf'
                            ? Icons.picture_as_pdf_rounded
                            : Icons.image_rounded,
                        size: 64,
                        color: DashboardColors.accent,
                      ),
                      const SizedBox(height: 12),
                      Text(att.fileName,
                          style: const TextStyle(
                              color: TekColors.textPrimary,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                          'Size: ${(att.fileSizeBytes / 1024).toStringAsFixed(1)} KB',
                          style: const TextStyle(color: TekColors.textSecondary)),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteBill(PurchaseBill bill, AuthController auth) async {
    final reasonCtrl = TextEditingController();

    // Check if deleting the bill will cause any item stock to fall below 0
    final negativeStockWarnings = <String>[];
    if (Db.items.isOpen) {
      for (final line in bill.items) {
        dynamic matchedKey = line.itemKey;
        if (matchedKey != null && Db.items.containsKey(matchedKey)) {
          final existing = Db.items.get(matchedKey);
          if (existing is Map) {
            final oldStock = (existing['stock'] as num?)?.toInt() ?? 0;
            final baseQty = line.isMultiUnit
                ? (line.quantity * line.conversionFactor)
                : line.quantity;
            if (oldStock - baseQty < 0) {
              negativeStockWarnings.add(
                  '${line.name}: Current $oldStock, will become ${oldStock - baseQty}');
            }
          }
        }
      }
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFFFFF),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: DashboardColors.alertRed),
            const SizedBox(width: 10),
            Text(
              'Void Purchase Bill (പർച്ചേസ് ബിൽ വോയിഡ് ചെയ്യുക)',
              style: DashboardTypography.poppins(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: TekColors.textPrimary,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Are you sure you want to void bill ${bill.billNumber} (${bill.vendorName})?',
                style: DashboardTypography.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: TekColors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0x26C23B34),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: const Color(0x66C23B34)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Financial & Inventory Effects:',
                      style: DashboardTypography.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: DashboardColors.alertRed,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '• Reverses vendor payable by ₹${bill.grandTotal.toStringAsFixed(2)}',
                      style: DashboardTypography.inter(
                          fontSize: 11.5, color: TekColors.textSecondary),
                    ),
                    Text(
                      '• Decrements inventory quantities added by this bill',
                      style: DashboardTypography.inter(
                          fontSize: 11.5, color: TekColors.textSecondary),
                    ),
                    if (bill.paidAmountPaise > 0)
                      Text(
                        '• Payments of ₹${bill.paidAmount.toStringAsFixed(2)} remain recorded as vendor advance credit',
                        style: DashboardTypography.inter(
                            fontSize: 11.5, color: DashboardColors.positive),
                      ),
                  ],
                ),
              ),
              if (negativeStockWarnings.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0x33C23B34),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: DashboardColors.alertRed),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.warning_rounded,
                              color: DashboardColors.alertRed, size: 16),
                          const SizedBox(width: 6),
                          Text(
                            'Negative Stock Warning (സ്റ്റോക്ക് 0-ൽ താഴെ പോകും):',
                            style: DashboardTypography.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: DashboardColors.alertRed,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      ...negativeStockWarnings.map(
                        (w) => Text(
                          '• $w',
                          style: DashboardTypography.inter(
                              fontSize: 11, color: TekColors.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: reasonCtrl,
                style: const TextStyle(color: TekColors.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'Reason for voiding (ഒഴിവാക്കാനുള്ള കാരണം) *',
                  labelStyle: TextStyle(color: TekColors.textSecondary),
                  filled: true,
                  fillColor: Color(0x0A000000),
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel',
                style: DashboardTypography.inter(color: TekColors.textSecondary)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(foregroundColor: Colors.white, 
                backgroundColor: DashboardColors.alertRed),
            onPressed: () {
              if (reasonCtrl.text.trim().isEmpty) {
                toast(context, 'Enter a reason for voiding this bill',
                    error: true);
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: Text('Void Bill',
                style: DashboardTypography.inter(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        await PurchaseBillService.instance.deletePurchaseBill(
          bill.key ?? widget.billKey,
          reason: reasonCtrl.text.trim(),
          staffId: auth.uid,
          staffName: auth.name.isNotEmpty ? auth.name : 'Owner',
        );
        if (mounted) {
          toast(context, 'Purchase bill ${bill.billNumber} voided');
          Navigator.pop(context);
        }
      } catch (e) {
        if (mounted) {
          toast(context, 'Failed to void bill: $e', error: true);
        }
      }
    }
  }

  Future<void> _showRecordReturnDialog(
      PurchaseBill bill, AuthController auth) async {
    final returnId = await PurchaseBillService.instance.generateReturnId();

    // 2. Calculate already returned amount against this bill
    int alreadyReturnedPaise = 0;
    final payments =
        PurchaseBillService.instance.getPaymentsForVendor(bill.vendorKey);
    for (final p in payments) {
      if (p.isReturn &&
          (p.billKey == bill.key ||
              '${p.billKey}' == '${bill.key}' ||
              p.billNumber == bill.billNumber)) {
        alreadyReturnedPaise += p.amountPaise;
      }
    }
    final remainingReturnPaise =
        (bill.grandTotalPaise - alreadyReturnedPaise).clamp(0, bill.grandTotalPaise);

    // Starts empty: a pre-filled full amount could return the whole bill by
    // mistake, and a rounded figure (1,279 for 1,278.50) exceeds the limit.
    final amountCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    final selectedQuantities = <String, int>{};
    String returnType = 'credit_note';
    bool submitting = false;

    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: const Color(0xFFFFFFFF),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          title: Row(
            children: [
              const Icon(Icons.assignment_return_rounded,
                  color: DashboardColors.caution),
              const SizedBox(width: 10),
              Text(
                'Record Purchase Return (പർച്ചേസ് റിട്ടേൺ)',
                style: DashboardTypography.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: TekColors.textPrimary,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0x262B62C4),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0x4D2B62C4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Bill: ${bill.billNumber} • Total: ₹${bill.grandTotal.toStringAsFixed(2)}',
                          style: DashboardTypography.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: TekColors.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Return ID: $returnId • Max Return Allowed: ₹${(remainingReturnPaise / 100.0).toStringAsFixed(2)}',
                          style: DashboardTypography.inter(
                              fontSize: 11, color: DashboardColors.accent),
                        ),
                      ],
                    ),
                  ),
                  if (bill.items.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Select Items to Return (സാധനങ്ങൾ തിരഞ്ഞെടുക്കുക):',
                      style: DashboardTypography.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: TekColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 160),
                      decoration: BoxDecoration(
                        color: const Color(0x14000000),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0x24000000)),
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: bill.items.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, color: Color(0x14000000)),
                        itemBuilder: (ctx, idx) {
                          final item = bill.items[idx];
                          final q = selectedQuantities[item.id] ?? 0;
                          final isSelected = q > 0;
                          final rate = item.purchaseRate;
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            child: Row(
                              children: [
                                Checkbox(
                                  value: isSelected,
                                  activeColor: DashboardColors.caution,
                                  onChanged: (checked) {
                                    setD(() {
                                      if (checked == true) {
                                        selectedQuantities[item.id] =
                                            item.quantity;
                                      } else {
                                        selectedQuantities.remove(item.id);
                                      }
                                      final totalPaise =
                                          bill.items.fold<int>(0, (sum, it) {
                                        final qty =
                                            selectedQuantities[it.id] ?? 0;
                                        return sum +
                                            (qty *
                                                    (it.purchaseRate * 100)
                                                        .round());
                                      });
                                      if (totalPaise > 0) {
                                        amountCtrl.text = (totalPaise / 100.0)
                                            .toStringAsFixed(2);
                                      }
                                    });
                                  },
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.name,
                                        style: DashboardTypography.inter(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: TekColors.textPrimary,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        'Rate: ₹${rate.toStringAsFixed(2)} • Billed: ${item.quantity}',
                                        style: DashboardTypography.inter(
                                          fontSize: 11,
                                          color: DashboardColors.textLight,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isSelected) ...[
                                  IconButton(
                                    icon: const Icon(
                                      Icons.remove_circle_outline,
                                      size: 18,
                                      color: TekColors.textSecondary,
                                    ),
                                    onPressed: q > 1
                                        ? () {
                                            setD(() {
                                              selectedQuantities[item.id] =
                                                  q - 1;
                                              final totalPaise = bill.items
                                                  .fold<int>(0, (sum, it) {
                                                final qty =
                                                    selectedQuantities[it.id] ??
                                                        0;
                                                return sum +
                                                    (qty *
                                                            (it.purchaseRate *
                                                                    100)
                                                                .round());
                                              });
                                              amountCtrl.text =
                                                  (totalPaise / 100.0)
                                                      .toStringAsFixed(2);
                                            });
                                          }
                                        : null,
                                  ),
                                  Text(
                                    '$q',
                                    style: const TextStyle(
                                      color: TekColors.textPrimary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.add_circle_outline,
                                      size: 18,
                                      color: TekColors.textSecondary,
                                    ),
                                    onPressed: q < item.quantity
                                        ? () {
                                            setD(() {
                                              selectedQuantities[item.id] =
                                                  q + 1;
                                              final totalPaise = bill.items
                                                  .fold<int>(0, (sum, it) {
                                                final qty =
                                                    selectedQuantities[it.id] ??
                                                        0;
                                                return sum +
                                                    (qty *
                                                            (it.purchaseRate *
                                                                    100)
                                                                .round());
                                              });
                                              amountCtrl.text =
                                                  (totalPaise / 100.0)
                                                      .toStringAsFixed(2);
                                            });
                                          }
                                        : null,
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(
                        color: TekColors.textPrimary, fontWeight: FontWeight.bold),
                    decoration: InputDecoration(
                      labelText: 'Return Amount (₹) *',
                      hintText:
                          'Max ₹${(remainingReturnPaise / 100.0).toStringAsFixed(2)}',
                      hintStyle: const TextStyle(color: TekColors.textMuted),
                      labelStyle: TextStyle(color: TekColors.textSecondary),
                      prefixText: '₹ ',
                      prefixStyle: TextStyle(
                          color: DashboardColors.caution,
                          fontWeight: FontWeight.bold),
                      filled: true,
                      fillColor: Color(0x0A000000),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text('Settlement Type *',
                      style: DashboardTypography.inter(
                          fontSize: 12, color: DashboardColors.textLight)),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: const Color(0x0A000000),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0x24000000)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        dropdownColor: const Color(0xFFF3EEE8),
                        value: returnType,
                        items: const [
                          DropdownMenuItem(
                            value: 'credit_note',
                            child: Text('Credit Note (Reduce Vendor Payable)',
                                style: TextStyle(color: TekColors.textPrimary)),
                          ),
                          DropdownMenuItem(
                            value: 'cash_refund',
                            child: Text('Cash / Bank Refund Received',
                                style: TextStyle(color: TekColors.textPrimary)),
                          ),
                        ],
                        onChanged: (val) =>
                            setD(() => returnType = val ?? 'credit_note'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonCtrl,
                    style: const TextStyle(color: TekColors.textPrimary),
                    decoration: const InputDecoration(
                      labelText: 'Reason for Return (റിട്ടേൺ കാരണം) *',
                      labelStyle: TextStyle(color: TekColors.textSecondary),
                      filled: true,
                      fillColor: Color(0x0A000000),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(ctx),
              child: Text('Cancel',
                  style: DashboardTypography.inter(color: TekColors.textSecondary)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(foregroundColor: Colors.white, 
                  backgroundColor: TekColors.warningFill),
              onPressed: submitting
                  ? null
                  : () async {
                      final amt =
                          double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                      if (amt <= 0) {
                        toast(context, 'Enter a valid return amount',
                            error: true);
                        return;
                      }
                      final amtPaise = (amt * 100).round();
                      if (amtPaise > remainingReturnPaise) {
                        toast(context,
                            'Return exceeds bill (റിട്ടേൺ ബില്ലിനേക്കാൾ കൂടുതലാണ്)',
                            error: true);
                        return;
                      }

                      // If items were selected, ensure amount does not exceed items value
                      final hasSelectedItems =
                          selectedQuantities.values.any((q) => q > 0);
                      if (hasSelectedItems) {
                        final itemsTotalPaise =
                            bill.items.fold<int>(0, (sum, it) {
                          final q = selectedQuantities[it.id] ?? 0;
                          return sum + (q * (it.purchaseRate * 100).round());
                        });
                        if (amtPaise > itemsTotalPaise) {
                          toast(
                              context,
                              'Return amount cannot exceed selected items total (തുക തിരഞ്ഞെടുത്ത സാധനങ്ങളുടെ മൂല്യത്തേക്കാൾ കൂടുതലാണ്)',
                              error: true);
                          return;
                        }
                      }

                      if (reasonCtrl.text.trim().isEmpty) {
                        toast(context, 'Enter a reason for the return',
                            error: true);
                        return;
                      }

                      final selectedReturnItems = <PurchaseBillItem>[];
                      for (final item in bill.items) {
                        final q = selectedQuantities[item.id] ?? 0;
                        if (q > 0) {
                          selectedReturnItems.add(PurchaseBillItem(
                            id: item.id,
                            itemKey: item.itemKey,
                            itemId: item.itemId,
                            name: item.name,
                            category: item.category,
                            brand: item.brand,
                            model: item.model,
                            quantity: q,
                            purchaseUnit: item.purchaseUnit,
                            conversionFactor: item.conversionFactor,
                            purchaseRate: item.purchaseRate,
                            sellingPrice: item.sellingPrice,
                            taxPercent: item.taxPercent,
                            hsnCode: item.hsnCode,
                          ));
                        }
                      }

                      setD(() => submitting = true);
                      try {
                        await PurchaseBillService.instance.recordPurchaseReturn(
                          vendorKey: bill.vendorKey,
                          vendorName: bill.vendorName,
                          billNumber: bill.billNumber,
                          billKey: bill.key ?? widget.billKey,
                          returnAmountPaise: amtPaise,
                          returnReference: returnId,
                          reason: reasonCtrl.text.trim(),
                          returnType: returnType,
                          items: selectedReturnItems,
                          staffId: auth.uid,
                          staffName:
                              auth.name.isNotEmpty ? auth.name : 'Owner',
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          toast(context,
                              'Purchase return of ₹$amt recorded');
                          setState(() {});
                        }
                      } catch (e) {
                        setD(() => submitting = false);
                        if (mounted) {
                          toast(context, 'Failed to record return: $e',
                              error: true);
                        }
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Text('Save Return',
                      style: DashboardTypography.inter(color: Colors.white, 
                          fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}
