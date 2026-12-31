import 'package:tekfix_erp_pos/ui/dashboard/stat_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../main.dart' show Db, toast;
import '../theme/tek_tokens.dart';
import 'owner_finance_models.dart';
import 'owner_finance_service.dart';
import 'owner_withdrawal_dialog.dart';

class OwnerLedgerView extends StatefulWidget {
  final String? shopId;

  const OwnerLedgerView({super.key, this.shopId});

  @override
  State<OwnerLedgerView> createState() => _OwnerLedgerViewState();
}

class _OwnerLedgerViewState extends State<OwnerLedgerView> {
  DateTime _selectedMonth =
      DateTime(DateTime.now().year, DateTime.now().month, 1);
  bool _loading = true;
  OwnerSalarySettings? _settings;
  OwnerMonthlyQuotaMetrics _metrics =
      OwnerMonthlyQuotaMetrics.empty(DateTime.now());
  List<OwnerWithdrawalItem> _withdrawals = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    final sId = widget.shopId ?? Db.setting('shop_id', 'tekfix');

    try {
      final s = await OwnerFinanceService.instance.getSettings(shopId: sId);
      final q = await OwnerFinanceService.instance.getQuotaMetrics(
        shopId: sId,
        forDate: _selectedMonth,
      );
      final list = await OwnerFinanceService.instance.getWithdrawalsForMonth(
        _selectedMonth,
        shopId: sId,
        includeVoided: true,
      );

      if (mounted) {
        setState(() {
          _settings = s;
          _metrics = q;
          _withdrawals = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _changeMonth(int offset) {
    setState(() {
      _selectedMonth =
          DateTime(_selectedMonth.year, _selectedMonth.month + offset, 1);
      _loading = true;
    });
    _loadData();
  }

  Future<void> _showSettingsDialog() async {
    final auth = context.read<AuthController>();
    if (!auth.isOwner) {
      toast(context, 'ഉടമയ്ക്ക് മാത്രമേ സെറ്റിംഗ്സ് മാറ്റാൻ അനുവാദമുള്ളൂ',
          error: true);
      return;
    }

    final hasLimit = _settings != null && _settings!.monthlySalaryLimit > 0;
    final limitCtrl = TextEditingController(
      text: hasLimit ? _settings!.monthlySalaryLimit.toStringAsFixed(0) : '',
    );

    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TekColors.mainBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        title: const Row(
          children: [
            Icon(Icons.settings_rounded, color: Color(0xFFC8500F)),
            SizedBox(width: 8),
            Text(
              'Owner Salary Limit',
              style: TextStyle(color: TekColors.textPrimary, fontSize: 16),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Set the monthly base salary limit. Any withdrawal above this amount will be categorized as Owner Excess Drawings (Equity).',
              style: TextStyle(color: TekColors.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: limitCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(
                  color: TekColors.textPrimary, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                labelText: 'Monthly Salary Cap (മാസ ശമ്പള പരിധി)',
                prefixText: '₹ ',
                prefixStyle: const TextStyle(
                    color: Color(0xFFC8500F), fontWeight: FontWeight.bold),
                filled: true,
                fillColor: TekColors.cardBg,
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(4)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel',
                style: TextStyle(color: TekColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFC8500F)),
            onPressed: () async {
              final newLimit = double.tryParse(limitCtrl.text.trim());
              if (newLimit == null || newLimit <= 0) {
                toast(ctx, 'ശരിയായ തുക നൽകുക', error: true);
                return;
              }
              final current = _settings ??
                  OwnerSalarySettings(effectiveDate: DateTime.now());
              final toSave = current.copyWith(
                monthlySalaryLimit: newLimit,
                monthlySalaryLimitPaise: (newLimit * 100).round(),
              );
              await OwnerFinanceService.instance.saveSettings(
                shopId: widget.shopId ?? auth.shopId,
                newSettings: toSave,
                staffId: auth.uid,
                staffName: auth.name,
              );
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Text('Save Limit'),
          ),
        ],
      ),
    );

    if (updated == true) {
      _loadData();
    }
  }

  Future<void> _voidWithdrawal(OwnerWithdrawalItem item) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TekColors.mainBg,
        title: const Text('Void Owner Withdrawal',
            style: TextStyle(color: TekColors.textPrimary)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to void this withdrawal of ₹${item.totalAmount.toStringAsFixed(0)}?',
              style:
                  const TextStyle(color: TekColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 10),
            Text(
              '• ${item.isCash ? "Cash in Hand" : "Bank Balance"} will be restored (+₹${item.totalAmount.toStringAsFixed(0)}).\n• Linked salary expense and drawings will be reversed.',
              style: const TextStyle(color: Color(0xFF2A7A45), fontSize: 11.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              style: const TextStyle(color: TekColors.textPrimary),
              decoration: const InputDecoration(
                labelText: 'Void Reason (കാരണം)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel',
                style: TextStyle(color: TekColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(foregroundColor: Colors.white, backgroundColor: TekColors.errorFill),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm Void'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final auth = context.read<AuthController>();
      try {
        await OwnerFinanceService.instance.voidWithdrawal(
          shopId: widget.shopId ?? auth.shopId,
          withdrawalId: item.id,
          voidedByUid: auth.uid,
          voidedByName: auth.name,
          voidReason: reasonCtrl.text.trim().isNotEmpty
              ? reasonCtrl.text.trim()
              : 'Voided by user',
        );
        if (mounted) {
          toast(context, 'Withdrawal reversed and balance restored');
          _loadData();
        }
      } catch (e) {
        if (mounted) toast(context, 'Void failed: $e', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    if (!auth.isOwner) {
      return Scaffold(
        backgroundColor: TekColors.mainBg,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFC8500F).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.lock_outline_rounded,
                    size: 48, color: Color(0xFFC8500F)),
              ),
              const SizedBox(height: 16),
              const Text(
                'ഉടമയ്ക്ക് മാത്രമുള്ള വിവരങ്ങൾ',
                style: TextStyle(
                    color: TekColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Owner Salary & Drawings Ledger is restricted to Shop Owner / Admin.',
                style: TextStyle(color: TekColors.textSecondary, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    final monthDisplay = DateFormat('MMMM yyyy').format(_selectedMonth);
    final isDesktop = MediaQuery.of(context).size.width >= 900;
    final quotaText = _settings != null && _settings!.monthlySalaryLimit > 0
        ? 'Monthly Quota: ₹${_settings!.monthlySalaryLimit.toStringAsFixed(0)}'
        : 'Quota: Not Configured';

    return Scaffold(
      backgroundColor: TekColors.mainBg,
      appBar: AppBar(
        backgroundColor: TekColors.sidebarBg,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Owner Salary & Drawings Ledger',
              style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.bold,
                  color: TekColors.textPrimary),
            ),
            Text(
              'ഉടമയുടെ ശമ്പളവും പിൻവലിക്കലുകളും • $quotaText',
              style:
                  const TextStyle(fontSize: 11, color: TekColors.textSecondary),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined, color: TekColors.textSecondary),
            tooltip: 'Configure Salary Quota',
            onPressed: _showSettingsDialog,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: TekColors.textSecondary),
            onPressed: _loadData,
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFFC8500F),
        foregroundColor: TekColors.onPrimary,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Withdrawal (പിൻവലിക്കൽ)'),
        onPressed: () async {
          final res =
              await OwnerWithdrawalDialog.show(context, shopId: widget.shopId);
          if (res == true) _loadData();
        },
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFC8500F)))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildMonthBar(monthDisplay),

                  const SizedBox(height: 16),

                  if (_settings == null ||
                      _settings!.monthlySalaryLimit <= 0) ...[
                    InkWell(
                      onTap: _showSettingsDialog,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF7D6200).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                              color: const Color(0xFF7D6200)
                                  .withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline_rounded,
                                color: Color(0xFF7D6200), size: 24),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Monthly Salary Quota is not configured',
                                    style: TextStyle(
                                        color: TekColors.textPrimary,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    'Tap here to configure your monthly salary limit in settings.',
                                    style: TextStyle(
                                        color: TekColors.textSecondary,
                                        fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.arrow_forward_ios_rounded,
                                color: Color(0xFF7D6200), size: 14),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  _buildMetricCards(isDesktop),

                  const SizedBox(height: 16),

                  _buildPnLEquityExplainerCard(),

                  const SizedBox(height: 20),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'WITHDRAWAL TRANSACTIONS (${_withdrawals.length})',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: TekColors.textSecondary,
                        ),
                      ),
                      Text(
                        'Total: ₹${_metrics.totalWithdrawnThisMonth.toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFC8500F),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  if (_withdrawals.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        color: TekColors.cardBg,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: TekColors.border),
                      ),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(Icons.account_balance_wallet_outlined,
                                size: 48,
                                color: TekColors.textSecondary
                                    .withValues(alpha: 0.5)),
                            const SizedBox(height: 10),
                            Text(
                              '$monthDisplay-ൽ പിൻവലിക്കലുകൾ ഒന്നും രേഖപ്പെടുത്തിയിട്ടില്ല.',
                              style: const TextStyle(
                                  color: TekColors.textSecondary, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _withdrawals.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (ctx, i) =>
                          _buildWithdrawalCard(_withdrawals[i]),
                    ),

                  const SizedBox(height: 80), // Padding for FAB
                ],
              ),
            ),
    );
  }

  Widget _buildMonthBar(String monthDisplay) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: TekColors.cardBg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: TekColors.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded, color: TekColors.textPrimary),
            onPressed: () => _changeMonth(-1),
          ),
          Row(
            children: [
              const Icon(Icons.calendar_month_rounded,
                  size: 18, color: Color(0xFFC8500F)),
              const SizedBox(width: 8),
              Text(
                monthDisplay,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: TekColors.textPrimary,
                ),
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded, color: TekColors.textPrimary),
            onPressed: () => _changeMonth(1),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricCards(bool isDesktop) {
    final count = isDesktop ? 4 : 2;
    final hasConfiguredQuota =
        _settings != null && _settings!.monthlySalaryLimit > 0;

    return GridView.count(
      crossAxisCount: count,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: isDesktop ? 2.1 : 1.7,
      children: [
        TekStatBox(
            'Monthly Salary Cap',
            hasConfiguredQuota
                ? '₹${_metrics.monthlyLimit.toStringAsFixed(0)}'
                : 'Not Configured',
            note: hasConfiguredQuota ? 'Base Limit' : 'Unconfigured'),
        TekStatBox('Owner Salary (OPEX)',
            '₹${_metrics.usedSalaryThisMonth.toStringAsFixed(0)}',
            note: 'P&L Expense'),
        TekStatBox(
            'Remaining Quota',
            hasConfiguredQuota
                ? '₹${_metrics.remainingSalaryThisMonth.toStringAsFixed(0)}'
                : 'Not Set',
            note: hasConfiguredQuota
                ? (_metrics.isQuotaFull ? 'Exhausted' : 'Available')
                : 'Unconfigured'),
        TekStatBox('Excess Drawings (Equity)',
            '₹${_metrics.excessDrawingsThisMonth.toStringAsFixed(0)}',
            note: 'Non-Expense'),
      ],
    );
  }

  Widget _buildPnLEquityExplainerCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: TekColors.cardBg,
        borderRadius: BorderRadius.circular(4),
        border:
            Border.all(color: const Color(0xFFC8500F).withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.auto_graph_rounded,
              color: Color(0xFFC8500F), size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Financial Accounting Classification (അക്കൗണ്ടിംഗ് തരംതിരിവ്)',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                      color: TekColors.textPrimary),
                ),
                const SizedBox(height: 3),
                RichText(
                  text: TextSpan(
                    style: const TextStyle(
                        fontSize: 11, color: TekColors.textSecondary),
                    children: [
                      const TextSpan(text: '• '),
                      TextSpan(
                        text:
                            '₹${_metrics.usedSalaryThisMonth.toStringAsFixed(0)} Owner Salary: ',
                        style: const TextStyle(
                            color: Color(0xFF2A7A45),
                            fontWeight: FontWeight.w600),
                      ),
                      const TextSpan(
                          text:
                              'Included in P&L as Operating Expense (OPEX).\n'),
                      const TextSpan(text: '• '),
                      TextSpan(
                        text:
                            '₹${_metrics.excessDrawingsThisMonth.toStringAsFixed(0)} Excess Drawings: ',
                        style: const TextStyle(
                            color: Color(0xFFA8430C),
                            fontWeight: FontWeight.w600),
                      ),
                      const TextSpan(
                          text:
                              'Treated as Owner Equity withdrawal (does NOT reduce Store Net Profit).'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWithdrawalCard(OwnerWithdrawalItem item) {
    final isVoided = item.isVoided;
    final dateDisplay = DateFormat('dd MMM yyyy, hh:mm a').format(item.date);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: TekColors.cardBg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: isVoided
              ? TekColors.error.withValues(alpha: 0.4)
              : TekColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: item.isCash
                          ? const Color(0xFF2A7A45).withValues(alpha: 0.15)
                          : const Color(0xFFA8430C).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Icon(
                      item.isCash
                          ? Icons.money_rounded
                          : Icons.account_balance_rounded,
                      size: 16,
                      color: item.isCash
                          ? const Color(0xFF2A7A45)
                          : const Color(0xFFA8430C),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dateDisplay,
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: TekColors.textPrimary),
                      ),
                      Text(
                        item.isCash
                            ? 'Cash in Hand (ക്യാഷ്)'
                            : 'Bank / UPI (ബാങ്ക്)',
                        style: const TextStyle(
                            fontSize: 10.5, color: TekColors.textSecondary),
                      ),
                    ],
                  ),
                ],
              ),
              Row(
                children: [
                  Text(
                    '₹${item.totalAmount.toStringAsFixed(0)}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      decoration: isVoided ? TextDecoration.lineThrough : null,
                      color: isVoided ? TekColors.textSecondary : TekColors.textPrimary,
                    ),
                  ),
                  if (!isVoided) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 18, color: TekColors.textSecondary),
                      tooltip: 'Void Withdrawal',
                      onPressed: () => _voidWithdrawal(item),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: TekColors.border),
          const SizedBox(height: 10),
          Row(
            children: [
              if (item.hasSalary)
                Expanded(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2A7A45).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                          color:
                              const Color(0xFF2A7A45).withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Owner Salary (OPEX)',
                            style: TextStyle(
                                fontSize: 9.5,
                                color: Color(0xFF2A7A45),
                                fontWeight: FontWeight.bold)),
                        Text('₹${item.salaryPortion.toStringAsFixed(0)}',
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: TekColors.textPrimary)),
                      ],
                    ),
                  ),
                ),
              if (item.isSplit) const SizedBox(width: 8),
              if (item.hasDrawings)
                Expanded(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFA8430C).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                          color:
                              const Color(0xFFA8430C).withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Owner Excess Drawings',
                            style: TextStyle(
                                fontSize: 9.5,
                                color: Color(0xFFA8430C),
                                fontWeight: FontWeight.bold)),
                        Text('₹${item.drawingsPortion.toStringAsFixed(0)}',
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: TekColors.textPrimary)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (item.notes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Notes: ${item.notes}',
              style: const TextStyle(
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: TekColors.textSecondary),
            ),
          ],
          if (isVoided) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: TekColors.error.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'VOIDED: ${item.voidReason ?? "Reversed"}',
                style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: TekColors.error),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
