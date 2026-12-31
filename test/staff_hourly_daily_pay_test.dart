// Hourly work and daily pay (ദിവസക്കൂലി) for staff.
import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/staff/staff_payroll.dart';

Map<String, dynamic> staff(
        {double rate = 400, double? shift, double? hourly}) =>
    {
      'name': 'ANU',
      'phone': '9000000001',
      'dailyRate': rate,
      if (shift != null) 'shiftHours': shift,
      if (hourly != null) 'hourlyRate': hourly,
      'attendance': <String, dynamic>{},
      'payments': <dynamic>[],
      'adjustments': <dynamic>[],
    };

void main() {
  test('parseHours accepts 2, 2.5 and 1:30; rejects bad values', () {
    expect(parseHours('2'), 2);
    expect(parseHours(' 2.5 '), 2.5);
    expect(parseHours('1:30'), 1.5);
    expect(parseHours('0:45'), 0.75);
    expect(parseHours('0'), isNull);
    expect(parseHours('25'), isNull);
    expect(parseHours('1:75'), isNull);
    expect(parseHours('abc'), isNull);
  });

  test('hours day: hours x (daily rate / 8)', () {
    var s = staff();
    s = withAttendanceMark(s, '2026-12-03', kHoursStatus, hours: 2);
    expect(dayEarning(s, '2026-12-03'), 100); // 400 / 8 * 2
    s = withAttendanceMark(s, '2026-12-04', 'Present');
    s = withAttendanceMark(s, '2026-12-05', 'Half Day');
    final p = payrollFor(s, '2026-12');
    expect(p.hourDays, 1);
    expect(p.hours, 2);
    expect(p.earned, 100 + 400 + 200);
    expect(p.daysWorked, 1.75);
  });

  test('own shift hours and a fixed hourly rate', () {
    var s = staff(shift: 10);
    s = withAttendanceMark(s, '2026-12-03', kHoursStatus, hours: 3);
    expect(dayEarning(s, '2026-12-03'), 120); // 400 / 10 * 3
    s['hourlyRate'] = 60.0;
    expect(dayEarning(s, '2026-12-03'), 180);
  });

  test('changing a day from hours to present removes the hours', () {
    var s = staff();
    s = withAttendanceMark(s, '2026-12-03', kHoursStatus, hours: 2);
    s = withAttendanceMark(s, '2026-12-03', 'Present');
    expect(hoursOn(s, '2026-12-03'), 0);
    s = withAttendanceMark(s, '2026-12-03', '');
    expect((s['attendance'] as Map).containsKey('2026-12-03'), isFalse);
    expect(() => withAttendanceMark(s, '2026-12-03', kHoursStatus),
        throwsArgumentError);
  });

  test('daily pay counts as paid for that month and that day', () {
    var s = staff();
    s = withAttendanceMark(s, '2026-12-03', kHoursStatus, hours: 2);
    s = withAttendanceMark(s, '2026-12-04', 'Present');
    (s['payments'] as List).addAll([
      {
        'month': '2026-12',
        'day': '2026-12-03',
        'amount': 100.0,
        'type': 'daily'
      },
      {
        'month': '2026-12',
        'day': '2026-12-04',
        'amount': 400.0,
        'type': 'daily',
        'reversed': true
      },
      {'month': '2026-12', 'amount': 150.0, 'type': 'salary'},
    ]);
    expect(dailyPaidOn(s, '2026-12-03'), 100);
    expect(dailyPaidOn(s, '2026-12-04'), 0); // reversed
    final p = payrollFor(s, '2026-12');
    expect(p.paidDaily, 100);
    expect(p.paidSalary, 150);
    expect(p.paid, 250);
    expect(p.net, 500 - 250);
    // Carried into January.
    expect(payrollFor(s, '2027-01').carriedIn, 250);
  });

  test('slip and month report mention hours and daily pay', () {
    var s = staff();
    s = withAttendanceMark(s, '2026-12-03', kHoursStatus, hours: 1.5);
    (s['payments'] as List).add({
      'month': '2026-12',
      'day': '2026-12-03',
      'amount': 75.0,
      'type': 'daily'
    });
    final p = payrollFor(s, '2026-12');
    final slip = salarySlipText(s, p);
    expect(slip, contains('1.5 മണിക്കൂർ'));
    expect(slip, contains('ദിവസക്കൂലി ₹75'));
    final report = salaryReportText(salaryReport({1: s}, '2026-12'), '2026-12');
    expect(report, contains('1.5 മണിക്കൂർ'));
  });

  test('edit form saves shift hours and clears a blank hourly rate', () {
    final s = applyStaffEdit({...staff(hourly: 70)},
        name: 'ANU',
        role: '',
        phone: '9000000001',
        dailyRate: 400,
        monthlySalary: 12000,
        pin: '1111',
        location: '',
        shiftHours: 6,
        hourlyRate: 0,
        now: DateTime(2026, 12, 5));
    expect(s['shiftHours'], 6);
    expect(s.containsKey('hourlyRate'), isFalse);
    expect(hourlyRateForMonth(s, '2026-12'), closeTo(66.67, 0.01));
  });

  test('daily pay never suggests more than is still owed', () {
    final now = DateTime(2026, 12, 20);
    Map<String, dynamic> staff(double salaryPaid) => {
          'dailyRate': 350.0,
          'attendance': {'2026-12-18': 'Present', '2026-12-19': 'Present'},
          'payments': [
            {'month': '2026-12', 'type': 'salary', 'amount': salaryPaid}
          ],
        };
    expect(dailyPaySuggestion(staff(0), '2026-12-19', now: now), 350);
    expect(dailyPaySuggestion(staff(500), '2026-12-19', now: now), 200);
    // Both days already covered by the salary payment.
    expect(dailyPaySuggestion(staff(700), '2026-12-19', now: now), 0);
  });
}
