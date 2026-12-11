// Wrong stock from the old sync bugs: finding it and putting it right; the
// phone catalog no longer writes cloud copies into the item list.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/inventory/stock_check.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/pos/pos_service.dart';

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('tekfix_stockcheck_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('finds stock that does not match its history and extra copies', () {
    final rows = stockCheckRows({
      1: {'_id': 'a', 'name': 'Redmi 9 Display', 'stock': 17},
      2: {'_id': 'b', 'name': 'Type-C Cable', 'stock': 4},
      3: {'_id': 'c', 'name': 'redmi 9  display', 'stock': 16}, // copy
    }, [
      {'itemId': 'a', 'itemKey': 99, 'delta': 5}, // phone move: uid counts
      {'itemId': 'a', 'delta': -5},
      {'itemKey': 2, 'delta': 6}, // old move without uid
      {'itemKey': 2, 'delta': -2},
    ]);
    final a = rows.firstWhere((r) => r.key == 1);
    expect(a.history, 0);
    expect(a.mismatch, isTrue); // sold out but showing 17
    expect(a.extraCopy, isFalse);
    final b = rows.firstWhere((r) => r.key == 2);
    expect(b.mismatch, isFalse);
    final c = rows.firstWhere((r) => r.key == 3);
    expect(c.extraCopy, isTrue);
    expect(c.mismatch, isFalse);
    expect(a.doubled, isFalse); // history 0: not a double count
    final d = stockCheckRows({
      1: {'_id': 'd', 'name': 'Earphone', 'stock': 8},
      2: {'_id': 'e', 'name': 'Cable', 'stock': 7},
    }, [
      {'itemId': 'd', 'delta': 4},
      {'itemId': 'e', 'delta': 4},
    ]);
    expect(d.firstWhere((r) => r.key == 1).doubled, isTrue);
    expect(d.firstWhere((r) => r.key == 2).doubled, isFalse);
  });

  test('setting checked stock records the change in the history', () async {
    await Db.items.clear();
    await Db.stockMoves.clear();
    final k = await Db.items.add({'_id': 'x', 'name': 'Battery', 'stock': 17});
    await setCheckedStock(k, 2, 'Stock check: counted');
    expect(Db.items.get(k)['stock'], 2);
    final move = Db.stockMoves.values.single as Map;
    expect(move['delta'], -15);
  });

  test('phone catalog reads the items and never writes to them', () async {
    await Db.items.clear();
    await Db.items.add(
        {'_id': 'i1', 'name': 'Glass', 'stock': 3, 'sellingPrice': 100.0, 'costPrice': 40.0});
    final first =
        await PosService.instance.streamCatalogItems('shop').first;
    expect(first.single.name, 'Glass');
    expect(first.single.stock, 3);
    expect(Db.items.length, 1);
    expect((Db.items.values.single as Map)['costPrice'], 40.0);
  });
}
