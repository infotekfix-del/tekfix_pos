// Quick Recharge moved to its own app on 31-12-2026. This file only reads
// what was recorded here before that, so the day close and the profit of old
// days stay right. Nothing here writes.

import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

import '../main.dart' show Db;
import '../utils/tek_helpers.dart';
import 'recharge_backend_bridge.dart';

/// No recharge is recorded in this app from this day on.
final DateTime kRechargeMovedOut = DateTime(2027, 1, 1);

DateTime _at(dynamic v) => v is Timestamp ? v.toDate() : tekDt(v);

/// The calendar day in India (yyyy-MM-dd), whatever the device's time zone.
String _istDay(DateTime t) => t
    .toUtc()
    .add(const Duration(hours: 5, minutes: 30))
    .toIso8601String()
    .substring(0, 10);

int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Cash the counter took for recharges on [day] (yyyy-MM-dd), minus cash
/// refunds made that day. In paise.
int oldRechargeCashPaise(Map<dynamic, dynamic> box, String day, String shopId) {
  final byId = <String, Map>{
    for (final e in box.entries)
      if (e.value is Map) '${e.value['rechargeId'] ?? e.key}': e.value as Map,
  };
  var total = 0;
  for (final m in byId.values) {
    final shop = '${m['shopId'] ?? ''}';
    if (shopId.isNotEmpty && shop.isNotEmpty && shop != shopId) continue;
    // Replaced by a correction.
    if ('${m['status']}'.toLowerCase().contains('correct')) continue;
    final mode = '${m['paymentMode']}'.toLowerCase();
    if (mode.contains('upi') || mode.contains('card')) continue;
    if (m['customerPaymentCollected'] != true) continue; // credit
    if (m['dateString'] == day) {
      total += (m['amountPaise'] as num?)?.toInt() ??
          (tekD(m['amount']) * 100).round();
    }
    final refund = (m['refundAmount'] as num?) ?? 0;
    if (refund > 0 &&
        m['refundMethod'] == 'cash' &&
        _istDay(_at(m['updatedAt'])) == day) {
      total -= (refund * 100).round();
    }
  }
  return total;
}

/// Cash in (+) / out (-) with the recharge agents on [day], in paise.
Future<int> oldRechargeAgentCashPaise(String shopId, String day) async {
  final res = await RechargeBackendBridge.supabaseClient!.accountingCall(
      'accounting-distributor-cash', {'shopId': shopId, 'date': day});
  return (res['entries'] as List? ?? const [])
      .fold<int>(0, (a, e) => a + _int((e as Map)['cash_paise']));
}

/// Commission inside the agents' refills from [start] to before [end], in
/// paise. Counted only from the owner's last reset, as before.
Future<int> oldRechargeTopUpCommissionPaise(
    String shopId, DateTime start, DateTime end) async {
  DateTime? reset;
  final raw = Db.setting('recharge_reset_point_v1_$shopId', '');
  if (raw.isNotEmpty) {
    reset = DateTime.tryParse('${(jsonDecode(raw) as Map)['at']}');
  }
  final res = await RechargeBackendBridge.supabaseClient!.accountingCall(
      'accounting-topup-commission-summary', {'shopId': shopId});
  var paise = 0;
  for (final e in (res['entries'] as List? ?? const [])) {
    final at = DateTime.parse('${(e as Map)['at']}');
    if (reset != null && at.isBefore(reset)) continue;
    if (!at.isBefore(start) && at.isBefore(end)) {
      paise += _int(e['amount_paise']);
    }
  }
  return paise;
}
