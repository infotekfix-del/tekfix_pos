// ============================================================================
// TEKFIX ERP - STAFF DAILY PAY (ദിവസക്കൂലി) and HOURLY WORK
// Like the daily room-rent entry: pick a day, mark how the staff member
// worked (full day / half day / hours), and pay that day's wage in one step.
// The day's pay counts in the month's salary, so the monthly balance and
// advance keep working as before.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../main.dart' show Db, ModeSelector, formDialog, rs, tf, toast;
import 'staff_payroll.dart';

/// Asks how many hours were worked. Returns null when cancelled.
Future<double?> askHours(BuildContext context,
    {required String title, double? initial}) async {
  final c = TextEditingController(
      text: initial == null || initial <= 0
          ? ''
          : (initial == initial.roundToDouble()
              ? initial.toStringAsFixed(0)
              : '$initial'));
  String? error;
  return showDialog<double>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        void done() {
          final h = parseHours(c.text);
          if (h == null) {
            set(() => error = 'ശരിയായ സമയം നൽകുക (ഉദാ: 2, 1.5, 1:30)');
            return;
          }
          Navigator.pop(ctx, h);
        }

        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final h in const [1, 2, 3, 4, 5, 6])
                    ActionChip(
                      key: ValueKey('hours-chip-$h'),
                      label: Text('$h മണിക്കൂർ'),
                      onPressed: () => Navigator.pop(ctx, h.toDouble()),
                    ),
                ]),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('hours-field'),
                  controller: c,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'മണിക്കൂർ (ഉദാ: 2.5 അല്ലെങ്കിൽ 1:30)',
                  ),
                  onSubmitted: (_) => done(),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(error!,
                        style: TextStyle(
                            color: Colors.red.shade400, fontSize: 13)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('റദ്ദാക്കുക')),
            FilledButton(
                key: const ValueKey('hours-ok'),
                onPressed: done,
                child: const Text('ശരി')),
          ],
        );
      },
    ),
  );
}

