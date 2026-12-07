// Staff phones must receive shop data (customer balances etc.): sync never
// waits for a choice on a staff phone, and the Service tab's local copies
// read this device's copy only (no second writer fighting the sync engine).
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart' show boxItems, boxServices, boxSales, boxParties;
import 'package:tekfix_erp_pos/repairs/repair_service.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  test('staff phone: cloud copies are re-downloaded, phone work is uploaded',
      () {
    // Copies of shop data the staff app cached.
    expect(staffLegacyIsCloudCopy(boxItems, {'name': 'Battery'}), isTrue);
    expect(
        staffLegacyIsCloudCopy(boxServices, {'jobId': 'SRV-1'}), isTrue);
    // Made on the phone: kept and uploaded.
    expect(
        staffLegacyIsCloudCopy(
            boxServices, {'jobId': 'SRV-2', 'createdBy': 'SHAHAL'}),
        isFalse);
    expect(staffLegacyIsCloudCopy(boxSales, {'invoice': 'INV-1'}), isFalse);
    expect(staffLegacyIsCloudCopy(boxParties, {'name': 'Anu'}), isFalse);
  });

  test('Service tab reads the local copy only and refreshes on changes',
      () async {
    final dir = await Directory.systemTemp.createTemp('svc_stream');
    Hive.init(dir.path);
    final box = await Hive.openBox(boxServices);
    await box.put('a', {'jobId': 'SRV-1', 'status': 'Received'});
    final it = StreamIterator(RepairService.instance.streamRepairs('shop-1'));
    expect(await it.moveNext(), isTrue);
    expect(it.current.map((j) => j.id), ['SRV-1']);
    await box.put('a', {'jobId': 'SRV-1', 'status': 'Ready'});
    await box.put('b', {'jobId': 'SRV-2', 'status': 'Received'});
    expect(await it.moveNext(), isTrue); // one refresh for both writes
    expect(it.current.length, 2);
    expect(it.current.firstWhere((j) => j.id == 'SRV-1').status, 'Ready');
    expect(box.length, 2); // nothing written back
    await it.cancel();
    await Hive.close();
  });
}
