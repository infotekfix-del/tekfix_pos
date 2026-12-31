import 'package:tekfix_erp_pos/theme/tek_tokens.dart';
import 'package:tekfix_erp_pos/ui/dashboard/stat_card.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../auth/auth_controller.dart';
import '../main.dart' show boxReturns, toast;
import '../ui/dashboard/dashboard_tokens.dart';
import 'return_models.dart';
import 'return_service.dart';
import 'customer_returns_screen.dart';
import 'return_details_screen.dart';

/// Main Hub & Owner/Staff Dashboard for Customer Returns, Warranty & Vendor Tracking.
/// Features 10 KPI summary cards, multi-field search, filters, follow-up alerts,
/// and live database reactivity.
class ReturnsDashboardView extends StatefulWidget {
  const ReturnsDashboardView({super.key});

  @override
  State<ReturnsDashboardView> createState() => _ReturnsDashboardViewState();
}

class _ReturnsDashboardViewState extends State<ReturnsDashboardView> {
  final _searchCtrl = TextEditingController();
  final _shortDateFormat = DateFormat('dd MMM yyyy');

  String _searchQuery = '';
  String? _selectedCardFilter;
  String _selectedVendor = 'All Vendors';
  String _selectedReturnStatus = 'All Statuses';
  String _selectedVendorStatus = 'All Vendor Statuses';
  DateTime? _startDate;
  DateTime? _endDate;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _resetFilters() {
    setState(() {
      _searchCtrl.clear();
      _searchQuery = '';
      _selectedCardFilter = null;
      _selectedVendor = 'All Vendors';
      _selectedReturnStatus = 'All Statuses';
      _selectedVendorStatus = 'All Vendor Statuses';
      _startDate = null;
      _endDate = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final isOwner = auth.isOwner;

    return ValueListenableBuilder(
      valueListenable: Hive.box(boxReturns).listenable(),
      builder: (context, Box box, _) {
        final metrics = ReturnService.instance.computeDashboardMetrics();
        final thresholdDays = ReturnService.instance.getFollowupThresholdDays();

        final returns = ReturnService.instance.searchAndFilter(
          query: _searchQuery,
          vendorFilter: _selectedVendor,
          returnStatusFilter: _selectedReturnStatus,
          vendorStatusFilter: _selectedVendorStatus,
          startDate: _startDate,
          endDate: _endDate,
          cardFilterCategory: _selectedCardFilter,
        );

        // Collect unique vendors for dropdown
        final allReturns = ReturnService.instance.getAllReturns();
        final vendorsSet = <String>{'All Vendors'};
        for (final r in allReturns) {
          if (r.originalVendorName != null &&
              r.originalVendorName!.isNotEmpty) {
            vendorsSet.add(r.originalVendorName!);
          }
          if (r.handoverRecord?.vendorName.isNotEmpty == true) {
            vendorsSet.add(r.handoverRecord!.vendorName);
          }
        }

        return Container(
          decoration: const BoxDecoration(
            color: DashboardColors.bg,
          ),
          child: Column(
            children: [
              _buildHeaderBar(isOwner, thresholdDays),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 10 KPI Dashboard Cards
                      _buildKpiCardsGrid(metrics),

                      const SizedBox(height: 20),

                      _buildSearchAndFilterToolbar(vendorsSet.toList()),

                      const SizedBox(height: 16),

                      // Active Filter Indicator (if any)
                      if (_selectedCardFilter != null ||
                          _selectedVendor != 'All Vendors' ||
                          _selectedReturnStatus != 'All Statuses' ||
                          _selectedVendorStatus != 'All Vendor Statuses' ||
                          _searchQuery.isNotEmpty) ...[
                        _buildActiveFiltersBar(returns.length),
                        const SizedBox(height: 14),
                      ],

                      _buildReturnsTable(returns, thresholdDays),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // HEADER BAR

  Widget _buildHeaderBar(bool isOwner, int thresholdDays) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
      decoration: const BoxDecoration(
        color: Color(0xFFFFFFFF),
        border: Border(bottom: BorderSide(color: Color(0x0F000000))),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: DashboardColors.primaryBlue,
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Icon(Icons.assignment_return_rounded,
                color: TekColors.onPrimary, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Customer returns',
                  style: DashboardTypography.poppins(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: TekColors.textPrimary,
                  ),
                ),
                Text(
                  'Returned items, from the customer to the vendor and back',
                  style: DashboardTypography.inter(
                    fontSize: 12,
                    color: DashboardColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (isOwner) ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: DashboardColors.caution,
                side: const BorderSide(color: DashboardColors.caution),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4)),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
              onPressed: () => _showFollowupSettingsDialog(thresholdDays),
              icon: const Icon(Icons.settings_suggest_rounded, size: 18),
              label: Text(
                'Follow-up: ${thresholdDays}d',
                style: DashboardTypography.inter(
                    fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 12),
          ],
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: DashboardColors.primaryBlue,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(4)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              elevation: 4,
            ),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const CustomerReturnsScreen()),
              );
            },
            icon: const Icon(Icons.add_rounded, size: 20),
            label: Text(
              'New Customer Return',
              style: DashboardTypography.poppins(color: TekColors.onPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiCardsGrid(Map<String, int> metrics) {
    const titles = [
      'Total Customer Returns',
      'Pending Inspection',
      'Handed Over to Vendors',
      'Awaiting Vendor Confirmation',
      'Under Repair at Vendor',
      'Replacement Awaited',
      'Vendor Follow-up Required',
      'Received from Vendor',
      'Ready for Customer',
      'Completed Returns',
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 1100;
        final isMedium = constraints.maxWidth >= 700;
        final count = isWide ? 5 : (isMedium ? 3 : 2);

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: count,
            mainAxisExtent: 84,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: titles.length,
          itemBuilder: (context, idx) {
            final title = titles[idx];
            final isSelected = _selectedCardFilter == title;

            return TekStatBox(
              title,
              '${metrics[title] ?? 0}',
              selected: isSelected,
              onTap: () => setState(() {
                _selectedCardFilter = isSelected ? null : title;
              }),
            );
          },
        );
      },
    );
  }

  // SEARCH & FILTER TOOLBAR (REQUIREMENT 15)

  Widget _buildSearchAndFilterToolbar(List<String> vendors) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: DashboardColors.panel(),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 4,
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0x0A000000),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: const Color(0x24000000)),
                  ),
                  child: TextField(
                    controller: _searchCtrl,
                    style: DashboardTypography.inter(
                        color: TekColors.textPrimary, fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText:
                          'Search by Return ID, Customer, Phone, Product, IMEI, Invoice, Vendor...',
                      hintStyle: DashboardTypography.inter(
                          color: DashboardColors.textMuted, fontSize: 12),
                      prefixIcon: const Icon(Icons.search_rounded,
                          color: DashboardColors.accent, size: 18),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded,
                                  color: DashboardColors.textMuted, size: 16),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                    ),
                    onChanged: (val) => setState(() => _searchQuery = val),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: _buildFilterDropdown(
                  value: _selectedVendor,
                  items: vendors,
                  onChanged: (val) =>
                      setState(() => _selectedVendor = val ?? 'All Vendors'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: _buildFilterDropdown(
                  value: _selectedReturnStatus,
                  items: ['All Statuses', ...CustomerReturnStatus.all],
                  onChanged: (val) => setState(
                      () => _selectedReturnStatus = val ?? 'All Statuses'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: _buildFilterDropdown(
                  value: _selectedVendorStatus,
                  items: ['All Vendor Statuses', ...VendorStatus.all],
                  onChanged: (val) => setState(() =>
                      _selectedVendorStatus = val ?? 'All Vendor Statuses'),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _startDate != null
                      ? DashboardColors.accent
                      : DashboardColors.textLight,
                  side: BorderSide(
                    color: _startDate != null
                        ? DashboardColors.accent
                        : const Color(0x24000000),
                  ),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
                onPressed: _pickDateRange,
                icon: const Icon(Icons.calendar_today_rounded, size: 16),
                label: Text(
                  _startDate != null
                      ? '${_shortDateFormat.format(_startDate!)} - ${_shortDateFormat.format(_endDate!)}'
                      : 'Date Range',
                  style: DashboardTypography.inter(fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterDropdown({
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Container(
      height: 44,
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
          value: items.contains(value) ? value : items.first,
          items: items.map((i) {
            return DropdownMenuItem(
              value: i,
              child: Text(
                i,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: DashboardTypography.inter(
                    color: TekColors.textPrimary, fontSize: 12.5),
              ),
            );
          }).toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }

  Future<void> _pickDateRange() async {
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
            onPrimary: TekColors.onPrimary,
            surface: Color(0xFFFFFFFF),
            onSurface: TekColors.textPrimary,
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
  }

  Widget _buildActiveFiltersBar(int matchCount) {
    return Row(
      children: [
        Text(
          'Matching Records: $matchCount',
          style: DashboardTypography.inter(
              fontSize: 12.5, fontWeight: FontWeight.bold, color: TekColors.textPrimary),
        ),
        const SizedBox(width: 12),
        if (_selectedCardFilter != null)
          _buildActiveChip('Card: $_selectedCardFilter',
              () => setState(() => _selectedCardFilter = null)),
        if (_selectedVendor != 'All Vendors')
          _buildActiveChip('Vendor: $_selectedVendor',
              () => setState(() => _selectedVendor = 'All Vendors')),
        if (_selectedReturnStatus != 'All Statuses')
          _buildActiveChip('Status: $_selectedReturnStatus',
              () => setState(() => _selectedReturnStatus = 'All Statuses')),
        if (_selectedVendorStatus != 'All Vendor Statuses')
          _buildActiveChip(
              'Vendor Status: $_selectedVendorStatus',
              () => setState(
                  () => _selectedVendorStatus = 'All Vendor Statuses')),
        if (_startDate != null)
          _buildActiveChip(
              'Date: ${_shortDateFormat.format(_startDate!)}',
              () => setState(() {
                    _startDate = null;
                    _endDate = null;
                  })),
        const Spacer(),
        TextButton(
          onPressed: _resetFilters,
          child: Text('Reset Filters',
              style: DashboardTypography.inter(
                  fontSize: 12, color: DashboardColors.negative)),
        ),
      ],
    );
  }

  Widget _buildActiveChip(String label, VoidCallback onRemove) {
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: DashboardColors.primaryBlue.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
            color: DashboardColors.primaryBlue.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style:
                  DashboardTypography.inter(fontSize: 11, color: TekColors.textPrimary)),
          const SizedBox(width: 4),
          InkWell(
            onTap: onRemove,
            child: const Icon(Icons.close_rounded,
                size: 14, color: TekColors.textSecondary),
          ),
        ],
      ),
    );
  }

  // RETURNS TABLE & ROWS

  Widget _buildReturnsTable(List<CustomerReturn> returns, int thresholdDays) {
    if (returns.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(48),
        decoration: DashboardColors.panel(),
        child: Column(
          children: [
            const Icon(Icons.inbox_rounded,
                size: 54, color: DashboardColors.textMuted),
            const SizedBox(height: 16),
            Text(
              'No Return Records Found',
              style: DashboardTypography.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: TekColors.textPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              'No returns match this search.',
              style: DashboardTypography.inter(
                  fontSize: 13, color: DashboardColors.textMuted),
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
            columnSpacing: 22,
            headingRowHeight: 48,
            dataRowMaxHeight: 64,
            headingRowColor: WidgetStateProperty.all(const Color(0xFFFFFFFF)),
            columns: [
              DataColumn(label: Text('RETURN ID', style: _tableHeaderStyle)),
              DataColumn(label: Text('CUSTOMER', style: _tableHeaderStyle)),
              DataColumn(label: Text('PRODUCT', style: _tableHeaderStyle)),
              DataColumn(
                  label: Text('INVOICE / DATE', style: _tableHeaderStyle)),
              DataColumn(
                  label: Text('RETURN STATUS', style: _tableHeaderStyle)),
              DataColumn(label: Text('WARRANTY', style: _tableHeaderStyle)),
              DataColumn(
                  label: Text('VENDOR STATUS', style: _tableHeaderStyle)),
              DataColumn(label: Text('DAYS PENDING', style: _tableHeaderStyle)),
              DataColumn(label: Text('ACTION', style: _tableHeaderStyle)),
            ],
            rows: returns.map((r) {
              final isOverdue = r.isFollowUpOverdue(thresholdDays);
              final retColor =
                  CustomerReturnStatus.getColor(r.customerReturnStatus);
              final warColor =
                  CustomerWarrantyStatus.getColor(r.customerWarrantyStatus);
              final venColor = VendorStatus.getColor(r.vendorStatus);

              return DataRow(
                color: WidgetStateProperty.resolveWith((states) {
                  if (states.contains(WidgetState.hovered)) {
                    return const Color(0x2B2B62C4);
                  }
                  return const Color(0x08000000);
                }),
                cells: [
                  DataCell(
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: DashboardColors.primaryBlue,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        r.returnId,
                        style: DashboardTypography.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: TekColors.onPrimary),
                      ),
                    ),
                  ),
                  DataCell(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(r.customerName,
                            style: DashboardTypography.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: TekColors.textPrimary)),
                        Text(r.customerPhone,
                            style: DashboardTypography.inter(
                                fontSize: 11,
                                color: DashboardColors.textMuted)),
                      ],
                    ),
                  ),
                  DataCell(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(r.productName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DashboardTypography.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: TekColors.textPrimary)),
                        Text(
                            'IMEI: ${r.serialNumber?.isNotEmpty == true ? r.serialNumber : "N/A"}',
                            style: DashboardTypography.inter(
                                fontSize: 11, color: DashboardColors.accent)),
                      ],
                    ),
                  ),
                  DataCell(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(r.originalInvoiceNumber,
                            style: DashboardTypography.inter(
                                fontSize: 12, color: TekColors.textPrimary)),
                        Text(_shortDateFormat.format(r.createdAt),
                            style: DashboardTypography.inter(
                                fontSize: 11,
                                color: DashboardColors.textMuted)),
                      ],
                    ),
                  ),
                  DataCell(
                    _buildTableBadge(r.customerReturnStatus, retColor),
                  ),
                  DataCell(
                    _buildTableBadge(r.customerWarrantyStatus, warColor),
                  ),
                  DataCell(
                    _buildTableBadge(r.vendorStatus, venColor),
                  ),
                  DataCell(
                    r.isPendingWithVendor
                        ? Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: isOverdue
                                  ? DashboardColors.negative
                                      .withValues(alpha: 0.2)
                                  : const Color(0x14000000),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: isOverdue
                                    ? DashboardColors.negative
                                    : const Color(0x24000000),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isOverdue) ...[
                                  const Icon(Icons.warning_amber_rounded,
                                      size: 12,
                                      color: DashboardColors.negative),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  '${r.daysPendingWithVendor} days',
                                  style: DashboardTypography.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isOverdue
                                        ? DashboardColors.negative
                                        : TekColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : Text('—',
                            style: DashboardTypography.inter(
                                color: DashboardColors.textMuted)),
                  ),
                  DataCell(
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: DashboardColors.primaryBlue,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                ReturnDetailsScreen(returnKey: r.key),
                          ),
                        );
                      },
                      child: Text('View Case',
                          style: DashboardTypography.inter(color: TekColors.onPrimary,
                              fontSize: 11.5, fontWeight: FontWeight.bold)),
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

  Widget _buildTableBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: DashboardTypography.inter(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  TextStyle get _tableHeaderStyle => DashboardTypography.poppins(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: DashboardColors.textLight,
      );

  // OWNER FOLLOW-UP SETTINGS MODAL (REQUIREMENT 8 & 14)

  void _showFollowupSettingsDialog(int currentDays) {
    final daysCtrl = TextEditingController(text: '$currentDays');
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: const Color(0xFFFFFFFF),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          title: Row(
            children: [
              const Icon(Icons.settings_suggest_rounded,
                  color: DashboardColors.caution),
              const SizedBox(width: 10),
              Text(
                'Vendor Follow-up Alert Settings',
                style: DashboardTypography.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: TekColors.textPrimary),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Configure the reminder threshold in days. If a product remains pending with a vendor longer than this duration, an automated "Vendor Follow-up Required" alert is triggered.',
                style: DashboardTypography.inter(
                    fontSize: 12,
                    color: DashboardColors.textMuted,
                    height: 1.4),
              ),
              const SizedBox(height: 18),
              Text(
                'Overdue Threshold (Days)',
                style: DashboardTypography.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: DashboardColors.textLight),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: daysCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: TekColors.textPrimary),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: const Color(0x0A000000),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(4)),
                  suffixText: 'Days',
                  suffixStyle: const TextStyle(color: TekColors.textSecondary),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: Text('Cancel',
                  style: DashboardTypography.inter(color: TekColors.textSecondary)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(foregroundColor: Colors.white, 
                  backgroundColor: TekColors.warningFill),
              onPressed: saving
                  ? null
                  : () async {
                      final val = int.tryParse(daysCtrl.text.trim());
                      if (val == null || val <= 0) {
                        toast(context, 'Enter a valid number of days (e.g. 7)',
                            error: true);
                        return;
                      }

                      setD(() => saving = true);
                      await ReturnService.instance
                          .setFollowupThresholdDays(val);
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) {
                        toast(context,
                            'Vendor Follow-up threshold updated to $val days');
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2))
                  : Text('Save Setting',
                      style: DashboardTypography.inter(color: Colors.white, 
                          fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
}
