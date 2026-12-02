// Audit fixes: bill dates follow the local day; a purchase return paid back
// in cash does not reduce what we owe twice.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/pos/daily_register_service.dart';
import 'package:tekfix_erp_pos/purchases/purchase_bill_service.dart';
import 'package:tekfix_erp_pos/utils/tek_helpers.dart';

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('tekfix_audit_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('UTC bill dates are read in local time', () async {
    const utc = '2026-12-02T19:30:00.000Z';
    final local = DateTime.parse(utc).toLocal();
    expect(tekDt(utc).isUtc, isFalse);
    expect(tekDt(utc).day, local.day);

    await Db.sales.clear();
    await Db.sales.add({'invoice': 'N-1', 'saleDate': utc, 'total': 10.0, 'cash': 10.0});
    final onLocalDay = await DailyRegisterService.instance
        .getSalesForDate(DateTime(local.year, local.month, local.day));
    expect(onLocalDay.map((s) => s['invoice']), ['N-1']);
  });

  test('purchase return refunded in cash: balance and statement agree',
      () async {
    PurchaseBillService.ownerCheckForTesting = true;
    addTearDown(() => PurchaseBillService.ownerCheckForTesting = null);
    final v = await Db.parties.add(
        {'name': 'Spare Hub', 'type': 'Supplier', 'balance': -1000.0});
    await Hive.box(boxPurchaseBills).clear();
    await Hive.box(boxVendorPayments).clear();
    await Hive.box(boxPurchaseBills).add({
      'billNumber': 'PB-R1', 'vendorKey': v, 'grandTotal': 1000.0,
      'paymentStatus': 'Unpaid', 'items': [],
    });
    await Db.bank.put('cash_in_hand', 0.0);
    await PurchaseBillService.instance.recordPurchaseReturn(
      vendorKey: v,
      vendorName: 'Spare Hub',
      returnAmountPaise: 30000,
      returnReference: 'RET-1',
      returnType: 'cash_refund',
      staffId: 'o',
      staffName: 'Owner',
    );
    // Vendor gave the cash back: we still owe 1000.
    expect(Db.parties.get(v)['balance'], -1000.0);
    expect(Db.cash, 300.0);
    final st = PurchaseBillService.instance.getVendorPaymentStatement(v);
    expect(st['balance'], 1000.0);
    expect(st['opening'], 0.0); // purchases - paid - returns explains it all
    expect(PurchaseBillService.instance.getVendorLedger(v).first.runningBalance,
        1000.0);
  });
}
