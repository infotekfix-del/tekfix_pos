import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  test('hiveSafe turns Firestore-only values into plain values', () {
    final ts = Timestamp.fromMillisecondsSinceEpoch(1000);
    final out = hiveSafe({
      'loc': const GeoPoint(11.1, 76.2),
      'nested': [
        {'at': ts, 'blob': Blob(Uint8List.fromList([1, 2]))}
      ],
      'name': 'job',
    }) as Map;
    expect(out['loc'], {'lat': 11.1, 'lng': 76.2});
    final n = (out['nested'] as List).first as Map;
    expect(n['at'], ts); // Timestamp has a Hive adapter: kept as is
    expect(n['blob'], [1, 2]);
    expect(out['name'], 'job');
  });
}
