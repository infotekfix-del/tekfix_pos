// Shop Daily Register: recharge cash is part of the expected drawer cash,
// and only the real leftover shows as Excess (owner rule 2026-11-21).
// Pure computation: no Hive, no Firestore.
import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/pos/daily_register_models.dart';
import 'package:tekfix_erp_pos/pos/daily_register_service.dart';
import 'package:tekfix_erp_pos/recharge/recharge_history.dart';

Map<String, dynamic> rc(double amount,
        {String mode = 'cash',
        bool collected = true,
        String date = '2026-11-21',
        String status = 'success',
        Map<String, dynamic> more = const {}}) =>
    {
      'shopId': 'S1',
      'amount': amount,
      'amountPaise': (amount * 100).round(),
      'paymentMode': mode,
      'customerPaymentCollected': collected,
      'dateString': date,
      'status': status,
      'updatedAt': '2026-11-21T06:00:00.000Z',
      ...more,
    };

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

  test('old recharge cash: collected cash of that day, minus cash refunds', () {
    final box = {
      'a': rc(500),
      'b': rc(500, more: {'shopId': ''}), // old record without a shop
      'c': rc(300, mode: 'upi'),
      'd': rc(200, collected: false), // credit
      'e': rc(400, date: '2026-11-20'),
      'f': rc(100, more: {'refundAmount': 100, 'refundMethod': 'cash'}),
      'g': rc(700, status: 'corrected'),
      'h': rc(900, more: {'shopId': 'S2'}),
      'i': rc(500, more: {'rechargeId': 'a'}), // the same recharge again
    };
    expect(oldRechargeCashPaise(box, '2026-11-21', 'S1'), 100000);
  });
}