/// Pays one day's wage (and marks the day). [day] defaults to today.
Future<void> showDailyPayDialog(BuildContext context, dynamic staffKey,
    {DateTime? day}) async {
  final raw = Db.staff.get(staffKey);
  if (raw is! Map) return;
  final name = '${raw['name'] ?? ''}';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  var d = day == null ? today : DateTime(day.year, day.month, day.day);
  if (d.isAfter(today)) d = today;

  Map<String, dynamic> staff() =>
      Map<String, dynamic>.from(Db.staff.get(staffKey) as Map? ?? raw);

  var mark = '';
  final hoursCtrl = TextEditingController();
  final amt = TextEditingController();
  final note = TextEditingController();
  var mode = 'Cash';

  // Loads the day's mark and fills the amount still to pay for it.
  void load() {
    final s = staff();
    final k = payrollDayKey(d);
    mark = '${((s['attendance'] as Map?) ?? const {})[k] ?? ''}';
    if (mark == 'Absent') mark = '';
    final h = hoursOn(s, k);
    hoursCtrl.text =
        h > 0 ? (h == h.roundToDouble() ? h.toStringAsFixed(0) : '$h') : '';
  }

  double earningFor(Map<String, dynamic> s) {
    final k = payrollDayKey(d);
    if (mark.isEmpty) return 0;
    final h = parseHours(hoursCtrl.text);
    if (mark == kHoursStatus && h == null) return 0;
    final marked =
        withAttendanceMark(s, k, mark, hours: mark == kHoursStatus ? h : null);
    return dayEarning(marked, k);
  }

  void fillAmount() {
    final s = staff();
    final left = earningFor(s) - dailyPaidOn(s, payrollDayKey(d));
    amt.text = left > 0
        ? (left == left.roundToDouble()
            ? left.toStringAsFixed(0)
            : left.toStringAsFixed(2))
        : '';
  }

  load();
  fillAmount();

  await formDialog(
    context,
    title: 'ദിവസക്കൂലി: $name',
    saveLabel: 'കൂലി നൽകുക',
    body: (set) {
      final s = staff();
      final k = payrollDayKey(d);
      final paid = dailyPaidOn(s, k);
      final earning = earningFor(s);
      final hourly = hourlyRateForMonth(s, payrollMonthKey(d));
      Widget markChip(String value, String label) => ChoiceChip(
            key: ValueKey('daily-mark-$value'),
            label: Text(label),
            selected: mark == value,
            onSelected: (_) => set(() {
              mark = value;
              fillAmount();
            }),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            IconButton(
              key: const ValueKey('daily-prev-day'),
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => set(() {
                d = DateTime(d.year, d.month, d.day - 1);
                load();
                fillAmount();
              }),
            ),
            Expanded(
              child: TextButton(
                onPressed: () async {
                  final p = await showDatePicker(
                    context: context,
                    initialDate: d,
                    firstDate: DateTime(2024),
                    lastDate: today,
                  );
                  if (p != null) {
                    set(() {
                      d = p;
                      load();
                      fillAmount();
                    });
                  }
                },
                child: Text(DateFormat('dd MMM yyyy, EEEE').format(d),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
            IconButton(
              key: const ValueKey('daily-next-day'),
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: d.isBefore(today)
                  ? () => set(() {
                        d = DateTime(d.year, d.month, d.day + 1);
                        load();
                        fillAmount();
                      })
                  : null,
            ),
          ]),
          const Text('അന്ന് എങ്ങനെ ജോലി ചെയ്തു?',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            markChip('Present', 'മുഴുവൻ ദിവസം'),
            markChip('Half Day', 'പകുതി ദിവസം'),
            markChip(kHoursStatus, 'മണിക്കൂർ'),
          ]),
          if (mark == kHoursStatus) ...[
            const SizedBox(height: 8),
            tf(hoursCtrl, 'എത്ര മണിക്കൂർ? (ഉദാ: 2, 1.5, 1:30)',
                number: true, onChanged: (_) => set(fillAmount)),
            Text('മണിക്കൂറിന് ${rs(double.parse(hourly.toStringAsFixed(2)))}',
                style: const TextStyle(fontSize: 12)),
          ],
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.teal.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('അന്നത്തെ കൂലി: ${rs(earning)}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              if (paid > 0) Text('ഇതിനകം നൽകിയത്: ${rs(paid)}'),
            ]),
          ),
          const SizedBox(height: 10),
          tf(amt, 'ഇപ്പോൾ നൽകുന്ന തുക ₹', number: true),
          tf(note, 'കുറിപ്പ് (Note)'),
          ModeSelector(value: mode, onChanged: (v) => set(() => mode = v)),
        ],
      );
    },
    onSave: () async {
      if (mark.isEmpty) return 'അന്ന് എങ്ങനെ ജോലി ചെയ്തു എന്ന് തിരഞ്ഞെടുക്കുക';
      double? h;
      if (mark == kHoursStatus) {
        h = parseHours(hoursCtrl.text);
        if (h == null) return 'ശരിയായ മണിക്കൂർ നൽകുക (ഉദാ: 2, 1.5, 1:30)';
      }
      final a = ((double.tryParse(amt.text.trim()) ?? 0) * 100).round() / 100;
      if (a <= 0) return 'ശരിയായ തുക നൽകുക';
      final k = payrollDayKey(d);
      final month = payrollMonthKey(d);
      final s = withAttendanceMark(staff(), k, mark, hours: h);
      final label = mark == kHoursStatus
          ? hoursLabel(h!)
          : (mark == 'Present' ? 'full day' : 'half day');
      final expenseKey = await Db.expenses.add({
        'category': 'Staff Salary',
        'title': 'Daily pay to $name ($k, $label)',
        'amount': a,
        'mode': mode,
        'createdAt': DateTime.now().toIso8601String(),
      });
      final pays = [
        for (final e in (s['payments'] as List?) ?? const [])
          Map<String, dynamic>.from(e as Map)
      ];
      pays.add({
        'id': 'PAY_${DateTime.now().microsecondsSinceEpoch}',
        'date': DateTime.now().toIso8601String(),
        'month': month,
        'day': k,
        'amount': a,
        'mode': mode,
        'type': 'daily',
        'note': note.text.trim(),
        'expenseKey': expenseKey,
      });
      s['payments'] = pays;
      await Db.staff.put(staffKey, s);
      await Db.moveMoney(mode, -a, 'Daily pay: $name ($k)');
      await Db.logAction(
          action: 'Staff Daily Pay',
          entity: 'Staff',
          entityId: '$staffKey',
          newValue: {
            'day': k,
            'status': mark,
            if (h != null) 'hours': h,
            'amount': a,
            'mode': mode,
          });
      if (context.mounted) toast(context, '$name: ${rs(a)} ദിവസക്കൂലി നൽകി');
      return null;
    },
  );
}
