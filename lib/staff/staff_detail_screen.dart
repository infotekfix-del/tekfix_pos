// ============================================================================
// TEKFIX ERP - STAFF DETAIL: month view, attendance calendar, salary /
// advance payments (with reversal), bonus / deduction, carry-forward balance
// and salary slip (WhatsApp / copy). Owner screen; local Hive (tek_staff).
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart' show Db, toast, tf, formDialog, rs;
import '../theme/tek_tokens.dart';
import '../ui/sync_status_icon.dart' show TekAppBar;
import 'staff_board.dart';
import 'staff_daily_pay.dart';
import 'staff_payroll.dart';

const _heading = TextStyle(
    color: TekColors.textPrimary, fontSize: 15.5, fontWeight: FontWeight.w700);
const _softText = TextStyle(color: TekColors.textSecondary, fontSize: 13.5);

class StaffDetailScreen extends StatefulWidget {
  final dynamic staffKey;
  const StaffDetailScreen({super.key, required this.staffKey});

  @override
  State<StaffDetailScreen> createState() => _StaffDetailScreenState();
}

class _StaffDetailScreenState extends State<StaffDetailScreen> {
  String _month = payrollMonthKey(DateTime.now());

  Map<String, dynamic>? get _staff {
    final v = Db.staff.get(widget.staffKey);
    return v is Map ? Map<String, dynamic>.from(v) : null;
  }

  Future<void> _save(Map<String, dynamic> s) async {
    s['lastUpdated'] = DateTime.now().toIso8601String();
    await Db.staff.put(widget.staffKey, s);
  }

  /// Wrong payment: marked reversed (kept for audit), money and the expense
  /// are put back with a reversing entry. Nothing is deleted.
  Future<void> _reversePayment(Map<String, dynamic> s, int index) async {
    final pays = [
      for (final e in (s['payments'] as List?) ?? const [])
        Map<String, dynamic>.from(e as Map)
    ];
    final x = pays[index];
    if (x['reversed'] == true) return;
    final a = (x['amount'] as num?)?.toDouble() ?? 0;
    final mode = '${x['mode'] ?? 'Cash'}';
    final ok = await _confirm(
        'ഈ പണം കൊടുത്തത് റദ്ദാക്കണോ?',
        mode == kPaidEarlier
            ? '${rs(a)} ഇനി കൊടുക്കാനുള്ളതിൽ തിരികെ വരും. ക്യാഷ് മാറില്ല.'
            : '${rs(a)} $mode-ലേക്ക് തിരികെ ചേർക്കും.');
    if (!ok) return;
    x['reversed'] = true;
    x['reversedAt'] = DateTime.now().toIso8601String();
    pays[index] = x;
    s['payments'] = pays;
    await _save(s);
    await Db.expenses.add({
      'category': 'Staff Salary',
      'title':
          'Reversal: ${x['type'] == 'advance' ? 'Advance' : x['type'] == 'daily' ? 'Daily pay' : 'Salary'} to ${s['name']} (${x['day'] ?? x['month']})',
      'amount': -a,
      'mode': mode,
      'createdAt': DateTime.now().toIso8601String(),
      'reversalOf': x['expenseKey'],
    });
    await Db.moveMoney(mode, a, 'Reversal of salary/advance: ${s['name']}');
    await Db.logAction(
        action: 'Staff Payment Reversed',
        entity: 'Staff',
        entityId: '${widget.staffKey}',
        newValue: {'amount': a, 'mode': mode, 'month': x['month']});
    if (mounted) toast(context, 'റദ്ദാക്കി');
  }

