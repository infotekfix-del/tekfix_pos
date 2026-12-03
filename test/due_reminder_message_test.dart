// Due reminder: polite text, real shop details, old blunt template replaced.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/reminders/reminder_service.dart';

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('tekfix_due_msg_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('polite message with shop name/phone and amount', () async {
    await Db.settings.put('shop_name', 'TEKFIX DIGITAL');
    await Db.settings.put('shop_phone', '7034093101');
    // Old blunt default saved by the Settings sheet must not be used.
    await Db.settings.put('reminders_msg_template',
        'നമസ്കാരം {customer_name}, TEKFIX MOBILE HUB-ൽ നിങ്ങളുടെ ബാക്കി തുക ₹{balance} ആണ് ({last_sale_date}). ദയവായി ഉടൻ അടയ്ക്കുക. {shop_phone}');
    final m = ReminderService.instance
        .buildReminderMessage(customerName: ' Rahul ', balance: 1250);
    expect(m, startsWith('പ്രിയ Rahul,\n\n'));
    expect(m, contains('₹1,250 ബാക്കി'));
    expect(m, contains('7034093101'));
    expect(m, endsWith('നന്ദി,\nTEKFIX DIGITAL'));
    expect(m, isNot(contains('MOBILE HUB')));
    expect(m, isNot(contains('{')));

    // The owner's own edited template is kept.
    await Db.settings.put('reminders_msg_template', 'Hi {customer_name} ₹{balance}');
    expect(
        ReminderService.instance
            .buildReminderMessage(customerName: 'A', balance: 10),
        'Hi A ₹10');
  });
}
