import 'package:tekfix_erp_pos/theme/tek_tokens.dart';
import 'package:tekfix_erp_pos/ui/dashboard/stat_card.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../main.dart' show boxPurchaseBills;
import '../ui/dashboard/dashboard_tokens.dart';
import '../ui/tek_feedback.dart';
import 'manual_purchase_draft_service.dart';
import 'manual_purchase_entry_screen.dart';
import 'purchase_bill_details_screen.dart';
import 'purchase_bill_service.dart';
import 'bill_import/bill_import_screen.dart';
import 'purchase_models.dart';
import 'supplier_payments_screen.dart';
import 'vendor_ledger_screen.dart';

class PurchaseBillsDashboardView extends StatefulWidget {
  const PurchaseBillsDashboardView({super.key});

  @override
  State<PurchaseBillsDashboardView> createState() =>
      _PurchaseBillsDashboardViewState();
}

class _PurchaseBillsDashboardViewState
    extends State<PurchaseBillsDashboardView> {
  final _searchCtrl = TextEditingController();

  String _statusFilter = 'All';
  dynamic _selectedVendorKey;
  DateTimeRange? _selectedDateRange;
  String _dateRangePreset = 'All Time';
  int _vendorSubTab = 0; // 0 = Bills, 1 = Payment History

  int _currentPage = 0;
  static const int _pageSize = 15;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _clearFilters() {
    setState(() {
      _searchCtrl.clear();
      _statusFilter = 'All';
      _selectedVendorKey = null;
      _selectedDateRange = null;
      _dateRangePreset = 'All Time';
      _vendorSubTab = 0;
      _currentPage = 0;
    });
  }

  void _applyDatePreset(String preset) {
    final now = DateTime.now();
    setState(() {
      _dateRangePreset = preset;
      _currentPage = 0;
      switch (preset) {
        case 'Today':
          final start = DateTime(now.year, now.month, now.day);
          final end = DateTime(now.year, now.month, now.day, 23, 59, 59);
          _selectedDateRange = DateTimeRange(start: start, end: end);
          break;
        case 'This Week':
          final start = now.subtract(Duration(days: now.weekday - 1));
          final sDate = DateTime(start.year, start.month, start.day);
          _selectedDateRange = DateTimeRange(start: sDate, end: now);
          break;
        case 'This Month':
          final start = DateTime(now.year, now.month, 1);
          _selectedDateRange = DateTimeRange(start: start, end: now);
          break;
        default:
          _selectedDateRange = null;
          break;
      }
    });
  }

  // Advance Payment Modal

  void _showRecordAdvancePaymentDialog({dynamic preselectedVendorKey}) {
    final vendors = PurchaseBillService.instance.getVendors();
    dynamic selVendorKey = preselectedVendorKey;
    String selVendorName = '';
    if (preselectedVendorKey != null) {
      final found = vendors.cast<Map<String, dynamic>?>().firstWhere(
            (v) => v?['key'] == preselectedVendorKey,
            orElse: () => null,
          );
      if (found != null) {
        selVendorName = found['name']?.toString() ?? '';
      }
    }
    final amountCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String payMethod = 'Bank Transfer';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return AlertDialog(
            backgroundColor: const Color(0xFFF3EEE8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: const BorderSide(color: DashboardColors.borderHover),
            ),
            title: Row(
              children: [
                const Icon(Icons.outbox_rounded,
                    color: DashboardColors.positive),
                const SizedBox(width: 10),
                Text('Record Advance Payment to Vendor',
                    style: DashboardTypography.poppins(
                        fontSize: 18, fontWeight: FontWeight.w700)),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<dynamic>(
                      value: selVendorKey,
                      dropdownColor: const Color(0xFFF3EEE8),
                      style: const TextStyle(color: TekColors.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Select Vendor *',
                        labelStyle:
                            const TextStyle(color: DashboardColors.textMuted),
                        prefixIcon: const Icon(Icons.business_rounded,
                            color: DashboardColors.accent),
                        filled: true,
                        fillColor: Colors.black.withValues(alpha: 0.05),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide:
                              const BorderSide(color: DashboardColors.border),
                        ),
                      ),
                      items: vendors.map((v) {
                        return DropdownMenuItem<dynamic>(
                          value: v['key'],
                          child: Text('${v['name']} (${v['phone']})',
                              overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (k) {
                        final found = vendors.firstWhere((v) => v['key'] == k,
                            orElse: () => {});
                        setModalState(() {
                          selVendorKey = k;
                          selVendorName = found['name'] ?? '';
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: amountCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(color: TekColors.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Advance Amount (₹) *',
                        labelStyle:
                            const TextStyle(color: DashboardColors.textMuted),
                        prefixIcon: const Icon(Icons.currency_rupee_rounded,
                            color: DashboardColors.positive),
                        filled: true,
                        fillColor: Colors.black.withValues(alpha: 0.05),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide:
                              const BorderSide(color: DashboardColors.border),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: payMethod,
                      dropdownColor: const Color(0xFFF3EEE8),
                      style: const TextStyle(color: TekColors.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Payment Method',
                        labelStyle:
                            const TextStyle(color: DashboardColors.textMuted),
                        prefixIcon: const Icon(Icons.payment_rounded,
                            color: DashboardColors.accent),
                        filled: true,
                        fillColor: Colors.black.withValues(alpha: 0.05),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide:
                              const BorderSide(color: DashboardColors.border),
                        ),
                      ),
                      items: [
                        'Cash',
                        'UPI',
                        'Bank Transfer',
                        'Card',
                        'Cheque',
                        'Other'
                      ].map((m) {
                        return DropdownMenuItem<String>(
                            value: m, child: Text(m));
                      }).toList(),
                      onChanged: (v) {
                        if (v != null) setModalState(() => payMethod = v);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: refCtrl,
                      style: const TextStyle(color: TekColors.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Transaction Reference / Cheque No.',
                        labelStyle:
                            const TextStyle(color: DashboardColors.textMuted),
                        prefixIcon: const Icon(Icons.tag_rounded,
                            color: DashboardColors.accent),
                        filled: true,
                        fillColor: Colors.black.withValues(alpha: 0.05),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide:
                              const BorderSide(color: DashboardColors.border),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: notesCtrl,
                      maxLines: 2,
                      style: const TextStyle(color: TekColors.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'Notes / Remarks (Optional)',
                        labelStyle:
                            const TextStyle(color: DashboardColors.textMuted),
                        prefixIcon: const Icon(Icons.notes_rounded,
                            color: DashboardColors.accent),
                        filled: true,
                        fillColor: Colors.black.withValues(alpha: 0.05),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                          borderSide:
                              const BorderSide(color: DashboardColors.border),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel',
                    style: TextStyle(color: DashboardColors.textMuted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(foregroundColor: Colors.white, 
                  backgroundColor: TekColors.successFill,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4)),
                ),
                onPressed: () async {
                  if (selVendorKey == null) {
                    TekFeedback.error('Select a vendor');
                    return;
                  }
                  final amt = double.tryParse(amountCtrl.text) ?? 0.0;
                  if (amt <= 0) {
                    TekFeedback.error('Enter a valid amount');
                    return;
                  }

                  final auth =
                      Provider.of<AuthController>(context, listen: false);
                  try {
                    await PurchaseBillService.instance.recordAdvancePayment(
                      vendorKey: selVendorKey,
                      vendorName: selVendorName,
                      amount: amt,
                      paymentMethod: payMethod,
                      transactionReference: refCtrl.text.trim(),
                      notes: notesCtrl.text.trim(),
                      staffId: auth.uid,
                      staffName: auth.name.isNotEmpty ? auth.name : 'Owner',
                    );
                    Navigator.pop(ctx);
                    TekFeedback.success(
                        'Advance payment of ₹${amt.toStringAsFixed(2)} recorded for $selVendorName');
                  } catch (e) {
                    TekFeedback.error('$e');
                  }
                },
                child: const Text('Confirm Payment',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 0 = purchase bills, 1 = supplier payments.
  int _mainTab = 0;

  Widget _buildMainTabs() {
    Widget tab(int i, String label, IconData icon) {
      final sel = _mainTab == i;
      return InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => setState(() => _mainTab = i),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: sel ? DashboardColors.primaryBlue : DashboardColors.surface,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
                color: sel ? DashboardColors.accent : DashboardColors.border),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon,
                size: 18,
                color: sel ? TekColors.onPrimary : DashboardColors.textMuted),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(
                    color: sel ? TekColors.onPrimary : DashboardColors.textLight,
                    fontWeight: sel ? FontWeight.w700 : FontWeight.w500)),
          ]),
        ),
      );
    }

    return Wrap(spacing: 8, runSpacing: 8, children: [
      tab(0, 'പർച്ചേസ് ബില്ലുകൾ', Icons.receipt_long_rounded),
      tab(1, 'സപ്ലയർ പേയ്മെന്റ്', Icons.payments_rounded),
    ]);
  }

  // Build Main Dashboard

  @override
  Widget build(BuildContext context) {
    if (!Hive.isBoxOpen(boxPurchaseBills)) {
      return const Center(
        child: CircularProgressIndicator(color: DashboardColors.accent),
      );
    }

    final billsBox = Hive.box(boxPurchaseBills);

    return ValueListenableBuilder(
      valueListenable: billsBox.listenable(),
      builder: (context, Box box, _) {
        if (_mainTab == 1) {
          return Container(
            color: DashboardColors.bg,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: _buildMainTabs(),
                ),
                Expanded(
                  child: SupplierPaymentsScreen(
                      embedded: true, initialVendorKey: _selectedVendorKey),
                ),
              ],
            ),
          );
        }
        final metrics = PurchaseBillService.instance.getDashboardMetrics();
        final vendors = PurchaseBillService.instance.getVendors();

        // Filter bills
        // Deleted (voided) bills are hidden unless "Deleted" is chosen.
        final filteredBills = PurchaseBillService.instance
            .searchPurchaseBills(
              query: _searchCtrl.text,
              vendorKey: _selectedVendorKey,
              status: _statusFilter,
              startDate: _selectedDateRange?.start,
              endDate: _selectedDateRange?.end,
            )
            .where(
                (b) => _statusFilter == BillPaymentStatus.voided || !b.isVoided)
            .toList();

        final totalPages = (filteredBills.length / _pageSize).ceil();
        final startIndex = _currentPage * _pageSize;
        final endIndex =
            (startIndex + _pageSize).clamp(0, filteredBills.length);
        final pageBills = startIndex < filteredBills.length
            ? filteredBills.sublist(startIndex, endIndex)
            : <PurchaseBill>[];

        return Container(
          color: DashboardColors.bg,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(context),
                const SizedBox(height: 14),
                _buildMainTabs(),
                const SizedBox(height: 16),

                _buildSummaryCards(metrics),
                const SizedBox(height: 24),

                _buildFilterBar(vendors),
                const SizedBox(height: 16),

                // 3B. VENDOR SUMMARY & PROFILE CARD (When a vendor is selected)
                if (_selectedVendorKey != null) ...[
                  _buildVendorProfileCard(vendors, filteredBills),
                  const SizedBox(height: 16),
                ],

                // 4. BILLS TABLE OR PAYMENTS TABLE (Vendor sub-tab)
                if (_selectedVendorKey != null && _vendorSubTab == 1)
                  _buildVendorPaymentsTable()
                else
                  _buildBillsTable(pageBills, filteredBills.length),
                const SizedBox(height: 16),

                // 5. PAGINATION (for bills)
                if (_vendorSubTab == 0 && totalPages > 1)
                  _buildPagination(totalPages),
                const SizedBox(height: 40),
              ],
            ),
          ),
        );
      },
    );
  }

  // 1. Header

  Widget _buildHeader(BuildContext context) {
    final titleWidget = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: DashboardColors.primaryBlue,
            borderRadius: BorderRadius.circular(4),
          ),
          child: const Icon(Icons.receipt_long_rounded,
              color: TekColors.onPrimary, size: 24),
        ),
        const SizedBox(width: 14),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Purchase Bills & Vendor Payments',
                style: DashboardTypography.poppins(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'Manage supplier invoices, document uploads, inventory updates & vendor ledgers',
                style: DashboardTypography.inter(
                  fontSize: 12.5,
                  color: DashboardColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final buttonsWidget = Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: DashboardColors.positive,
            side: const BorderSide(color: DashboardColors.positive),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
          icon: const Icon(Icons.payments_rounded, size: 18),
          label: const Text('സപ്ലയർക്ക് പണം കൊടുക്കുക',
              style: TextStyle(fontWeight: FontWeight.w600)),
          onPressed: () => setState(() => _mainTab = 1),
        ),
        const SizedBox(width: 12),

        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: DashboardColors.accentSoft,
            side: const BorderSide(color: DashboardColors.accentSoft),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
          icon: const Icon(Icons.menu_book_rounded, size: 18),
          label: const Text('Vendor Ledgers',
              style: TextStyle(fontWeight: FontWeight.w600)),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const VendorLedgerScreen()),
            );
          },
        ),
        const SizedBox(width: 12),

        // Resume Draft Button (if draft exists)
        if (ManualPurchaseDraftService.instance.hasDraft()) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: DashboardColors.caution,
              side: const BorderSide(color: DashboardColors.caution),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4)),
            ),
            icon: const Icon(Icons.restore_rounded, size: 18),
            label: const Text('Resume Draft',
                style: TextStyle(fontWeight: FontWeight.w600)),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const ManualPurchaseEntryScreen()),
              );
            },
          ),
          const SizedBox(width: 12),
        ],

        // Choice A: [ Upload / Capture Bill ]
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: DashboardColors.accent,
            side: const BorderSide(color: DashboardColors.accent, width: 1.5),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
          icon: const Icon(Icons.document_scanner_rounded, size: 18),
          label: Text(
            'Upload Vendor Bill (ബിൽ അപ്‌ലോഡ്)',
            style: DashboardTypography.poppins(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: DashboardColors.accent,
            ),
          ),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const BillImportScreen(),
              ),
            );
          },
        ),
        const SizedBox(width: 12),

        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: DashboardColors.primaryBlue,
            foregroundColor: TekColors.onPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          ),
          icon: const Icon(Icons.edit_note_rounded,
              color: TekColors.onPrimary, size: 20),
          label: Text(
            'Manual Purchase Entry',
            style: DashboardTypography.poppins(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: TekColors.onPrimary,
            ),
          ),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const ManualPurchaseEntryScreen(),
              ),
            );
          },
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 1350) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleWidget,
              const SizedBox(height: 14),
              buttonsWidget,
            ],
          );
        }
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: titleWidget),
            const SizedBox(width: 16),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerRight,
                child: buttonsWidget,
              ),
            ),
          ],
        );
      },
    );
  }

  // 2. Summary Metric Cards (9 Cards)

  Widget _buildSummaryCards(Map<String, dynamic> m) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = (constraints.maxWidth - (8 * 14)) / 9;
        final safeWidth = cardWidth < 140 ? 140.0 : cardWidth;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              TekStatBox('Total Bills', '${m['totalBills'] ?? 0}',
                  note: 'All saved bills',
                  width: safeWidth,
                  onTap: () => setState(() {
                        _statusFilter = 'All';
                        _currentPage = 0;
                      }),
                  selected: _statusFilter == 'All'),
              const SizedBox(width: 12),
              TekStatBox('Total Value',
                  '₹${(m['totalPurchaseValue'] ?? 0.0).toStringAsFixed(0)}',
                  note: 'Gross purchases', width: safeWidth),
              const SizedBox(width: 12),
              TekStatBox('Total Paid',
                  '₹${(m['totalPaid'] ?? 0.0).toStringAsFixed(0)}',
                  note: 'Disbursed to vendors', width: safeWidth),
              const SizedBox(width: 12),
              TekStatBox('Outstanding Payables',
                  '₹${(m['totalOutstanding'] ?? 0.0).toStringAsFixed(0)}',
                  note: 'Debt due to suppliers', width: safeWidth),
              const SizedBox(width: 12),
              TekStatBox('Fully Paid', '${m['fullyPaidBills'] ?? 0}',
                  note: 'Tap to filter',
                  width: safeWidth,
                  onTap: () => setState(() {
                        _statusFilter = _statusFilter == BillPaymentStatus.paid
                            ? 'All'
                            : BillPaymentStatus.paid;
                        _currentPage = 0;
                      }),
                  selected: _statusFilter == BillPaymentStatus.paid),
              const SizedBox(width: 12),
              TekStatBox('Partially Paid', '${m['partiallyPaidBills'] ?? 0}',
                  note: 'Tap to filter',
                  width: safeWidth,
                  onTap: () => setState(() {
                        _statusFilter =
                            _statusFilter == BillPaymentStatus.partiallyPaid
                                ? 'All'
                                : BillPaymentStatus.partiallyPaid;
                        _currentPage = 0;
                      }),
                  selected: _statusFilter == BillPaymentStatus.partiallyPaid),
              const SizedBox(width: 12),
              TekStatBox('Unpaid Bills', '${m['unpaidBills'] ?? 0}',
                  note: 'Tap to filter unpaid',
                  width: safeWidth,
                  onTap: () => setState(() {
                        _statusFilter =
                            _statusFilter == BillPaymentStatus.unpaid
                                ? 'All'
                                : BillPaymentStatus.unpaid;
                        _currentPage = 0;
                      }),
                  selected: _statusFilter == BillPaymentStatus.unpaid),
              const SizedBox(width: 12),
              TekStatBox('Uploaded Today', '${m['billsUploadedToday'] ?? 0}',
                  note: 'New entries today',
                  width: safeWidth,
                  onTap: () => setState(() {
                        _dateRangePreset =
                            _dateRangePreset == 'Today' ? 'All Time' : 'Today';
                        _applyDatePreset(_dateRangePreset);
                        _currentPage = 0;
                      }),
                  selected: _dateRangePreset == 'Today'),
              const SizedBox(width: 12),
              TekStatBox('This Month',
                  '₹${(m['purchasesThisMonth'] ?? 0.0).toStringAsFixed(0)}',
                  note: 'Current month total',
                  width: safeWidth,
                  onTap: () => setState(() {
                        _dateRangePreset = _dateRangePreset == 'This Month'
                            ? 'All Time'
                            : 'This Month';
                        _applyDatePreset(_dateRangePreset);
                        _currentPage = 0;
                      }),
                  selected: _dateRangePreset == 'This Month'),
            ],
          ),
        );
      },
    );
  }

  // 3. Filter Bar

  Widget _buildFilterBar(List<Map<String, dynamic>> vendors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0x14000000)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: TextField(
              controller: _searchCtrl,
              style: const TextStyle(color: TekColors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                hintText:
                    'Search by Bill #, Invoice #, Vendor Name, or Item Name...',
                hintStyle: const TextStyle(
                    color: DashboardColors.textMuted, fontSize: 13),
                prefixIcon: const Icon(Icons.search_rounded,
                    color: DashboardColors.accent, size: 18),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded,
                            size: 16, color: DashboardColors.textMuted),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _currentPage = 0);
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.black.withValues(alpha: 0.04),
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (_) => setState(() => _currentPage = 0),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: DropdownButtonFormField<dynamic>(
              isExpanded: true,
              value: _selectedVendorKey,
              dropdownColor: const Color(0xFFF3EEE8),
              style: const TextStyle(color: TekColors.textPrimary, fontSize: 13),
              decoration: InputDecoration(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                filled: true,
                fillColor: Colors.black.withValues(alpha: 0.04),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                  borderSide: BorderSide.none,
                ),
              ),
              hint: const Text('All Vendors',
                  style: TextStyle(
                      color: DashboardColors.textMuted, fontSize: 13)),
              items: [
                const DropdownMenuItem<dynamic>(
                  value: null,
                  child: Text('All Vendors'),
                ),
                ...vendors.map((v) {
                  return DropdownMenuItem<dynamic>(
                    value: v['key'],
                    child: Text(v['name'], overflow: TextOverflow.ellipsis),
                  );
                }),
              ],
              onChanged: (k) => setState(() {
                _selectedVendorKey = k;
                _currentPage = 0;
              }),
            ),
          ),
          const SizedBox(width: 12),
          DropdownButton<String>(
            value: _statusFilter,
            dropdownColor: const Color(0xFFF3EEE8),
            style: const TextStyle(color: TekColors.textPrimary, fontSize: 13),
            underline: const SizedBox(),
            items: [
              'All',
              BillPaymentStatus.paid,
              BillPaymentStatus.partiallyPaid,
              BillPaymentStatus.unpaid,
              BillPaymentStatus.draft,
              BillPaymentStatus.voided,
            ].map<DropdownMenuItem<String>>((s) {
              return DropdownMenuItem<String>(
                  value: s,
                  child: Text(s == BillPaymentStatus.voided
                      ? 'Status: Deleted (ഡിലീറ്റ് ചെയ്തവ)'
                      : 'Status: $s'));
            }).toList(),
            onChanged: (val) {
              if (val != null) {
                setState(() {
                  _statusFilter = val;
                  _currentPage = 0;
                });
              }
            },
          ),
          const SizedBox(width: 12),
          DropdownButton<String>(
            value: _dateRangePreset,
            dropdownColor: const Color(0xFFF3EEE8),
            style: const TextStyle(color: TekColors.textPrimary, fontSize: 13),
            underline: const SizedBox(),
            items: ['All Time', 'Today', 'This Week', 'This Month', 'Custom']
                .map((p) {
              return DropdownMenuItem(value: p, child: Text(p));
            }).toList(),
            onChanged: (val) async {
              if (val == 'Custom') {
                final range = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(const Duration(days: 30)),
                );
                if (range != null) {
                  setState(() {
                    _dateRangePreset = 'Custom';
                    _selectedDateRange = range;
                    _currentPage = 0;
                  });
                }
              } else if (val != null) {
                _applyDatePreset(val);
              }
            },
          ),
          const SizedBox(width: 12),
          IconButton(
            icon: const Icon(Icons.refresh_rounded,
                color: DashboardColors.accent, size: 20),
            tooltip: 'Reset Filters',
            onPressed: _clearFilters,
          ),
        ],
      ),
    );
  }

  // 3B. Vendor Profile & Drill-down Card (Vyapar-like tracking)

  Widget _buildVendorProfileCard(
      List<Map<String, dynamic>> vendors, List<PurchaseBill> filteredBills) {
    final vendor = vendors.cast<Map<String, dynamic>?>().firstWhere(
          (v) => v?['key'] == _selectedVendorKey,
          orElse: () => null,
        );

    final vendorName = vendor?['name']?.toString() ?? 'Selected Vendor';
    final vendorPhone = vendor?['phone']?.toString() ?? '';
    final vendorGst = vendor?['gst']?.toString() ?? '';
    final vendorAddress = vendor?['address']?.toString() ?? '';

    final summary =
        PurchaseBillService.instance.getVendorSummary(_selectedVendorKey);
    final statement = PurchaseBillService.instance
        .getVendorPaymentStatement(_selectedVendorKey);
    final vendorPayments = statement['payments'] as List<VendorPaymentRecord>;

    final billsCount = summary['billsCount'] as int? ?? filteredBills.length;
    final totalPurchases = summary['totalPurchases'] as double? ?? 0.0;
    final totalPaid = statement['totalPaid'] as double;
    final totalReturns = statement['totalReturns'] as double;
    final balance = statement['balance'] as double;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFF3EEE8),
        borderRadius: BorderRadius.circular(4),
        border:
            Border.all(color: DashboardColors.accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Vendor Header info & action buttons
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: DashboardColors.primaryBlue,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Center(
                  child: Text(
                    vendorName.isNotEmpty ? vendorName[0].toUpperCase() : 'V',
                    style: const TextStyle(
                      color: TekColors.onPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            vendorName,
                            style: DashboardTypography.poppins(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: TekColors.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color:
                                DashboardColors.accent.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                color: DashboardColors.accent
                                    .withValues(alpha: 0.3)),
                          ),
                          child: const Text(
                            'SUPPLIER',
                            style: TextStyle(
                              color: DashboardColors.accent,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        if (vendorPhone.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.phone_rounded,
                                  size: 13, color: DashboardColors.textMuted),
                              const SizedBox(width: 4),
                              Text(vendorPhone,
                                  style: const TextStyle(
                                      color: DashboardColors.textMuted,
                                      fontSize: 12)),
                            ],
                          ),
                        if (vendorGst.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.badge_rounded,
                                  size: 13, color: DashboardColors.accent),
                              const SizedBox(width: 4),
                              Text('GSTIN: $vendorGst',
                                  style: const TextStyle(
                                      color: DashboardColors.accent,
                                      fontSize: 12)),
                            ],
                          ),
                        if (vendorAddress.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.location_on_rounded,
                                  size: 13, color: DashboardColors.textMuted),
                              const SizedBox(width: 4),
                              Text(vendorAddress,
                                  style: const TextStyle(
                                      color: DashboardColors.textMuted,
                                      fontSize: 12)),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Action buttons for vendor
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          DashboardColors.accentSoft.withValues(alpha: 0.15),
                      foregroundColor: DashboardColors.accentSoft,
                      side: const BorderSide(color: DashboardColors.accentSoft),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                    ),
                    icon: const Icon(Icons.menu_book_rounded, size: 16),
                    label: const Text('View Full Ledger',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 12)),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => VendorLedgerScreen(
                            vendorKey: _selectedVendorKey,
                            vendorName: vendorName,
                          ),
                        ),
                      );
                    },
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          DashboardColors.positive.withValues(alpha: 0.15),
                      foregroundColor: DashboardColors.positive,
                      side: const BorderSide(color: DashboardColors.positive),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                    ),
                    icon: const Icon(Icons.payment_rounded, size: 16),
                    label: const Text('പണം കൊടുക്കുക',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 12)),
                    onPressed: () => setState(() => _mainTab = 1),
                  ),
                  // New Bill for Vendor button
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          DashboardColors.accent.withValues(alpha: 0.15),
                      foregroundColor: DashboardColors.accent,
                      side: const BorderSide(color: DashboardColors.accent),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                    ),
                    icon:
                        const Icon(Icons.add_circle_outline_rounded, size: 16),
                    label: const Text('+ New Bill',
                        style: TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 12)),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ManualPurchaseEntryScreen(
                            initialVendorKey: _selectedVendorKey,
                            initialVendorName: vendorName,
                          ),
                        ),
                      );
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded,
                        color: DashboardColors.textMuted, size: 18),
                    tooltip: 'Clear vendor filter',
                    onPressed: () {
                      setState(() {
                        _selectedVendorKey = null;
                        _vendorSubTab = 0;
                        _currentPage = 0;
                      });
                    },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(color: DashboardColors.borderHover, height: 1),
          const SizedBox(height: 14),

          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              _buildVendorKpiPill('Total Bills', '$billsCount',
                  Icons.receipt_rounded, DashboardColors.accent),
              _buildVendorKpiPill(
                  'Purchases',
                  '₹${NumberFormat('#,##0.00').format(totalPurchases)}',
                  Icons.shopping_bag_rounded,
                  DashboardColors.positive),
              _buildVendorKpiPill(
                  'ആകെ കൊടുത്തത്',
                  '₹${NumberFormat('#,##0.00').format(totalPaid)}',
                  Icons.check_circle_outline_rounded,
                  DashboardColors.positive),
              if (totalReturns > 0)
                _buildVendorKpiPill(
                    'റിട്ടേൺ',
                    '₹${NumberFormat('#,##0.00').format(totalReturns)}',
                    Icons.undo_rounded,
                    DashboardColors.accentSoft),
              _buildVendorKpiPill(
                balance < 0 ? 'അഡ്വാൻസ് ഉണ്ട്' : 'ഇനി കൊടുക്കാനുള്ളത്',
                '₹${NumberFormat('#,##0.00').format(balance.abs())}',
                Icons.pending_actions_rounded,
                balance > 0
                    ? DashboardColors.alertOrange
                    : DashboardColors.positive,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Row 3: Sub-tab toggle (Bills vs Payment History)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildVendorSubTabButton(
                index: 0,
                title: 'Purchase Bills ($billsCount)',
                icon: Icons.receipt_long_rounded,
              ),
              _buildVendorSubTabButton(
                index: 1,
                title: 'പണം കൊടുത്തത് / Payments (${vendorPayments.length})',
                icon: Icons.history_rounded,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVendorKpiPill(
      String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title,
                  style: const TextStyle(
                      color: DashboardColors.textMuted, fontSize: 10)),
              Text(value,
                  style: DashboardTypography.poppins(
                      fontSize: 14, fontWeight: FontWeight.w700, color: color)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVendorSubTabButton({
    required int index,
    required String title,
    required IconData icon,
  }) {
    final isSel = _vendorSubTab == index;
    return InkWell(
      onTap: () => setState(() => _vendorSubTab = index),
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSel
              ? DashboardColors.accent.withValues(alpha: 0.2)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: isSel
                ? DashboardColors.accent
                : Colors.black.withValues(alpha: 0.1),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 15,
                color:
                    isSel ? DashboardColors.accent : DashboardColors.textMuted),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                color: isSel ? TekColors.textPrimary : DashboardColors.textMuted,
                fontSize: 12,
                fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVendorPaymentsTable() {
    final payments = PurchaseBillService.instance
            .getVendorPaymentStatement(_selectedVendorKey)['payments']
        as List<VendorPaymentRecord>;
    if (payments.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 40),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.02),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0x14000000)),
        ),
        child: Center(
          child: Column(
            children: [
              const Icon(Icons.payment_rounded,
                  size: 48, color: DashboardColors.textMuted),
              const SizedBox(height: 12),
              const Text('No payment vouchers recorded for this vendor yet.',
                  style: TextStyle(
                      color: DashboardColors.textMuted, fontSize: 14)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: DashboardColors.positive,
                  side: const BorderSide(color: DashboardColors.positive),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4)),
                ),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Record Payment Now'),
                onPressed: () => _showRecordAdvancePaymentDialog(
                    preselectedVendorKey: _selectedVendorKey),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0x14000000)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text(
                  'പണം കൊടുത്ത തീയതികൾ (${payments.length})',
                  style: DashboardTypography.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: TekColors.textPrimary,
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: DashboardColors.primaryBlue,
                    foregroundColor: TekColors.onPrimary,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4)),
                  ),
                  icon: const Icon(Icons.add_rounded,
                      size: 16, color: Colors.white),
                  label: const Text('Record Payment',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                  onPressed: () => _showRecordAdvancePaymentDialog(
                      preselectedVendorKey: _selectedVendorKey),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowColor:
                  WidgetStateProperty.all(Colors.black.withValues(alpha: 0.04)),
              columns: const [
                DataColumn(
                    label: Text('DATE',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: DashboardColors.textMuted))),
                DataColumn(
                    label: Text('TYPE',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: DashboardColors.textMuted))),
                DataColumn(
                    label: Text('PAYMENT REF',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: DashboardColors.textMuted))),
                DataColumn(
                    label: Text('BILL #',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: DashboardColors.textMuted))),
                DataColumn(
                    label: Text('METHOD',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: DashboardColors.textMuted))),
                DataColumn(
                    label: Text('AMOUNT (₹)',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: DashboardColors.textMuted))),
                DataColumn(
                    label: Text('NOTES',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: DashboardColors.textMuted))),
                DataColumn(
                    label: Text('RECORDED BY',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: DashboardColors.textMuted))),
              ],
              rows: payments.map((p) {
                return DataRow(
                  cells: [
                    DataCell(Text(
                        DateFormat('dd MMM yyyy').format(p.paymentDate),
                        style: const TextStyle(
                            color: TekColors.textPrimary, fontSize: 12.5))),
                    DataCell(Text(PurchaseBillService.paymentKind(p),
                        style: TextStyle(
                            color: p.isReturn
                                ? DashboardColors.accentSoft
                                : TekColors.textSecondary,
                            fontSize: 12))),
                    DataCell(Text(
                        p.transactionReference.isNotEmpty
                            ? p.transactionReference
                            : p.paymentId,
                        style: const TextStyle(
                            color: DashboardColors.accent,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600))),
                    DataCell(Text(p.billNumber.isNotEmpty ? p.billNumber : '—',
                        style: const TextStyle(
                            color: TekColors.textSecondary, fontSize: 12))),
                    DataCell(Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(p.paymentMethod,
                          style: const TextStyle(
                              color: TekColors.textPrimary, fontSize: 11.5)),
                    )),
                    DataCell(Text(
                        '₹${NumberFormat('#,##0.00').format(p.amount)}',
                        style: TextStyle(
                            color: p.isReturn
                                ? DashboardColors.accentSoft
                                : DashboardColors.positive,
                            fontSize: 13,
                            fontWeight: FontWeight.w700))),
                    DataCell(Text(p.notes ?? '—',
                        style: const TextStyle(
                            color: DashboardColors.textMuted, fontSize: 12))),
                    DataCell(Text(p.recordedByName,
                        style: const TextStyle(
                            color: DashboardColors.textDarkMuted,
                            fontSize: 11.5))),
                  ],
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  // 4. Bills Table

  Widget _buildBillsTable(List<PurchaseBill> bills, int totalCount) {
    if (bills.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 60),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.02),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0x14000000)),
        ),
        child: Center(
          child: Column(
            children: [
              const Icon(Icons.receipt_long_outlined,
                  size: 54, color: DashboardColors.textMuted),
              const SizedBox(height: 14),
              const Text('No purchase bills found matching your criteria',
                  style: TextStyle(
                      color: TekColors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              const Text(
                  'Upload a new purchase bill or adjust search/filter settings',
                  style: TextStyle(
                      color: DashboardColors.textMuted, fontSize: 13)),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: DashboardColors.accent,
                      side: const BorderSide(color: DashboardColors.accent),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                    ),
                    icon: const Icon(Icons.document_scanner_rounded, size: 18),
                    label: const Text('Upload Vendor Bill (ബിൽ അപ്‌ലോഡ്)',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const BillImportScreen(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 14),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: DashboardColors.primaryBlue,
                      foregroundColor: TekColors.onPrimary,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 12),
                    ),
                    icon: const Icon(Icons.edit_note_rounded, size: 18),
                    label: const Text('Manual Purchase Entry',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ManualPurchaseEntryScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final isNarrow = MediaQuery.of(context).size.width < 768;
    if (isNarrow) {
      return _buildBillsCardList(bills);
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: const Color(0x14000000)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowColor:
                WidgetStateProperty.all(Colors.black.withValues(alpha: 0.06)),
            dataRowColor: WidgetStateProperty.all(Colors.transparent),
            columnSpacing: 24,
            columns: const [
              DataColumn(
                  label: Text('Bill #',
                      style: TextStyle(
                          color: TekColors.textPrimary, fontWeight: FontWeight.bold))),
              DataColumn(
                  label: Text('Vendor Details',
                      style: TextStyle(
                          color: TekColors.textPrimary, fontWeight: FontWeight.bold))),
              DataColumn(
                  label: Text('Invoice #',
                      style: TextStyle(
                          color: TekColors.textPrimary, fontWeight: FontWeight.bold))),
              DataColumn(
                  label: Text('Purchase Date',
                      style: TextStyle(
                          color: TekColors.textPrimary, fontWeight: FontWeight.bold))),
              DataColumn(
                  label: Text('Grand Total',
                      style: TextStyle(
                          color: TekColors.textPrimary, fontWeight: FontWeight.bold))),
              DataColumn(
                  label: Text('Paid',
                      style: TextStyle(
                          color: DashboardColors.positive,
                          fontWeight: FontWeight.bold))),
              DataColumn(
                  label: Text('Balance Due',
                      style: TextStyle(
                          color: DashboardColors.alertOrange,
                          fontWeight: FontWeight.bold))),
              DataColumn(
                  label: Text('Payment Status',
                      style: TextStyle(
                          color: TekColors.textPrimary, fontWeight: FontWeight.bold))),
              DataColumn(
                  label: Text('Items',
                      style: TextStyle(
                          color: TekColors.textPrimary, fontWeight: FontWeight.bold))),
              DataColumn(
                  label: Text('Attachment',
                      style: TextStyle(
                          color: TekColors.textPrimary, fontWeight: FontWeight.bold))),
              DataColumn(
                  label: Text('Actions',
                      style: TextStyle(
                          color: TekColors.textPrimary, fontWeight: FontWeight.bold))),
            ],
            rows: bills.map((b) {
              return DataRow(
                onSelectChanged: (_) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          PurchaseBillDetailsScreen(billKey: b.key, bill: b),
                    ),
                  ).then((_) {
                    if (mounted) setState(() {});
                  });
                },
                cells: [
                  DataCell(
                    InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PurchaseBillDetailsScreen(
                                billKey: b.key, bill: b),
                          ),
                        ).then((_) {
                          if (mounted) setState(() {});
                        });
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            b.billNumber,
                            style: const TextStyle(
                              color: DashboardColors.accent,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 3),
                          _buildSourceChip(b.entrySource),
                        ],
                      ),
                    ),
                  ),
                  DataCell(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(b.vendorName,
                            style: const TextStyle(
                                color: TekColors.textPrimary,
                                fontWeight: FontWeight.w600)),
                        if (b.vendorPhone.isNotEmpty)
                          Text(b.vendorPhone,
                              style: const TextStyle(
                                  color: DashboardColors.textMuted,
                                  fontSize: 11)),
                      ],
                    ),
                  ),
                  DataCell(Text(b.vendorInvoiceNumber,
                      style: const TextStyle(color: TekColors.textPrimary))),
                  DataCell(
                    Text(
                      DateFormat('dd MMM yyyy, hh:mm a').format(b.purchaseDate),
                      style: const TextStyle(
                          color: DashboardColors.textLight, fontSize: 12),
                    ),
                  ),
                  DataCell(
                    Text('₹${b.grandTotal.toStringAsFixed(2)}',
                        style: const TextStyle(
                            color: TekColors.textPrimary, fontWeight: FontWeight.bold)),
                  ),
                  DataCell(
                    Text('₹${b.paidAmount.toStringAsFixed(2)}',
                        style: const TextStyle(
                            color: DashboardColors.positive,
                            fontWeight: FontWeight.bold)),
                  ),
                  DataCell(
                    Text('₹${b.balanceDue.toStringAsFixed(2)}',
                        style: TextStyle(
                          color: b.balanceDue > 0
                              ? DashboardColors.alertOrange
                              : DashboardColors.positive,
                          fontWeight: FontWeight.bold,
                        )),
                  ),
                  DataCell(_buildStatusBadge(b.paymentStatus)),
                  DataCell(
                    Text('${b.items.length} items (${b.totalQuantity} units)',
                        style: const TextStyle(
                            color: DashboardColors.textLight, fontSize: 12)),
                  ),
                  DataCell(
                    b.attachment != null
                        ? Icon(
                            b.attachment!.isPdf
                                ? Icons.picture_as_pdf_rounded
                                : Icons.image_rounded,
                            size: 18,
                            color: b.attachment!.isPdf
                                ? const Color(0xFFB93A33)
                                : DashboardColors.accent,
                          )
                        : const Text('-',
                            style: TextStyle(color: DashboardColors.textMuted)),
                  ),
                  DataCell(
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_note_rounded,
                              color: DashboardColors.caution, size: 20),
                          tooltip: 'Edit Bill',
                          onPressed: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    ManualPurchaseEntryScreen(editBill: b),
                              ),
                            );
                            if (mounted) setState(() {});
                          },
                        ),

                        IconButton(
                          icon: const Icon(Icons.visibility_rounded,
                              color: DashboardColors.accent, size: 18),
                          tooltip: 'View Details',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PurchaseBillDetailsScreen(
                                    billKey: b.key, bill: b),
                              ),
                            ).then((_) {
                              if (mounted) setState(() {});
                            });
                          },
                        ),

                        IconButton(
                          icon: const Icon(Icons.menu_book_rounded,
                              color: DashboardColors.accentSoft, size: 18),
                          tooltip: 'View Vendor Ledger',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => VendorLedgerScreen(
                                    vendorKey: b.vendorKey,
                                    vendorName: b.vendorName),
                              ),
                            );
                          },
                        ),

                        // Delete (owner, not already deleted)
                        if (!b.isVoided && AuthController.instance.isOwner)
                          IconButton(
                            key: ValueKey('bill-delete-${b.billNumber}'),
                            icon: const Icon(Icons.delete_outline_rounded,
                                color: DashboardColors.alertRed, size: 19),
                            tooltip: 'ബിൽ ഡിലീറ്റ് ചെയ്യുക',
                            onPressed: () => _deleteBill(b),
                          ),
                      ],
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

  /// Deletes one bill (owner): stock and supplier balance are reversed,
  /// money already paid stays as an advance with the supplier. The bill is
  /// kept as "Deleted" for the record.
  Future<void> _deleteBill(PurchaseBill b) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFFFFF),
        title: const Text('ബിൽ ഡിലീറ്റ് ചെയ്യണോ?',
            style: TextStyle(color: TekColors.textPrimary)),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${b.billNumber} • ${b.vendorName}\n'
                'Supplier bill: ${b.vendorInvoiceNumber} • '
                '₹${b.grandTotal.toStringAsFixed(2)}',
                style: const TextStyle(
                    color: TekColors.textPrimary, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              const Text(
                '• ഈ ബില്ലിലെ സാധനങ്ങൾ സ്റ്റോക്കിൽ നിന്ന് കുറയും.\n'
                '• സപ്ലയർക്ക് കൊടുക്കാനുള്ള ബാക്കി കുറയും.\n'
                '• കൊടുത്ത പണം സപ്ലയറുടെ അഡ്വാൻസായി നിൽക്കും.\n'
                '• ബിൽ "Deleted" ആയി രേഖയിൽ സൂക്ഷിക്കും.',
                style: TextStyle(color: TekColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('bill-delete-reason'),
                controller: reason,
                style: const TextStyle(color: TekColors.textPrimary),
                decoration: const InputDecoration(
                  labelText: 'കാരണം (ഉദാ: ഡബിൾ എൻട്രി)',
                  labelStyle: TextStyle(color: TekColors.textSecondary),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child:
                  const Text('വേണ്ട', style: TextStyle(color: TekColors.textSecondary))),
          FilledButton(
            key: const ValueKey('bill-delete-confirm'),
            style: FilledButton.styleFrom(foregroundColor: Colors.white, 
                backgroundColor: DashboardColors.alertRed),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ഡിലീറ്റ് ചെയ്യുക'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final auth = AuthController.instance;
    try {
      await PurchaseBillService.instance.deletePurchaseBill(
        b.key,
        reason: reason.text.trim().isEmpty
            ? 'Deleted from bills list'
            : reason.text.trim(),
        staffId: auth.uid,
        staffName: auth.name.isNotEmpty ? auth.name : 'Owner',
      );
      TekFeedback.success('ബിൽ ${b.billNumber} ഡിലീറ്റ് ചെയ്തു');
      if (mounted) setState(() {});
    } catch (e) {
      TekFeedback.error('ഡിലീറ്റ് ചെയ്യാനായില്ല: $e');
    }
  }

  Widget _buildBillsCardList(List<PurchaseBill> bills) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: bills.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final b = bills[index];
        return InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    PurchaseBillDetailsScreen(billKey: b.key, bill: b),
              ),
            ).then((_) {
              if (mounted) setState(() {});
            });
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0x14000000)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Text(
                          b.billNumber,
                          style: const TextStyle(
                            color: DashboardColors.accent,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildSourceChip(b.entrySource),
                      ],
                    ),
                    _buildStatusBadge(b.paymentStatus),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.vendorName,
                            style: const TextStyle(
                              color: TekColors.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                          if (b.vendorInvoiceNumber.isNotEmpty)
                            Text(
                              'Inv: ${b.vendorInvoiceNumber}',
                              style: const TextStyle(
                                color: DashboardColors.textMuted,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      DateFormat('dd MMM yyyy').format(b.purchaseDate),
                      style: const TextStyle(
                          color: DashboardColors.textLight, fontSize: 12),
                    ),
                  ],
                ),
                const Divider(color: Color(0x14000000), height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Grand Total',
                            style: TextStyle(
                                color: DashboardColors.textMuted,
                                fontSize: 11)),
                        Text('₹${b.grandTotal.toStringAsFixed(2)}',
                            style: const TextStyle(
                                color: TekColors.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 14)),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const Text('Paid',
                            style: TextStyle(
                                color: DashboardColors.textMuted,
                                fontSize: 11)),
                        Text('₹${b.paidAmount.toStringAsFixed(2)}',
                            style: const TextStyle(
                                color: DashboardColors.positive,
                                fontWeight: FontWeight.bold,
                                fontSize: 14)),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text('Balance Due',
                            style: TextStyle(
                                color: DashboardColors.textMuted,
                                fontSize: 11)),
                        Text(
                          '₹${b.balanceDue.toStringAsFixed(2)}',
                          style: TextStyle(
                            color: b.balanceDue > 0
                                ? DashboardColors.alertOrange
                                : DashboardColors.positive,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DashboardColors.caution,
                        side: const BorderSide(color: DashboardColors.caution),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        minimumSize: const Size(0, 30),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4)),
                      ),
                      icon: const Icon(Icons.edit_note_rounded, size: 16),
                      label: const Text('Edit',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold)),
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                ManualPurchaseEntryScreen(editBill: b),
                          ),
                        );
                        if (mounted) setState(() {});
                      },
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: DashboardColors.accent,
                        side: const BorderSide(color: DashboardColors.accent),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        minimumSize: const Size(0, 30),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4)),
                      ),
                      icon: const Icon(Icons.visibility_rounded, size: 16),
                      label: const Text('Details',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold)),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PurchaseBillDetailsScreen(
                                billKey: b.key, bill: b),
                          ),
                        ).then((_) {
                          if (mounted) setState(() {});
                        });
                      },
                    ),
                    if (!b.isVoided && AuthController.instance.isOwner)
                      IconButton(
                        key: ValueKey('bill-delete-card-${b.billNumber}'),
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_outline_rounded,
                            color: DashboardColors.alertRed, size: 20),
                        tooltip: 'ബിൽ ഡിലീറ്റ് ചെയ്യുക',
                        onPressed: () => _deleteBill(b),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 5. Pagination

  Widget _buildPagination(int totalPages) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(
          'Page ${_currentPage + 1} of $totalPages',
          style:
              const TextStyle(color: DashboardColors.textMuted, fontSize: 13),
        ),
        const SizedBox(width: 14),
        IconButton(
          icon: const Icon(Icons.chevron_left_rounded, color: TekColors.textPrimary),
          onPressed:
              _currentPage > 0 ? () => setState(() => _currentPage--) : null,
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right_rounded, color: TekColors.textPrimary),
          onPressed: _currentPage < totalPages - 1
              ? () => setState(() => _currentPage++)
              : null,
        ),
      ],
    );
  }

  // Helper Widgets

  Widget _buildStatusBadge(String status) {
    Color bg;
    Color border;
    Color text;

    if (BillPaymentStatus.isPaid(status)) {
      bg = DashboardColors.positive.withValues(alpha: 0.15);
      border = DashboardColors.positive;
      text = DashboardColors.positive;
    } else if (BillPaymentStatus.isPartial(status)) {
      bg = DashboardColors.accent.withValues(alpha: 0.15);
      border = DashboardColors.accent;
      text = DashboardColors.accent;
    } else if (BillPaymentStatus.isDraft(status)) {
      bg = DashboardColors.caution.withValues(alpha: 0.15);
      border = DashboardColors.caution;
      text = DashboardColors.caution;
    } else {
      bg = DashboardColors.alertOrange.withValues(alpha: 0.15);
      border = DashboardColors.alertOrange;
      text = DashboardColors.alertOrange;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: border),
      ),
      child: Text(
        status.toUpperCase(),
        style:
            TextStyle(color: text, fontWeight: FontWeight.bold, fontSize: 11),
      ),
    );
  }

  Widget _buildSourceChip(String source) {
    final isManual = source == EntrySource.manual;
    final color =
        isManual ? DashboardColors.positive : DashboardColors.accentSoft;
    final label = isManual ? 'Manual' : 'Auto';
    final icon =
        isManual ? Icons.edit_note_rounded : Icons.document_scanner_rounded;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: color),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
