import 'dart:convert';
import 'package:http/http.dart' as http;

/// ============================================================================
/// TEKFIX ERP - PHASE 14.9.2: SECURE SUPABASE RECHARGE BRIDGE CLIENT
/// ZERO-COST BACKEND CLIENT FOR RECHARGE ACCOUNTING & TRUSTED DEVICES
/// ============================================================================
///
/// Communicates securely with the server-side Supabase Edge Function
/// (`recharge-bridge`) using authentic Firebase ID Tokens and hardware-bound
/// ECDSA P-256 signatures for EVERY financial operation.
/// ============================================================================

class SupabaseRechargeBridgeClient {
  final String edgeFunctionBaseUrl;
  final Future<String?> Function() getFirebaseIdToken;
  final http.Client _httpClient;

  SupabaseRechargeBridgeClient({
    required this.edgeFunctionBaseUrl,
    required this.getFirebaseIdToken,
    http.Client? httpClient,
  }) : _httpClient = httpClient ?? http.Client();

  /// Helper to send authenticated POST requests to the Edge Function
  Future<Map<String, dynamic>> _post(String endpoint, Map<String, dynamic> body) async {
    final token = await getFirebaseIdToken();
    if (token == null || token.trim().isEmpty) {
      throw StateError('[SupabaseRechargeBridgeClient] Authentication required: Missing Firebase ID Token.');
    }

    final url = Uri.parse('$edgeFunctionBaseUrl/$endpoint');
    final response = await _httpClient.post(
      url,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    );

    Map<String, dynamic> responseData = {};
    try {
      if (response.body.isNotEmpty) {
        responseData = jsonDecode(response.body) as Map<String, dynamic>;
      }
    } catch (_) {}

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return responseData;
    }

    final errorMessage = responseData['error']?.toString() ??
        'HTTP ${response.statusCode}: ${response.reasonPhrase}';

    if (response.statusCode == 401) {
      throw StateError('Unauthenticated: $errorMessage');
    }
    if (response.statusCode == 403) {
      throw StateError('Permission Denied: $errorMessage');
    }
    if (response.statusCode == 400) {
      throw ArgumentError('Invalid Request: $errorMessage');
    }

    throw Exception('Server Error ($errorMessage)');
  }

  /// Request a short-lived challenge nonce (300s TTL) for device signing
  Future<({String nonce, String expiresAt})> requestChallenge({
    required String shopId,
    required String deviceId,
    String? ownerUid,
  }) async {
    final payload = <String, dynamic>{
      'shopId': shopId,
      'deviceId': deviceId,
    };
    if (ownerUid != null && ownerUid.isNotEmpty) {
      payload['ownerUid'] = ownerUid;
    }
    final res = await _post('request-challenge', payload);

    final nonce = res['nonce']?.toString() ?? '';
    final expiresAt = res['expiresAt']?.toString() ?? '';

    if (nonce.isEmpty) {
      throw StateError('Malformed server response: Missing challenge nonce.');
    }

    return (nonce: nonce, expiresAt: expiresAt);
  }

  /// Register an owner's trusted device (mobile or laptop) with cross-signing for 2nd device
  Future<Map<String, dynamic>> registerDevice({
    required String shopId,
    required String deviceId,
    required String deviceType,
    required String platform,
    required String deviceModel,
    required String publicKeyPem,
    String? authorizingDeviceId,
    String? authorizingSignature,
    String? nonce,
  }) async {
    return await _post('register-device', {
      'shopId': shopId,
      'deviceId': deviceId,
      'deviceType': deviceType,
      'platform': platform,
      'deviceModel': deviceModel,
      'publicKeyPem': publicKeyPem,
      if (authorizingDeviceId != null) 'authorizingDeviceId': authorizingDeviceId,
      if (authorizingSignature != null) 'authorizingSignature': authorizingSignature,
      if (nonce != null) 'nonce': nonce,
    });
  }

  /// Revoke a registered trusted device
  Future<Map<String, dynamic>> revokeDevice({
    required String shopId,
    required String deviceId,
    String reason = 'Revoked by owner',
  }) async {
    return await _post('revoke-device', {
      'shopId': shopId,
      'deviceId': deviceId,
      'reason': reason,
    });
  }

  /// Fetch trusted devices from PostgreSQL (Read-Only Owner Authenticated)
  Future<List<Map<String, dynamic>>> getDevices({
    required String shopId,
  }) async {
    final res = await _post('get-devices', {
      'shopId': shopId,
    });
    final list = res['devices'] as List<dynamic>?;
    if (list == null) return [];
    return list.cast<Map<String, dynamic>>();
  }

  /// Read-only `accounting-*` routes for the figures of old days.
  Future<Map<String, dynamic>> accountingCall(
      String endpoint, Map<String, dynamic> body) async {
    if (!endpoint.startsWith('accounting-')) {
      throw ArgumentError('Not an accounting endpoint: $endpoint');
    }
    return await _post(endpoint, body);
  }
}
