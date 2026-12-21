import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';

import '../auth/auth_controller.dart';
import '../theme/tek_tokens.dart';
import 'recharge_accounting_backend.dart';
import 'recharge_accounting_service.dart';
import 'recharge_models.dart' show DistributorProfile, RechargeOperator;
import 'recharge_period_accounting.dart';
import 'recharge_period_widgets.dart';

/// Days a distributor's agent came to the shop. Payments come from the
/// accounting server (never stored twice); this box only keeps visits with
/// no payment ("came, nothing paid") and their notes.
const String boxAgentVisits = 'tek_agent_visits';

const kAgentOperators = [
  RechargeOperator.vi,
  RechargeOperator.airtel,
  RechargeOperator.jio,
  RechargeOperator.bsnl,
];

Color agentOperatorColor(RechargeOperator op) => switch (op) {
      RechargeOperator.vi => const Color(0xFFFACC15), // yellow
      RechargeOperator.airtel => const Color(0xFFEF4444), // red
      RechargeOperator.jio => const Color(0xFF3B82F6),
      RechargeOperator.bsnl => const Color(0xFF22C55E),
      _ => TekColors.textMuted,
    };

class AgentVisit {
  final DateTime at; // local time
  final RechargeOperator operator;
  final String distributorName;
  final int paidPaise; // 0 = came, nothing paid
  final String note;
  final dynamic localKey; // null for server rows
  final String mode; // Cash / UPI ... of a payment
  final int creditPaise; // balance the agent gave on credit (+ = we owe more)
  final bool isAdjust; // dues set to what the agent said
  const AgentVisit(this.at, this.operator, this.distributorName, this.paidPaise,
      this.note,
      [this.localKey, this.mode = '', this.creditPaise = 0, this.isAdjust = false]);

  /// The agent came (paid or not). Credit loads and auto-refills are
  /// recharge wallet moves: they only feed the balance, never the calendar.
  bool get isVisit => creditPaise == 0 && !isAdjust;
}

/// Marks the server entry of an agent balance check; the local record of the
/// check stands for it (a reversal has no ledger row).
const kAgentCheckTag = '[AGENT-CHECK]';

/// Agent's figure minus the app's (paise): + we owe more, - we owe less.
/// Both are dues; an advance is a negative due.
int agentCheckDiff({required int appDuePaise, required int agentDuePaise}) =>
    agentDuePaise - appDuePaise;

/// What we owed [op]'s agents right after [at]: today's dues, minus credit
/// given since, plus payments made since.
int agentBalanceAfter(
    List<AgentVisit> visits, RechargeOperator op, DateTime at, int nowPaise) {
  var b = nowPaise;
  for (final v in visits) {
    if (v.operator != op || !v.at.isAfter(at)) continue;
    b += v.paidPaise - v.creditPaise;
  }
  return b;
}

