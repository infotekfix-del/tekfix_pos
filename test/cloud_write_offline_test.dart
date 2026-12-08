import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  test('cloudWrite still reports a quick error (e.g. permission denied)', () {
    expect(cloudWrite(Future.error(StateError('denied'))), throwsStateError);
  });

  test('cloudWrite never hangs when the cloud does not answer', () async {
    final never = Completer<void>().future; // like a Firestore write offline
    final sw = Stopwatch()..start();
    await cloudWrite(never);
    expect(sw.elapsed, lessThan(const Duration(seconds: 6)));
    // A slow answer must not switch the app (or Firestore) to offline.
    expect(SyncEngine.instance.online, isTrue);
  });
}
