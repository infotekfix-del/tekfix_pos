// Items added to a service job before billing, and pre-filled in the bill.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/pos/pos_models.dart';
import 'package:tekfix_erp_pos/repairs/job_items.dart';
import 'package:tekfix_erp_pos/repairs/job_items_sheet.dart';
import 'package:tekfix_erp_pos/repairs/service_bill_dialog.dart';

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 15; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

const catalog = [
  PosItem(
      id: 'bat1',
      name: 'Redmi Note 12 Battery',
      category: 'Spares',
      sellingPrice: 1200,
      minPrice: 900,
      stock: 3),
  PosItem(
      id: 'gl1',
      name: 'Tempered Glass',
      category: 'Glass',
      sellingPrice: 150,
      minPrice: 100,
      stock: 20),
];

Map<String, dynamic> job() => {
      'jobId': 'SRV-1',
      'customerName': 'Anu',
      'phone': '9846012345',
      'brandModel': 'Redmi Note 12',
      'estimatedCost': 500.0,
      'advance': 200.0,
      'status': 'In Progress',
      'billCreated': false,
      'parts': <dynamic>[],
    };

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_job_items_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('items: same map as the bill, totals and amount to collect', () {
    final a = JobItem(itemId: 'bat1', name: 'Battery', unitPrice: 1200);
    final b = JobItem(name: 'Display (outside)', unitPrice: 2499.5, quantity: 2);
    final m = a.toMap();
    expect(m['unitPricePaise'], 120000);
    expect(m['source'], 'INVENTORY');
    expect(b.toMap()['source'], 'EXTERNAL');
    expect(b.toMap()['itemId'], isNull);
    final back = jobItemsOf({'parts': [m, b.toMap()]});
    expect(back.length, 2);
    expect(back[1].quantity, 2);
    expect(back[1].unitPrice, 2499.5);
    expect(jobItemsTotal(back), 1200 + 4999);
    // 500 service + 6199 items - 200 advance
    expect(jobAmountToCollect(job(), back), 6499);
  });

  test('saving keeps the job and refuses a billed job', () async {
    await Db.services.clear();
    final k = await Db.services.add(job());
    final saved = await saveJobItems(
      shopId: '',
      jobId: 'SRV-1',
      hiveKey: k,
      items: [JobItem(itemId: 'gl1', name: 'Tempered Glass', unitPrice: 150)],
      staffName: 'SHAHAL',
    );
    expect(saved['customerName'], 'Anu');
    expect((saved['parts'] as List).length, 1);
    expect(saved['partsTotal'], 150);
    final stored = Map<String, dynamic>.from(Db.services.get(k) as Map);
    expect(jobItemsOf(stored).single.name, 'Tempered Glass');

    await Db.services.put(k, {...stored, 'billCreated': true});
    await expectLater(
        saveJobItems(
            shopId: '',
            jobId: 'SRV-1',
            hiveKey: k,
            items: const [],
            staffName: 'S'),
        throwsStateError);
  });

  // One widget test on purpose (Hive writes in widget tests block the next).
  testWidgets('phone: add items to a job, then the bill starts with them',
      (t) async {
    final key = await t.runAsync(() async {
      await Db.services.clear();
      return Db.services.add(job());
    });
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Center(
            child: FilledButton(
              onPressed: () => showJobItemsSheet(ctx,
                  shopId: '',
                  jobId: 'SRV-1',
                  hiveKey: key,
                  job: job(),
                  staffName: 'SHAHAL',
                  catalog: catalog),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    // Stock item from search, twice -> qty 2.
    await t.enterText(find.byKey(const ValueKey('job-item-search')), 'battery');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('job-item-result-bat1')));
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('job-item-search')), 'battery');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('job-item-result-bat1')));
    await t.pump();

    // Outside part.
    await t.tap(find.byKey(const ValueKey('job-item-custom')));
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const ValueKey('job-item-custom-name')), 'Charging port');
    await t.enterText(
        find.byKey(const ValueKey('job-item-custom-price')), '350');
    await t.tap(find.byKey(const ValueKey('job-item-custom-add')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    // 500 + 2400 + 350 - 200 = 3050
    expect(find.text('₹3,050'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('job-items-save')));
    await settle(t);
    expect(t.takeException(), isNull);

    final stored = Map<String, dynamic>.from(Db.services.get(key) as Map);
    final items = jobItemsOf(stored);
    expect(items.length, 2);
    expect(items.first.quantity, 2);
    expect(items.last.isInventory, isFalse);
    await t.pump(const Duration(seconds: 4));

    // The bill dialog starts with these items.
    t.view.physicalSize = const Size(1366, 900);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ServiceBillDialog(jobKey: key, jobData: stored, shopId: ''),
      ),
    ));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('bill-preloaded-items')), findsOneWidget);
    expect(find.textContaining('Charging port'), findsWidgets);
    await t.pump(const Duration(seconds: 4));
  });
}