  // ----------------------------------------------------------- adjustments
  Future<void> _adjust(Map<String, dynamic> s, String month) async {
    final amt = TextEditingController();
    final note = TextEditingController();
    String kind = 'bonus';
    await formDialog(
      context,
      title: 'ബോണസ് / കുറവ്: ${s['name']} ($month)',
      body: (set) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'bonus', label: Text('ബോണസ് / ഓവർടൈം')),
              ButtonSegment(value: 'deduction', label: Text('കുറവ് / പിഴ')),
            ],
            selected: {kind},
            onSelectionChanged: (v) => set(() => kind = v.first),
          ),
          const SizedBox(height: 12),
          tf(amt, 'തുക ₹', number: true),
          tf(note, 'കാരണം (Reason) *'),
        ],
      ),
      onSave: () async {
        final a = ((double.tryParse(amt.text.trim()) ?? 0) * 100).round() / 100;
        if (a <= 0) return 'ശരിയായ തുക നൽകുക';
        if (note.text.trim().isEmpty) return 'കാരണം നൽകുക (Reason required)';
        final adjs = [
          for (final e in (s['adjustments'] as List?) ?? const [])
            Map<String, dynamic>.from(e as Map)
        ];
        adjs.add({
          'id': 'ADJ_${DateTime.now().microsecondsSinceEpoch}',
          'date': DateTime.now().toIso8601String(),
          'month': month,
          'amount': kind == 'bonus' ? a : -a,
          'note': note.text.trim(),
        });
        s['adjustments'] = adjs;
        await _save(s);
        await Db.logAction(
            action:
                kind == 'bonus' ? 'Staff Bonus Added' : 'Staff Deduction Added',
            entity: 'Staff',
            entityId: '${widget.staffKey}',
            newValue: {
              'amount': kind == 'bonus' ? a : -a,
              'month': month,
              'note': note.text.trim()
            });
        return null;
      },
    );
  }

  Future<void> _reverseAdjustment(Map<String, dynamic> s, int index) async {
    final adjs = [
      for (final e in (s['adjustments'] as List?) ?? const [])
        Map<String, dynamic>.from(e as Map)
    ];
    final x = adjs[index];
    if (x['reversed'] == true) return;
    if (!await _confirm('ഇത് റദ്ദാക്കണോ? (Cancel this bonus / deduction?)',
        '${rs((x['amount'] as num?) ?? 0)} • ${x['note'] ?? ''}')) {
      return;
    }
    x['reversed'] = true;
    x['reversedAt'] = DateTime.now().toIso8601String();
    adjs[index] = x;
    s['adjustments'] = adjs;
    await _save(s);
    await Db.logAction(
        action: 'Staff Adjustment Reversed',
        entity: 'Staff',
        entityId: '${widget.staffKey}',
        newValue: {'amount': x['amount'], 'month': x['month']});
  }

  // ------------------------------------------------------------------ slip
  Future<void> _shareSlip(Map<String, dynamic> s, PayrollMonth p) async {
    final text = salarySlipText(s, p);
    final digits = '${s['phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 10) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted)
        toast(context,
            'ഫോൺ നമ്പർ ഇല്ല. സ്ലിപ്പ് കോപ്പി ചെയ്തു (No phone: slip copied)');
      return;
    }
    final phone = digits.length == 10 ? '91$digits' : digits;
    final uri = Uri.https('wa.me', '/$phone', {'text': text});
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) toast(context, 'WhatsApp തുറക്കാനായില്ല', error: true);
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('വേണ്ട (No)')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('ശരി (Yes)')),
          ],
        ),
      ) ==
      true;

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Db.staff.listenable(keys: [widget.staffKey]),
      builder: (context, _, __) {
        final s = _staff;
        if (s == null) {
          return const Scaffold(body: Center(child: Text('Staff not found')));
        }
        final p = payrollFor(s, _month);
        final current = payrollMonthKey(DateTime.now());
        return Scaffold(
          appBar: TekAppBar(
            title: Text('${s['name']}'),
            actions: [
              IconButton(
                key: const ValueKey('staff-slip-share'),
                tooltip: 'Salary slip – WhatsApp',
                icon: const Icon(Icons.share_rounded),
                onPressed: () => _shareSlip(s, p),
              ),
              IconButton(
                tooltip: 'Copy salary slip',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () async {
                  await Clipboard.setData(
                      ClipboardData(text: salarySlipText(s, p)));
                  if (context.mounted)
                    toast(context, 'സ്ലിപ്പ് കോപ്പി ചെയ്തു (Slip copied)');
                },
              ),
            ],
          ),
          body: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        key: const ValueKey('staff-month-prev'),
                        icon: const Icon(Icons.chevron_left_rounded),
                        onPressed: () =>
                            setState(() => _month = shiftMonth(_month, -1)),
                      ),
                      Text(staffMonthText(_month),
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w800)),
                      IconButton(
                        key: const ValueKey('staff-month-next'),
                        icon: const Icon(Icons.chevron_right_rounded),
                        onPressed: _month.compareTo(current) >= 0
                            ? null
                            : () =>
                                setState(() => _month = shiftMonth(_month, 1)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _summary(p),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        key: const ValueKey('staff-pay'),
                        onPressed: () => showSalaryPayDialog(
                            context, widget.staffKey,
                            month: _month),
                        child: const Text('ശമ്പളം കൊടുക്കുക'),
                      ),
                      OutlinedButton(
                        key: const ValueKey('staff-adjust'),
                        onPressed: () => _adjust(s, _month),
                        child: const Text('ബോണസ് / കുറവ്'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Text('ഹാജർ', style: _heading),
                  const SizedBox(height: 8),
                  _calendar(s),
                  const SizedBox(height: 18),
                  const Text('കൊടുത്ത പണം', style: _heading),
                  const SizedBox(height: 4),
                  if (p.payments.isEmpty)
                    const Text('ഈ മാസം ഒന്നും കൊടുത്തിട്ടില്ല.',
                        style: _softText),
                  ..._paymentRows(s),
                  const SizedBox(height: 18),
                  if (p.adjustmentEntries.isNotEmpty)
                    const Text('ബോണസ് / കുറവ്', style: _heading),
                  ..._adjustmentRows(s),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _summary(PayrollMonth p) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SalaryAccount(p),
          const SizedBox(height: 6),
          Text(
              'ഹാജർ ${p.present}, പകുതി ${p.halfDays}, ലീവ് ${p.absent}'
              '${p.hourDays > 0 ? ', ${hoursLabel(p.hours)}' : ''}',
              style: const TextStyle(
                  color: TekColors.textSecondary, fontSize: 13.5)),
        ],
      );

  Widget _calendar(Map<String, dynamic> s) {
    final start = monthStart(_month);
    final days = DateTime(start.year, start.month + 1, 0).day;
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    return Column(
      children: [
        Row(children: [
          for (final d in const ['തി', 'ചൊ', 'ബു', 'വ്യാ', 'വെ', 'ശ', 'ഞാ'])
            Expanded(
                child: Center(
                    child: Text(d,
                        style: const TextStyle(
                            color: TekColors.textSecondary, fontSize: 13)))),
        ]),
        const SizedBox(height: 4),
        GridView(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7, mainAxisExtent: 50),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 1; i < start.weekday; i++) const SizedBox.shrink(),
            for (var d = 1; d <= days; d++)
              () {
                final day = DateTime(start.year, start.month, d);
                return StaffDayCell(
                  key: ValueKey('staff-day-$d'),
                  staff: s,
                  day: day,
                  onTap: day.isAfter(today)
                      ? null
                      : () => pickStaffDay(
                          context, widget.staffKey, '${s['name']}', day),
                );
              }(),
          ],
        ),
        const SizedBox(height: 6),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
              'ഹാ = ഹാജർ, ½ = പകുതി, ലീ = ലീവ്, ₹ = ആ ദിവസത്തെ കൂലി കൊടുത്തു',
              style: TextStyle(color: TekColors.textSecondary, fontSize: 12.5)),
        ),
      ],
    );
  }

  List<Widget> _paymentRows(Map<String, dynamic> s) {
    final pays = (s['payments'] as List?) ?? const [];
    final out = <Widget>[];
    for (var i = pays.length - 1; i >= 0; i--) {
      final x = Map<String, dynamic>.from(pays[i] as Map);
      if ('${x['month']}' != _month) continue;
      final rev = x['reversed'] == true;
      final dt = DateTime.tryParse('${x['date']}')?.toLocal();
      final day = DateTime.tryParse('${x['day'] ?? ''}');
      final style = TextStyle(
          color: rev ? TekColors.textMuted : TekColors.textPrimary,
          fontSize: 14.5,
          fontFeatures: const [FontFeature.tabularFigures()],
          decoration: rev ? TextDecoration.lineThrough : null);
      final what = x['type'] == 'advance'
          ? 'അഡ്വാൻസ്'
          : x['type'] == 'daily'
              ? 'ദിവസക്കൂലി${day == null ? '' : ' (${DateFormat('dd-MM').format(day)})'}'
              : 'ശമ്പളം';
      out.add(Container(
        constraints: const BoxConstraints(minHeight: 44),
        decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: TekColors.border))),
        child: Row(children: [
          SizedBox(
              width: 58,
              child: Text(dt == null ? '' : DateFormat('dd-MM').format(dt),
                  style: style)),
          Expanded(
            child: Text(
                [
                  what,
                  staffPayModeLabel('${x['mode'] ?? ''}'),
                  if ('${x['note'] ?? ''}'.isNotEmpty) '${x['note']}',
                ].join(', '),
                style: style),
          ),
          Text(rs((x['amount'] as num?) ?? 0), style: style),
          SizedBox(
            width: 110,
            child: rev
                ? const Center(
                    child: Text('റദ്ദാക്കി',
                        style: TextStyle(
                            color: TekColors.textMuted, fontSize: 13)))
                : TextButton(
                    key: ValueKey('staff-pay-reverse-$i'),
                    onPressed: () => _reversePayment(_staff ?? s, i),
                    child: const Text('റദ്ദാക്കുക', softWrap: false),
                  ),
          ),
        ]),
      ));
    }
    return out;
  }

  List<Widget> _adjustmentRows(Map<String, dynamic> s) {
    final adjs = (s['adjustments'] as List?) ?? const [];
    final out = <Widget>[];
    for (var i = 0; i < adjs.length; i++) {
      final x = Map<String, dynamic>.from(adjs[i] as Map);
      if ('${x['month']}' != _month) continue;
      final rev = x['reversed'] == true;
      final a = (x['amount'] as num?)?.toDouble() ?? 0;
      out.add(ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text('${a >= 0 ? 'ബോണസ്' : 'കുറവ്'} ${rs(a.abs())}',
            style:
                TextStyle(decoration: rev ? TextDecoration.lineThrough : null)),
        subtitle: Text('${x['note'] ?? ''}${rev ? ' • റദ്ദാക്കി' : ''}'),
        trailing: rev
            ? null
            : IconButton(
                tooltip: 'Cancel',
                icon: const Icon(Icons.undo_rounded, color: Colors.red),
                onPressed: () => _reverseAdjustment(s, i),
              ),
      ));
    }
    return out;
  }
}