class AgentVisitStats {
  final DateTime? last;
  final int? avgGapDays;
  final DateTime? next;
  const AgentVisitStats(this.last, this.avgGapDays, this.next);
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Last visit, average gap between visit days, and the expected next visit.
AgentVisitStats agentVisitStats(Iterable<DateTime> visits) {
  final days = {for (final v in visits) _day(v)}.toList()..sort();
  if (days.isEmpty) return const AgentVisitStats(null, null, null);
  if (days.length < 2) return AgentVisitStats(days.last, null, null);
  final avg =
      (days.last.difference(days.first).inDays / (days.length - 1)).round();
  if (avg < 1) return AgentVisitStats(days.last, null, null);
  return AgentVisitStats(days.last, avg, days.last.add(Duration(days: avg)));
}

/// Server payments + local "came" visits, and the current settlement.
Future<({List<AgentVisit> visits, SettlementSummary? summary, String? error})>
    loadAgentVisits(String shopId) async {
  final visits = <AgentVisit>[];
  SettlementSummary? summary;
  String? error;
  try {
    summary = await RechargeAccountingService.instance.settlement(shopId);
    final ids = {for (final a in summary.accounts) a.distributorId};
    final names = {for (final a in summary.accounts) a.distributorId: a.distributorName};
    await Future.wait(ids.map((id) async {
      final rows = await RechargeAccountingService.instance
          .distributorEntries(shopId, id, null);
      for (final r in rows) {
        if (r.voided || r.notes.contains(kAgentCheckTag)) continue;
        visits.add(r.isPayment
            ? AgentVisit(r.at.toLocal(), r.operator, names[id] ?? '',
                r.amountPaise, r.notes, null, r.paymentMode)
            : AgentVisit(r.at.toLocal(), r.operator, names[id] ?? '', 0,
                r.notes, null, '', r.amountPaise));
      }
    }));
  } catch (e) {
    error = accountingErrorText(e);
  }
  if (Hive.isBoxOpen(boxAgentVisits)) {
    final box = Hive.box(boxAgentVisits);
    for (final k in box.keys) {
      final m = box.get(k);
      if (m is! Map) continue;
      final at = DateTime.tryParse('${m['date']}');
      if (at == null) continue;
      final op = RechargeOperator.fromString('${m['operator']}');
      final name = '${m['distributorName'] ?? ''}';
      visits.add(m['type'] == 'adjust'
          ? AgentVisit(at.toLocal(), op, name, 0, '${m['note'] ?? ''}', k, '',
              (m['diffPaise'] as num?)?.toInt() ?? 0, true)
          : AgentVisit(at.toLocal(), op, name, 0, '${m['note'] ?? ''}', k));
    }
  }
  visits.sort((a, b) => a.at.compareTo(b.at));
  return (visits: visits, summary: summary, error: error);
}

class AgentVisitCalendarScreen extends StatefulWidget {
  final AccountingActor actor;
  final List<DistributorProfile> distributors;
  const AgentVisitCalendarScreen(
      {super.key, required this.actor, required this.distributors});

  static Future<void> show(BuildContext context,
          {required AccountingActor actor,
          required List<DistributorProfile> distributors}) =>
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => AgentVisitCalendarScreen(
              actor: actor, distributors: distributors)));

  @override
  State<AgentVisitCalendarScreen> createState() => _AgentVisitCalendarState();
}

