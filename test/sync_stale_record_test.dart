// Dec 2026: the staff phone came back online after weeks and re-sent its old
// copies of items. Those old copies overwrote the shop PC's newer stock and
// prices. A cloud copy older than ours must not win.
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/crm/crm_messaging.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/connectivity'),
            (c) async => ['wifi']);
    dir = await Directory.systemTemp.createTemp('tek_sync_stale_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      await Hive.openBox(b);
    }
    for (final b in [kBoxCrmTemplates, kBoxCrmSettings, kBoxCrmCampaigns, kBoxMessageLog]) {
      await Hive.openBox(b);
    }
  });

  tearDownAll(() async {
    await SyncEngine.instance.stop();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  Map item(dynamic k) => Map.from(Db.items.get(k) as Map);

  test('older cloud copy keeps our fields and is sent back; newer one wins',
      () async {
    final e = SyncEngine.instance;
    await e.initForTesting(isOwner: true);
    final k = await Db.items.add({'_id': 'c1', 'name': 'NARZO 50I COMBO', 'stock': 0, 'sellingPrice': 1800.0});
    await Future.delayed(const Duration(milliseconds: 100));
    final ourU = item(k)['_u'] as int;
    await Hive.box('tek_sync_meta').put('ls:$boxItems|c1', 0);
    await Hive.box('tek_sync_outbox').clear();

    // the phone's weeks-old copy: old price, old time, no stock change
    await e.applyForTesting(boxItems, 'c1', {
      '_id': 'c1', 'name': 'NARZO 50I COMBO', 'stock': 0,
      'sellingPrice': 1500.0, '_u': ourU - 3600000,
    });
    expect(item(k)['sellingPrice'], 1800.0);
    expect(item(k)['_u'], ourU);
    expect(Hive.box('tek_sync_outbox').containsKey('$boxItems|c1'), isTrue);

    // a real later edit elsewhere (price change + one sold) is taken
    await e.applyForTesting(boxItems, 'c1', {
      '_id': 'c1', 'name': 'NARZO 50I COMBO', 'stock': 0,
      'sellingPrice': 2000.0, '_u': ourU + 1000,
    });
    expect(item(k)['sellingPrice'], 2000.0);
    expect(item(k)['stock'], 0);
  });

  test('cloud stock -1 shows 0, and its repair to 0 is not a phantom 1',
      () async {
    final e = SyncEngine.instance;
    final k = await Db.items.add({'_id': 'c2', 'name': 'COMBO A11', 'stock': 0});
    await Future.delayed(const Duration(milliseconds: 100));
    final u = item(k)['_u'] as int;
    await Hive.box('tek_sync_meta').put('ls:$boxItems|c2', 0);
    await e.applyForTesting(boxItems, 'c2',
        {'_id': 'c2', 'name': 'COMBO A11', 'stock': -1, '_u': u + 1});
    expect(item(k)['stock'], 0);
    await e.applyForTesting(boxItems, 'c2',
        {'_id': 'c2', 'name': 'COMBO A11', 'stock': 0, '_u': u + 2});
    expect(item(k)['stock'], 0); // was 1
    await e.applyForTesting(boxItems, 'c2',
        {'_id': 'c2', 'name': 'COMBO A11', 'stock': 2, '_u': u + 3});
    expect(item(k)['stock'], 2);
  });
}
