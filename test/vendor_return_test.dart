import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/purchases/purchase_bill_service.dart';
import 'package:tekfix_erp_pos/purchases/vendor_return.dart';

void main() {
  late Directory dir;
  late dynamic vendor, earpod, newPod;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vendor_return_test_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      await Hive.openBox(b);
    }
    PurchaseBillService.ownerCheckForTesting = true;
    vendor = await Db.parties.add(
        {'name': 'Acme', 'type': 'Supplier', 'balance': -1000.0});
    earpod = await Db.items.add({'name': 'Earpod', 'stock': 5, 'costPrice': 500.0});
    newPod = await Db.items.add({'name': 'Earpod Pro', 'stock': 0, 'costPrice': 510.0});
  });

  tearDown(() async {
    PurchaseBillService.ownerCheckForTesting = null;
    await Hive.close();
    await dir.delete(recursive: true);
  });

  int stock(dynamic k) => (Db.items.get(k) as Map)['stock'] as int;
  double bal() => (Db.parties.get(vendor) as Map)['balance'] as double;

  test('send cuts stock only; same product back restores it', () async {
    final r = await VendorReturnService.send(
        vendorKey: vendor, itemKey: earpod, qty: 2, complaint: 'no sound');
    expect(stock(earpod), 3);
    expect(bal(), -1000.0);
    expect(Db.stockMoves.values.last['delta'], -2);

    expect(await VendorReturnService.receive(r), 0);
    expect(stock(earpod), 5);
    expect(bal(), -1000.0);
    expect(Hive.box(boxVendorReturns).get(r)['status'], 'Received');
    expect(() => VendorReturnService.receive(r), throwsStateError);
  });

  test('different, dearer product: we owe the vendor the difference', () async {
    final r = await VendorReturnService.send(
        vendorKey: vendor, itemKey: earpod, qty: 2, complaint: 'faulty');
    final diff = await VendorReturnService.receive(r,
        newItemKey: newPod, newPrice: 510);
    expect(diff, 20.0);
    expect(stock(newPod), 2);
    expect(stock(earpod), 3);
    expect(bal(), -1020.0);
  });

  test('cheaper replacement reduces payable; over-stock send is refused', () async {
    final r = await VendorReturnService.send(
        vendorKey: vendor, itemKey: earpod, qty: 1, complaint: 'faulty');
    await VendorReturnService.receive(r, newItemKey: newPod, newPrice: 450);
    expect(bal(), -950.0);
    expect(
        () => VendorReturnService.send(
            vendorKey: vendor, itemKey: earpod, qty: 99, complaint: 'x'),
        throwsArgumentError);
  });

  test('vendor cuts the amount from our bill: payable drops, stock stays', () async {
    final r = await VendorReturnService.send(
        vendorKey: vendor, itemKey: earpod, qty: 2, complaint: 'dead');
    expect(await VendorReturnService.receive(r, credit: 1000), -1000.0);
    expect(stock(earpod), 3);
    expect(bal(), 0.0);
    final rec = Hive.box(boxVendorReturns).get(r);
    expect(rec['status'], 'Received');
    expect(rec['credit'], 1000.0);
    final r2 = await VendorReturnService.send(
        vendorKey: vendor, itemKey: earpod, qty: 1, complaint: 'x');
    expect(() => VendorReturnService.receive(r2, credit: 0), throwsArgumentError);
  });

  test('staff cannot use it', () async {
    PurchaseBillService.ownerCheckForTesting = false;
    expect(
        () => VendorReturnService.send(
            vendorKey: vendor, itemKey: earpod, qty: 1, complaint: 'x'),
        throwsStateError);
  });
}
