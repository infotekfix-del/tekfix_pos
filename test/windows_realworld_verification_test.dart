import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:provider/provider.dart';
import 'package:tekfix_erp_pos/auth/auth_controller.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/pos/daily_sales_ledger_view.dart';
import 'package:tekfix_erp_pos/security/staging_identity_service.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('tekfix_windows_realworld_');
    Hive.init(tempDir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  tearDownAll(() async {
    try {
      await Hive.close().timeout(const Duration(seconds: 2), onTimeout: () => null);
    } catch (_) {}
    if (tempDir.existsSync()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  testWidgets('WINDOWS REAL-WORLD E2E VERIFICATION: Full Operations Workflow',
      (WidgetTester tester) async {
    // -------------------------------------------------------------------------
    // STEP 1 & 2: Launch & Owner Authentication
    // -------------------------------------------------------------------------
    final auth = AuthController.instance;
    await tester.runAsync(() async {
      await auth.signIn(
        StagingIdentityService.defaultShopId,
        'staging-owner@tekfix.internal',
        AuthController.defaultStagingPassword,
      );
    });

    expect(auth.isOwner, isTrue, reason: 'Owner login must be verified');
    debugPrint('[REAL-WORLD VERIFICATION] 1. Owner Login Successful: uid=${auth.uid}, shopId=${auth.shopId}');

    // Configure Windows Desktop resolution (1366x768 / 1920x1080 standard)
    tester.view.physicalSize = const Size(1366, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    // Mount full AppShell with navigation
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>.value(value: auth),
          ChangeNotifierProvider<SyncEngine>.value(value: SyncEngine.instance),
        ],
        child: const MaterialApp(
          home: AppShell(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Confirm main HomeView is initially active
    expect(find.byType(AppShell), findsOneWidget);
    debugPrint('[REAL-WORLD VERIFICATION] 2. AppShell mounted on Windows Desktop');

    // Quick Recharge is its own app now: not in the sidebar or on the home.
    expect(find.text('Quick Recharge'), findsNothing);
    expect(find.text('Recharge'), findsNothing);

    // Each sidebar entry opens its own screen.
    for (final (label, screen) in [
      ('Daily Sales & EOD', DailySalesLedgerView),
      ('Items / Stock', ItemsView),
      ('Services / Repairs', ServicesView),
      ('Dashboard', HomeView),
    ]) {
      await tester.tap(find.text(label).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(screen), findsOneWidget, reason: label);
    }
  });
}
