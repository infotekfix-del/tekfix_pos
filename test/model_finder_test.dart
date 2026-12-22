import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/compat/model_finder.dart';

void main() {
  final d = CompatData.parse(File('assets/compat/glass.txt').readAsStringSync(),
      File('assets/compat/pouch.txt').readAsStringSync());

  test('normModel merges brand aliases', () {
    expect(normModel('Xiaomi Redmi Note 9 Pro+'), 'redmi note 9 pro plus');
    expect(normModel('Vivo iQ00 Z3 5G'), 'iqoo z3 5g');
    expect(normModel('Samsung Galaxy A15'), 'samsung a15');
  });

  test('bundled lists load and have every big brand', () {
    expect(d.groups.where((g) => g.kind == 'P').length, greaterThan(150));
    expect(d.groups.where((g) => g.kind != 'P').length, greaterThan(200));
    for (final b in ['realme', 'redmi', 'vivo', 'oppo', 'samsung', 'iphone', 'oneplus', 'poco', 'iqoo', 'moto']) {
      expect(d.models.keys.any((k) => k.startsWith('$b ')), isTrue, reason: b);
    }
  });

  test('Realme 5: search, same glass and same pouch', () {
    final hits = d.search('realme 5');
    expect(hits.first.toLowerCase(), 'realme 5');
    expect(hits.any((m) => normModel(m) == 'realme 5i'), isTrue);
    final pouch = CompatData.others('Realme 5', d.groupsFor('Realme 5', {'P'}));
    expect(pouch.map(normModel), containsAll(['realme 5i', 'realme 5s']));
    final glass = d.groupsFor('Realme 5', {'N', 'V', 'U'});
    expect(glass, isNotEmpty);
  });
}
