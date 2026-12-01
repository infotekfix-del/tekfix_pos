// Barcode labels after saving an item; no duplicate purchase bills; delete.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/barcode/barcode_label_models.dart';
import 'package:tekfix_erp_pos/barcode/barcode_label_service.dart';
import 'package:tekfix_erp_pos/barcode/tspl_generator.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/purchases/purchase_bill_service.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_items_purch_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('labels: whole stock for a new item, only added pieces on edit', () {
    expect(
        barcodeLabelsToPrint(
            isNew: true, oldStock: 0, newStock: 5, enabled: true),
        5);
    expect(
        barcodeLabelsToPrint(
            isNew: false, oldStock: 5, newStock: 8, enabled: true),
        3);
    expect(
        barcodeLabelsToPrint(
            isNew: false, oldStock: 8, newStock: 6, enabled: true),
        0);
    expect(
        barcodeLabelsToPrint(
            isNew: true, oldStock: 0, newStock: 5, enabled: false),
        0);
    expect(
        barcodeLabelsToPrint(
            isNew: true,
            oldStock: 0,
            newStock: 500,
            enabled: true,
            isMultiUnit: true),
        0);
  });

  test('same supplier bill number cannot be saved twice', () async {
    final box = Hive.box(boxPurchaseBills);
    await box.clear();
    await box.add({
      'billNumber': 'PB-0001',
      'vendorInvoiceNumber': 'INV-0012',
      'vendorKey': 7,
      'vendorName': 'Mobile World',
      'paymentStatus': 'Paid',
      'items': [],
    });
    final svc = PurchaseBillService.instance;
    expect(PurchaseBillService.normalizeInvoiceNo(' inv 0012 '), 'INV0012');

    // Same bill number written differently, same supplier -> blocked.
    expect(
        () => svc.assertNotDuplicateBill(
            vendorInvoiceNumber: 'inv/0012', vendorKey: 7),
        throwsA(isA<DuplicatePurchaseBillException>()));
    // Same supplier by name (no key) -> blocked.
    expect(
        () => svc.assertNotDuplicateBill(
            vendorInvoiceNumber: 'INV-0012', vendorName: ' mobile  world'),
        throwsA(isA<DuplicatePurchaseBillException>()));
    // Another supplier may use the same number.
    svc.assertNotDuplicateBill(vendorInvoiceNumber: 'INV-0012', vendorKey: 9);
    // Editing that same bill is fine.
    svc.assertNotDuplicateBill(
        vendorInvoiceNumber: 'INV-0012',
        vendorKey: 7,
        excludeBillNumber: 'PB-0001');

    // Drafts and deleted (voided) bills do not count.
    await box.clear();
    await box.add({
      'billNumber': 'PB-0002',
      'vendorInvoiceNumber': 'INV-0012',
      'vendorKey': 7,
      'paymentStatus': 'voided',
      'isVoided': true,
      'items': [],
    });
    await box.add({
      'billNumber': 'PB-0003',
      'vendorInvoiceNumber': 'INV-0012',
      'vendorKey': 7,
      'paymentStatus': 'Draft',
      'isDraft': true,
      'items': [],
    });
    svc.assertNotDuplicateBill(vendorInvoiceNumber: 'INV-0012', vendorKey: 7);
  });

  test('an item always prints its own barcode; others are never copied in',
      () async {
    final svc = BarcodeLabelService.instance;
    await Db.items.clear();
    // Empty "barcode" must not hide the real code.
    expect(BarcodeLabelService.itemBarcodeOf({'barcode': '', 'code': 'TF100'}),
        'TF100');
    final a = await Db.items.add({'name': 'Case A', 'barcode': 'TF111111'});
    final b = await Db.items.add({'name': 'Glass B', 'barcode': '', 'sku': ''});
    final c = await Db.items.add({'name': 'Cable C'});

    // A bill-line SKU never replaces a saved barcode.
    expect(await svc.ensureItemHasBarcode(a, defaultBarcode: 'SUP-9'),
        'TF111111');
    // Item without a barcode: the SKU is used when nobody else has it.
    expect(await svc.ensureItemHasBarcode(b, defaultBarcode: 'SUP-9'), 'SUP-9');
    expect(Db.items.get(b)['barcode'], 'SUP-9');
    // ...but not when another item already scans as it.
    final cCode = await svc.ensureItemHasBarcode(c, defaultBarcode: 'TF111111');
    expect(cCode, isNot('TF111111'));
    expect(svc.barcodeOwner(cCode, exceptKey: c), isNull);

    // Printing never overwrites an existing barcode.
    await svc.saveItemBarcode(a, 'OTHER1');
    expect(Db.items.get(a)['barcode'], 'TF111111');

    expect(BarcodeLabelService.isPrintableBarcode('8901234567890'), isTrue);
    expect(BarcodeLabelService.isPrintableBarcode('AB 12'), isFalse);
    expect(BarcodeLabelService.isPrintableBarcode('ബാർ'), isFalse);
  });

  test('label commands survive quotes and Malayalam in the name', () {
    final tspl = TsplGenerator.generateSingleLabel(
      item: BarcodeLabelItem(
          name: 'iPhone 6" glass ഗ്ലാസ്', barcode: 'TF123456', quantity: 1),
    );
    final textLines =
        tspl.split('\n').where((l) => l.startsWith('TEXT') || l.startsWith('BARCODE'));
    for (final l in textLines) {
      expect('"'.allMatches(l).length.isEven, isTrue, reason: l);
      expect(RegExp(r'[^ -~]').hasMatch(l), isFalse, reason: l);
    }
    expect(tspl, contains('"TF123456"'));
  });

  testWidgets('item form: empty barcode gets one; labels open after Save',
      (t) async {
    await t.runAsync(() async {
      await Db.items.clear();
      await Db.settings.put(kItemAutoBarcodePrint, 'true');
    });
    t.view.physicalSize = const Size(1400, 1000);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
              onPressed: () => showItemForm(c), child: const Text('open')),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.enterText(
        find.widgetWithText(TextField, 'ഇനത്തിന്റെ പേര് *'), 'Type-C Cable');
    await t.enterText(
        find.widgetWithText(TextField, 'എണ്ണം (Stock)'), '3');
    await t.runAsync(() async {
      await t.tap(find.text('സേവ്'));
      await Future.delayed(const Duration(milliseconds: 400));
    });
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));

    final saved = Db.items.values.single as Map;
    final code = BarcodeLabelService.itemBarcodeOf(saved);
    expect(code, startsWith('TF'));
    // The label dialog opens for the 3 pieces with that same barcode.
    expect(find.textContaining('Print Barcode Labels'), findsOneWidget);
    expect(find.text(code), findsWidgets);
    t.view.resetPhysicalSize();
  });
}
