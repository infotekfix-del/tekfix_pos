// ============================================================================
// TEKFIX ERP - STAFF DAILY PAY (ദിവസക്കൂലി) and HOURLY WORK
// Like the daily room-rent entry: pick a day, mark how the staff member
// worked (full day / half day / hours), and pay that day's wage in one step.
// The day's pay counts in the month's salary, so the monthly balance and
// advance keep working as before.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../main.dart' show Db, formDialog, rs, tf, toast;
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

/// Saves one payment to a staff member: payment list, expense and cash / bank.
/// [change] edits the fresh record first (daily pay marks the day with it).
Future<void> recordStaffPayment(
  dynamic staffKey, {
  required double amount,
  required String mode,
  required String month,
  required String type,
  String? day,
  String note = '',
  Map<String, dynamic> Function(Map<String, dynamic> staff)? change,
}) async {
  var s = Map<String, dynamic>.from(Db.staff.get(staffKey) as Map);
  if (change != null) s = change(s);
  final name = '${s['name'] ?? ''}';
  final what = type == 'daily'
      ? 'Daily pay'
      : type == 'advance'
          ? 'Advance'
          : 'Salary';
  final now = DateTime.now();
  final expenseKey = await Db.expenses.add({
    'category': 'Staff Salary',
    'title': '$what to $name (${day ?? month})',
    'amount': amount,
    'mode': mode,
    'createdAt': now.toIso8601String(),
  });
  s['payments'] = [
    ...?(s['payments'] as List?),
    {
      'id': 'PAY_${now.microsecondsSinceEpoch}',
      'date': now.toIso8601String(),
      'month': month,
      if (day != null) 'day': day,
      'amount': amount,
      'mode': mode,
      'type': type,
      'note': note,
      'expenseKey': expenseKey,
    },
  ];
  s['lastUpdated'] = now.toIso8601String();
  await Db.staff.put(staffKey, s);
  await Db.moveMoney(mode, -amount, '$what: $name (${day ?? month})');
  await Db.logAction(
      action: type == 'daily' ? 'Staff Daily Pay' : 'Salary Paid',
      entity: 'Staff',
      entityId: '$staffKey',
      newValue: {
        'amount': amount,
        'mode': mode,
        'month': month,
        'type': type,
        if (day != null) 'day': day,
      });
}

/// True for an expense written by the staff salary book (or its reversal).
bool isStaffBookExpense(dynamic expenseKey, Map e) {
  if (e['category'] != 'Staff Salary') return false;
  if (e['reversalOf'] != null) return true;
  return Db.staff.values.whereType<Map>().any((s) =>
      ((s['payments'] as List?) ?? const []).whereType<Map>().any(
          (p) => p['expenseKey'] == expenseKey && p['amount'] == e['amount']));
}

String staffPayModeLabel(String mode) =>
    mode == kPaidEarlier ? 'നേരത്തെ കൊടുത്തത്' : mode;

/// Cash / UPI / handed over earlier.
Widget _modePicker(String mode, ValueChanged<String> onChanged) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in const ['Cash', 'UPI', kPaidEarlier])
            ChoiceChip(
              key: ValueKey('pay-mode-$m'),
              label: Text(staffPayModeLabel(m)),
              selected: mode == m,
              onSelected: (_) => onChanged(m),
            ),
        ]),
        if (mode == kPaidEarlier)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
                'മുമ്പേ കൊടുത്ത പണം എഴുതിവെക്കാൻ മാത്രം. '
                'ക്യാഷിൽ നിന്നോ ബാങ്കിൽ നിന്നോ ഇപ്പോൾ കുറയില്ല.',
                style: TextStyle(fontSize: 13)),
          ),
      ],
    );

String _amountText(double v) =>
    v <= 0 ? '' : v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2);

