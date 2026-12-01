// Vendor payment statement: every payment counts and the totals reconcile.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/purchases/purchase_bill_service.dart';
import 'package:tekfix_erp_pos/purchases/purchase_models.dart';

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('tekfix_vendor_pay_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('paid at entry + later + advance all count; balance matches', () async {
    const v = 5;
    final bills = Hive.box(boxPurchaseBills);
    final pays = Hive.box(boxVendorPayments);
    await bills.clear();
    await pays.clear();
    await bills.add({
      'billNumber': 'PB-1', 'vendorKey': v, 'grandTotal': 1000.0,
      'paymentStatus': 'Partial', 'items': [],
    });
    await bills.add({
      'billNumber': 'PB-2', 'vendorKey': v, 'grandTotal': 500.0,
      'paymentStatus': 'Unpaid', 'items': [],
    });
    // Draft bill: its old payment moved no money.
    await bills.add({
      'billNumber': 'PB-3', 'vendorKey': v, 'grandTotal': 900.0,
      'isDraft': true, 'paymentStatus': 'Draft', 'items': [],
    });
    Map<String, dynamic> pay(String id, String bill, double amt, String day,
            {bool adv = false, bool ret = false, String? notes}) =>
        {
          'paymentId': id, 'billNumber': bill, 'vendorKey': v,
          'amount': amt, 'paymentDate': day, 'paymentMethod': 'Cash',
          'isAdvance': adv, 'isReturn': ret, 'notes': notes,
        };
    await pays.add(pay('P1', 'PB-1', 300, '2026-11-01',
        notes: 'Payment recorded during purchase bill entry'));
    await pays.add(pay('P2', 'PB-1', 200, '2026-11-10'));
    await pays.add(pay('P3', '', 150, '2026-11-20', adv: true));
    await pays.add(pay('P4', '', 100, '2026-11-25', ret: true));
    await pays.add(pay('P5', 'PB-3', 900, '2026-11-26'));
    // Party balance: owe 1500 - 650 - 100 = 750 (negative = we owe).
    await Db.parties.put(v, {'name': 'Mobile World', 'balance': -750.0});

    final svc = PurchaseBillService.instance;
    final st = svc.getVendorPaymentStatement(v);
    final list = st['payments'] as List<VendorPaymentRecord>;
    expect(list.map((p) => p.paymentId), ['P4', 'P3', 'P2', 'P1']);
    expect(st['totalPurchases'], 1500.0);
    expect(st['totalPaid'], 650.0);
    expect(st['totalReturns'], 100.0);
    expect(st['balance'], 750.0);
    expect(st['opening'], 0.0);
    expect(svc.getVendorSummary(v)['totalPaid'], 650.0);
    expect(PurchaseBillService.paymentKind(list.last), contains('bill entry'));
    expect(PurchaseBillService.paymentKind(list[1]), contains('Advance'));

    // Ledger closing balance agrees.
    expect(svc.getVendorLedger(v).first.runningBalance, 750.0);
  });
}
