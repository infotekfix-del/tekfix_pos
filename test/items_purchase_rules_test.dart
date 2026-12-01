// Barcode labels after saving an item; no duplicate purchase bills; delete.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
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
}