/// Pays the balance (or part of it, or more as an advance) for [month].
Future<void> showSalaryPayDialog(BuildContext context, dynamic staffKey,
    {String? month}) async {
  final raw = Db.staff.get(staffKey);
  if (raw is! Map) return;
  final name = '${raw['name'] ?? ''}';
  final m = month ?? payrollMonthKey(DateTime.now());
  double due() =>
      payrollFor(Map<String, dynamic>.from(Db.staff.get(staffKey) as Map), m)
          .net;
  final amt = TextEditingController(text: _amountText(due()));
  final note = TextEditingController();
  var mode = 'Cash';
  double amount() =>
      ((double.tryParse(amt.text.trim()) ?? 0) * 100).round() / 100;

  await formDialog(
    context,
    title: '$name: ശമ്പളം കൊടുക്കുക',
    saveLabel: 'കൊടുത്തു',
    body: (set) {
      final d = due(), after = d - amount();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(d >= 0
              ? 'കൊടുക്കാനുള്ളത് ${rs(d)}'
              : 'ഇപ്പോൾ തന്നെ ${rs(-d)} കൂടുതൽ കൊടുത്തിട്ടുണ്ട്'),
          const SizedBox(height: 10),
          tf(amt, 'കൊടുക്കുന്ന തുക ₹',
              number: true, onChanged: (_) => set(() {})),
          Text(
            after >= 0
                ? 'ഇത് കഴിഞ്ഞാൽ ബാക്കി ${rs(after)}'
                : 'ഇത് കഴിഞ്ഞാൽ ${rs(-after)} അഡ്വാൻസ് ആകും',
            key: const ValueKey('pay-after'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          _modePicker(mode, (v) => set(() => mode = v)),
          const SizedBox(height: 14),
          tf(note, 'കുറിപ്പ്'),
        ],
      );
    },
    onSave: () async {
      final a = amount();
      if (a <= 0) return 'ശരിയായ തുക നൽകുക';
      await recordStaffPayment(staffKey,
          amount: a,
          mode: mode,
          month: m,
          type: due() > 0 ? 'salary' : 'advance',
          note: note.text.trim());
      if (context.mounted) toast(context, '$name: ${rs(a)} എഴുതി');
      return null;
    },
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

  Map<String, dynamic>? marked() {
    if (mark.isEmpty) return null;
    final h = mark == kHoursStatus ? parseHours(hoursCtrl.text) : null;
    if (mark == kHoursStatus && h == null) return null;
    return withAttendanceMark(staff(), payrollDayKey(d), mark, hours: h);
  }

  double suggestion() {
    final s = marked();
    return s == null ? 0 : dailyPaySuggestion(s, payrollDayKey(d));
  }

  void fillAmount() => amt.text = _amountText(suggestion());

  load();
  fillAmount();

  await formDialog(
    context,
    title: '$name: ദിവസക്കൂലി',
    saveLabel: 'കൊടുത്തു',
    body: (set) {
      final s = staff();
      final k = payrollDayKey(d);
      final paid = dailyPaidOn(s, k);
      final m = marked();
      final earning = m == null ? 0.0 : dayEarning(m, k);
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
          Text('അന്നത്തെ കൂലി ${rs(earning)}'
              '${paid > 0 ? ', കൊടുത്തത് ${rs(paid)}' : ''}'),
          if (earning > 0 && suggestion() == 0)
            const Text('ഈ ദിവസത്തെ കൂലി കൊടുത്തുകഴിഞ്ഞു.',
                key: ValueKey('daily-settled'),
                style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          tf(amt, 'ഇപ്പോൾ നൽകുന്ന തുക ₹', number: true),
          _modePicker(mode, (v) => set(() => mode = v)),
          const SizedBox(height: 14),
          tf(note, 'കുറിപ്പ്'),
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
      if (suggestion() == 0) {
        return 'ഈ ദിവസത്തെ കൂലി കൊടുത്തുകഴിഞ്ഞു. അഡ്വാൻസ് ആണെങ്കിൽ "ശമ്പളം കൊടുക്കുക" ഉപയോഗിക്കുക.';
      }
      await recordStaffPayment(staffKey,
          amount: a,
          mode: mode,
          month: payrollMonthKey(d),
          type: 'daily',
          day: k,
          note: note.text.trim(),
          change: (s) => withAttendanceMark(s, k, mark, hours: h));
      if (context.mounted) toast(context, '$name: ${rs(a)} ദിവസക്കൂലി എഴുതി');
      return null;
    },
  );
}
