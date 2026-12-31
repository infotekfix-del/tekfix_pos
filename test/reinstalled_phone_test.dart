// A reinstalled staff phone replaced the shop's cash with its own small total
// and used bill numbers again (28-12-2026).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/pos/pos_service.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  late Directory dir;
  Box meta() => Hive.box('tek_sync_meta');
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('tekfix_reinstall_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      await Hive.openBox(b);
    }
    await SyncEngine.instance.openBoxes();
  });
  setUp(() async {
    await meta().clear();
    await Hive.box('tek_sync_outbox').clear();
    await Db.bank.clear();
  });
  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('balance already on the phone is not sent again', () async {
    await Db.bank.put('cash_in_hand', 50.0);
    await Db.bank.put('txn_log', [
      {'_id': 'a', 'account': 'Cash', 'amount': 50.0},
    ]);
    await SyncEngine.instance.ensureBankBaselineForTesting();
    expect(meta().get('ls:bank|cash_in_hand'), 50.0);
    expect(Hive.box('tek_sync_outbox').isEmpty, isTrue);
  });

  test('empty phone starts from 0, so its first sale is only added', () async {
    await SyncEngine.instance.ensureBankBaselineForTesting();
    expect(meta().get('ls:bank|cash_in_hand'), 0.0);
    expect(meta().get('ls:bank|bank_balance'), 0.0);
  });

  test('money saved before sync started is still sent', () async {
    await Db.moveMoney('Cash', 430, 'Sale X');
    await SyncEngine.instance.ensureBankBaselineForTesting();
    expect(meta().get('ls:bank|cash_in_hand'), 0.0); // 430 is the change
    expect(Hive.box('tek_sync_outbox').containsKey('bank|cash_in_hand'), isTrue);
  });

  test('an existing baseline is left alone', () async {
    await meta().put('ls:bank|cash_in_hand', 700.0);
    await Db.bank.put('cash_in_hand', 900.0);
    await SyncEngine.instance.ensureBankBaselineForTesting();
    expect(meta().get('ls:bank|cash_in_hand'), 700.0);
  });

  test('bill and job numbers already used are skipped', () async {
    await Db.sales.add({'invoice': 'INV-MUHAM-1001'});
    await Db.sales.add({'invoice': 'INV-MUHAM-1002'});
    expect(await PosService.instance.generateStaffInvoiceId('S', 'Muhammed'),
        'INV-MUHAM-1003');
    final job = await Db.nextJobId();
    await Db.services.add({'jobId': job});
    await Db.settings.put('job_seq', 0);
    expect(await Db.nextJobId(), isNot(job));
  });
}
