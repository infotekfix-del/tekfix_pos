// Spare parts kept apart from accessories: items, vendors, Spares screen.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:provider/provider.dart';
import 'package:tekfix_erp_pos/auth/auth_controller.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/purchases/purchase_bill_service.dart';
import 'package:tekfix_erp_pos/purchases/purchase_models.dart';
import 'package:tekfix_erp_pos/spares/spare_groups.dart';
import 'package:tekfix_erp_pos/spares/spares_view.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_spares_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('spare items and vendors', () async {
    expect(isSpareItem({'category': 'Spares / Display'}), isTrue);
    expect(isSpareItem({'category': 'Spare', 'itemGroup': 'Accessory'}), isFalse);
    expect(isSpareItem({'category': 'Cover'}), isFalse);
    expect(isSpareItem({'itemGroup': 'Spare'}), isTrue);

    await Db.items.clear();
    final a = await Db.items.add({'name': 'Back cover', 'category': 'Cover'});
    await setItemsSpare([a], true);
    expect(isSpareItem(Db.items.get(a) as Map), isTrue);
    await setItemsSpare([a], false);
    expect(isSpareItem(Db.items.get(a) as Map), isFalse);

    final v = await Db.parties.add(
        {'name': 'Spare World', 'type': 'Supplier', 'balance': 0.0});
    await setVendorSpare(v, true);
    expect(isSpareVendor(Db.parties.get(v) as Map), isTrue);
    expect(spareGroupFor(v), {'itemGroup': 'Spare'});
    expect(spareGroupFor('$v'), {'itemGroup': 'Spare'}); // bills keep "47"
    await setVendorSpare(v, false);
    expect(spareGroupFor(v), isEmpty);
  });

  test('a new item on a spare vendor\'s purchase bill becomes a spare',
      () async {
    await Db.items.clear();
    final v = await Db.parties.add({
      'name': 'Display House',
      'type': 'Supplier',
      'balance': 0.0,
      'vendorGroup': 'Spare'
    });
    await PurchaseBillService.instance.confirmPurchaseBill(
      billNumber: 'PB-SP-1',
      vendorInvoiceNumber: 'DH-77',
      vendorKey: v,
      vendorName: 'Display House',
      vendorPhone: '',
      purchaseDate: DateTime(2026, 12, 2),
      items: [
        PurchaseBillItem(
          name: 'Redmi 9 Display',
          category: 'Display',
          quantity: 2,
          purchaseRate: 900,
          sellingPrice: 1500,
          lineTotal: 1800,
        ),
      ],
      staffId: 'o',
      staffName: 'Owner',
    );
    final made = Db.items.values
        .cast<Map>()
        .firstWhere((m) => m['name'] == 'Redmi 9 Display');
    expect(isSpareItem(made), isTrue);
  });

  test('fixSpareVendorItems: combo filed as a phone moves to Spares', () async {
    final v = await Db.parties.add({
      'name': 'JAS', 'type': 'Supplier', 'balance': 0.0, 'vendorGroup': 'Spare'});
    final combo = await Db.items.add({
      'name': 'IPHONE XS MAX COMBO', 'category': 'Mobile Phones',
      'imeiRequired': true, 'stock': 1});
    final mine = await Db.items.add({
      'name': 'CASE', 'category': 'Covers', 'itemGroup': 'Accessory', 'stock': 1});
    await Hive.box(boxPurchaseBills).put('PB-FIX-1', {
      'billNumber': 'PB-FIX-1', 'vendorKey': '$v',
      'items': [
        {'name': 'IPHONE XS MAX COMBO', 'itemKey': combo},
        {'name': 'CASE', 'itemKey': mine},
      ],
    });
    expect(await PurchaseBillService.instance.fixSpareVendorItems(), 1);
    final c = Db.items.get(combo) as Map;
    expect(c['itemGroup'], 'Spare');
    expect(c['category'], 'General');
    expect(c['imeiRequired'], false);
    expect((Db.items.get(mine) as Map)['itemGroup'], 'Accessory');
    expect(await PurchaseBillService.instance.fixSpareVendorItems(), 0);
  });

  testWidgets('party edit keeps its fields and an advance stays an advance',
      (t) async {
    late dynamic key;
    await t.runAsync(() async {
      key = await Db.parties.add({
        '_id': 'sup-1',
        'name': 'Sun Spares',
        'type': 'Supplier',
        'balance': 500.0, // our advance with them
        'gst': '32ABC',
      });
    });
    t.view.physicalSize = const Size(1200, 1400);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(
              onPressed: () => showPartyForm(c, key,
                  Map<String, dynamic>.from(Db.parties.get(key) as Map)),
              child: const Text('open')),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('party-spare-vendor')));
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.text('സേവ്'));
      await Future.delayed(const Duration(milliseconds: 300));
    });
    await t.pump();
    final p = Map<String, dynamic>.from(Db.parties.get(key) as Map);
    expect(p['balance'], 500.0);
    expect(p['_id'], 'sup-1');
    expect(p['gst'], '32ABC');
    expect(isSpareVendor(p), isTrue);

    // Spares screen: both tabs open without layout errors.
    t.view.physicalSize = const Size(1400, 900);
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(
            value: AuthController.instance),
        ChangeNotifierProvider<SyncEngine>.value(value: SyncEngine.instance),
      ],
      child: const MaterialApp(home: SparesView()),
    ));
    await t.pump();
    expect(find.text('സ്പെയർ ഐറ്റംസ്'), findsOneWidget);
    await t.tap(find.text('സ്പെയർ വെണ്ടേഴ്സ്'));
    await t.pumpAndSettle();
    expect(find.text('Sun Spares'), findsWidgets);
    expect(t.takeException(), isNull);
    t.view.resetPhysicalSize();
  });

  testWidgets('spare parts added as normal items can be moved to Spares',
      (t) async {
    late dynamic glass, cover;
    await t.runAsync(() async {
      await Db.items.clear();
      glass = await Db.items
          .add({'name': 'Vivo Y20 Touch Glass', 'category': 'Mobile', 'stock': 4});
      cover = await Db.items
          .add({'name': 'Silicon Cover', 'category': 'Accessory', 'stock': 9});
    });
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(
            value: AuthController.instance),
        ChangeNotifierProvider<SyncEngine>.value(value: SyncEngine.instance),
      ],
      child: const MaterialApp(home: SparesView()),
    ));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('move-items-to-spares')));
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const ValueKey('move-spares-search')), 'touch');
    await t.pump();
    expect(find.text('Silicon Cover'), findsNothing);
    await t.tap(find.text('Vivo Y20 Touch Glass'));
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.text('1 എണ്ണം മാറ്റുക'));
      await Future.delayed(const Duration(milliseconds: 300));
    });
    await t.pumpAndSettle();
    expect(isSpareItem(Db.items.get(glass) as Map), isTrue);
    expect((Db.items.get(glass) as Map)['stock'], 4); // stock moves with it
    expect(isSpareItem(Db.items.get(cover) as Map), isFalse);

    // Items / Stock on a phone: the selection bar with the move button fits.
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(
            value: AuthController.instance),
        ChangeNotifierProvider<SyncEngine>.value(value: SyncEngine.instance),
      ],
      child: const MaterialApp(home: ItemsView()),
    ));
    await t.pump();
    await t.tap(find.byType(Checkbox).first); // select all
    await t.pump();
    expect(find.byKey(const ValueKey('items-move-group')), findsOneWidget);
    expect(t.takeException(), isNull);
    t.view.resetPhysicalSize();
  });

}