class _AgentVisitCalendarState extends State<AgentVisitCalendarScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<AgentVisit> _visits = [];
  SettlementSummary? _summary;
  String? _error;
  bool _loading = true;

  String get _shop => AuthController.instance.shopId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final r = await loadAgentVisits(_shop);
    if (!mounted) return;
    setState(() {
      _visits = r.visits;
      _summary = r.summary;
      _error = r.error;
      _loading = false;
    });
  }

  int? _balanceAfter(AgentVisit v) => _summary == null
      ? null
      : agentBalanceAfter(_visits, v.operator, v.at, _balance(v.operator));

  /// Paid (green) and still to give (orange) for one visit.
  Widget _amounts(AgentVisit v) {
    final bal = _balanceAfter(v);
    return Wrap(spacing: 8, runSpacing: 4, children: [
      if (v.isAdjust)
        _Chip('ബാക്കി ശരിയാക്കി (Agent പറഞ്ഞത്) '
            '${v.creditPaise > 0 ? '+' : '−'}${formatInrPaise(v.creditPaise.abs())}',
            TekColors.primaryLight)
      else if (v.paidPaise > 0)
        _Chip('കൊടുത്തത് ${formatInrPaise(v.paidPaise)}'
            '${v.mode.isEmpty ? '' : ' · ${v.mode.toUpperCase()}'}', TekColors.success)
      else
        const _Chip('വന്നു, പണം കൊടുത്തില്ല', TekColors.warning),
      if (bal != null) _balanceChip(bal),
    ]);
  }

  Widget _history() {
    final f = DateFormat('dd MMM yyyy · hh:mm a');
    final rows = [
      for (final v in _visits)
        if ((v.isVisit || v.isAdjust) &&
            v.at.year == _month.year &&
            v.at.month == _month.month)
          v
    ].reversed.toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('ഏജന്റ് വന്നത് · ${DateFormat('MMMM yyyy').format(_month)}',
          style: const TextStyle(
              color: TekColors.textPrimary, fontSize: 15, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      if (rows.isEmpty)
        const Text('ഈ മാസം ഏജന്റ് വന്നതായി രേഖയില്ല.',
            style: TextStyle(color: TekColors.textSecondary, fontSize: 12)),
      for (final v in rows)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: TekColors.cardBg,
            borderRadius: BorderRadius.circular(8),
            border: Border(left: BorderSide(color: agentOperatorColor(v.operator), width: 3)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${operatorShortName(v.operator)}'
                '${v.distributorName.isEmpty ? '' : ' · ${v.distributorName}'}',
                style: const TextStyle(
                    color: TekColors.textPrimary, fontSize: 14, fontWeight: FontWeight.w600)),
            Text(f.format(v.at),
                style: const TextStyle(color: TekColors.textSecondary, fontSize: 12)),
            const SizedBox(height: 6),
            _amounts(v),
            if (v.note.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(v.note,
                  style: const TextStyle(color: TekColors.textMuted, fontSize: 12)),
            ],
          ]),
        ),
    ]);
  }

  List<AgentVisit> _on(DateTime day) =>
      [for (final v in _came) if (_day(v.at) == day) v];

  /// Agent visits only (no recharge credit rows).
  List<AgentVisit> get _came => [for (final v in _visits) if (v.isVisit) v];

  /// What we owe [op]'s agents now; negative = we paid ahead (advance).
  int _balance(RechargeOperator op) => [
        for (final a in _summary?.accounts ?? const <SettlementAccount>[])
          if (a.operator == op) a.balancePaise
      ].fold(0, (s, p) => s + p);

  Widget _balanceChip(int bal) => bal > 0
      ? _Chip('കൊടുക്കാനുള്ളത് ${formatInrPaise(bal)}', TekColors.warning)
      : bal < 0
          ? _Chip('അഡ്വാൻസ് ${formatInrPaise(-bal)}', TekColors.primaryLight)
          : const _Chip('ബാക്കിയില്ല', TekColors.textMuted);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TekColors.mainBg,
      appBar: AppBar(
        backgroundColor: TekColors.mainBg,
        title: const Text('Agent Calendar (ഏജന്റ് കലണ്ടർ)'),
        actions: [
          IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('Payments could not load: $_error',
                        style: const TextStyle(color: TekColors.warning, fontSize: 12)),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    key: const ValueKey('agent-today'),
                    onPressed: () => _openDay(_day(DateTime.now())),
                    icon: const Icon(Icons.how_to_reg_rounded),
                    label: const Text('ഇന്ന് ഹാജർ രേഖപ്പെടുത്തുക (Agent came today)'),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(spacing: 12, runSpacing: 12, children: [
                  for (final op in kAgentOperators) _operatorCard(op),
                ]),
                const SizedBox(height: 20),
                _monthHeader(),
                const SizedBox(height: 8),
                _grid(),
                const SizedBox(height: 12),
                const Wrap(spacing: 16, children: [
                  _Legend(TekColors.success, 'പണം കൊടുത്തു'),
                  _Legend(TekColors.warning, 'വന്നു, പണം കൊടുത്തില്ല'),
                  _Legend(TekColors.primaryLight, 'വരാൻ സാധ്യത'),
                ]),
                const SizedBox(height: 20),
                _history(),
              ],
            ),
    );
  }

  Widget _operatorCard(RechargeOperator op) {
    final mine = [for (final v in _came) if (v.operator == op) v];
    final st = agentVisitStats(mine.map((v) => v.at));
    final today = _day(DateTime.now());
    final paidMonth = mine
        .where((v) => v.at.year == _month.year && v.at.month == _month.month)
        .fold(0, (s, v) => s + v.paidPaise);
    final f = DateFormat('dd MMM');
    final due = _balance(op);
    Widget row(String k, String v, [Color c = TekColors.textSecondary]) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(children: [
            Expanded(
                child: Text(k,
                    style: const TextStyle(color: TekColors.textMuted, fontSize: 12))),
            Text(v, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        );
    return Container(
      width: 290,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: TekColors.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: agentOperatorColor(op), width: 4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(operatorShortName(op),
            style: const TextStyle(
                color: TekColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 15)),
        due < 0
            ? row('അഡ്വാൻസ് (കൂടുതൽ കൊടുത്തത്)', formatInrPaise(-due),
                TekColors.primaryLight)
            : row('കൊടുക്കാനുള്ളത്', _summary == null ? '—' : formatInrPaise(due),
                due > 0 ? TekColors.warning : TekColors.success),
        row('ഈ മാസം കൊടുത്തത്', formatInrPaise(paidMonth), TekColors.success),
        row('അവസാനം വന്നത്',
            st.last == null ? 'ഇതുവരെ ഇല്ല' : f.format(st.last!)),
        if (st.next != null)
          row(
              'അടുത്ത വരവ്',
              st.next!.isBefore(today)
                  ? '${f.format(st.next!)} (വൈകി)'
                  : st.next == today
                      ? 'ഇന്ന്'
                      : f.format(st.next!),
              TekColors.primaryLight),
      ]),
    );
  }

  Widget _monthHeader() => Row(children: [
        IconButton(
            onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
            icon: const Icon(Icons.chevron_left_rounded)),
        Expanded(
          child: Text(DateFormat('MMMM yyyy').format(_month),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: TekColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w600)),
        ),
        IconButton(
            onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
            icon: const Icon(Icons.chevron_right_rounded)),
      ]);

  Widget _grid() {
    final first = DateTime(_month.year, _month.month);
    final lead = first.weekday % 7; // Sunday first
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final today = _day(DateTime.now());
    final expected = <DateTime, List<RechargeOperator>>{};
    for (final op in kAgentOperators) {
      final n = agentVisitStats([for (final v in _came) if (v.operator == op) v.at]).next;
      if (n != null) (expected[n] ??= []).add(op);
    }
    const wd = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
    return Column(children: [
      Row(children: [
        for (final w in wd)
          Expanded(
              child: Center(
                  child: Text(w,
                      style: const TextStyle(color: TekColors.textMuted, fontSize: 12)))),
      ]),
      const SizedBox(height: 4),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: lead + days,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7, mainAxisExtent: 64, crossAxisSpacing: 4, mainAxisSpacing: 4),
        itemBuilder: (_, i) {
          if (i < lead) return const SizedBox.shrink();
          final day = DateTime(_month.year, _month.month, i - lead + 1);
          final vs = _on(day);
          final paid = vs.any((v) => v.paidPaise > 0);
          final exp = expected[day];
          final border = vs.isNotEmpty
              ? (paid ? TekColors.success : TekColors.warning)
              : exp != null
                  ? TekColors.primaryLight
                  : (day == today ? TekColors.textSecondary : TekColors.border);
          return InkWell(
            key: ValueKey('agent-day-${day.day}'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => _openDay(day),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: TekColors.cardBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: border, width: vs.isNotEmpty || exp != null ? 1.5 : 1),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${day.day}',
                    style: TextStyle(
                        color: TekColors.textPrimary,
                        fontWeight: day == today ? FontWeight.w800 : FontWeight.w400,
                        fontSize: 12)),
                Expanded(
                  child: ClipRect(
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Wrap(spacing: 3, runSpacing: 3, children: [
                        for (final op in {for (final v in vs) v.operator})
                          _OpBadge(op),
                        if (vs.isEmpty)
                          for (final op in exp ?? const <RechargeOperator>[])
                            _OpBadge(op, hollow: true),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    ]);
  }

  Future<void> _openDay(DateTime day) async {
    final vs = _on(day);
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: TekColors.cardBg,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(DateFormat('EEEE, dd MMM yyyy').format(day),
                style: const TextStyle(
                    color: TekColors.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (vs.isEmpty)
              const Text('ഈ ദിവസം ആരും വന്നതായി രേഖയില്ല.',
                  style: TextStyle(color: TekColors.textSecondary)),
            for (final v in vs)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _OpBadge(v.operator),
                title: Text(
                    '${operatorShortName(v.operator)} · ${v.distributorName}',
                    style: const TextStyle(color: TekColors.textPrimary, fontSize: 14)),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(DateFormat('hh:mm a').format(v.at),
                        style: const TextStyle(color: TekColors.textSecondary, fontSize: 12)),
                    const SizedBox(height: 4),
                    _amounts(v),
                    if (v.note.isNotEmpty)
                      Text(v.note,
                          style: const TextStyle(color: TekColors.textMuted, fontSize: 12)),
                  ]),
                ),
                trailing: v.localKey == null
                    ? null
                    : IconButton(
                        tooltip: 'Delete',
                        icon: const Icon(Icons.delete_outline_rounded, color: TekColors.error),
                        onPressed: () async {
                          await Hive.box(boxAgentVisits).delete(v.localKey);
                          if (ctx.mounted) Navigator.pop(ctx, 'reload');
                        },
                      ),
              ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                key: const ValueKey('agent-paid'),
                onPressed: () => Navigator.pop(ctx, 'pay'),
                icon: const Icon(Icons.payments_rounded),
                label: const Text('പണം കൊടുത്തു'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('agent-came'),
                onPressed: () => Navigator.pop(ctx, 'came'),
                icon: const Icon(Icons.how_to_reg_rounded),
                label: const Text('വന്നു, പണം കൊടുത്തില്ല'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('agent-check'),
                onPressed: () => Navigator.pop(ctx, 'check'),
                icon: const Icon(Icons.fact_check_rounded),
                label: const Text('ബാക്കി ശരിയാക്കുക (Agent പറഞ്ഞത്)'),
              ),
            ]),
          ]),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'pay') {
      final ok = await DistributorPaymentV2Dialog.show(context,
          shopId: _shop,
          actor: widget.actor,
          distributors: widget.distributors,
          summary: _summary,
          initialDate: day);
      if (ok != true) return;
      await _load(); // balance after this payment
      if (mounted) await _checkBalance();
      return;
    } else if (action == 'came') {
      if (!await _addCame(day)) return;
    } else if (action == 'check') {
      await _checkBalance();
      return;
    }
    _load();
  }

  /// Agent says what we owe (or our advance); the app's dues are set to it.
  Future<void> _checkBalance() async {
    final accounts = _summary?.accounts ?? const <SettlementAccount>[];
    if (accounts.isEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
          content: Text('Distributor കണക്ക് load ആയില്ല. Refresh ചെയ്യുക.')));
      return;
    }
    var acc = accounts.first;
    var advance = false;
    final amt = TextEditingController();
    final note = TextEditingController();
    int agentDue() {
      final p = ((double.tryParse(amt.text.trim()) ?? 0) * 100).round();
      return advance ? -p : p;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        final appDue = acc.balancePaise;
        // Nothing typed is not ₹0: no difference until the agent's figure is in.
        final typed = double.tryParse(amt.text.trim()) != null;
        final diff = typed
            ? agentCheckDiff(appDuePaise: appDue, agentDuePaise: agentDue())
            : 0;
        String show(int p) => p >= 0
            ? 'കൊടുക്കാനുള്ളത് ${formatInrPaise(p)}'
            : 'അഡ്വാൻസ് ${formatInrPaise(-p)}';
        return AlertDialog(
          backgroundColor: TekColors.cardBg,
          title: const Text('ബാക്കി ശരിയാക്കുക (Agent പറഞ്ഞത്)',
              style: TextStyle(color: TekColors.textPrimary, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              DropdownButtonFormField<SettlementAccount>(
                initialValue: acc,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Agent'),
                items: [
                  for (final a in accounts)
                    DropdownMenuItem(
                        value: a,
                        child: Text('${operatorShortName(a.operator)} · ${a.distributorName}',
                            overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setLocal(() => acc = v ?? acc),
              ),
              const SizedBox(height: 10),
              Text('App-ൽ ഇപ്പോൾ: ${show(appDue)}',
                  style: const TextStyle(color: TekColors.textSecondary, fontSize: 13)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                ChoiceChip(
                    label: const Text('കൊടുക്കാനുള്ളത്'),
                    selected: !advance,
                    onSelected: (_) => setLocal(() => advance = false)),
                ChoiceChip(
                    label: const Text('അഡ്വാൻസ് (കൂടുതൽ കൊടുത്തത്)'),
                    selected: advance,
                    onSelected: (_) => setLocal(() => advance = true)),
              ]),
              TextField(
                key: const ValueKey('agent-check-amount'),
                controller: amt,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Agent പറഞ്ഞ തുക ₹', prefixText: '₹ '),
                onChanged: (_) => setLocal(() {}),
              ),
              TextField(
                controller: note,
                decoration: const InputDecoration(labelText: 'കുറിപ്പ് (optional)'),
              ),
              const SizedBox(height: 10),
              Text(
                  !typed
                      ? 'Agent പറഞ്ഞ തുക അടിക്കുക'
                      : diff == 0
                      ? 'വ്യത്യാസമില്ല - കണക്ക് ശരിയാണ്'
                      : 'വ്യത്യാസം: ${diff > 0 ? '+' : '−'}${formatInrPaise(diff.abs())} '
                          '(${diff > 0 ? 'കൊടുക്കാനുള്ളത് കൂടും' : 'കൊടുക്കാനുള്ളത് കുറയും'})',
                  style: TextStyle(
                      color: !typed
                          ? TekColors.textMuted
                          : diff == 0
                              ? TekColors.success
                              : TekColors.warning,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('വേണ്ട')),
            FilledButton(
                key: const ValueKey('agent-check-save'),
                onPressed: diff == 0 ? null : () => Navigator.pop(ctx, true),
                child: const Text('ശരിയാക്കുക')),
          ],
        );
      }),
    );
    final diff = double.tryParse(amt.text.trim()) == null
        ? 0
        : agentCheckDiff(appDuePaise: acc.balancePaise, agentDuePaise: agentDue());
    final text = note.text.trim();
    amt.dispose();
    note.dispose();
    if (ok != true || diff == 0 || !mounted) return;
    final now = DateTime.now();
    final reason = '$kAgentCheckTag Agent statement ${DateFormat('dd MMM yyyy').format(now)}'
        '${text.isEmpty ? '' : ': $text'}';
    try {
      if (diff > 0) {
        await RechargeAccountingService.instance.distributorOpeningDues(
            shopId: _shop, actor: widget.actor, distributorId: acc.distributorId,
            operator: acc.operator, amountPaise: diff, reason: reason);
      } else {
        await RechargeAccountingService.instance.distributorCreditReversal(
            shopId: _shop, actor: widget.actor, distributorId: acc.distributorId,
            operator: acc.operator, amountPaise: -diff, reason: reason,
            referenceNo: 'AGENT_CHECK_${now.millisecondsSinceEpoch}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
            content: Text(accountingErrorText(e)), backgroundColor: TekColors.error));
      }
      return;
    }
    await Hive.box(boxAgentVisits).add({
      'type': 'adjust',
      'date': now.toIso8601String(),
      'operator': acc.operator.name,
      'distributorName': acc.distributorName,
      'diffPaise': diff,
      'note': text,
      'staffName': widget.actor.name,
    });
    _load();
  }

  Future<bool> _addCame(DateTime day) async {
    var op = RechargeOperator.vi;
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: TekColors.cardBg,
          title: Text('ഏജന്റ് വന്നു · ${DateFormat('dd MMM').format(day)}',
              style: const TextStyle(color: TekColors.textPrimary, fontSize: 16)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<RechargeOperator>(
              initialValue: op,
              decoration: const InputDecoration(labelText: 'Operator'),
              items: [
                for (final o in kAgentOperators)
                  DropdownMenuItem(value: o, child: Text(operatorShortName(o))),
              ],
              onChanged: (v) => setLocal(() => op = v ?? op),
            ),
            TextField(
              key: const ValueKey('agent-note'),
              controller: note,
              decoration: const InputDecoration(
                  labelText: 'കുറിപ്പ് (optional)', hintText: 'ഉദാ: നാളെ വരും, ₹2000 തരാനുണ്ട്'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('വേണ്ട')),
            FilledButton(
                key: const ValueKey('agent-came-save'),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('സേവ്')),
          ],
        ),
      ),
    );
    final text = note.text.trim();
    note.dispose();
    if (ok != true) return false;
    final names = {
      for (final a in _summary?.accounts ?? const <SettlementAccount>[])
        if (a.operator == op) a.distributorName
    };
    final now = DateTime.now();
    await Hive.box(boxAgentVisits).add({
      'date': DateTime(day.year, day.month, day.day, now.hour, now.minute).toIso8601String(),
      'operator': op.name,
      'distributorName': names.join(', '),
      'note': text,
      'staffName': widget.actor.name,
    });
    return true;
  }
}

