// Stock doubled on the shop PC (Dec 2026): a device without a sync baseline
// added its whole local stock to the cloud stock. These pin the rule.
import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  test('cloud update keeps this device\'s pending change', () {
    // synced at 10, sold 2 here (8), cloud now 12 after a purchase elsewhere
    expect(mergeCounter(12, 8, 10.0), 10);
  });

  test('no baseline: take the cloud value, never add local on top', () {
    expect(mergeCounter(10, 10, null), 10); // was 20 before the fix
    expect(mergeCounter(7.5, 3, null), 7.5);
  });

  test('new record on this device: cloud value', () {
    expect(mergeCounter(5, null, null), 5);
  });
}
