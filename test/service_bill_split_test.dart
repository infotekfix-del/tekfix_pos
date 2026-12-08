// Service bill paid part Cash, part UPI (split), like a sale bill.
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
    await t
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

final Map<String, dynamic> job9 = {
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
final Map<String, dynamic> job10 = {
  'jobId': 'SRV-10',
  'customerName': 'Binu',
  'phone': '9846099999',
  'brandModel': 'Vivo Y20',
  'estimatedCost': 300.0,
  'advance': 0.0,
  'status': 'In Progress',
  'billCreated': false,
  'parts': <dynamic>[],
};
late dynamic key9, key10;

/// The bill saved for [jobId] (waits for the save to finish).
Future<Map<String, dynamic>> saleFor(WidgetTester t, Object? jobId) async {
  for (var i = 0; i < 50; i++) {
    for (final v in Db.sales.values) {
      if (v is Map && v['serviceJobId'] == jobId)
        return Map<String, dynamic>.from(v);
    }
    await settle(t);
  }
  throw StateError('no bill for $jobId');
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
    key9 = await Db.services.add(job9);
    key10 = await Db.services.add(job10);
  });

  testWidgets('split: Cash 100 + UPI 200 of 300, nothing on credit', (t) async {
    final job = job10;
    final key = key10;
    final cashBefore = (Db.bank.get('cash_in_hand') as num?)?.toDouble() ?? 0;
    final bankBefore = (Db.bank.get('bank_balance') as num?)?.toDouble() ?? 0;

    t.view.physicalSize = const Size(1366, 1100);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () => showDialog(
                context: c,
                builder: (_) =>
                    ServiceBillDialog(jobKey: key, jobData: job, shopId: '')),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await settle(t);
    await t.ensureVisible(find.text('Split'));
    await t.pump();
    await t.tap(find.text('Split'));
    await t.pump();
    TextField field(String k) => t.widget<TextField>(find.descendant(
        of: find.byKey(ValueKey(k)), matching: find.byType(TextField)));
    expect(field('bill-split-cash'), isNotNull);
    await t.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('bill-split-cash')),
            matching: find.byType(TextField)),
        '100');
    await t.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('bill-split-upi')),
            matching: find.byType(TextField)),
        '200');
    await t.pump();
    expect(find.textContaining('ബാക്കി (Credit)'), findsNothing);

    await t.ensureVisible(find.byKey(const ValueKey('bill-confirm')));
    await t.tap(find.byKey(const ValueKey('bill-confirm')));
    await settle(t);
    expect(t.takeException(), isNull);

    final sale = await saleFor(t, job['jobId']);
    expect(sale['cash'], 100.0);
    expect(sale['upi'], 200.0);
    expect(sale['due'], 0.0);
    expect(sale['isBackdated'], isFalse);
    expect(sale['saleDate'], isNotNull);
    expect((Db.bank.get('cash_in_hand') as num).toDouble(), cashBefore + 100);
    expect((Db.bank.get('bank_balance') as num).toDouble(), bankBefore + 200);
    await t.pump(const Duration(seconds: 4));
  });
}
