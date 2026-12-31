// ============================================================================
// TEKFIX ERP - STAFF PAYROLL (pure rules, no I/O)
// ============================================================================
//
// Staff record (Hive box tek_staff) fields used here:
//   attendance  : { 'yyyy-MM-dd': 'Present' | 'Half Day' | 'Hours' | 'Absent' }
//   workHours   : { 'yyyy-MM-dd': hours }  (for 'Hours' days only)
//   shiftHours  : hours in a full day (default 8); hourlyRate (optional)
//   payments    : [ {date, month 'yyyy-MM', amount, mode, note,
//                    type: 'salary' | 'advance' | 'daily', day?: 'yyyy-MM-dd'
//                    (daily pay for one day), reversed?: bool} ]
//   adjustments : [ {date, month, amount (+ bonus / - deduction), note,
//                    reversed?: bool} ]
//
// Balance carries forward month to month from [kPayrollCarryStartMonth]:
//   net(month) = carriedIn + earned + adjustments - paid
// net > 0  : salary still to pay (ബാക്കി)
// net < 0  : advance already given (അഡ്വാൻസ്), recovered next month.
// ============================================================================

import '../attendance/attendance_models.dart';
import 'salary_calculator.dart';

/// Months before this are not carried forward (older records may have been
/// settled outside the app).
const String kPayrollCarryStartMonth = '2026-11';

/// Attendance status for a short visit paid by the hour (1, 2, 2.5 hours...).
const String kHoursStatus = 'Hours';

/// Payment mode for wages handed over earlier and only written down now: the
/// salary and the expense count, Cash in Hand and the bank stay as they are.
const String kPaidEarlier = 'Paid earlier';

/// Hours in a full working day ([dailyRate] / this = hourly rate).
const double kDefaultShiftHours = 8;

String payrollMonthKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

String payrollDayKey(DateTime d) =>
    '${payrollMonthKey(d)}-${d.day.toString().padLeft(2, '0')}';

DateTime monthStart(String monthKey) {
  final p = monthKey.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]));
}

String shiftMonth(String monthKey, int delta) {
  final d = monthStart(monthKey);
  return payrollMonthKey(DateTime(d.year, d.month + delta));
}

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
double _r2(double v) => (v * 100).round() / 100;

List<Map<String, dynamic>> _list(dynamic v) => [
      for (final e in (v as List?) ?? const [])
        if (e is Map) Map<String, dynamic>.from(e)
    ];

class PayrollMonth {
  final String month;
  final int present;
  final int halfDays;
  final int hourDays; // days paid by the hour
  final double hours; // total hours on those days
  final double hourlyRate;
  final int absent;
  final double dailyRate;
  final int daysInMonth;
  final double earned;
  final double adjustments; // + bonus, - deduction
  final double paidSalary;
  final double paidAdvance;
  final double paidDaily; // daily pay (ദിവസക്കൂലി) given for single days
  final double carriedIn; // + owed to staff, - advance from earlier months
  final List<Map<String, dynamic>> payments; // this month, incl. reversed
  final List<Map<String, dynamic>> adjustmentEntries;

  const PayrollMonth({
    required this.month,
    required this.present,
    required this.halfDays,
    this.hourDays = 0,
    this.hours = 0,
    this.hourlyRate = 0,
    required this.absent,
    required this.dailyRate,
    required this.daysInMonth,
    required this.earned,
    required this.adjustments,
    required this.paidSalary,
    required this.paidAdvance,
    this.paidDaily = 0,
    required this.carriedIn,
    required this.payments,
    required this.adjustmentEntries,
  });

  /// Full days, half days and hours as days (8 hours = 1 day).
  double get daysWorked => _r2(present + 0.5 * halfDays +
      (dailyRate > 0 && hourlyRate > 0 ? hours * hourlyRate / dailyRate : 0));
  double get monthlySalary => _r2(dailyRate * daysInMonth);
  double get paid => _r2(paidSalary + paidAdvance + paidDaily);

  /// > 0 still to pay, < 0 advance.
  double get net => _r2(carriedIn + earned + adjustments - paid);
}

