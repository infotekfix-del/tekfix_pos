// Shop Daily Register: recharge cash is part of the expected drawer cash,
// and only the real leftover shows as Excess (owner rule 2026-11-21).
// Pure computation: no Hive, no Firestore.
import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/pos/daily_register_models.dart';
import 'package:tekfix_erp_pos/pos/daily_register_service.dart';
void main() {
  final svc = DailyRegisterService.instance;
  final sales = [
    {'total': 2000.0, 'subtotal': 2000.0, 'cash': 2000.0, 'items': const []},
  ];

  test('owner example: sales 2,000 + recharge 1,000, counted 3,500 -> Excess 500', () {
    final s = svc.computeDailySummary(
      sales: sales,
      date: DateTime(2026, 11, 21),
      openingCash: 0,
      rechargeCashCollection: 1000,
      physicalCashCount: 3500,
    );
    expect(s.expectedClosingCash, 3000);
    expect(s.cashDiscrepancy, 500);
    expect(s.cashExcess, 500);
    expect(s.cashShortage, 0);
  });

  test('counted 2,900 -> Shortage 100, only shown', () {
    final s = svc.computeDailySummary(
      sales: sales,
      date: DateTime(2026, 11, 21),
      rechargeCashCollection: 1000,
      physicalCashCount: 2900,
    );
    expect(s.cashShortage, 100);
    expect(s.cashExcess, 0);
    expect(s.rechargeCashCollection, 1000, reason: 'recharge cash is not reduced');
  });

  test('recharge cash survives save/load of a closed register', () {
    final s = svc.computeDailySummary(
      sales: sales, date: DateTime(2026, 11, 21), rechargeCashCollection: 1000,
      physicalCashCount: 3500);
    final back = DailyRegisterSummary.fromMap(s.toMap());
    expect(back.rechargeCashCollection, 1000);
    expect(back.expectedClosingCash, 3000);
  });


  test('evening agent collection: paid 1,000 cash -> no false shortage', () {
    final s = svc.computeDailySummary(
      sales: sales,
      date: DateTime(2026, 11, 21),
      rechargeCashCollection: 1000,
      distributorCashPaid: 1000,
      physicalCashCount: 2000,
    );
    expect(s.expectedClosingCash, 2000);
    expect(s.cashDiscrepancy, 0);
    expect(s.totalCashOutflows, 1000);
    final back = DailyRegisterSummary.fromMap(s.toMap());
    expect(back.distributorCashPaid, 1000);
    expect(back.expectedClosingCash, 2000);
  });

}
