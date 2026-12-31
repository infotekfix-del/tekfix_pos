// ============================================================================
// TEKFIX ERP - STAFF BOARD (attendance register and salary account)
// * Today: marked once; a marked day changes only through "തിരുത്തുക".
// * Forgotten days, last 7 days, and one account per staff member:
//   last month's balance + this month's work - paid = still to pay.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';

import '../main.dart' show Db, rs, toast;
import '../theme/tek_tokens.dart';
import 'staff_daily_pay.dart';
import 'staff_detail_screen.dart';
import 'staff_payroll.dart';

typedef StaffAction = void Function(dynamic key, Map<String, dynamic> staff);

const _present = 'Present';
const _half = 'Half Day';
const _absent = 'Absent';

const _weekdays = [
  'തിങ്കൾ', 'ചൊവ്വ', 'ബുധൻ', 'വ്യാഴം', 'വെള്ളി', 'ശനി', 'ഞായർ' //
];
const _months = [
  'ജനുവരി', 'ഫെബ്രുവരി', 'മാർച്ച്', 'ഏപ്രിൽ', 'മേയ്', 'ജൂൺ', //
  'ജൂലൈ', 'ഓഗസ്റ്റ്', 'സെപ്റ്റംബർ', 'ഒക്ടോബർ', 'നവംബർ', 'ഡിസംബർ'
];

/// "31 ഡിസംബർ, വ്യാഴം".
String staffDayText(DateTime d) =>
    '${d.day} ${_months[d.month - 1]}, ${_weekdays[d.weekday - 1]}';

/// "ഡിസംബർ 2026".
String staffMonthText(String monthKey) {
  final d = monthStart(monthKey);
  return '${_months[d.month - 1]} ${d.year}';
}

/// 31 or 29.5.
String staffDays(double d) =>
    d == d.roundToDouble() ? d.toStringAsFixed(0) : '$d';

const _soft = TextStyle(color: TekColors.textSecondary, fontSize: 13.5);
const _ink = TextStyle(color: TekColors.textPrimary, fontSize: 14.5);
const _strong = TextStyle(
    color: TekColors.textPrimary, fontSize: 14.5, fontWeight: FontWeight.w700);
const _figures = [FontFeature.tabularFigures()];

String _label(String s, [double hours = 0]) => s == _present
    ? 'ഹാജർ'
    : s == _half
        ? 'പകുതി ദിവസം'
        : s == kHoursStatus
            ? hoursLabel(hours)
            : 'ലീവ്';

/// Writes one attendance mark ('' clears it) and logs it. [hours] is needed
/// for [kHoursStatus].
Future<void> markStaffDay(dynamic key, DateTime day, String status,
    {double? hours}) async {
  final raw = Db.staff.get(key);
  if (raw is! Map) return;
  final k = payrollDayKey(day);
  final s = withAttendanceMark(Map<String, dynamic>.from(raw), k, status,
      hours: hours);
  await Db.staff.put(key, s);
  await Db.logAction(
      action: 'Attendance Marked',
      entity: 'Staff',
      entityId: '$key',
      newValue: {
        'date': k,
        'status': status.isEmpty ? 'cleared' : status,
        if (hours != null) 'hours': hours,
      });
}

/// Marks a day; for "hours" first asks how many hours.
Future<void> markStaffDayAsking(BuildContext context, dynamic key, String name,
    DateTime day, String status) async {
  if (status != kHoursStatus) return markStaffDay(key, day, status);
  final raw = Db.staff.get(key);
  final current = raw is Map
      ? hoursOn(Map<String, dynamic>.from(raw), payrollDayKey(day))
      : 0.0;
  final h = await askHours(context,
      title: '$name • ${DateFormat('dd MMM').format(day)} – എത്ര മണിക്കൂർ?',
      initial: current);
  if (h != null) await markStaffDay(key, day, kHoursStatus, hours: h);
}

