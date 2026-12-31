import 'package:tekfix_erp_pos/theme/tek_tokens.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../auth/auth_controller.dart';
import '../main.dart' show Db, toast;
import '../ui/dashboard/dashboard_tokens.dart';
import 'purchase_models.dart';
import 'purchase_bill_service.dart';

/// Vendor Account Ledger Screen.
/// Displays overall outstanding balance, chronological debit/credit ledger,
/// transaction references, running balances, and allows recording payments or advances.
class VendorLedgerScreen extends StatefulWidget {
  final dynamic vendorKey;
  final String? vendorName;

  const VendorLedgerScreen({
    super.key,
    dynamic vendorKey,
    this.vendorName,
    dynamic initialVendorKey,
  }) : vendorKey = vendorKey ?? initialVendorKey;

  @override
  State<VendorLedgerScreen> createState() => _VendorLedgerScreenState();
}

class _VendorLedgerScreenState extends State<VendorLedgerScreen> {
  final _dateFormat = DateFormat('dd MMM yyyy, hh:mm a');
  final _shortDateFormat = DateFormat('dd MMM yyyy');

  dynamic _activeVendorKey;
  String _activeVendorName = '';

  String _filterType = 'All';
  DateTime? _startDate;
  DateTime? _endDate;

  @override
  void initState() {
    super.initState();
    _initVendor();
  }

  void _initVendor() {
    final vendors = PurchaseBillService.instance.getVendors();
    if (widget.vendorKey != null) {
      _activeVendorKey = widget.vendorKey;
      final found = vendors.firstWhere(
        (v) =>
            v['key'] == widget.vendorKey ||
            '${v['key']}' == '${widget.vendorKey}',
        orElse: () => {},
      );
      _activeVendorName = found['name'] ?? widget.vendorName ?? 'Vendor';
    } else if (vendors.isNotEmpty) {
      _activeVendorKey = vendors.first['key'];
      _activeVendorName = vendors.first['name'];
    }
  }

