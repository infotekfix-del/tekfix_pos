// Audit P0 batch 2: admin password hashing + migration, no master PINs,
// fail-closed auth checks, and config files that must stay locked down.
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/auth/auth_controller.dart';
import 'package:tekfix_erp_pos/auth/login_gate.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/recharge/recharge_service.dart';
import 'package:tekfix_erp_pos/security/admin_pass.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('tekfix_audit_b2_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  setUp(() async => Db.settings.clear());

  group('AdminPass', () {
    test('plaintext admin_pass migrates to a salted hash, same password works',
        () async {
      await Db.settings.put('admin_pass', 'shop@2026');
      await AdminPass.migrate();
      expect(Db.settings.get('admin_pass'), isNull); // no plaintext left
      expect(Db.settings.get(AdminPass.kHashKey), isNot(contains('shop@2026')));
      expect(AdminPass.verify('shop@2026'), isTrue);
      expect(AdminPass.verify('admin123'), isFalse);
    });

    test('verify migrates lazily and salts differ per install', () async {
      await Db.settings.put('admin_pass', '4321');
      expect(AdminPass.verify('4321'), isTrue);
      await Future<void>.delayed(Duration.zero);
      await AdminPass.migrate();
      final salt1 = Db.settings.get(AdminPass.kSaltKey);
      expect(Db.settings.get('admin_pass'), isNull);
      await AdminPass.set('4321');
      expect(Db.settings.get(AdminPass.kSaltKey), isNot(salt1));
      expect(AdminPass.verify('4321'), isTrue);
    });

    test('fresh install keeps the old default until it is changed', () async {
      expect(AdminPass.verify('admin123'), isTrue);
      await AdminPass.set('NewPass1');
      expect(AdminPass.verify('admin123'), isFalse);
      expect(AdminPass.verify('NewPass1'), isTrue);
    });

    test('no fixed master PIN / password remains in the source', () {
      for (final f in [
        'lib/pos/shift_sales_date_dialog.dart',
        'lib/reminders/reminders_screen.dart',
        'lib/auth/auth_controller.dart',
      ]) {
        final src = File(f).readAsStringSync();
        expect(src, isNot(contains("== '9999'")), reason: f);
        expect(src, isNot(contains("!= '9999'")), reason: f);
        expect(src, isNot(contains("entered == 'admin123'")), reason: f);
      }
      final lib = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      for (final f in lib) {
        expect(f.readAsStringSync(), isNot(contains("Db.setting('admin_pass'")),
            reason: f.path);
      }
    });
  });

  group('Fail-closed auth', () {
    test('only network errors allow the offline staff login', () {
      expect(isOfflineAuthError(const SocketException('x')), isTrue);
      expect(
          isOfflineAuthError(
              FirebaseException(plugin: 'cloud_firestore', code: 'unavailable')),
          isTrue);
      expect(
          isOfflineAuthError(FirebaseException(
              plugin: 'cloud_firestore', code: 'permission-denied')),
          isFalse);
      expect(isOfflineAuthError(StateError('x')), isFalse);
    });

    test('staff session expires after the TTL', () async {
      final auth = AuthController.instance;
      await Db.settings.put('staff_logged_in', 'true');
      await Db.settings.put('staff_login_at', DateTime.now().toIso8601String());
      expect(auth.isStaffLoggedIn, isTrue);
      await Db.settings.put(
          'staff_login_at',
          DateTime.now()
              .subtract(AuthController.staffSessionTtl + const Duration(hours: 1))
              .toIso8601String());
      expect(auth.isStaffLoggedIn, isFalse);
    });

    test('isAuthorizedShopOwner refuses empty shop / no signed-in owner',
        () async {
      final svc = RechargeService.instance;
      expect(await svc.isAuthorizedShopOwner(shopId: '', uid: 'u1'), isFalse);
      await AuthController.instance.signOut();
      expect(await svc.isAuthorizedShopOwner(shopId: 'shop_x', uid: 'u1'),
          isFalse);
    });
  });

  group('Server / platform config (code only, not deployed)', () {
    test('recharge-bridge fails closed', () {
      final src =
          File('supabase/functions/recharge-bridge/index.ts').readAsStringSync();
      expect(src, contains(': !STAGING_IDENTITY_MODE;'));
      expect(src, contains('const isServiceAdmin = STAGING_IDENTITY_MODE &&'));
    });

    test('storage-bridge has no hardcoded staging project', () {
      final src =
          File('supabase/functions/storage-bridge/index.ts').readAsStringSync();
      expect(src, isNot(contains('"tekfix-staging"')));
      expect(src, contains('Deno.env.get("FIREBASE_PROJECT_ID")'));
      expect(src, contains('if (!FIREBASE_PROJECT_ID)'));
    });

    test('firestore rules: inactive staff/members are not shop members', () {
      final r = File('firebase/firestore.rules').readAsStringSync();
      expect(r, isNot(contains(
          'exists(/databases/\$(db)/documents/shops/\$(shopId)/staff/\$(request.auth.uid)) ||')));
      expect(r, contains("staff/\$(request.auth.uid)).data.get('active', true) != false"));
      expect(r, contains("members/\$(request.auth.uid)).data.get('approved', true) != false"));
      expect(File('lib/firestore.rules').readAsStringSync(), r);
    });

    test('storage rules: staff create only, owner overwrites/deletes', () {
      final r = File('firebase/storage.rules').readAsStringSync();
      expect(r, isNot(contains('allow write: if isShopMember')));
      expect('allow delete: if isShopOwner(shopId);'.allMatches(r).length, 3);
    });

    test('android release: no cleartext, no debug-key fallback', () {
      final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(m, isNot(contains('usesCleartextTraffic')));
      final g = File('android/app/build.gradle.kts').readAsStringSync();
      expect(g, isNot(contains('signingConfigs.getByName("debug")')));
      expect(g, contains('key.properties is missing'));
    });
  });
}
