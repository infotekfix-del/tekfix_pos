// Job sheet: typing a known phone number fills in the customer's name.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/crm/crm_app.dart';
import 'package:tekfix_erp_pos/main.dart';

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('tekfix_name_lookup_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('name from parties, past jobs, then past bills', () async {
    await Db.parties.clear();
    await Db.services.clear();
    await Db.sales.clear();
    await Db.parties.add({'name': 'Anu Party', 'phone': '+91 98460 11111'});
    await Db.services.add({
      'customerName': 'Old Job Name', 'phone': '9846022222',
      'createdAt': '2026-01-01T10:00:00',
    });
    await Db.services.add({
      'customerName': 'New Job Name', 'phone': '9846022222',
      'createdAt': '2026-06-01T10:00:00',
    });
    await Db.sales.add({
      'customerName': 'Walk-in Customer', 'customerPhone': '9846033333',
      'createdAt': '2026-07-01T10:00:00',
    });
    await Db.sales.add({
      'customerName': 'Bill Name', 'customerPhone': '919846033333',
      'createdAt': '2026-05-01T10:00:00',
    });

    expect(customerNameForPhone('9846011111'), 'Anu Party');
    expect(customerNameForPhone('9846022222'), 'New Job Name');
    expect(customerNameForPhone('98460 33333'), 'Bill Name');
    expect(customerNameForPhone('98460'), isNull); // incomplete
    expect(customerNameForPhone('9846099999'), isNull); // unknown
  });
}