/// Shows one day and lets the owner mark it or correct it.
Future<void> pickStaffDay(
    BuildContext context, dynamic key, String name, DateTime d) async {
  Map<String, dynamic> staff() =>
      Map<String, dynamic>.from(Db.staff.get(key) as Map? ?? const {});
  final k = payrollDayKey(d);
  final current = (staff()['attendance'] as Map?)?[k] as String?;
  final paid = dailyPaidOn(staff(), k);
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text('$name, ${staffDayText(d)}'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
              current == null
                  ? 'ഹാജർ രേഖപ്പെടുത്തിയിട്ടില്ല.'
                  : 'രേഖപ്പെടുത്തിയത്: ${_label(current, hoursOn(staff(), k))}'
                      '${paid > 0 ? '. കൂലി ${rs(paid)} കൊടുത്തു.' : '.'}',
              style: _soft),
        ),
        for (final (st, text) in const [
          (_present, 'ഹാജർ'),
          (_half, 'പകുതി ദിവസം'),
          (kHoursStatus, 'മണിക്കൂർ കണക്കിൽ'),
          (_absent, 'ലീവ്'),
        ])
          SimpleDialogOption(
            key: ValueKey('sheet-$st'),
            onPressed: () => Navigator.pop(ctx, st),
            child: Row(children: [
              Expanded(child: Text(text, style: _ink)),
              if (st == current) const Icon(Icons.check, size: 20),
            ]),
          ),
        if (current != null)
          SimpleDialogOption(
            key: const ValueKey('sheet-clear'),
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('രേഖപ്പെടുത്തിയത് മായ്ക്കുക', style: _ink),
          ),
        const Divider(),
        SimpleDialogOption(
          key: const ValueKey('sheet-daily-pay'),
          onPressed: () => Navigator.pop(ctx, '__pay'),
          child: const Text('ഈ ദിവസത്തെ കൂലി കൊടുക്കുക', style: _strong),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == '__pay') {
    await showDailyPayDialog(context, key, day: d);
    return;
  }
  if (choice == current && choice != kHoursStatus) return;
  if (paid > 0 && (choice.isEmpty || choice == _absent)) {
    toast(context,
        'ഈ ദിവസത്തെ കൂലി ${rs(paid)} കൊടുത്തതാണ്. ആദ്യം കലണ്ടർ പേജിൽ ആ പണം റദ്ദാക്കുക.',
        error: true);
    return;
  }
  await markStaffDayAsking(context, key, name, d, choice);
}

/// The salary sum the way it is written in an account book.
class SalaryAccount extends StatelessWidget {
  final PayrollMonth p;
  const SalaryAccount(this.p, {super.key});

  @override
  Widget build(BuildContext context) {
    Widget line(String what, double v, {bool minus = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(child: Text(what, style: _soft)),
            const SizedBox(width: 12),
            Text('${minus ? '− ' : ''}${rs(v)}',
                style: _ink.copyWith(fontFeatures: _figures)),
          ]),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p.carriedIn > 0) line('കഴിഞ്ഞ മാസത്തെ ബാക്കി', p.carriedIn),
        line('ജോലി: ${staffDays(p.daysWorked)} ദിവസം × ${rs(p.dailyRate)}', p.earned),
        if (p.adjustments > 0) line('ബോണസ്', p.adjustments),
        if (p.adjustments < 0) line('കുറവ്', -p.adjustments, minus: true),
        if (p.carriedIn < 0)
          line('കഴിഞ്ഞ മാസം കൂടുതൽ കൊടുത്തത്', -p.carriedIn, minus: true),
        line('ഈ മാസം കൊടുത്തത്', p.paid, minus: p.paid > 0),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: Divider(color: TekColors.textMuted),
        ),
        Row(children: [
          Expanded(
            child: Text(
                p.net > 0
                    ? 'ഇനി കൊടുക്കാനുള്ളത്'
                    : p.net < 0
                        ? 'കൂടുതൽ കൊടുത്തത് (അടുത്ത മാസം കുറയും)'
                        : 'എല്ലാം കൊടുത്തുതീർത്തു',
                style: _strong),
          ),
          const SizedBox(width: 12),
          Text(rs(p.net.abs()),
              key: const ValueKey('salary-net'),
              style: _strong.copyWith(fontSize: 20, fontFeatures: _figures)),
        ]),
      ],
    );
  }
}

/// One day square: date on top, what was marked below. ₹ = that day's wage paid.
class StaffDayCell extends StatelessWidget {
  final Map<String, dynamic> staff;
  final DateTime day;
  final String? top;
  final VoidCallback? onTap;
  const StaffDayCell(
      {super.key,
      required this.staff,
      required this.day,
      this.top,
      this.onTap});