double shiftHoursOf(Map<String, dynamic> staff) {
  final h = _num(staff['shiftHours']);
  return h > 0 && h <= 24 ? h : kDefaultShiftHours;
}

/// Hourly rate for [month]: the saved hourly rate, or daily rate / shift hours.
double hourlyRateForMonth(Map<String, dynamic> staff, String month) {
  final explicit = _num(staff['hourlyRate']);
  if (explicit > 0) return explicit;
  return dailyRateForMonth(staff, month) / shiftHoursOf(staff);
}

/// Hours saved for an 'Hours' day (0 if none).
double hoursOn(Map<String, dynamic> staff, String dayKey) =>
    _num(((staff['workHours'] as Map?) ?? const {})[dayKey]);

/// What the staff member earned on one day from its attendance mark.
double dayEarning(Map<String, dynamic> staff, String dayKey) {
  final st = '${((staff['attendance'] as Map?) ?? const {})[dayKey] ?? ''}';
  final month = dayKey.substring(0, 7);
  final rate = dailyRateForMonth(staff, month);
  if (st == 'Present') return _r2(rate);
  if (st == 'Half Day') return _r2(rate / 2);
  if (st == kHoursStatus) {
    return _r2(hoursOn(staff, dayKey) * hourlyRateForMonth(staff, month));
  }
  return 0;
}

/// Daily pay already given for one day (reversed entries not counted).
double dailyPaidOn(Map<String, dynamic> staff, String dayKey) {
  var t = 0.0;
  for (final x in _list(staff['payments'])) {
    if (x['reversed'] == true || '${x['type']}' != 'daily' || '${x['day']}' != dayKey) {
      continue;
    }
    t += _num(x['amount']);
  }
  return _r2(t);
}

/// What to suggest when paying [dayKey]'s wage: never more than is still owed
/// overall, so a day already covered by a salary payment is not paid twice.
double dailyPaySuggestion(Map<String, dynamic> staff, String dayKey,
    {DateTime? now}) {
  final left = dayEarning(staff, dayKey) - dailyPaidOn(staff, dayKey);
  final owed = payrollFor(staff, payrollMonthKey(now ?? DateTime.now())).net;
  final v = left < owed ? left : owed;
  return v > 0 ? _r2(v) : 0;
}

/// Staff record with one day's attendance set. [status] '' clears the day.
/// For [kHoursStatus], [hours] is saved in workHours; other marks remove it.
Map<String, dynamic> withAttendanceMark(
    Map<String, dynamic> staff, String dayKey, String status,
    {double? hours, DateTime? now}) {
  final s = Map<String, dynamic>.from(staff);
  final att = Map<String, dynamic>.from((s['attendance'] as Map?) ?? const {});
  final wh = Map<String, dynamic>.from((s['workHours'] as Map?) ?? const {});
  if (status.isEmpty) {
    att.remove(dayKey);
    wh.remove(dayKey);
  } else if (status == kHoursStatus) {
    if (hours == null || hours <= 0) throw ArgumentError('hours must be > 0');
    att[dayKey] = kHoursStatus;
    wh[dayKey] = _r2(hours);
  } else {
    att[dayKey] = status;
    wh.remove(dayKey);
  }
  s['attendance'] = att;
  s['workHours'] = wh;
  s['lastUpdated'] = (now ?? DateTime.now()).toIso8601String();
  return s;
}

/// "2", "2.5", "1:30" (1 h 30 min) -> hours; null if not between 0 and 24.
double? parseHours(String raw) {
  final t = raw.trim();
  double? h;
  final m = RegExp(r'^(\d{1,2}):(\d{1,2})$').firstMatch(t);
  if (m != null) {
    final min = int.parse(m.group(2)!);
    if (min < 60) h = int.parse(m.group(1)!) + min / 60;
  } else {
    h = double.tryParse(t);
  }
  if (h == null || h <= 0 || h > 24) return null;
  return _r2(h);
}

/// "2 മണിക്കൂർ", "1.5 മണിക്കൂർ".
String hoursLabel(double h) =>
    '${h == h.roundToDouble() ? h.toStringAsFixed(0) : h.toString()} മണിക്കൂർ';

