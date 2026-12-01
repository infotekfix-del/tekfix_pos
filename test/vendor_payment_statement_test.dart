// Vendor payment statement: every payment counts and the totals reconcile.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:tekfix_erp_pos/auth/auth_controller.dart';
import 'package:tekfix_erp_pos/purchases/supplier_payments_screen.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/purchases/purchase_bill_service.dart';
import 'package:tekfix_erp_pos/purchases/purchase_models.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_vendor_pay_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('paid at entry + later + advance all count; balance matches', () async {
    const v = 5;
    final bills = Hive.box(boxPurchaseBills);
    final pays = Hive.box(boxVendorPayments);
    await bills.clear();
    await pays.clear();
    await bills.add({
      'billNumber': 'PB-1', 'vendorKey': v, 'grandTotal': 1000.0,
      'paymentStatus': 'Partial', 'items': [],
    });
    await bills.add({
      'billNumber': 'PB-2', 'vendorKey': v, 'grandTotal': 500.0,
      'paymentStatus': 'Unpaid', 'items': [],
    });
    // Draft bill: its old payment moved no money.
    await bills.add({
      'billNumber': 'PB-3', 'vendorKey': v, 'grandTotal': 900.0,
      'isDraft': true, 'paymentStatus': 'Draft', 'items': [],
    });
    Map<String, dynamic> pay(String id, String bill, double amt, String day,
            {bool adv = false, bool ret = false, String? notes}) =>
        {
          'paymentId': id, 'billNumber': bill, 'vendorKey': v,
          'amount': amt, 'paymentDate': day, 'paymentMethod': 'Cash',
          'isAdvance': adv, 'isReturn': ret, 'notes': notes,
        };
    await pays.add(pay('P1', 'PB-1', 300, '2026-11-01',
        notes: 'Payment recorded during purchase bill entry'));
    await pays.add(pay('P2', 'PB-1', 200, '2026-11-10'));
    await pays.add(pay('P3', '', 150, '2026-11-20', adv: true));
    await pays.add(pay('P4', '', 100, '2026-11-25', ret: true));
    await pays.add(pay('P5', 'PB-3', 900, '2026-11-26'));
    // Party balance: owe 1500 - 650 - 100 = 750 (negative = we owe).
    await Db.parties.put(v, {'name': 'Mobile World', 'balance': -750.0});

    final svc = PurchaseBillService.instance;
    final st = svc.getVendorPaymentStatement(v);
    final list = st['payments'] as List<VendorPaymentRecord>;
    expect(list.map((p) => p.paymentId), ['P4', 'P3', 'P2', 'P1']);
    expect(st['totalPurchases'], 1500.0);
    expect(st['totalPaid'], 650.0);
    expect(st['totalReturns'], 100.0);
    expect(st['balance'], 750.0);
    expect(st['opening'], 0.0);
    expect(svc.getVendorSummary(v)['totalPaid'], 650.0);
    expect(PurchaseBillService.paymentKind(list.last), contains('bill entry'));
    expect(PurchaseBillService.paymentKind(list[1]), contains('Advance'));

    // Ledger closing balance agrees.
    expect(svc.getVendorLedger(v).first.runningBalance, 750.0);
  });

  test('Pay: oldest bills first, extra kept as advance', () async {
    const v = 8;
    final bills = Hive.box(boxPurchaseBills);
    await bills.put('b1', {
      'billNumber': 'PB-11', 'vendorInvoiceNumber': 'A1', 'vendorKey': v,
      'vendorName': 'Sun Traders', 'grandTotal': 400.0, 'paidAmount': 100.0,
      'balanceDue': 300.0, 'paymentStatus': 'Partial',
      'purchaseDate': '2026-10-01T00:00:00.000', 'items': [],
    });
    await bills.put('b2', {
      'billNumber': 'PB-12', 'vendorInvoiceNumber': 'A2', 'vendorKey': v,
      'vendorName': 'Sun Traders', 'grandTotal': 500.0, 'paidAmount': 0.0,
      'balanceDue': 500.0, 'paymentStatus': 'Unpaid',
      'purchaseDate': '2026-11-01T00:00:00.000', 'items': [],
    });
    await Db.parties.put(v, {'name': 'Sun Traders', 'type': 'Supplier', 'balance': -800.0});
    final svc = PurchaseBillService.instance;
    expect(svc.getUnpaidBills(v).map((b) => b.billNumber), ['PB-11', 'PB-12']);

    final res = await svc.payVendor(
      vendorKey: v, vendorName: 'Sun Traders', amount: 1000,
      paymentDate: DateTime(2026, 12, 1), paymentMethod: 'Cash',
      staffId: 'o', staffName: 'Owner',
    );
    expect(res, {'PB-11': 300.0, 'PB-12': 500.0, 'ADVANCE': 200.0});
    expect(svc.getUnpaidBills(v), isEmpty);
    final st = svc.getVendorPaymentStatement(v);
    expect(st['balance'], -200.0); // advance with the supplier
    expect(Db.parties.get(v)['balance'], 200.0);

    // A specific bill: only its due goes to it.
    await bills.put('b3', {
      'billNumber': 'PB-13', 'vendorKey': v, 'vendorName': 'Sun Traders',
      'grandTotal': 250.0, 'paidAmount': 0.0, 'balanceDue': 250.0,
      'paymentStatus': 'Unpaid', 'purchaseDate': '2026-11-20T00:00:00.000',
      'items': [],
    });
    final r2 = await svc.payVendor(
      vendorKey: v, vendorName: 'Sun Traders', amount: 100, billKey: 'b3',
      paymentDate: DateTime(2026, 12, 1), paymentMethod: 'UPI',
      staffId: 'o', staffName: 'Owner',
    );
    expect(r2, {'PB-13': 100.0});
    expect(svc.getUnpaidBills(v).single.balanceDue, 150.0);
  });

  testWidgets('Supplier Payments screen at phone and PC width', (t) async {
    for (final size in const [Size(390, 844), Size(1400, 900)]) {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      await t.pumpWidget(ChangeNotifierProvider<AuthController>.value(
        value: AuthController.instance,
        child: const MaterialApp(
            home: SupplierPaymentsScreen(initialVendorKey: 8)),
      ));
      await t.pump();
      expect(find.text('Sun Traders'), findsWidgets);
      expect(find.textContaining('പണം കൊടുക്കുക'), findsWidgets);
      await t.tap(find.text('പണം കൊടുക്കുക (Pay)'));
      await t.pumpAndSettle();
      expect(find.textContaining('Oldest bills first'), findsOneWidget);
      await t.tap(find.text('റദ്ദാക്കുക'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
          find.textContaining('Payment history'), 300,
          scrollable: find.byType(Scrollable).last);
      expect(find.textContaining('Payment history'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
    t.view.resetPhysicalSize();
  });
}