  @override
  Widget build(BuildContext context) {
    final k = payrollDayKey(day);
    final st = (staff['attendance'] as Map?)?[k] as String?;
    final h = hoursOn(staff, k);
    final paid = dailyPaidOn(staff, k) > 0;
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day) == day;
    final mark = st == null
        ? ''
        : st == _present
            ? 'ഹാ'
            : st == _half
                ? '½'
                : st == kHoursStatus
                    ? '${h == h.roundToDouble() ? h.toStringAsFixed(0) : h}h'
                    : 'ലീ';
    return Semantics(
      button: onTap != null,
      label:
          '${staffDayText(day)}, ${st == null ? 'രേഖപ്പെടുത്തിയിട്ടില്ല' : _label(st, h)}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          decoration: BoxDecoration(
            color: st == null ? null : TekColors.elevatedSurface,
            border: Border.all(
                color: today ? TekColors.textPrimary : TekColors.border),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${top == null ? '' : '$top '}${day.day}',
                  style: TextStyle(
                      fontSize: 12,
                      color: onTap == null
                          ? TekColors.textMuted
                          : TekColors.textSecondary)),
              Text(paid ? '$mark ₹' : mark,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: st == _absent
                          ? TekColors.error
                          : TekColors.textPrimary)),
            ]),
          ),
        ),
      ),
    );
  }
}

class StaffBoard extends StatefulWidget {
  final VoidCallback? onAdd;
  final StaffAction onEdit;
  final StaffAction onDelete;
  const StaffBoard(
      {super.key, this.onAdd, required this.onEdit, required this.onDelete});

  @override
  State<StaffBoard> createState() => _StaffBoardState();
}

