// Bill payments with a text vendor key ("47") move the party balance, and a
// duplicate payment can be reversed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/purchases/purchase_bill_service.dart';

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('tekfix_vpay_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('text vendor key adjusts the party', () async {
    await Db.parties.put(47, {'name': 'G NEXT', 'type': 'Supplier', 'balance': -1000.0});
    await Db.adjustParty('47', 500);
    expect((Db.parties.get(47) as Map)['balance'], -500.0);
    expect(Db.parties.containsKey('47'), isFalse);
  });

  test('pay twice, reverse the second', () async {
    await Db.parties.put(48, {'name': 'V', 'type': 'Supplier', 'balance': -3000.0});
    await Db.bank.put('cash_in_hand', 2000.0);
    final svc = PurchaseBillService.instance;
    await Hive.box(boxPurchaseBills).put('PB-1', {
      'billNumber': 'PB-1', 'vendorKey': '48', 'vendorName': 'V',
      'purchaseDate': DateTime(2026, 12, 1).toIso8601String(),
      'grandTotal': 3000.0, 'grandTotalPaise': 300000,
      'subtotal': 3000.0, 'subtotalPaise': 300000,
      'paidAmount': 0.0, 'paidAmountPaise': 0,
      'balanceDue': 3000.0, 'balanceDuePaise': 300000,
      'paymentStatus': 'Unpaid', 'status': 'CONFIRMED', 'payments': [], 'items': [],
    });
    for (var i = 0; i < 2; i++) {
      await svc.recordBillPayment(
          billKey: 'PB-1', amount: 500, paymentDate: DateTime.now(),
          paymentMethod: 'Cash', transactionReference: '',
          staffId: 's', staffName: 'S');
    }
    expect((Db.parties.get(48) as Map)['balance'], -2000.0);
    expect(Db.bank.get('cash_in_hand'), 1000.0);
    final second = Hive.box(boxVendorPayments).values
        .whereType<Map>().where((m) => m['billNumber'] == 'PB-1').last['paymentId'] as String;
    expect(await svc.reverseBillPayment(second), isTrue);
    expect(await svc.reverseBillPayment(second), isFalse);
    final bill = Hive.box(boxPurchaseBills).get('PB-1') as Map;
    expect(bill['balanceDue'], 2500.0);
    expect((bill['payments'] as List).length, 1);
    expect((Db.parties.get(48) as Map)['balance'], -2500.0);
    expect(Db.bank.get('cash_in_hand'), 1500.0);
  });
}
