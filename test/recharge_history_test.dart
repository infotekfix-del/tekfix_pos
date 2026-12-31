// Old recharge figures still read from the server for old days (read only).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/recharge/recharge_backend_bridge.dart';
import 'package:tekfix_erp_pos/recharge/recharge_history.dart';
import 'package:tekfix_erp_pos/recharge/supabase_recharge_bridge_client.dart';

void main() {
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('tekfix_rc_hist_');
    Hive.init(dir.path);
    await Hive.openBox(boxSettings);
    RechargeBackendBridge.configure(
      mode: RechargeBackendMode.supabaseEdgeFunction,
      supabaseClient: SupabaseRechargeBridgeClient(
        edgeFunctionBaseUrl: 'https://example.test',
        getFirebaseIdToken: () async => 't',
        httpClient: MockClient((r) async => http.Response(
            jsonEncode({
              'entries': r.url.path.endsWith('accounting-distributor-cash')
                  ? [
                      {'cash_paise': -200000},
                      {'cash_paise': '10000'},
                    ]
                  : [
                      {'amount_paise': 100, 'at': '2026-12-01T06:00:00Z'},
                      {'amount_paise': 3900, 'at': '2026-12-10T06:00:00Z'},
                      {'amount_paise': 500, 'at': '2027-01-02T06:00:00Z'},
                    ],
            }),
            200)),
      ),
    );
  });
  tearDownAll(() async {
    RechargeBackendBridge.reset();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('agent cash of a day is added up', () async {
    expect(await oldRechargeAgentCashPaise('S1', '2026-12-01'), -190000);
  });

  test('refill commission: only the month, and only after a reset', () async {
    final start = DateTime(2026, 12), end = DateTime(2027);
    expect(await oldRechargeTopUpCommissionPaise('S1', start, end), 4000);
    await Db.settings.put('recharge_reset_point_v1_S1',
        jsonEncode({'at': '2026-12-05T00:00:00Z', 'settlement': {}}));
    expect(await oldRechargeTopUpCommissionPaise('S1', start, end), 3900);
  });
}
