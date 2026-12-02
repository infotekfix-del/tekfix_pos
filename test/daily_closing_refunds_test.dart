// Daily closing: returned bills and refunds give the right drawer cash.
import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/pos/daily_register_models.dart';
import 'package:tekfix_erp_pos/pos/daily_register_service.dart';

void main() {
  final day = DateTime(2026, 12, 2);
  const d = '2026-12-02';

  test('cash refunds come from the cash log', () {
    final log = [
      {'account': 'Cash', 'date': '${d}T10:00', 'amount': 500, 'note': 'Sale INV-1'},
      {'account': 'Cash', 'date': '${d}T11:00', 'amount': -500, 'note': 'Sales return INV-1'},
      // old bill returned today
      {'account': 'Cash', 'date': '${d}T12:00', 'amount': -300, 'note': 'Sales return INV-0'},
      // sold and cancelled the same day: both left out
      {'account': 'Cash', 'date': '${d}T13:00', 'amount': 200, 'note': 'Sale INV-2'},
      {'account': 'Cash', 'date': '${d}T13:30', 'amount': -200, 'note': 'Cancelled INV-2'},
      // UPI refund never leaves the drawer
      {'account': 'Bank', 'date': '${d}T14:00', 'amount': -900, 'note': 'Sales return INV-3'},
      // another day
      {'account': 'Cash', 'date': '2026-12-01T14:00', 'amount': -50, 'note': 'Sales return INV-9'},
    ];
    expect(cashRefundsFromLog(log, d), 800.0);
  });

  test('expected drawer cash with returned bills', () {
    final log = [
      {'account': 'Cash', 'date': '${d}T10:00', 'amount': 500, 'note': 'Sale INV-1'},
      {'account': 'Cash', 'date': '${d}T11:00', 'amount': -500, 'note': 'Sales return INV-1'},
      {'account': 'Cash', 'date': '${d}T12:00', 'amount': -300, 'note': 'Sales return INV-0'},
    ];
    final s = DailyRegisterService.instance.computeDailySummary(
      date: day,
      openingCash: 1000,
      cashLog: log,
      sales: [
        // sold for cash and returned today: in and out, net 0
        {'invoice': 'INV-1', 'total': 500.0, 'cash': 500.0, 'status': 'RETURNED', 'items': []},
        // a normal cash bill
        {'invoice': 'INV-5', 'total': 1200.0, 'cash': 1200.0, 'items': []},
        // returned bill paid by UPI: drawer not touched
        {'invoice': 'INV-6', 'total': 900.0, 'upi': 900.0, 'returned': true, 'items': []},
      ],
    );
    // 1000 opening + 500 + 1200 cash in - 500 - 300 cash refunds = 1900
    expect(s.rawExpectedClosingCash, 1900.0);
    expect(s.refunds, 800.0);
    expect(s.netRevenue, 1200.0); // returned bills are not sales
    expect(s.totalOrdersCount, 1);
  });
}
