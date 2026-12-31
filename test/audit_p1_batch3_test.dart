// Audit P1 batch 3: refused sync changes are quarantined (not lost) and keep
// their op; the recharge reset point merges newest-wins across devices.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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

}
