// "Sale to Customer" pressed on the wrong job: undo returns the bill and
// puts the job back to Ready.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_undo_bill_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
    await Db.settings.put('shop_id', 'shop_undo');
  });

  test('undoServiceBill returns stock + cash and reopens the job', () async {
    await Db.bank.put('cash_in_hand', 1000.0);
    final itemKey = await Db.items.add({'_id': 'u-display', 'name': 'Display', 'stock': 2});
    final jobKey = await Db.services.add({
      'jobId': 'SRV-1',
      'status': 'COMPLETED',
      'billCreated': true,
      'invoice': 'INV-9',
      'deliveryStatus': 'DELIVERED',
      'advance': 200.0,
    });
    final saleKey = await Db.sales.add({
      'invoice': 'INV-9',
      'serviceBill': true,
      'serviceJobId': 'SRV-1',
      'total': 1500.0,
      'cash': 800.0,
      'items': [
        {'name': 'Service #SRV-1', 'qty': 1, 'price': 500.0},
        {'itemId': 'u-display', 'name': 'Display [INVENTORY]', 'qty': 1, 'price': 1000.0},
      ],
      'status': 'SOLD',
    });

    await Db.undoServiceBill(jobKey);

    final job = Map.from(Db.services.get(jobKey) as Map);
    expect(job['status'], 'Ready');
    expect(job['billCreated'], false);
    expect(job['invoice'], isNull);
    expect(job['advance'], 200.0); // advance stays with the job
    expect(Map.from(Db.sales.get(saleKey) as Map)['status'], 'RETURNED');
    expect(Map.from(Db.items.get(itemKey) as Map)['stock'], 3);
    expect(Db.cash, 200.0);

    // A job without a bill cannot be undone.
    expect(() => Db.undoServiceBill(jobKey), throwsStateError);
  });
}
