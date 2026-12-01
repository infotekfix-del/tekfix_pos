// Owner phone app: today's figures and the ☰ menu with every option.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:provider/provider.dart';
import 'package:tekfix_erp_pos/auth/auth_controller.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/owner/owner_mobile_shell.dart';
import 'package:tekfix_erp_pos/owner/owner_today.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  test('today: same rules as the PC dashboard', () {
    final now = DateTime(2026, 12, 1, 15);
    String at(int dayOffset) =>
        DateTime(2026, 12, 1 + dayOffset, 11).toUtc().toIso8601String();
    final t = computeOwnerToday(
      now: now,
      sales: [
        {'total': 1000.0, 'cash': 1000.0, 'saleDate': at(0)},
        {'total': 500.0, 'upi': 300.0, 'due': 200.0, 'saleDate': at(0)},
        {'total': 900.0, 'cash': 900.0, 'saleDate': at(0), 'status': 'RETURNED'},
        {'total': 400.0, 'returnedAmount': 100.0, 'card': 400.0, 'saleDate': at(0)},
        {'total': 1000.0, 'cash': 1000.0, 'saleDate': at(-1)},
      ],
      expenses: [
        {'amount': 150.0, 'createdAt': at(0)},
        {'amount': 999.0, 'createdAt': at(-1)},
      ],
      parties: [
        {'type': 'Customer', 'balance': 700.0},
        {'balance': 300.0},
        {'type': 'Supplier', 'balance': 5000.0},
        {'type': 'Customer', 'balance': 0.0},
      ],
      staff: [
        {'attendance': {'2026-12-01': 'Present'}},
        {'attendance': {'2026-12-01': 'Hours'}},
        {'attendance': {'2026-12-01': 'Absent'}},
        {'attendance': <String, dynamic>{}},
        {'active': false, 'attendance': {'2026-12-01': 'Present'}},
      ],
      cashInHand: 4391,
      bank: 1795,
    );
    expect(t.sales, 1000 + 500 + 300);
    expect(t.bills, 3);
    expect(t.cashIn, 1000);
    expect(t.upiIn, 300 + 400);
    expect(t.creditGiven, 200);
    expect(t.expenses, 150);
    expect(t.receivable, 1000);
    expect(t.customersOwing, 2);
    expect(t.staffPresent, 2);
    expect(t.staffTotal, 4);
    expect(t.changeVsYesterday, '+80%');
  });

  group('owner phone shell', () {
    setUpAll(() async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final dir = await Directory.systemTemp.createTemp('tekfix_owner_mobile_');
      Hive.init(dir.path);
      for (final b in allBoxes) {
        if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
      }
    });

    testWidgets('home, ☰ menu lists every PC screen, search works',
        (t) async {
      t.view.physicalSize = const Size(360, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final cats = getNavCategories('', isOwner: true);
      await t.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>.value(
              value: AuthController.instance),
          ChangeNotifierProvider<SyncEngine>.value(value: SyncEngine.instance),
        ],
        child: MaterialApp(home: OwnerMobileShell(categories: cats)),
      ));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('owner-today')), findsOneWidget);
      expect(find.byKey(const ValueKey('owner-tile-sale')), findsOneWidget);

      // ☰ from the bottom bar.
      await t.tap(find.byKey(const ValueKey('owner-nav--1')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('owner-menu')), findsOneWidget);
      expect(t.takeException(), isNull);

      // Every PC screen (except the PC dashboard) is in the menu.
      for (final m in cats.expand((c) => c.items)) {
        if (m.label == 'Home') continue;
        await t.enterText(
            find.byKey(const ValueKey('owner-menu-search')), m.label);
        await t.pump();
        expect(find.byKey(ValueKey('m-${m.label}')), findsOneWidget,
            reason: m.label);
      }
      // Malayalam search.
      await t.enterText(find.byKey(const ValueKey('owner-menu-search')), 'കടം');
      await t.pump();
      expect(find.byKey(const ValueKey('m-credit')), findsOneWidget);
      expect(find.byKey(const ValueKey('owner-signout')), findsOneWidget);

      // Menu item switches to the credit tab.
      await t.tap(find.byKey(const ValueKey('m-credit')));
      await t.pumpAndSettle();
      expect(find.text('കടം (Credit)'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
