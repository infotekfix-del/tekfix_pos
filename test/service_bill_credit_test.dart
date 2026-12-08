// Service bill with part paid now: the rest goes on the customer's account.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/crm/customer_crm.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/repairs/service_bill_dialog.dart';

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 20; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_bill_credit_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
    await CustomerCrm.open(parties: Db.parties, sales: Db.sales);
  });

  testWidgets('received 100 of 300: cash +100, customer owes 200', (t) async {
    final job = {
      'jobId': 'SRV-9',
      'customerName': 'Anu',
      'phone': '9846012345',
      'brandModel': 'Redmi Note 12',
      'estimatedCost': 500.0,
      'advance': 200.0,
      'status': 'In Progress',
      'billCreated': false,
      'parts': <dynamic>[],
    };
    final key = (await t.runAsync(() => Db.services.add(job)))!;
    final cashBefore = (Db.bank.get('cash_in_hand') as num?)?.toDouble() ?? 0;

    t.view.physicalSize = const Size(1366, 1000);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () => showDialog(
                context: c,
                builder: (_) => ServiceBillDialog(jobKey: key, jobData: job, shopId: '')),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await settle(t);

    final field = find.descendant(
        of: find.byKey(const ValueKey('bill-received')), matching: find.byType(TextField));
    await t.enterText(field, '100');
    await t.pump();
    expect(find.textContaining('ബാക്കി (Credit): ₹200'), findsOneWidget);

    await t.ensureVisible(find.byKey(const ValueKey('bill-confirm')));
    await t.tap(find.byKey(const ValueKey('bill-confirm')));
    await settle(t);
    expect(t.takeException(), isNull);

    final sale = Map<String, dynamic>.from(Db.sales.values.last as Map);
    expect(sale['due'], 200.0);
    expect(sale['cash'], 100.0);
    expect(sale['partyKey'], isNotNull);
    final party = Map<String, dynamic>.from(Db.parties.get(sale['partyKey']) as Map);
    expect((party['balance'] as num).toDouble(), 200.0);
    expect((Db.bank.get('cash_in_hand') as num).toDouble(), cashBefore + 100);
    await t.pump(const Duration(seconds: 4));
  });
}