/// Daily rate for [month]. A salary change is saved in `rateHistory`
/// ({from: 'yyyy-MM', rate}) so earlier months keep the old rate.
double dailyRateForMonth(Map<String, dynamic> staff, String month) {
  double? best;
  var bestFrom = '';
  for (final e in _list(staff['rateHistory'])) {
    final from = '${e['from'] ?? ''}';
    final r = _num(e['rate']);
    if (r <= 0 || from.compareTo(month) > 0) continue;
    if (best == null || from.compareTo(bestFrom) >= 0) {
      best = r;
      bestFrom = from;
    }
  }
  return best ?? SalaryCalculator.getDailyRate(staff, monthStart(month));
}

/// Saved staff record after the add / edit form. Everything already on the
/// record (attendance, payments, bonus / deductions, join date, ...) is kept.
/// A changed daily rate starts from [now]'s month; earlier months keep the
/// old rate.
Map<String, dynamic> applyStaffEdit(
  Map<String, dynamic>? old, {
  required String name,
  required String role,
  required String phone,
  required double dailyRate,
  required double monthlySalary,
  required String pin,
  required String location,
  double? shiftHours,
  double? hourlyRate,
  DateTime? now,
}) {
  final t = now ?? DateTime.now();
  final out = <String, dynamic>{...?old};
  out['attendance'] ??= <String, dynamic>{};
  out['payments'] ??= <dynamic>[];
  out['adjustments'] ??= <dynamic>[];
  out['joinedAt'] ??= t.toIso8601String();
  if (old != null) {
    final month = payrollMonthKey(t);
    final oldRate = dailyRateForMonth(old, month);
    if ((oldRate - dailyRate).abs() >= 0.005) {
      final hist = _list(old['rateHistory']);
      if (hist.isEmpty) hist.add({'from': '0000-01', 'rate': oldRate});
      hist.removeWhere((e) => '${e['from']}' == month);
      hist.add({'from': month, 'rate': dailyRate});
      out['rateHistory'] = hist;
    }
  }
  out
    ..['name'] = name
    ..['role'] = role
    ..['phone'] = phone
    ..['dailyRate'] = dailyRate
    ..['daily_rate'] = dailyRate
    ..['monthlySalary'] = monthlySalary
    ..['pin'] = pin
    ..['lastLocation'] = location
    ..['lastUpdated'] = t.toIso8601String();
  if (shiftHours != null) out['shiftHours'] = shiftHours;
  if (hourlyRate != null) {
    if (hourlyRate > 0) {
      out['hourlyRate'] = hourlyRate;
    } else {
      out.remove('hourlyRate');
    }
  }
  return out;
}

/// Checks the add / edit staff form. null = OK, else the message to show.
String? validateStaffForm({
  required String name,
  required String phone,
  required String pin,
  required double? dailyRate,
  required Iterable<Map<String, dynamic>> otherStaff,
}) {
  if (name.trim().isEmpty) return 'പേര് നൽകുക (Enter name)';
  final digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.length < 10) return 'ശരിയായ 10 അക്ക ഫോൺ നമ്പർ നൽകുക';
  if (!RegExp(r'^\d{4}$').hasMatch(pin.trim())) {
    return '4 അക്ക ലോഗിൻ PIN നൽകുക (Enter 4-digit PIN)';
  }
  if (dailyRate == null || dailyRate <= 0) {
    return 'പ്രതിദിന വേതനം നൽകുക (Enter daily rate)';
  }
  for (final o in otherStaff) {
    if ('${o['pin'] ?? ''}' == pin.trim()) {
      return 'ഈ PIN ${o['name']} ഉപയോഗിക്കുന്നുണ്ട്. വേറെ PIN നൽകുക.';
    }
    final od = '${o['phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
    if (od.length >= 10 && od.substring(od.length - 10) == digits.substring(digits.length - 10)) {
      return 'ഈ ഫോൺ നമ്പർ ${o['name']} ഉപയോഗിക്കുന്നുണ്ട്.';
    }
  }
  return null;
}

