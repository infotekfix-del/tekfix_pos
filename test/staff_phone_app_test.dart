// Staff phone app: price lookup and customer orders sent to WhatsApp.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/orders/order_models.dart';
import 'package:tekfix_erp_pos/orders/order_service.dart';
import 'package:tekfix_erp_pos/orders/staff_orders_screen.dart';
import 'package:tekfix_erp_pos/pos/pos_models.dart';
import 'package:tekfix_erp_pos/pos/staff_pos_screen.dart';
import 'package:tekfix_erp_pos/repairs/staff_repairs_screen.dart';
import 'package:tekfix_erp_pos/staff/staff_price_lookup.dart';

const items = [
  PosItem(
      id: 'a',
      name: 'Type-C Fast Charger 25W',
      sku: 'CHG25',
      barcode: '890100',
      category: 'Chargers',
      sellingPrice: 799,
      minPrice: 650,
      stock: 12),
  PosItem(
      id: 'b',
      name: 'Redmi Note 13 Tempered Glass',
      category: 'Glass',
      sellingPrice: 149,
      minPrice: 120,
      stock: 0),
  PosItem(
      id: 'c',
      name: 'Boat Earphone',
      category: 'Audio',
      sellingPrice: 499.5,
      minPrice: 450,
      stock: 3),
];

StaffOrder order({String name = '', String phone = ''}) => StaffOrder(
      orderId: 'TF-20261130-0001',
      shopId: 's',
      staffId: 'u',
      staffName: 'SHAHAL',
      createdDate: '2026-11-30',
      createdTime: '10:00 AM',
      createdAt: DateTime(2026, 11, 30, 10),
      products: [
        StaffOrderProduct(
            id: '1', name: 'iPhone 13 Back Glass', quantity: 1, model: 'Blue'),
      ],
      totalTypes: 1,
      totalQuantity: 1,
      customerName: name,
      customerPhone: phone,
    );

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_staff_phone_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('price search: every word must match; in-stock first', () {
    expect(searchPriceItems(items, '').map((e) => e.id), ['c', 'a', 'b']);
    expect(searchPriceItems(items, 'charger 25').single.id, 'a');
    expect(searchPriceItems(items, '890100').single.id, 'a');
    expect(searchPriceItems(items, 'GLASS redmi').single.id, 'b');
    expect(searchPriceItems(items, 'iphone'), isEmpty);
    expect(priceText(799), '₹799');
    expect(priceText(499.5), '₹499.50');
    final share = priceShareText(items[1], shopName: 'TEKFIX');
    expect(share, contains('₹149'));
    expect(share, contains('Out of stock'));
  });

  test('order keeps customer name and phone; messages include them', () {
    final o = order(name: 'Anu', phone: '9846012345');
    final back = StaffOrder.fromMap(o.orderId, o.toMap(useServerTimestamp: false));
    expect(back.customerName, 'Anu');
    expect(back.customerPhone, '9846012345');
    expect(back.hasCustomer, isTrue);

    final group = OrderService.instance.formatWhatsAppMessage(o);
    expect(group, contains('Name: Anu'));
    expect(group, contains('Phone: 9846012345'));
    final cust =
        OrderService.instance.formatCustomerMessage(o, shopName: 'TEKFIX');
    expect(cust, contains('Hi Anu'));
    expect(cust, contains('iPhone 13 Back Glass (Blue) × 1'));
    expect(OrderService.instance.exportOrdersToCsv([o]),
        contains('"Anu","9846012345"'));

    // A shop stock order has no customer block.
    final stock = order();
    expect(stock.toMap(useServerTimestamp: false).containsKey('customerName'),
        isFalse);
    expect(OrderService.instance.formatWhatsAppMessage(stock),
        isNot(contains('CUSTOMER')));
  });

  testWidgets('order review at phone size: customer name + phone, then send',
      (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(
      home: StaffOrdersScreen(shopId: '', staffId: 'u1', staffName: 'SHAHAL'),
    ));
    await t.pump();
    expect(t.takeException(), isNull);

    // Write the item by hand (custom item).
    await t.tap(find.byIcon(Icons.add_circle_outline_rounded));
    await t.pumpAndSettle();
    await t.enterText(
        find
            .descendant(
                of: find.byType(AlertDialog), matching: find.byType(TextField))
            .first,
        'iPhone 13 Back Glass');
    await t.tap(find.text('ചേർക്കുക (Add to Order)'));
    await t.pumpAndSettle();

    await t.pump(const Duration(seconds: 5)); // let the "added" toast go
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('order-review')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.enterText(
        find.byKey(const ValueKey('order-customer-name')), 'Anu');
    await t.enterText(
        find.byKey(const ValueKey('order-customer-phone')), '12345');
    await t.tap(find.byKey(const ValueKey('order-submit')));
    await t.pumpAndSettle();
    expect(find.textContaining('10 അക്ക'), findsOneWidget); // bad phone

    await t.enterText(find.byKey(const ValueKey('order-customer-phone')),
        '+91 98460 12345');
    await t.tap(find.byKey(const ValueKey('order-submit')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byKey(const ValueKey('order-send-whatsapp')), findsOneWidget);
    expect(find.textContaining('കസ്റ്റമർക്ക് അയക്കുക (Anu)'), findsOneWidget);
  });

  for (final entry in <String, Widget Function()>{
    'sales': () => StaffPosScreen(
        shopId: '',
        staffId: 'u1',
        staffName: 'SHAHAL',
        onNavigateToAttendance: () {}),
    'service job sheet': () => const StaffRepairsScreen(
        shopId: '', staffId: 'u1', staffName: 'SHAHAL'),
  }.entries) {
    testWidgets('${entry.key} screen fits a phone', (t) async {
      t.view.physicalSize = const Size(360, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: entry.value())));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('price screen at phone size: search, tap, see price and stock',
      (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final ctrl = StreamController<List<PosItem>>();
    addTearDown(ctrl.close);
    await t.pumpWidget(MaterialApp(
      home: StaffPriceLookupScreen(shopId: '', catalog: ctrl.stream),
    ));
    ctrl.add(items);
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('₹799'), findsOneWidget);
    expect(find.text('സ്റ്റോക്കില്ല'), findsOneWidget);
    expect(find.text('കുറവ്: 3'), findsOneWidget);

    await t.enterText(find.byKey(const ValueKey('price-search')), 'charger');
    await t.pump();
    expect(find.byKey(const ValueKey('price-item-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('price-item-b')), findsNothing);

    await t.tap(find.byKey(const ValueKey('price-item-a')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('₹650'), findsOneWidget); // lowest price without approval
    expect(find.byKey(const ValueKey('price-share-whatsapp')), findsOneWidget);
  });
}
