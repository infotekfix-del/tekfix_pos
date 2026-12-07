// Audit P1 batch 3: refused sync changes are quarantined (not lost) and keep
// their op; the recharge reset point merges newest-wins across devices.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/recharge/recharge_reset_point.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  test('quarantine note keeps the outbox op for retry', () {
    expect(SyncEngine.rejectedOp('2026-12-07T10:00 op=delete [permission-denied]'),
        'delete');
    expect(SyncEngine.rejectedOp('2026-12-07T10:00 op=upsert x'), 'upsert');
    // Notes written by older versions had no op: they were upserts.
    expect(SyncEngine.rejectedOp('2026-12-01T10:00 permission-denied'), 'upsert');
  });

  test('sync engine never silently drops a permission-denied change', () {
    final src = File('lib/sync/sync_engine.dart').readAsStringSync();
    expect(src, isNot(contains('dropping from outbox')));
    expect(src, isNot(contains('-> dropping.')));
    expect(src, contains("await _quarantine(k, 'delete', e);"));
  });

  test('reset point: the newest reset wins on every device', () {
    final older = RechargeResetPoint(
        at: DateTime.utc(2026, 12, 1), settlementBaseline: const {});
    final newer = RechargeResetPoint(
        at: DateTime.utc(2026, 12, 5), settlementBaseline: const {});
    expect(RechargeResetStore.newer(older, newer), same(newer));
    expect(RechargeResetStore.newer(newer, older), same(newer));
    expect(RechargeResetStore.newer(null, older), same(older));
    expect(RechargeResetStore.newer(older, null), same(older));
    // Round-trips through the Firestore map form.
    final back = RechargeResetPoint.fromJson(newer.toJson());
    expect(back!.atUtc, newer.atUtc);
  });
}