// ------------------------------------------------------------ month report
class SalaryReportRow {
  final dynamic staffKey;
  final String name;
  final PayrollMonth p;
  const SalaryReportRow(this.staffKey, this.name, this.p);
}

/// One row per staff member for [month], sorted by name.
List<SalaryReportRow> salaryReport(Map<dynamic, Map<String, dynamic>> staffByKey, String month) {
  final rows = [
    for (final e in staffByKey.entries)
      SalaryReportRow(e.key, '${e.value['name'] ?? ''}', payrollFor(e.value, month)),
  ];
  rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return rows;
}

/// Plain-text month report for all staff (copy / WhatsApp).
String salaryReportText(List<SalaryReportRow> rows, String month,
    {String shopName = 'TEKFIX Digital'}) {
  String r(double v) => '₹${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';
  var earned = 0.0, paid = 0.0, toPay = 0.0, advance = 0.0;
  final b = StringBuffer()
    ..writeln('🧾 $shopName – Staff Salary Report')
    ..writeln('📅 Month: $month')
    ..writeln('');
  for (final x in rows) {
    final p = x.p;
    earned += p.earned + p.adjustments;
    paid += p.paid;
    if (p.net >= 0) {
      toPay += p.net;
    } else {
      advance += -p.net;
    }
    b
      ..writeln('👤 ${x.name}')
      ..writeln('   ദിവസം ${p.daysWorked} (ഹാജർ ${p.present}, പകുതി ${p.halfDays}'
          '${p.hourDays > 0 ? ', ${hoursLabel(p.hours)}' : ''}, ലീവ് ${p.absent})')
      ..writeln('   നേടിയത് ${r(p.earned)}'
          '${p.adjustments == 0 ? '' : ' • ${p.adjustments > 0 ? 'ബോണസ്' : 'കുറവ്'} ${r(p.adjustments.abs())}'}'
          '${p.carriedIn == 0 ? '' : ' • കഴിഞ്ഞ മാസം ${p.carriedIn > 0 ? '+' : '-'}${r(p.carriedIn.abs())}'}')
      ..writeln('   നൽകിയത് ${r(p.paid)} • '
          '${p.net >= 0 ? 'ഇനി നൽകാൻ ${r(p.net)}' : 'അഡ്വാൻസ് ${r(-p.net)}'}');
  }
  b
    ..writeln('')
    ..writeln('ആകെ നേടിയത്: ${r(_r2(earned))}')
    ..writeln('ആകെ നൽകിയത്: ${r(_r2(paid))}')
    ..writeln('ആകെ ഇനി നൽകാൻ: ${r(_r2(toPay))}');
  if (advance > 0) b.writeln('ആകെ അഡ്വാൻസ്: ${r(_r2(advance))}');
  return b.toString().trim();
}

