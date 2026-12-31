// ignore_for_file: subtype_of_sealed_class
import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/pos/pos_service.dart';
import 'package:tekfix_erp_pos/sync/shop_transaction.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';
import 'package:tekfix_erp_pos/ui/stable_stream_builder.dart';

class _Batch implements WriteBatch {
  final sets = <Object?>[];
  int commits = 0;
  Future<void> Function() onCommit = () async {};
  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) =>
      sets.add(data);
  @override
  Future<void> commit() {
    commits++;
    return onCommit();
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Fs implements FirebaseFirestore {
  final b = _Batch();
  final net = <String>[];
  Future<void> Function() onDisable = () async {};
  @override
  WriteBatch batch() => b;
  @override
  Future<void> disableNetwork() {
    net.add('off');
    return onDisable();
  }

  @override
  Future<void> enableNetwork() async => net.add('on');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Snap implements DocumentSnapshot<Map<String, dynamic>> {
  @override
  bool get exists => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Ref implements DocumentReference<Map<String, dynamic>> {
  int gets = 0;
  final Future<DocumentSnapshot<Map<String, dynamic>>> Function() answer;
  _Ref(this.answer);
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) {
    gets++;
    expect(options?.source, Source.server);
    return answer();
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  const wait = Duration(milliseconds: 50);
  Future<T> run<T>(_Fs fs, Future<T> Function(Transaction) body,
          {bool online = true, void Function()? stalled}) =>
      runBatchTransaction(fs, body,
          online: () => online,
          onStalled: stalled ?? () {},
          getWait: wait,
          commitWait: wait);

  test('reads, then writes everything in one batch', () async {
    final fs = _Fs(), ref = _Ref(() async => _Snap());
    final r = await run(fs, (tx) async {
      final s = await tx.get(ref);
      tx.set(ref, {'a': 1});
      return s.exists;
    });
    expect(r, true);
    expect(fs.b.sets, [
      {'a': 1}
    ]);
    expect(fs.b.commits, 1);
  });

  test('dead connection: fails as offline, waits once, writes nothing',
      () async {
    final fs = _Fs();
    final ref =
        _Ref(() => Completer<DocumentSnapshot<Map<String, dynamic>>>().future);
    var stalled = 0;
    Object? err;
    try {
      await run(fs, (tx) async {
        for (var i = 0; i < 5; i++) {
          try {
            await tx.get(ref);
          } catch (_) {} // some callers swallow this
        }
        tx.set(ref, {'a': 1});
      }, stalled: () => stalled++);
    } catch (e) {
      err = e;
    }
    expect(PosService.isOfflineTxnError(err!), true);
    expect(ref.gets, 1);
    expect(stalled, 1);
    expect(fs.b.commits, 0);
  });

  test('offline: no waiting at all', () async {
    final fs = _Fs(), ref = _Ref(() async => _Snap());
    await expectLater(run(fs, (tx) => tx.get(ref), online: false),
        throwsA(predicate((e) => PosService.isOfflineTxnError(e!))));
    expect(ref.gets, 0);
  });

  test('stock error aborts; slow commit is fine; refused commit throws',
      () async {
    final fs = _Fs(), ref = _Ref(() async => _Snap());
    await expectLater(
        run(fs, (tx) async => throw PosInsufficientStockException('x')),
        throwsA(isA<PosInsufficientStockException>()));
    expect(fs.b.commits, 0);
    fs.b.onCommit = () => Completer<void>().future;
    await run(fs, (tx) async => tx.set(ref, {'a': 1}));
    fs.b.onCommit = () async =>
        throw FirebaseException(plugin: 'x', code: 'permission-denied');
    await expectLater(run(fs, (tx) async => tx.set(ref, {'a': 1})),
        throwsA(isA<FirebaseException>()));
  });

  testWidgets('stream is opened once across redraws, again for a new id',
      (t) async {
    var opened = 0;
    Widget w(String id) => StableStreamBuilder<int>(
        id: id,
        create: () {
          opened++;
          return const Stream.empty();
        },
        builder: (_, __) => const SizedBox());
    await t.pumpWidget(w('a'));
    await t.pumpWidget(w('a'));
    await t.pumpWidget(w('a'));
    expect(opened, 1);
    await t.pumpWidget(w('b'));
    expect(opened, 2);
  });

  test('reconnect always switches the network on again', () async {
    for (final off in <Future<void> Function()>[
      () async {},
      () async => throw StateError('x'),
      () => Completer<void>().future, // never answers
    ]) {
      final fs = _Fs()..onDisable = off;
      await SyncEngine.cycleNetwork(fs, wait: wait);
      expect(fs.net, ['off', 'on']);
    }
  });

  testWidgets('stream that failed is opened again', (t) async {
    var opened = 0;
    await t.pumpWidget(StableStreamBuilder<int>(
        id: 'a',
        create: () =>
            opened++ == 0 ? Stream.error('denied') : Stream.value(7),
        builder: (_, s) =>
            Text('${s.data}', textDirection: TextDirection.ltr)));
    await t.pump();
    expect(find.text('null'), findsOneWidget);
    await t.pump(const Duration(seconds: 10));
    await t.pump();
    expect(find.text('7'), findsOneWidget);
    expect(opened, 2);
  });

  test('no direct runTransaction: it freezes the Windows app', () {
    final bad = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            !f.path.endsWith('shop_transaction.dart') &&
            f.readAsStringSync().contains('.runTransaction('))
          f.path
    ];
    expect(bad, isEmpty);
  });
}
