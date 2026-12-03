// Staff phone app: credit book (കടം) and the new service job sheet.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/repairs/staff_job_sheet_screen.dart';
import 'package:tekfix_erp_pos/staff/staff_credit.dart';
import 'package:tekfix_erp_pos/staff/staff_credit_screen.dart';

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 15; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

double bal(String phone) {
  for (final v in Db.parties.values) {
    if (v is Map && v['phone'] == phone) return (v['balance'] as num).toDouble();
  }
  return -1;
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_credit_job_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  Future<void> clearAll() async {
    await Db.parties.clear();
    await Db.sales.clear();
    await Db.services.clear();
  }

  test('due list: only customers who owe, biggest first, searchable', () async {
    await clearAll();
    await Db.parties.addAll([
      {'_id': 'a', 'name': 'ANU', 'phone': '9846012345', 'type': 'Customer', 'balance': 500.0},
      {'_id': 'b', 'name': 'RAHUL', 'phone': '9746011111', 'type': 'Customer', 'balance': 1200.0},
      {'_id': 'c', 'name': 'PAID', 'phone': '9946022222', 'type': 'Customer', 'balance': 0.0},
      {'_id': 'd', 'name': 'SUPPLIER', 'phone': '9000000000', 'type': 'Supplier', 'balance': 900.0},
    ]);
    final list = dueCustomers(Db.parties);
    expect(list.map((e) => e.name), ['RAHUL', 'ANU']);
    expect(totalDue(list), 1700);
    expect(dueCustomers(Db.parties, query: '012345').single.name, 'ANU');
    expect(dueReminderText(list.first, shopName: 'TEKFIX'), contains('₹1,200'));
  });

  test('credit entry rules', () {
    String? e(String n, String p, String w, double a, double paid) =>
        creditEntryError(name: n, phone: p, what: w, amount: a, paidNow: paid);
    expect(e('Anu', '', 'Charger', 500, 0), contains('ഫോൺ'));
    expect(e('Anu', '12345', 'Charger', 500, 0), contains('10 അക്ക'));
    expect(e('', '9846012345', 'Charger', 500, 0), contains('പേര്'));
    expect(e('Anu', '9846012345', '', 500, 0), contains('സാധനം'));
    expect(e('Anu', '9846012345', 'Charger', 0, 0), contains('തുക'));
    expect(e('Anu', '9846012345', 'Charger', 500, 500), isNotNull);
    expect(e('Anu', '9846012345', 'Charger', 500, 100), isNull);
  });

  test('credit sale adds to the balance; paying back reduces it', () async {
    await clearAll();
    final sale = await recordCreditSale(
      name: 'Anu',
      phone: '+91 98460 12345',
      what: 'Charger 25W',
      amount: 800,
      paidNow: 300,
      mode: 'Cash',
      shopId: '',
      staffId: 'u1',
      staffName: 'SHAHAL',
    );
    expect(sale['total'], 800);
    expect(sale['cash'], 300);
    expect(sale['due'], 500);
    expect(sale['creditEntry'], isTrue);
    expect(sale['staffName'], 'SHAHAL');
    expect(Db.sales.length, 1);
    expect(bal('9846012345'), 500);

    // Second credit for the same phone goes to the same customer.
    await recordCreditSale(
        name: 'Anu',
        phone: '9846012345',
        what: 'Back glass',
        amount: 200,
        shopId: '',
        staffId: 'u1',
        staffName: 'SHAHAL');
    expect(Db.parties.length, 1);
    expect(bal('9846012345'), 700);

    final c = dueCustomers(Db.parties).single;
    expect(creditBillsOf(Db.sales, c).length, 2);

    await expectLater(
        collectDue(partyKey: c.key, amount: 900, mode: 'Cash', staffName: 'S'),
        throwsFormatException);
    await collectDue(partyKey: c.key, amount: 700, mode: 'UPI', staffName: 'S');
    expect(bal('9846012345'), 0);
    expect(dueCustomers(Db.parties), isEmpty);
  });

  test('job sheet rules and saved record', () async {
    await clearAll();
    expect(
        jobSheetError(
            phone: '', name: 'A', complaint: 'x', estimate: 0, advance: 0),
        isNotNull);
    expect(
        jobSheetError(
            phone: '9846012345',
            name: 'A',
            complaint: 'Display',
            estimate: 1000,
            advance: 2000),
        contains('അഡ്വാൻസ്'));
    final job = await createServiceJob(
      phone: '98460 12345',
      name: 'Anu',
      productType: 'Mobile',
      model: 'Redmi Note 12',
      complaint: 'Display, Battery',
      estimate: 2500,
      advance: 500,
      expectedDelivery: '2026-12-02',
      staffName: 'SHAHAL',
    );
    expect('${job['jobId']}', startsWith('SRV-'));
    expect(job['phone'], '9846012345');
    expect(job['status'], 'Received');
    expect(job['advance'], 500);
    expect(job['createdBy'], 'SHAHAL');
    expect(Db.services.length, 1);
  });

  // One widget test on purpose: Hive writes inside a widget test can block the
  // next test's I/O in this project.
  testWidgets('phone: add credit, then a new job sheet', (t) async {
    await t.runAsync(clearAll);
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(
      home: StaffCreditScreen(shopId: '', staffId: 'u1', staffName: 'SHAHAL'),
    ));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('ആരും കടം തരാനില്ല 👍'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('credit-add')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.enterText(find.byKey(const ValueKey('credit-phone')), '9846012345');
    await t.enterText(find.byKey(const ValueKey('credit-name')), 'Anu');
    await t.enterText(find.byKey(const ValueKey('credit-what')), 'Charger');
    await t.enterText(find.byKey(const ValueKey('credit-amount')), '650');
    await t.pump();
    await t.ensureVisible(find.byKey(const ValueKey('credit-save')));
    await t.tap(find.byKey(const ValueKey('credit-save')));
    await settle(t);
    expect(t.takeException(), isNull);
    expect(bal('9846012345'), 650);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('Anu'), findsOneWidget);
    expect(find.byKey(const ValueKey('credit-total')), findsOneWidget);

    // ---- new job sheet
    await t.pumpWidget(const MaterialApp(
      home: StaffJobSheetScreen(staffName: 'SHAHAL'),
    ));
    await t.pump();
    expect(t.takeException(), isNull);

    // Save without data shows what is missing.
    await t.tap(find.byKey(const ValueKey('job-save')));
    await t.pump();
    expect(find.byKey(const ValueKey('job-error')), findsOneWidget);

    await t.enterText(find.byKey(const ValueKey('job-phone')), '9846012345');
    await t.enterText(find.byKey(const ValueKey('job-name')), 'Anu');
    await t.enterText(find.byKey(const ValueKey('job-model')), 'Redmi Note 12');
    FocusManager.instance.primaryFocus?.unfocus(); // close model suggestions
    await t.pump();
    await t.scrollUntilVisible(
        find.byKey(const ValueKey('job-problem-Display')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('job-problem-Display')));
    await t.pump();
    // Do not open WhatsApp in the test.
    await t.scrollUntilVisible(find.text('വേണ്ട'), 300,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('വേണ്ട'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('job-save')));
    await settle(t);
    expect(t.takeException(), isNull);
    expect(Db.services.length, 1);
    final job = Map<String, dynamic>.from(Db.services.values.first as Map);
    expect(job['complaint'], 'Display');
    expect(job['brandModel'], 'Redmi Note 12');
    expect(job['expectedDelivery'], isNotEmpty); // "tomorrow" by default
    await t.pump(const Duration(seconds: 4));
  });
}