/// Month summary with carry-forward from [kPayrollCarryStartMonth].
PayrollMonth payrollFor(Map<String, dynamic> staff, String month, {DateTime? now}) {
  final att = Map<String, dynamic>.from((staff['attendance'] as Map?) ?? const {});
  final pays = _list(staff['payments']);
  final adjs = _list(staff['adjustments']);
  final ref = monthStart(month);
  final rate = dailyRateForMonth(staff, month);

  ({
    int p,
    int h,
    int hd,
    double hrs,
    int a,
    double earned,
    double adj,
    double sal,
    double adv,
    double daily
  }) one(String m) {
    // Each month uses its own rate (a raise does not change earlier months).
    final rate = dailyRateForMonth(staff, m);
    final hourly = hourlyRateForMonth(staff, m);
    var p = 0, h = 0, hd = 0, a = 0;
    var hrs = 0.0;
    att.forEach((d, st) {
      if (!d.startsWith(m)) return;
      if (st == 'Present') p++;
      if (st == 'Half Day') h++;
      if (st == kHoursStatus) {
        hd++;
        hrs += hoursOn(staff, d);
      }
      if (st == 'Absent') a++;
    });
    final earned = _r2(rate * (p + 0.5 * h) + hourly * hrs);
    var adj = 0.0;
    for (final x in adjs) {
      if ('${x['month']}' == m && x['reversed'] != true) adj += _num(x['amount']);
    }
    var sal = 0.0, adv = 0.0, daily = 0.0;
    for (final x in pays) {
      if ('${x['month']}' != m || x['reversed'] == true) continue;
      final type = '${x['type'] ?? 'salary'}';
      if (type == 'advance') {
        adv += _num(x['amount']);
      } else if (type == 'daily') {
        daily += _num(x['amount']);
      } else {
        sal += _num(x['amount']);
      }
    }
    return (
      p: p,
      h: h,
      hd: hd,
      hrs: _r2(hrs),
      a: a,
      earned: earned,
      adj: _r2(adj),
      sal: _r2(sal),
      adv: _r2(adv),
      daily: _r2(daily),
    );
  }

  var carried = 0.0;
  if (month.compareTo(kPayrollCarryStartMonth) > 0) {
    var m = kPayrollCarryStartMonth;
    var guard = 0;
    while (m.compareTo(month) < 0 && guard++ < 240) {
      final o = one(m);
      carried = _r2(carried + o.earned + o.adj - o.sal - o.adv - o.daily);
      m = shiftMonth(m, 1);
    }
  }
  final o = one(month);
  return PayrollMonth(
    month: month,
    present: o.p,
    halfDays: o.h,
    hourDays: o.hd,
    hours: o.hrs,
    hourlyRate: hourlyRateForMonth(staff, month),
    absent: o.a,
    dailyRate: rate,
    daysInMonth: SalaryCalculator.getDaysInMonth(ref),
    earned: o.earned,
    adjustments: o.adj,
    paidSalary: o.sal,
    paidAdvance: o.adv,
    paidDaily: o.daily,
    carriedIn: carried,
    payments: [for (final x in pays) if ('${x['month']}' == month) x],
    adjustmentEntries: [for (final x in adjs) if ('${x['month']}' == month) x],
  );
}

/// Plain-text salary slip (for WhatsApp / copy).
String salarySlipText(Map<String, dynamic> staff, PayrollMonth p,
    {String shopName = 'TEKFIX Digital'}) {
  String r(double v) => '₹${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';
  final b = StringBuffer()
    ..writeln('🧾 $shopName – Salary Slip')
    ..writeln('👤 ${staff['name']}${'${staff['role'] ?? ''}'.isEmpty ? '' : ' (${staff['role']})'}')
    ..writeln('📅 Month: ${p.month}')
    ..writeln('')
    ..writeln('ഹാജർ (Present): ${p.present}  •  Half day: ${p.halfDays}  •  ലീവ്: ${p.absent}');
  if (p.hourDays > 0) {
    b.writeln('മണിക്കൂർ ജോലി: ${p.hourDays} ദിവസം, ആകെ ${hoursLabel(p.hours)} × ${r(_r2(p.hourlyRate))}');
  }
  b
    ..writeln('ജോലി ചെയ്ത ദിവസം: ${p.daysWorked}')
    ..writeln('പ്രതിദിന വേതനം: ${r(p.dailyRate)}')
    ..writeln('നേടിയത് (Earned): ${r(p.earned)}');
  if (p.adjustments != 0) {
    b.writeln('${p.adjustments > 0 ? 'ബോണസ്' : 'കുറവ്'} (Adjustment): ${r(p.adjustments)}');
  }
  if (p.carriedIn != 0) {
    b.writeln(p.carriedIn > 0
        ? 'കഴിഞ്ഞ മാസത്തെ ബാക്കി: ${r(p.carriedIn)}'
        : 'കഴിഞ്ഞ മാസത്തെ അഡ്വാൻസ്: -${r(-p.carriedIn)}');
  }
  b
    ..writeln('നൽകിയത് (Paid): ${r(p.paid)}'
        '${p.paidDaily > 0 ? '  (ദിവസക്കൂലി ${r(p.paidDaily)})' : ''}')
    ..writeln('')
    ..writeln(p.net >= 0
        ? '✅ ഇനി നൽകാനുള്ളത്: ${r(p.net)}'
        : '⚠️ അഡ്വാൻസ് (അടുത്ത മാസം കുറയ്ക്കും): ${r(-p.net)}');
  return b.toString().trim();
}

