// Staff management fixes: edit keeps bonus / deductions, a raise does not
// change earlier months, form checks, phone matching, month salary report.
import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/staff/staff_payroll.dart';

Map<String, dynamic> base() => {
      'name': 'SHAHAL',
      'phone': '9946268502',
      'pin': '1234',
      'dailyRate': 350.0,
      'attendance': <String, dynamic>{
        for (var d = 1; d <= 10; d++) '2026-11-${d.toString().padLeft(2, '0')}': 'Present',
        for (var d = 1; d <= 10; d++) '2026-12-${d.toString().padLeft(2, '0')}': 'Present',
      },
      'payments': <dynamic>[],
      'adjustments': <dynamic>[
        {'month': '2026-11', 'amount': 500.0, 'note': 'bonus'},
      ],
      'joinedAt': '2026-11-01T09:00:00.000',
    };

Map<String, dynamic> edit(Map<String, dynamic> old, double rate, DateTime now) => applyStaffEdit(old,
    name: 'SHAHAL',
    role: 'SERVICE',
    phone: '9946268502',
    dailyRate: rate,
    monthlySalary: rate * 30,
    pin: '1234',
    location: 'Store',
    now: now);

void main() {
  test('edit keeps attendance, payments, bonus / deductions and join date', () {
    final s = edit(base(), 350, DateTime(2026, 12, 5));
    expect((s['adjustments'] as List).length, 1);
    expect((s['attendance'] as Map).length, 20);
    expect(s['joinedAt'], '2026-11-01T09:00:00.000');
    expect(s['rateHistory'], isNull); // rate unchanged
  });

  test('a raise applies from this month; November keeps the old rate', () {
    final before = payrollFor(base(), '2026-12');
    final s = edit(base(), 400, DateTime(2026, 12, 5));
    final nov = payrollFor(s, '2026-11');
    final dec = payrollFor(s, '2026-12');
    expect(nov.dailyRate, 350);
    expect(nov.earned, 3500);
    expect(dec.dailyRate, 400);
    expect(dec.earned, 4000);
    // November balance (3500 + 500 bonus) carried in, unchanged by the raise.
    expect(dec.carriedIn, before.carriedIn);
    expect(dec.carriedIn, 4000);
  });

  test('carry-forward uses each month\'s own rate (monthly salary staff)', () {
    final s = base()
      ..remove('dailyRate')
      ..['monthlySalary'] = 9300.0; // Nov 30 days = 310/day, Dec 31 = 300/day
    final dec = payrollFor(s, '2026-12');
    expect(dec.carriedIn, 3100 + 500);
    expect(dec.earned, 3000);
  });

  test('form checks: phone, 4-digit PIN, rate, duplicate PIN / phone', () {
    String? v({String name = 'A', String phone = '9876543210', String pin = '1111', double? rate = 300,
            List<Map<String, dynamic>> others = const []}) =>
        validateStaffForm(name: name, phone: phone, pin: pin, dailyRate: rate, otherStaff: others);
    expect(v(), isNull);
    expect(v(name: ' '), isNotNull);
    expect(v(phone: '12345'), isNotNull);
    expect(v(pin: '12a4'), isNotNull);
    expect(v(pin: '123'), isNotNull);
    expect(v(rate: 0), isNotNull);
    expect(v(others: [{'name': 'B', 'pin': '1111', 'phone': '9000000000'}]), contains('B'));
    expect(v(others: [{'name': 'C', 'pin': '2222', 'phone': '+91 98765 43210'}]), contains('C'));
  });

  test('staff-app match by phone ignores short phone numbers', () {
    final staff = <dynamic, Map<String, dynamic>>{
      1: {'name': 'X', 'phone': '2'},
      2: {'name': 'SHAHAL', 'phone': '9946268502'},
    };
    expect(findStaffKey(staff, staffId: '919946268502', staffName: ''), 2);
    expect(findStaffKey(staff, staffId: '9876543212', staffName: ''), isNull);
  });

  test('month report: rows and totals text', () {
    final a = base()..['payments'] = [
        {'month': '2026-12', 'amount': 5000.0, 'type': 'salary'}
      ];
    final b = {...base(), 'name': 'ANU', 'phone': '9000000001', 'pin': '2222'};
    final rows = salaryReport({1: a, 2: b}, '2026-12');
    expect(rows.map((r) => r.name), ['ANU', 'SHAHAL']);
    expect(rows[1].p.net, 4000 + 3500 - 5000);
    final t = salaryReportText(rows, '2026-12');
    expect(t, contains('ആകെ നൽകിയത്: ₹5000'));
    expect(t, contains('ആകെ ഇനി നൽകാൻ: ₹10000'));
  });
}
