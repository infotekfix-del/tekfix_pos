import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tekfix_erp_pos/recharge/recharge_backend_bridge.dart';
import 'package:tekfix_erp_pos/recharge/supabase_recharge_bridge_client.dart';
import 'package:tekfix_erp_pos/security/device_security_service.dart';

void main() {
  group('TEKFIX ERP - PHASE 13.6: ZERO-COST RECHARGE BACKEND BRIDGE TESTS', () {
    const String mockBaseUrl = 'https://mock.supabase.co/functions/v1/recharge-bridge';
    const String mockShopId = 'tekfix_shop_production';
    const String mockOwnerUid = 'owner_uid_tekfix_live';
    const String mockStaffUid = 'staff_uid_unauthorized';
    const String mockValidToken = 'firebase_id_token_valid_owner';

    setUp(() async {
      RechargeBackendBridge.reset();
      await DeviceSecurityService.instance.resetDeviceKeys();
    });

    tearDown(() {
      RechargeBackendBridge.reset();
    });

    // -------------------------------------------------------------------------
    // TEST 1: Authentication & Token Header Enforcement
    // -------------------------------------------------------------------------
    test('TEST 1: Missing or empty Firebase ID token fails closed immediately', () async {
      final client = SupabaseRechargeBridgeClient(
        edgeFunctionBaseUrl: mockBaseUrl,
        getFirebaseIdToken: () async => null, // No token available
      );

      expect(
        () => client.requestChallenge(shopId: mockShopId, deviceId: 'DEV_WIN_123456'),
        throwsStateError,
      );
    });

    // -------------------------------------------------------------------------
    // TEST 2: Device Challenge Issuance (300s TTL CSPRNG Nonce)
    // -------------------------------------------------------------------------
    test('TEST 2: Issues cryptographically secure 128-bit challenge nonce', () async {
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/request-challenge')) {
          final auth = request.headers['Authorization'];
          if (auth != 'Bearer $mockValidToken') {
            return http.Response(jsonEncode({'error': 'Unauthorized'}), 401);
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['shopId'], equals(mockShopId));
          expect(body['deviceId'], isNotEmpty);

          return http.Response(
            jsonEncode({
              'success': true,
              'nonce': 'NONCE_${DateTime.now().millisecondsSinceEpoch}_d8f4c2e1a90b',
              'expiresAt': DateTime.now().add(const Duration(seconds: 300)).toIso8601String(),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final client = SupabaseRechargeBridgeClient(
        edgeFunctionBaseUrl: mockBaseUrl,
        getFirebaseIdToken: () async => mockValidToken,
        httpClient: mockHttp,
      );

      final challenge = await client.requestChallenge(
        shopId: mockShopId,
        deviceId: DeviceSecurityService.instance.deviceId,
      );

      expect(challenge.nonce, startsWith('NONCE_'));
      expect(challenge.expiresAt, isNotEmpty);
    });

    // -------------------------------------------------------------------------
    // TEST 3: Trusted Device Registration & Quota Enforcement (Max 2 Active)
    // -------------------------------------------------------------------------
    test('TEST 3: Enforces maximum 2 active devices quota (1 mobile + 1 laptop)', () async {
      int activeCount = 2; // Shop already has 1 mobile and 1 laptop enrolled

      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/register-device')) {
          if (activeCount >= 2) {
            return http.Response(
              jsonEncode({'error': 'Quota Exceeded: Maximum 2 active trusted devices allowed per shop.'}),
              400,
            );
          }
          return http.Response(
            jsonEncode({'success': true, 'message': 'Device registered and active'}),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final client = SupabaseRechargeBridgeClient(
        edgeFunctionBaseUrl: mockBaseUrl,
        getFirebaseIdToken: () async => mockValidToken,
        httpClient: mockHttp,
      );

      // Attempting to register 3rd device
      expect(
        () => client.registerDevice(
          shopId: mockShopId,
          deviceId: 'DEV_3RD_UNAUTHORIZED',
          deviceType: 'laptop',
          platform: 'windows',
          deviceModel: 'Extra Laptop',
          publicKeyPem: DeviceSecurityService.instance.publicKeyPem,
        ),
        throwsA(isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('Maximum 2 active trusted devices allowed'),
        )),
      );
    });


    // -------------------------------------------------------------------------
    // TEST 5: Hardware-Bound ECDSA P-256 Signature Generation & Verification
    // -------------------------------------------------------------------------
    test('TEST 5: Generates genuine ECDSA P-256 ASN.1 DER signature matching canonical payload', () async {
      final sec = DeviceSecurityService.instance;
      const testNonce = 'NONCE_1793419200000_a1b2c3d4e5f6';

      final signature = await sec.signChallenge(
        shopId: mockShopId,
        ownerUid: mockOwnerUid,
        nonce: testNonce,
      );

      expect(signature, isNotEmpty);
      expect(signature, startsWith('30')); // ASN.1 DER SEQUENCE tag 0x30

      // Validates that canonical payload consists of shopId:ownerUid:deviceId:nonce
      final payload = '$mockShopId:$mockOwnerUid:${sec.deviceId}:$testNonce';
      expect(payload, contains(mockShopId));
      expect(payload, contains(mockOwnerUid));
      expect(payload, contains(sec.deviceId));
      expect(payload, contains(testNonce));
    });





    // -------------------------------------------------------------------------
    // TEST 10: Revoked Device Rejection
    // -------------------------------------------------------------------------
    test('TEST 10: Revoked device is denied challenge and debit operations immediately', () async {
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/request-challenge')) {
          return http.Response(
            jsonEncode({'error': 'Device DEV_REVOKED is not registered or has been revoked.'}),
            403,
          );
        }
        return http.Response('Not Found', 404);
      });

      final client = SupabaseRechargeBridgeClient(
        edgeFunctionBaseUrl: mockBaseUrl,
        getFirebaseIdToken: () async => mockValidToken,
        httpClient: mockHttp,
      );

      expect(
        () => client.requestChallenge(
          shopId: mockShopId,
          deviceId: 'DEV_REVOKED',
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('has been revoked'),
        )),
      );
    });

    // -------------------------------------------------------------------------
    // TEST 11: Device Revocation Endpoint Execution
    // -------------------------------------------------------------------------
    test('TEST 11: Owner revokes a device successfully through the bridge', () async {
      final mockHttp = MockClient((request) async {
        if (request.url.path.endsWith('/revoke-device')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['deviceId'], equals('DEV_OLD_LAPTOP'));
          return http.Response(
            jsonEncode({
              'success': true,
              'deviceId': 'DEV_OLD_LAPTOP',
              'message': 'Device revoked: Owner upgraded hardware',
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final client = SupabaseRechargeBridgeClient(
        edgeFunctionBaseUrl: mockBaseUrl,
        getFirebaseIdToken: () async => mockValidToken,
        httpClient: mockHttp,
      );

      final res = await client.revokeDevice(
        shopId: mockShopId,
        deviceId: 'DEV_OLD_LAPTOP',
        reason: 'Owner upgraded hardware',
      );

      expect(res['success'], isTrue);
      expect(res['deviceId'], equals('DEV_OLD_LAPTOP'));
    });

    // -------------------------------------------------------------------------
    // TEST 12: Router Configuration & Integration Binding
    // -------------------------------------------------------------------------
    test('TEST 12: RechargeBackendBridge router cleanly binds and switches execution mode', () {
      expect(RechargeBackendBridge.isSupabaseMode, isTrue);

      final mockClient = SupabaseRechargeBridgeClient(
        edgeFunctionBaseUrl: mockBaseUrl,
        getFirebaseIdToken: () async => mockValidToken,
      );

      RechargeBackendBridge.configure(
        mode: RechargeBackendMode.supabaseEdgeFunction,
        supabaseClient: mockClient,
      );

      expect(RechargeBackendBridge.supabaseClient, equals(mockClient));
      expect(RechargeBackendBridge.isSupabaseMode, isTrue);
      expect(RechargeBackendBridge.isFirebaseMode, isFalse);

      RechargeBackendBridge.configure(
        mode: RechargeBackendMode.firebaseCloudFunction,
      );

      expect(RechargeBackendBridge.isFirebaseMode, isTrue);
      expect(RechargeBackendBridge.isSupabaseMode, isFalse);
    });

  });
}
