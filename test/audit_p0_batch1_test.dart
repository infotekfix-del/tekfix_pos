// Audit P0 batch 1: credit invoice PDF, unitPrice lines, POS stock abort and
// double-tap guard, duplicate EOD close, purchase stock guards, cash log cap.
import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/pos/daily_register_models.dart';
import 'package:tekfix_erp_pos/pos/daily_register_service.dart';
import 'package:tekfix_erp_pos/pos/invoice_pdf.dart';
import 'package:tekfix_erp_pos/pos/pos_models.dart';
import 'package:tekfix_erp_pos/pos/pos_service.dart';
import 'package:tekfix_erp_pos/purchases/purchase_bill_service.dart';
import 'package:tekfix_erp_pos/purchases/purchase_models.dart';
import 'package:tekfix_erp_pos/returns/return_service.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_audit_b1_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
    await Db.settings.put('shop_id', 'shop_audit');
    await Db.settings.put('store_state_code', '32');
  });

  group('Invoice PDF', () {
    test('100% credit bill stays unpaid and shows Credit', () {
      final inv = InvoiceData.fromMap({
        'invoice': 'TF-1',
        'total': 1500.0,
        'cash': 0.0,
        'upi': 0.0,
        'card': 0.0,
        'due': 1500.0,
        'items': [
          {'name': 'Charger', 'qty': 1, 'unitPrice': 1500.0},
        ],
      });
      expect(inv.paid, 0);
      expect(inv.balance, 1500.0);
      expect(inv.isPaid, isFalse);
      expect(inv.paymentMode, 'Credit');
      // POS lines carry only unitPrice.
      expect(inv.lines.single.rate, 1500.0);
    });

    test('partly paid bill keeps its balance due', () {
      final inv = InvoiceData.fromMap({
        'total': 1000.0,
        'cash': 400.0,
        'due': 600.0,
        'items': [
          {'name': 'Glass', 'qty': 2, 'unitPrice': 500.0},
        ],
      });
      expect(inv.paid, 400.0);
      expect(inv.balance, 600.0);
      expect(inv.paymentMode, 'Cash');
    });
  });

  test('returns lookup reads unitPrice of POS lines', () async {
    await Db.sales.clear();
    await Db.sales.add({
      'invoice': 'TF-2',
      'customerPhone': '9447000001',
      'createdAt': DateTime.now().toIso8601String(),
      'items': [
        {'itemId': 'x', 'name': 'Earphone', 'qty': 1, 'unitPrice': 799.0},
      ],
    });
    final list = ReturnService.instance.getPurchasedProductsByPhone('9447000001');
    expect(list.single.price, 799.0);
  });

  group('PosService', () {
    test('insufficient stock / rejected writes are not treated as offline', () {
      expect(PosService.isOfflineTxnError(PosInsufficientStockException('x')),
          isFalse);
      expect(
          PosService.isOfflineTxnError(
              FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied')),
          isFalse);
      expect(
          PosService.isOfflineTxnError(
              FirebaseException(plugin: 'cloud_firestore', code: 'unavailable')),
          isTrue);
      expect(PosService.isOfflineTxnError(TimeoutException('t')), isTrue);
    });

    test('double tap is blocked before an invoice number is drawn', () async {
      await Db.items.clear();
      await Db.items.add({'_id': 'it-9', 'name': 'Cable', 'stock': 5});
      const item = PosItem(
          id: 'it-9', name: 'Cable', sellingPrice: 100, minPrice: 0, stock: 5);
      const seqKey = 'seq_pos_staff';
      await Db.settings.put(seqKey, 2000);
      Future<PosInvoice> sale() => PosService.instance.completeSale(
            shopId: 'shop_audit',
            staffId: 'S1',
            staffName: 'Staff',
            cartItems: [PosCartItem(item: item, unitPrice: 100)],
            payment: const PosPayment(
                mode: 'Cash', totalAmount: 100, cashAmount: 100),
            subtotal: 100,
            discount: 0,
            total: 100,
          );
      final first = sale();
      await expectLater(sale(), throwsException);
      await first;
      expect(Db.settings.get(seqKey), 2001); // only one number used
      // The guard is released afterwards.
      await sale();
      expect(Db.settings.get(seqKey), 2002);
    });
  });

  test('EOD: closing an already closed day needs owner override', () async {
    final day = DateTime(2026, 10, 2);
    final summary = DailyRegisterSummary(
      dateString: DailyRegisterService.toDateString(day),
      date: day,
      totalOrdersCount: 1,
      grossSales: 500,
      totalDiscounts: 0,
      netRevenue: 500,
      totalCash: 500,
      totalUpi: 0,
      totalCard: 0,
      totalDue: 0,
      physicalCashCount: 500,
      retainedCashFloat: 500,
    );
    Future<void> close({bool reopen = false}) =>
        DailyRegisterService.instance.closeDailyRegister(
          summary: summary,
          shopId: 'shop_audit',
          staffId: 's',
          staffName: 'S',
          allowReopen: reopen,
        );
    await close();
    await expectLater(close(), throwsA(isA<RegisterAlreadyClosedException>()));
    await close(reopen: true); // explicit owner override still works
  });

  group('Purchase stock', () {
    test('nonNegativeStock clamps at zero', () {
      expect(nonNegativeStock(3, -5), 0);
      expect(nonNegativeStock(3, 2), 5);
    });

    test('multi-unit new item and edit use conversionFactor; edit never goes negative',
        () async {
      final vendorKey =
          await Db.parties.add({'name': 'Paper Co', 'phone': '9000000001'});
      final line = PurchaseBillItem(
        id: 'p1',
        name: 'A4 Paper Bundle Audit',
        sku: 'A4-AUDIT',
        quantity: 2,
        purchaseRate: 200,
        taxPercent: 0,
        isMultiUnit: true,
        purchaseUnit: 'Bundle',
        baseUnit: 'Sheet',
        conversionFactor: 500,
      );
      final bill = await PurchaseBillService.instance.confirmPurchaseBill(
        billNumber: 'PB-AUDIT-1',
        vendorInvoiceNumber: 'V-AUDIT-1',
        vendorKey: vendorKey,
        vendorName: 'Paper Co',
        vendorPhone: '9000000001',
        purchaseDate: DateTime(2026, 10, 1),
        items: [line],
        staffId: 'O',
        staffName: 'Owner',
      );
      final itemKey = Db.items.keys.firstWhere(
          (k) => (Db.items.get(k) as Map)['name'] == 'A4 Paper Bundle Audit');
      expect((Db.items.get(itemKey) as Map)['stock'], 1000);

      // 3 bundles now: +500 sheets, not +1.
      final edited = await PurchaseBillService.instance
          .updateConfirmedPurchaseBill(
        originalBill: bill,
        vendorInvoiceNumber: 'V-AUDIT-1',
        vendorKey: vendorKey,
        vendorName: 'Paper Co',
        vendorPhone: '9000000001',
        purchaseDate: DateTime(2026, 10, 1),
        items: [bill.items.single.copyWith(quantity: 3)],
        staffId: 'O',
        staffName: 'Owner',
      );
      expect((Db.items.get(itemKey) as Map)['stock'], 1500);

      // Most sheets sold, then the bill is cut to 1 bundle: clamp at 0.
      final m = Map<String, dynamic>.from(Db.items.get(itemKey) as Map);
      m['stock'] = 100;
      await Db.items.put(itemKey, m);
      await PurchaseBillService.instance.updateConfirmedPurchaseBill(
        originalBill: edited,
        vendorInvoiceNumber: 'V-AUDIT-1',
        vendorKey: vendorKey,
        vendorName: 'Paper Co',
        vendorPhone: '9000000001',
        purchaseDate: DateTime(2026, 10, 1),
        items: [edited.items.single.copyWith(quantity: 1)],
        staffId: 'O',
        staffName: 'Owner',
      );
      expect((Db.items.get(itemKey) as Map)['stock'], 0);
    });
  });

  test('cash log cap archives old rows and keeps recent ones live', () async {
    await Db.bank.clear();
    final old = DateTime.now().subtract(const Duration(days: 200));
    final log = [
      for (var i = 0; i < 520; i++)
        {'date': old.toIso8601String(), 'amount': 1.0, 'note': 'old $i'},
      {'date': DateTime.now().toIso8601String(), 'amount': 5.0, 'note': 'today'},
    ];
    final kept = await Db.capTxnLog(log);
    expect(kept.length, 500);
    expect(kept.last['note'], 'today');
    expect((Db.bank.get('txn_log_archive') as List).length, 21);
    await Db.bank.put('txn_log', kept);
    expect(Db.fullTxnLog.length, 521); // nothing lost

    // Recent rows are never archived even when over the cap.
    final recent = [
      for (var i = 0; i < 510; i++)
        {'date': DateTime.now().toIso8601String(), 'amount': 1.0}
    ];
    expect((await Db.capTxnLog(recent)).length, 510);
  });
}