class _StaffBoardState extends State<StaffBoard> {
  bool _showAllMissing = false;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Db.staff.listenable(),
      builder: (context, _, __) {
        final staff = <dynamic, Map<String, dynamic>>{
          for (final k in Db.staff.keys)
            if (Db.staff.get(k) is Map)
              k: Map<String, dynamic>.from(Db.staff.get(k) as Map),
        };
        final add = widget.onAdd == null
            ? const SizedBox.shrink()
            : Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: widget.onAdd,
                  child: const Text('പുതിയ ജീവനക്കാരനെ ചേർക്കുക'),
                ),
              );
        if (staff.isEmpty) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('ജീവനക്കാരെ ചേർത്തിട്ടില്ല.', style: _soft),
              const SizedBox(height: 12),
              add,
            ]),
          );
        }
        final now = DateTime.now();
        final today = payrollDayKey(now);
        final unmarked = staff.values
            .where((s) => (s['attendance'] as Map?)?[today] == null)
            .length;
        final missing = missingAttendance(staff, now: now);
        return Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
              children: [
                Text(staffDayText(now), style: _strong.copyWith(fontSize: 19)),
                const SizedBox(height: 2),
                Text(
                    unmarked == 0
                        ? 'ഇന്നത്തെ ഹാജർ രേഖപ്പെടുത്തി.'
                        : '$unmarked പേരുടെ ഇന്നത്തെ ഹാജർ ബാക്കിയുണ്ട്.',
                    style: _soft),
                if (missing.isNotEmpty) _missingList(missing),
                for (final e in staff.entries) _staff(e.key, e.value, now),
                const SizedBox(height: 16),
                add,
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _box({Key? key, required Widget child}) => Container(
        key: key,
        margin: const EdgeInsets.only(top: 16),
        decoration: BoxDecoration(
          color: TekColors.cardBg,
          border: Border.all(color: TekColors.border),
          borderRadius: BorderRadius.circular(4),
        ),
        child: child,
      );

  // ---------------------------------------------------------------- missing
  Widget _missingList(List<MissingAttendance> missing) {
    final shown = _showAllMissing ? missing : missing.take(8).toList();
    return _box(
      key: const ValueKey('staff-missing-panel'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('ഹാജർ എഴുതാൻ വിട്ടുപോയ ${missing.length} ദിവസം',
                style: _strong),
            const SizedBox(height: 6),
            for (final m in shown)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    Text('${staffDayText(m.day)}, ${m.staffName}', style: _ink),
                    _MarkButtons(
                      keyPrefix:
                          'missing-${m.staffKey}-${payrollDayKey(m.day)}',
                      onMark: (st) => markStaffDayAsking(
                          context, m.staffKey, m.staffName, m.day, st),
                    ),
                  ],
                ),
              ),
            if (missing.length > 8)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () =>
                      setState(() => _showAllMissing = !_showAllMissing),
                  child: Text(_showAllMissing
                      ? 'കുറച്ച് കാണിക്കുക'
                      : 'എല്ലാം കാണിക്കുക (${missing.length})'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ one person
  Widget _staff(dynamic key, Map<String, dynamic> s, DateTime now) {
    final name = '${s['name'] ?? ''}';
    final todayKey = payrollDayKey(now);
    final today = (s['attendance'] as Map?)?[todayKey] as String?;
    final day0 = DateTime(now.year, now.month, now.day);

    final attendance = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('ഇന്നത്തെ ഹാജർ', style: _soft),
        const SizedBox(height: 6),
        if (today == null)
          _MarkButtons(
            keyPrefix: 'today-$key',
            onMark: (st) => markStaffDayAsking(context, key, name, now, st),
          )
        else
          Row(children: [
            const Icon(Icons.check, size: 20, color: TekColors.success),
            const SizedBox(width: 6),
            Flexible(
                child: Text(_label(today, hoursOn(s, todayKey)),
                    key: ValueKey('today-marked-$key'), style: _strong)),
            const SizedBox(width: 8),
            TextButton(
              key: ValueKey('today-change-$key'),
              onPressed: () => pickStaffDay(context, key, name, day0),
              child: const Text('തിരുത്തുക'),
            ),
          ]),
        const SizedBox(height: 14),
        const Text('കഴിഞ്ഞ 7 ദിവസം', style: _soft),
        const SizedBox(height: 6),
        SizedBox(
          height: 52,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 6; i >= 0; i--)
                Expanded(child: () {
                  final d = DateTime(now.year, now.month, now.day - i);
                  return StaffDayCell(
                    key: ValueKey('week-$key-$i'),
                    staff: s,
                    day: d,
                    onTap: () => pickStaffDay(context, key, name, d),
                  );
                }()),
            ],
          ),
        ),
      ],
    );

    final account = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SalaryAccount(payrollFor(s, payrollMonthKey(now))),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton(
            key: ValueKey('staff-pay-$key'),
            onPressed: () => showSalaryPayDialog(context, key),
            child: const Text('ശമ്പളം കൊടുക്കുക'),
          ),
          OutlinedButton(
            key: ValueKey('staff-daily-pay-$key'),
            onPressed: () => showDailyPayDialog(context, key),
            child: const Text('ദിവസക്കൂലി'),
          ),
          OutlinedButton(
            key: ValueKey('staff-details-$key'),
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => StaffDetailScreen(staffKey: key))),
            child: const Text('കലണ്ടറും പഴയ കണക്കും'),
          ),
        ]),
      ],
    );

    return _box(
      key: ValueKey('staff-card-$key'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: Row(children: [
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: name, style: _strong.copyWith(fontSize: 17)),
                  if ('${s['role'] ?? ''}'.isNotEmpty)
                    TextSpan(text: '   ${s['role']}', style: _soft),
                ])),
              ),
              PopupMenuButton<StaffAction>(
                key: ValueKey('staff-menu-$key'),
                tooltip: '$name: കൂടുതൽ',
                onSelected: (f) => f(key, s),
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: widget.onEdit,
                      child: const Text('വിവരങ്ങൾ മാറ്റുക')),
                  PopupMenuItem(
                      value: widget.onDelete,
                      child: const Text('ഡിലീറ്റ് ചെയ്യുക')),
                ],
              ),
            ]),
          ),
          const Divider(),
          LayoutBuilder(
            builder: (_, c) => c.maxWidth < 760
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        attendance,
                        const SizedBox(height: 18),
                        account
                      ],
                    ),
                  )
                : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: attendance)),
                        const VerticalDivider(width: 1),
                        Expanded(
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: account)),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Four choices for a day that has not been marked yet.
class _MarkButtons extends StatelessWidget {
  final String keyPrefix;
  final ValueChanged<String> onMark;
  const _MarkButtons({required this.keyPrefix, required this.onMark});

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (st, text) in const [
          (_present, 'ഹാജർ'),
          (_half, 'പകുതി'),
          (kHoursStatus, 'മണിക്കൂർ'),
          (_absent, 'ലീവ്'),
        ])
          OutlinedButton(
            key: ValueKey('$keyPrefix-$st'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(56, 38),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: () => onMark(st),
            child: Text(text),
          ),
      ]);
}