/// Dashboard text: what we now owe each agent (the wallet ran past ₹0 and
/// the rest went on the agent's credit), and agents expected today.
String? agentReminderText(
    List<AgentVisit> visits, SettlementSummary? summary, DateTime now) {
  final today = _day(now);
  int owe(RechargeOperator op) => [
        for (final a in summary?.accounts ?? const <SettlementAccount>[])
          if (a.operator == op) a.outstandingPaise
      ].fold(0, (s, p) => s + p);
  final owed = [
    for (final op in kAgentOperators)
      if (owe(op) > 0) '${operatorShortName(op)}-ന് ${formatInrPaise(owe(op))}'
  ];
  final due = [
    for (final op in kAgentOperators)
      if ((agentVisitStats([for (final v in visits) if (v.operator == op && v.isVisit) v.at])
                  .next ??
              DateTime(9999))
          .isBefore(today.add(const Duration(days: 1))))
        operatorShortName(op)
  ];
  final lines = [
    if (owed.isNotEmpty) 'കൊടുക്കാനായി: ${owed.join(', ')}',
    if (due.isNotEmpty) 'ഇന്ന് വരാൻ സാധ്യത: ${due.join(', ')}',
  ];
  return lines.isEmpty ? null : lines.join('\n');
}

/// Dashboard line: agents expected today (or overdue), with what we owe.
class AgentVisitReminder extends StatefulWidget {
  final VoidCallback? onTap;
  const AgentVisitReminder({super.key, this.onTap});
  @override
  State<AgentVisitReminder> createState() => _AgentVisitReminderState();
}