/// Maps an owner-approved staff-app attendance record to the manual
/// attendance status used for salary. null = leave it to the owner.
String? statusFromApproved(AttendanceRecord r) {
  if (r.approvalStatus != 'approved') return null;
  return statusForApprovedRecord(r);
}

/// Same mapping for a record the owner has just approved.
String? statusForApprovedRecord(AttendanceRecord r) {
  if (r.status == 'absent' || r.status == 'leave') return 'Absent';
  if (r.dutyStage.startsWith('Full Duty')) return 'Present';
  if (r.dutyStage.startsWith('Half Duty')) return 'Half Day';
  return null;
}

/// 'YYYY-MM-DD' or 'yyyyMMdd' -> 'yyyy-MM-dd' (null if unreadable).
String? normalizeAttendanceDate(String raw) {
  final s = raw.trim();
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s)) return s;
  if (RegExp(r'^\d{8}$').hasMatch(s)) {
    return '${s.substring(0, 4)}-${s.substring(4, 6)}-${s.substring(6, 8)}';
  }
  return null;
}

/// Finds the staff record for a staff-app record (by phone, then by name).
dynamic findStaffKey(Map<dynamic, Map<String, dynamic>> staffByKey,
    {required String staffId, required String staffName}) {
  String digits(String v) => v.replaceAll(RegExp(r'\D'), '');
  final id = digits(staffId);
  if (id.length >= 10) {
    for (final e in staffByKey.entries) {
      final ph = digits('${e.value['phone'] ?? ''}');
      if (ph.length >= 10 && ph.endsWith(id.substring(id.length - 10))) {
        return e.key;
      }
    }
  }
  final n = staffName.trim().toLowerCase();
  if (n.isEmpty) return null;
  for (final e in staffByKey.entries) {
    if ('${e.value['name'] ?? ''}'.trim().toLowerCase() == n) return e.key;
  }
  return null;
}

// ------------------------------------------------------------------ missing
class MissingAttendance {
  final dynamic staffKey;
  final String staffName;
  final DateTime day;
  const MissingAttendance(this.staffKey, this.staffName, this.day);
}

/// Days on which a staff member has no attendance mark, from the first day
/// they were marked (or joined) - never before the payroll carry start - up
/// to yesterday. Newest first. Today is handled by the quick "today" buttons.
List<MissingAttendance> missingAttendance(
  Map<dynamic, Map<String, dynamic>> staffByKey, {
  DateTime? now,
  int maxDaysBack = 62,
}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final floor = monthStart(kPayrollCarryStartMonth);
  final limit = today.subtract(Duration(days: maxDaysBack));
  final out = <MissingAttendance>[];
  staffByKey.forEach((key, s) {
    final att = Map<String, dynamic>.from((s['attendance'] as Map?) ?? const {});
    DateTime? start;
    for (final k in att.keys) {
      final d = DateTime.tryParse(k);
      if (d != null && (start == null || d.isBefore(start))) start = d;
    }
    final joined = DateTime.tryParse('${s['joinedAt'] ?? s['createdAt'] ?? ''}');
    if (joined != null && (start == null || joined.isBefore(start))) {
      start = DateTime(joined.year, joined.month, joined.day);
    }
    if (start == null) return; // never marked: nothing to chase yet
    if (start.isBefore(floor)) start = floor;
    if (start.isBefore(limit)) start = limit;
    for (var d = start; d.isBefore(today); d = DateTime(d.year, d.month, d.day + 1)) {
      if (att[payrollDayKey(d)] == null) {
        out.add(MissingAttendance(key, '${s['name'] ?? ''}', d));
      }
    }
  });
  out.sort((a, b) {
    final c = b.day.compareTo(a.day);
    return c != 0 ? c : a.staffName.compareTo(b.staffName);
  });
  return out;
}
