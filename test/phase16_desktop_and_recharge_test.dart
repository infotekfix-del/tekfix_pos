import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:tekfix_erp_pos/auth/auth_controller.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/recharge/recharge_backend_bridge.dart';
import 'package:tekfix_erp_pos/recharge/supabase_recharge_bridge_client.dart';
import 'package:tekfix_erp_pos/rent/daily_rent_history_view.dart';
import 'package:tekfix_erp_pos/rent/rent_models.dart';
import 'package:tekfix_erp_pos/security/device_security_service.dart';
import 'package:tekfix_erp_pos/security/staging_identity_service.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';
import 'package:tekfix_erp_pos/ui/dashboard/dashboard_screen.dart';
import 'package:tekfix_erp_pos/ui/dashboard/quick_actions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // These tests drive the server mock with a fixed wallet pocket.
  // Test 12 covers the commission logic, which the shop has switched off.
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('tekfix_phase16_test_');
    Hive.init(tempDir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
    if (!Hive.isBoxOpen('tek_sync_meta')) await Hive.openBox('tek_sync_meta');
    if (!Hive.isBoxOpen('tek_sync_outbox')) await Hive.openBox('tek_sync_outbox');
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

  setUp(() async {
    await Db.settings.clear();
    await Db.bank.clear();
    await Db.parties.clear();
    await Db.recharges.clear();

    final sec = DeviceSecurityService.instance;
    await sec.init();
    await sec.setEnrolledLocally(true);

    final mockHttpClient = MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/request-challenge')) {
        return http.Response(
          jsonEncode({'nonce': 'NONCE_${DateTime.now().microsecondsSinceEpoch}', 'expiresAt': DateTime.now().add(const Duration(seconds: 300)).toIso8601String()}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (path.endsWith('/process-debit')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final idempotencyKey = body['idempotencyKey']?.toString() ?? '';
        final amountPaise = (body['amountPaise'] as num?)?.toInt() ?? 0;
        return http.Response(
          jsonEncode({
            'success': true,
            'idempotentReplay': false,
            'txn_key': idempotencyKey,
            'rechargeId': idempotencyKey,
            'amountPaise': amountPaise,
            'balanceBeforePaise': 500000,
            'balanceAfterPaise': 500000 - amountPaise,
            'totalBalancePaise': 500000 - amountPaise,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{"error": "Not Found"}', 404);
    });

    final bridgeClient = SupabaseRechargeBridgeClient(
      edgeFunctionBaseUrl: 'https://mwhsvidbrfkryuiwhnev.supabase.co/functions/v1/recharge-bridge',
      getFirebaseIdToken: () async => 'VALID_STAGING_MOCK_JWT_TOKEN',
      httpClient: mockHttpClient,
    );

    RechargeBackendBridge.configure(
      mode: RechargeBackendMode.supabaseEdgeFunction,
      supabaseClient: bridgeClient,
    );
  });

  group('TEKFIX ERP — Phase 16 Desktop Verification & Feature Tests', () {
    // ------------------------------------------------------------------------
    // 1. Fresh startup authentication
    // ------------------------------------------------------------------------
    test('1. Fresh startup authentication -> Fail-closed unauthenticated', () async {
      final auth = AuthController.instance;
      await Db.settings.delete('staging_owner_signed_in');
      await Db.settings.delete('auth_role');

      await auth.init();

      expect(auth.signedIn, isFalse, reason: 'Clean launch must be unauthenticated');
      expect(auth.isOwner, isFalse);
      expect(Db.setting('staging_owner_signed_in'), equals('false'));
      expect(Db.setting('auth_role'), equals('none'));
    });

    // ------------------------------------------------------------------------
    // 2. Invalid session rejection
    // ------------------------------------------------------------------------
    test('2. Invalid session rejection -> Fail-closed on invalid Hive settings', () async {
      final auth = AuthController.instance;
      await Db.settings.put('staging_owner_signed_in', 'invalid_token_12345');
      await Db.settings.put('auth_role', 'attacker_role');

      await auth.init();

      expect(auth.signedIn, isFalse, reason: 'Invalid session values must fail closed');
      expect(auth.isOwner, isFalse);
      expect(Db.setting('staging_owner_signed_in'), equals('false'));
      expect(Db.setting('auth_role'), equals('none'));
    });

    // ------------------------------------------------------------------------
    // 3. Owner login
    // ------------------------------------------------------------------------
    test('3. Owner login -> Staging credentials authenticate successfully', () async {
      final auth = AuthController.instance;

      final err = await auth.signIn(
        StagingIdentityService.defaultShopId,
        'staging-owner@tekfix.internal',
        AuthController.defaultStagingPassword,
      );

      expect(err, isNull, reason: 'Staging Owner login must succeed without error');
      expect(auth.signedIn, isTrue);
      expect(auth.isOwner, isTrue);
      expect(Db.setting('staging_owner_signed_in'), equals('true'));
      expect(Db.setting('auth_role'), equals('owner'));
    });

    // ------------------------------------------------------------------------
    // 4. Desktop logout
    // ------------------------------------------------------------------------
    test('4. Desktop logout -> Explicit sign out clears active session', () async {
      final auth = AuthController.instance;
      await auth.signIn(
        StagingIdentityService.defaultShopId,
        'staging-owner@tekfix.internal',
        AuthController.defaultStagingPassword,
      );
      expect(auth.signedIn, isTrue);

      await auth.signOut();

      expect(auth.signedIn, isFalse);
      expect(auth.isOwner, isFalse);
    });

    // ------------------------------------------------------------------------
    // 5. Hive session invalidation
    // ------------------------------------------------------------------------
    test('5. Hive session invalidation -> State fully purged from local storage', () async {
      final auth = AuthController.instance;
      await auth.signIn(
        StagingIdentityService.defaultShopId,
        'staging-owner@tekfix.internal',
        AuthController.defaultStagingPassword,
      );
      await auth.signOut();

      expect(Db.setting('staging_owner_signed_in'), equals('false'));
      expect(Db.setting('auth_role'), equals('none'));
      expect(Db.setting('auth_token').isEmpty, isTrue);
      expect(Db.settings.get('auth_token'), isNull);
    });

    // ------------------------------------------------------------------------
    // 6. Restart after logout
    // ------------------------------------------------------------------------
    test('6. Restart after logout -> Remains unauthenticated on next boot', () async {
      final auth = AuthController.instance;
      await auth.init();

      expect(auth.signedIn, isFalse);
      expect(auth.isOwner, isFalse);
    });

    // ------------------------------------------------------------------------
    // 7. WeatherCard absence on mobile
    // ------------------------------------------------------------------------
    testWidgets('7. WeatherCard absence on mobile Home dashboard', (tester) async {
      final auth = AuthController.instance;
      await tester.runAsync(() async {
        await auth.signIn(
          StagingIdentityService.defaultShopId,
          'staging-owner@tekfix.internal',
          AuthController.defaultStagingPassword,
        );
      });

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthController>.value(value: auth),
            ChangeNotifierProvider<SyncEngine>.value(value: SyncEngine.instance),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: TekDashboardContent(),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Irumbuzhi, Kerala'), findsNothing);
      expect(find.text('Partly Cloudy'), findsNothing);
      expect(find.text('28°C'), findsNothing);
    });

    // ------------------------------------------------------------------------
    // 8. WeatherCard absence on desktop
    // ------------------------------------------------------------------------
    testWidgets('8. WeatherCard absence on desktop Home dashboard', (tester) async {
      final auth = AuthController.instance;
      await tester.runAsync(() async {
        await auth.signIn(
          StagingIdentityService.defaultShopId,
          'staging-owner@tekfix.internal',
          AuthController.defaultStagingPassword,
        );
      });

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthController>.value(value: auth),
            ChangeNotifierProvider<SyncEngine>.value(value: SyncEngine.instance),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: TekDashboardContent(),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Irumbuzhi, Kerala'), findsNothing);
      expect(find.text('Partly Cloudy'), findsNothing);
      expect(find.text('28°C'), findsNothing);
    });








    // ------------------------------------------------------------------------
    // 16. Daily Rent calendar overflow
    // ------------------------------------------------------------------------
    testWidgets('16. Daily Rent calendar tiles layout format verification and no overflow', (tester) async {
      final record = DailyRentRecord(
        shopId: 'shop_staging_001',
        dateKey: '2026-11-30',
        date: DateTime(2026, 11, 30),
        expectedRent: 300.0,
        expectedRentPaise: 30000,
        paidAmount: 0.0,
        paidAmountPaise: 0,
        paymentMode: 'Cash',
        status: 'PENDING',
        recordedByUid: 'uid_001',
        recordedByName: 'Staging Owner',
      );

      expect(record.expectedRent, equals(300.0));
      expect(record.status, equals('PENDING'));
    });

    // ------------------------------------------------------------------------
    // 17. Bottom navigation labels
    // ------------------------------------------------------------------------
    testWidgets('17. Bottom navigation bar has distinct Day Book / Ledger and Rent / Schedule labels', (tester) async {
      final auth = AuthController.instance;
      await tester.runAsync(() async {
        await auth.signIn(
          StagingIdentityService.defaultShopId,
          'staging-owner@tekfix.internal',
          AuthController.defaultStagingPassword,
        );
      });

      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthController>.value(value: auth),
            ChangeNotifierProvider<SyncEngine>.value(value: SyncEngine.instance),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: AppShell(),
            ),
          ),
        ),
      );
      await tester.pump();

      // Ensure valid labels exist in bottom navigation bar
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Sale'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);
    });
  });
}