class _AgentVisitReminderState extends State<AgentVisitReminder> {
  late final Future<String?> _text = _build();

  Future<String?> _build() async {
    final shop = AuthController.instance.shopId;
    if (shop.isEmpty) return null;
    final r = await loadAgentVisits(shop);
    return agentReminderText(r.visits, r.summary, DateTime.now());
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: _text,
        builder: (_, s) {
          final t = s.data;
          if (t == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Material(
              color: TekColors.cardBg,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: widget.onTap,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    const Icon(Icons.event_available_rounded, color: TekColors.primaryLight),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(t,
                            style: const TextStyle(color: TekColors.textPrimary, fontSize: 13))),
                  ]),
                ),
              ),
            ),
          );
        },
      );
}

class _Chip extends StatelessWidget {
  final String text;
  final Color color;
  const _Chip(this.text, this.color);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(text,
            style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

/// Operator name on its brand colour: Vi yellow, Airtel red, Jio blue.
class _OpBadge extends StatelessWidget {
  final RechargeOperator op;
  final bool hollow; // expected visit
  const _OpBadge(this.op, {this.hollow = false});
  @override
  Widget build(BuildContext context) {
    final c = agentOperatorColor(op);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: hollow ? null : c,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: c, width: 1.2),
      ),
      child: Text(operatorShortName(op),
          style: TextStyle(
              color: hollow
                  ? c
                  : (op == RechargeOperator.vi ? Colors.black : Colors.white),
              fontSize: 9.5,
              fontWeight: FontWeight.w800)),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String text;
  const _Legend(this.color, this.text);
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
                border: Border.all(color: color, width: 1.5),
                borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(color: TekColors.textSecondary, fontSize: 12)),
      ]);
}