  @override
  Widget build(BuildContext context) {
    final vendors = PurchaseBillService.instance.getVendors();
    if (_activeVendorKey == null && vendors.isNotEmpty) {
      _activeVendorKey = vendors.first['key'];
      _activeVendorName = vendors.first['name'];
    }

    if (_activeVendorKey == null) {
      return Scaffold(
        backgroundColor: DashboardColors.bg,
        appBar: AppBar(
          backgroundColor: const Color(0xFFFFFFFF),
          title: const Text('Vendor Ledgers'),
        ),
        body: const Center(
          child: Text('No vendors found. Add a vendor first.',
              style: TextStyle(color: TekColors.textPrimary)),
        ),
      );
    }

    final ledger =
        PurchaseBillService.instance.getVendorLedger(_activeVendorKey);
    final vendorData = Db.parties.get(_activeVendorKey) as Map?;
    final vendorPhone = vendorData?['phone']?.toString() ?? '';
    final vendorGst = vendorData?['gst']?.toString() ?? '';
    final vendorAddress = vendorData?['address']?.toString() ?? '';
    final outstandingBalance = PurchaseBillService.instance
        .getVendorOutstandingBalance(_activeVendorKey);

    final filtered = ledger.where((e) {
      if (_filterType != 'All' && e.type != _filterType) return false;
      if (_startDate != null && e.date.isBefore(_startDate!)) return false;
      if (_endDate != null &&
          e.date.isAfter(_endDate!.add(const Duration(days: 1)))) return false;
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: DashboardColors.bg,
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFFFFF),
        elevation: 0,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: DashboardColors.primaryBlue,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Icon(Icons.account_balance_wallet_rounded,
                  color: TekColors.onPrimary, size: 20),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonHideUnderline(
                  child: DropdownButton<dynamic>(
                    value: _activeVendorKey,
                    dropdownColor: const Color(0xFFF3EEE8),
                    style: DashboardTypography.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: TekColors.textPrimary),
                    icon: const Icon(Icons.arrow_drop_down,
                        color: DashboardColors.accent),
                    items: vendors.map((v) {
                      return DropdownMenuItem<dynamic>(
                        value: v['key'],
                        child: Text('${v['name']}',
                            style: const TextStyle(color: TekColors.textPrimary)),
                      );
                    }).toList(),
                    onChanged: (k) {
                      final found = vendors.firstWhere((v) => v['key'] == k,
                          orElse: () => {});
                      setState(() {
                        _activeVendorKey = k;
                        _activeVendorName = found['name'] ?? 'Vendor';
                      });
                    },
                  ),
                ),
                Text(
                  'Complete chronological statement of purchase bills, payments and balance',
                  style: DashboardTypography.inter(
                      fontSize: 11.5, color: DashboardColors.textMuted),
                ),
              ],
            ),
          ],
        ),
        actions: [
          if (AuthController.instance.isOwner)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: DashboardColors.caution,
                  side: const BorderSide(color: DashboardColors.caution),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4)),
                ),
                onPressed: () => _showRecordReturnDialog(),
                icon: const Icon(Icons.assignment_return_rounded, size: 16),
                label: Text(
                  'Record Return',
                  style: DashboardTypography.poppins(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: DashboardColors.caution),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: DashboardColors.positive,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4)),
              ),
              onPressed: () => _showRecordAdvancePaymentDialog(),
              icon: const Icon(Icons.payment_rounded,
                  color: Colors.white, size: 18),
              label: Text(
                'Record Payment / Advance',
                style: DashboardTypography.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white),
              ),
            ),
          ),
        ],
      ),
      body: Container(
        decoration:
            const BoxDecoration(color: DashboardColors.bg),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildVendorSummaryCard(
                phone: vendorPhone,
                gst: vendorGst,
                address: vendorAddress,
                outstandingBalance: outstandingBalance,
                totalTransactions: ledger.length,
              ),

              const SizedBox(height: 12),
              _buildPaymentTotals(),
              const SizedBox(height: 20),

              _buildFilterToolbar(),

              const SizedBox(height: 16),

              _buildLedgerTable(filtered),
            ],
          ),
        ),
      ),
    );
  }

  // Paid at bill entry, paid later and advances all count as paid.
  Widget _buildPaymentTotals() {
    final st = PurchaseBillService.instance
        .getVendorPaymentStatement(_activeVendorKey);
    final payments = st['payments'] as List<VendorPaymentRecord>;
    final balance = st['balance'] as double;
    final returns = st['totalReturns'] as double;
    final last = payments.where((p) => !p.isReturn).firstOrNull;
    final f = NumberFormat('#,##0.00');
    Widget chip(String label, String value, Color c) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: c.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  style: const TextStyle(
                      color: DashboardColors.textMuted, fontSize: 11)),
              Text(value,
                  style: TextStyle(
                      color: c, fontSize: 15, fontWeight: FontWeight.w700)),
            ],
          ),
        );
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        chip('ആകെ വാങ്ങിയത്',
            '₹${f.format(st['totalPurchases'])}', DashboardColors.accent),
        chip('ആകെ കൊടുത്തത്', '₹${f.format(st['totalPaid'])}',
            DashboardColors.positive),
        if (returns > 0)
          chip('റിട്ടേൺ', '₹${f.format(returns)}',
              DashboardColors.accentSoft),
        chip(
            balance < 0
                ? 'അഡ്വാൻസ് ഉണ്ട്'
                : 'ഇനി കൊടുക്കാനുള്ളത്',
            '₹${f.format(balance.abs())}',
            balance > 0
                ? DashboardColors.alertOrange
                : DashboardColors.positive),
        if (last != null)
          chip(
              'അവസാനം കൊടുത്തത്',
              '₹${f.format(last.amount)} · '
                  '${DateFormat('dd MMM yyyy').format(last.paymentDate)}',
              TekColors.textSecondary),
      ],
    );
  }

  // VENDOR SUMMARY CARD

  Widget _buildVendorSummaryCard({
    required String phone,
    required String gst,
    required String address,
    required double outstandingBalance,
    required int totalTransactions,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: DashboardColors.panel(
        borderColor:
            outstandingBalance > 0 ? DashboardColors.alertOrange : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: DashboardColors.primaryBlue.withValues(alpha: 0.2),
            child: const Icon(Icons.store_rounded,
                color: DashboardColors.accent, size: 30),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      _activeVendorName,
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
                        color: const Color(0x332B62C4),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Verified Supplier',
                        style: DashboardTypography.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: DashboardColors.accent),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    if (phone.isNotEmpty)
                      _buildInfoSnippet(Icons.phone_rounded, 'Phone: $phone'),
                    if (gst.isNotEmpty)
                      _buildInfoSnippet(Icons.receipt_rounded, 'GST: $gst'),
                    if (address.isNotEmpty)
                      _buildInfoSnippet(Icons.location_on_rounded, address),
                    _buildInfoSnippet(Icons.history_rounded,
                        '$totalTransactions recorded entries'),
                  ],
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: outstandingBalance > 0
                  ? const Color(0x26C23B34)
                  : const Color(0x262A7A45),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: outstandingBalance > 0
                    ? const Color(0x80C23B34)
                    : const Color(0x802A7A45),
                width: 1.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'Total Outstanding Balance',
                  style: DashboardTypography.inter(
                      fontSize: 11.5, color: DashboardColors.textLight),
                ),
                const SizedBox(height: 4),
                Text(
                  '₹${outstandingBalance.toStringAsFixed(2)}',
                  style: DashboardTypography.poppins(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: outstandingBalance > 0
                        ? DashboardColors.alertOrange
                        : DashboardColors.positive,
                  ),
                ),
                Text(
                  outstandingBalance > 0 ? 'Payable Debt' : 'All Dues Settled',
                  style: DashboardTypography.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: outstandingBalance > 0
                        ? const Color(0xFFB93A33)
                        : DashboardColors.positive,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoSnippet(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: DashboardColors.textMuted),
        const SizedBox(width: 4),
        Text(
          text,
          style: DashboardTypography.inter(
              fontSize: 12, color: DashboardColors.textLight),
        ),
      ],
    );
  }

  // FILTER TOOLBAR

  Widget _buildFilterToolbar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: DashboardColors.panel(),
      child: Row(
        children: [
          const Icon(Icons.filter_list_rounded,
              color: DashboardColors.accent, size: 18),
          const SizedBox(width: 8),
          Text(
            'Filter Ledger:',
            style: DashboardTypography.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                color: TekColors.textPrimary),
          ),
          const SizedBox(width: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'All', label: Text('All')),
              ButtonSegment(value: 'Purchase Bill', label: Text('Bills')),
              ButtonSegment(value: 'Bill Payment', label: Text('Payments')),
              ButtonSegment(value: 'Advance Payment', label: Text('Advances')),
              ButtonSegment(value: 'Purchase Return', label: Text('Returns')),
            ],
            selected: {_filterType},
            onSelectionChanged: (set) =>
                setState(() => _filterType = set.first),
            style: SegmentedButton.styleFrom(
              backgroundColor: const Color(0x0A000000),
              selectedBackgroundColor: DashboardColors.primaryBlue,
              foregroundColor: TekColors.onPrimary,
              selectedForegroundColor: TekColors.onPrimary,
              textStyle: DashboardTypography.inter(color: Colors.white, fontSize: 11),
            ),
          ),
          const Spacer(),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: _startDate != null
                  ? DashboardColors.accent
                  : DashboardColors.textLight,
              side: BorderSide(
                  color: _startDate != null
                      ? DashboardColors.accent
                      : const Color(0x24000000)),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            onPressed: () async {
              final picked = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2020),
                lastDate: DateTime.now().add(const Duration(days: 30)),
                initialDateRange: _startDate != null && _endDate != null
                    ? DateTimeRange(start: _startDate!, end: _endDate!)
                    : null,
                builder: (context, child) => Theme(
                  data: ThemeData.light().copyWith(
                    colorScheme: const ColorScheme.light(
                      primary: DashboardColors.primaryBlue,
                      surface: Color(0xFFFFFFFF),
                    ),
                  ),
                  child: child!,
                ),
              );
              if (picked != null) {
                setState(() {
                  _startDate = picked.start;
                  _endDate = picked.end;
                });
              }
            },
            icon: const Icon(Icons.calendar_today_rounded, size: 14),
            label: Text(
              _startDate != null
                  ? '${_shortDateFormat.format(_startDate!)} - ${_shortDateFormat.format(_endDate!)}'
                  : 'Date Range',
              style: DashboardTypography.inter(fontSize: 11.5),
            ),
          ),
          if (_startDate != null) ...[
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.clear_rounded,
                  size: 16, color: DashboardColors.textMuted),
              onPressed: () => setState(() {
                _startDate = null;
                _endDate = null;
              }),
            ),
          ],
        ],
      ),
    );
  }

  // LEDGER TABLE

  Widget _buildLedgerTable(List<VendorLedgerEntry> entries) {
    if (entries.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(48),
        decoration: DashboardColors.panel(),
        child: Column(
          children: [
            const Icon(Icons.account_balance_wallet_outlined,
                size: 48, color: DashboardColors.textMuted),
            const SizedBox(height: 14),
            Text(
              'No Transactions Recorded in Ledger',
              style: DashboardTypography.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: TekColors.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              'No bills or payments for this vendor yet.',
              style: DashboardTypography.inter(
                  fontSize: 12.5, color: DashboardColors.textMuted),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: DashboardColors.panel(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            horizontalMargin: 20,
            columnSpacing: 24,
            headingRowHeight: 46,
            dataRowMaxHeight: 56,
            headingRowColor: WidgetStateProperty.all(const Color(0xFFFFFFFF)),
            columns: [
              DataColumn(label: Text('DATE', style: _headerStyle)),
              DataColumn(label: Text('TRANSACTION TYPE', style: _headerStyle)),
              DataColumn(label: Text('REFERENCE', style: _headerStyle)),
              DataColumn(label: Text('VENDOR INVOICE', style: _headerStyle)),
              DataColumn(label: Text('DEBIT (BILLS)', style: _headerStyle)),
              DataColumn(label: Text('CREDIT (PAID)', style: _headerStyle)),
              DataColumn(label: Text('RUNNING BALANCE', style: _headerStyle)),
              DataColumn(label: Text('NOTES', style: _headerStyle)),
            ],
            rows: entries.map((e) {
              final isBill = e.type == 'Purchase Bill';
              final isAdvance = e.type == 'Advance Payment';
              final isReturn = e.type == 'Purchase Return';

              return DataRow(
                cells: [
                  DataCell(Text(_dateFormat.format(e.date),
                      style: DashboardTypography.inter(
                          fontSize: 12, color: TekColors.textPrimary))),

                  DataCell(
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isBill
                            ? DashboardColors.primaryBlue
                                .withValues(alpha: 0.15)
                            : (isAdvance
                                ? DashboardColors.accentSoft
                                    .withValues(alpha: 0.15)
                                : (isReturn
                                    ? DashboardColors.caution
                                        .withValues(alpha: 0.15)
                                    : DashboardColors.positive
                                        .withValues(alpha: 0.15))),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: isBill
                              ? DashboardColors.primaryBlue
                                  .withValues(alpha: 0.5)
                              : (isAdvance
                                  ? DashboardColors.accentSoft
                                      .withValues(alpha: 0.5)
                                  : (isReturn
                                      ? DashboardColors.caution
                                          .withValues(alpha: 0.5)
                                      : DashboardColors.positive
                                          .withValues(alpha: 0.5))),
                        ),
                      ),
                      child: Text(
                        e.type,
                        style: DashboardTypography.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isBill
                              ? DashboardColors.accent
                              : (isAdvance
                                  ? DashboardColors.accentSoft
                                  : (isReturn
                                      ? DashboardColors.caution
                                      : DashboardColors.positive)),
                        ),
                      ),
                    ),
                  ),

                  DataCell(Text(e.reference,
                      style: DashboardTypography.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: TekColors.textPrimary))),

                  DataCell(Text(e.vendorInvoiceNumber ?? '—',
                      style: DashboardTypography.inter(
                          fontSize: 12, color: DashboardColors.textLight))),

                  DataCell(
                    Text(
                      e.debit > 0 ? '₹${e.debit.toStringAsFixed(2)}' : '—',
                      style: DashboardTypography.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: e.debit > 0
                            ? DashboardColors.alertOrange
                            : DashboardColors.textMuted,
                      ),
                    ),
                  ),

                  DataCell(
                    Text(
                      e.credit > 0 ? '₹${e.credit.toStringAsFixed(2)}' : '—',
                      style: DashboardTypography.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: e.credit > 0
                            ? DashboardColors.positive
                            : DashboardColors.textMuted,
                      ),
                    ),
                  ),

                  DataCell(
                    Text(
                      '₹${e.runningBalance.toStringAsFixed(2)}',
                      style: DashboardTypography.poppins(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: e.runningBalance > 0
                            ? DashboardColors.alertOrange
                            : DashboardColors.positive,
                      ),
                    ),
                  ),

                  DataCell(
                    SizedBox(
                      width: 180,
                      child: Text(
                        e.notes ?? '—',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DashboardTypography.inter(
                            fontSize: 11.5, color: DashboardColors.textMuted),
                      ),
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  TextStyle get _headerStyle => DashboardTypography.poppins(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: DashboardColors.textLight,
      );

  // MODAL: RECORD ADVANCE / DIRECT PAYMENT

  void _showRecordAdvancePaymentDialog() {
    final amountCtrl = TextEditingController();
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
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(4),
            side: const BorderSide(color: Color(0x332A7A45)),
          ),
          title: Row(
            children: [
              const Icon(Icons.payment_rounded,
                  color: DashboardColors.positive),
              const SizedBox(width: 10),
              Text(
                'Record Vendor Payment / Advance',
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
                  'Record a direct payment or advance payment to $_activeVendorName. This automatically updates the vendor ledger and cash/bank account.',
                  style: DashboardTypography.inter(
                      fontSize: 12, color: DashboardColors.textMuted),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(
                      color: TekColors.textPrimary, fontWeight: FontWeight.bold),
                  decoration: const InputDecoration(
                    labelText: 'Payment Amount (₹) *',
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
                Text('Payment Mode *',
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
                        await PurchaseBillService.instance.recordAdvancePayment(
                          vendorKey: _activeVendorKey,
                          vendorName: _activeVendorName,
                          amount: amt,
                          paymentDate: payDate,
                          paymentMethod: method,
                          transactionReference: refCtrl.text.trim(),
                          notes: notesCtrl.text.trim().isNotEmpty
                              ? notesCtrl.text.trim()
                              : null,
                          staffId: 'staff_1',
                          staffName: 'Staff User',
                        );
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                          toast(context,
                              'Payment of ₹$amt recorded in vendor ledger');
                          setState(() {});
                        }
                      } catch (e) {
                        setD(() => submitting = false);
                        if (ctx.mounted)
                          toast(context, 'Failed: $e', error: true);
                      }
                    },
              child: submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : Text('Save Payment',
                      style: DashboardTypography.inter(
                          fontWeight: FontWeight.bold, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showRecordReturnDialog() async {
    final returnId = await PurchaseBillService.instance.generateReturnId();
    final amountCtrl = TextEditingController();
    final billRefCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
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
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0x262B62C4),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0x4D2B62C4)),
                  ),
                  child: Text(
                    'Vendor: $_activeVendorName • Return ID: $returnId',
                    style: DashboardTypography.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: DashboardColors.accent),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  style: const TextStyle(
                      color: TekColors.textPrimary, fontWeight: FontWeight.bold),
                  decoration: const InputDecoration(
                    labelText: 'Return Amount (₹) *',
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
                  controller: billRefCtrl,
                  style: const TextStyle(color: TekColors.textPrimary),
                  decoration: const InputDecoration(
                    labelText: 'Bill # / Reference (ബിൽ നമ്പർ / റഫറൻസ്)',
                    labelStyle: TextStyle(color: TekColors.textSecondary),
                    filled: true,
                    fillColor: Color(0x0A000000),
                    border: OutlineInputBorder(),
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
                      if (reasonCtrl.text.trim().isEmpty) {
                        toast(context, 'Enter a reason for the return',
                            error: true);
                        return;
                      }

                      setD(() => submitting = true);
                      try {
                        final amtPaise = (amt * 100).round();
                        await PurchaseBillService.instance.recordPurchaseReturn(
                          vendorKey: _activeVendorKey,
                          vendorName: _activeVendorName,
                          billNumber: billRefCtrl.text.trim().isNotEmpty
                              ? billRefCtrl.text.trim()
                              : null,
                          returnAmountPaise: amtPaise,
                          returnReference: returnId,
                          reason: reasonCtrl.text.trim(),
                          returnType: returnType,
                          staffId: AuthController.instance.uid,
                          staffName: AuthController.instance.name.isNotEmpty
                              ? AuthController.instance.name
                              : 'Owner',
                        );
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                          toast(context,
                              'Purchase return of ₹$amt recorded in vendor ledger');
                          setState(() {});
                        }
                      } catch (e) {
                        setD(() => submitting = false);
                        if (ctx.mounted) {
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
                  : Text('Save Return',
                      style: DashboardTypography.inter(
                          fontWeight: FontWeight.bold, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }
}
