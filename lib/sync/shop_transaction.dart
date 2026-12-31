import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'sync_engine.dart';

const _kGetWait = Duration(seconds: 6);
const _kCommitWait = Duration(seconds: 4);

/// Use instead of [FirebaseFirestore.runTransaction].
///
/// On Windows the plugin's Transaction.get blocks the UI thread until the
/// server answers, and for ever when the connection is dead (the app shows
/// "Not responding"). There the same reads run as normal server reads and the
/// writes as one batch.
/// shortcut: on Windows a change made by another device between the read and
/// the write is not detected; go back when the plugin's get is asynchronous.
Future<T> runShopTransaction<T>(
    FirebaseFirestore fs, Future<T> Function(Transaction tx) body) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
    return fs.runTransaction(body);
  }
  return runBatchTransaction(fs, body,
      online: () => SyncEngine.instance.online,
      onStalled: SyncEngine.instance.reconnectCloud);
}

@visibleForTesting
Future<T> runBatchTransaction<T>(
  FirebaseFirestore fs,
  Future<T> Function(Transaction tx) body, {
  required bool Function() online,
  required void Function() onStalled,
  Duration getWait = _kGetWait,
  Duration commitWait = _kCommitWait,
}) async {
  final tx = _BatchTransaction(fs.batch(), online, onStalled, getWait);
  final out = await body(tx);
  // Some callers swallow a failed read; a real transaction still fails then.
  final failed = tx.readError;
  if (failed != null) throw failed;
  // Firestore keeps the batch on this PC and sends it when the net is back,
  // so a slow answer is not an error. A quick refusal still throws.
  await tx.batch.commit().timeout(commitWait, onTimeout: () {});
  return out;
}

class _BatchTransaction implements Transaction {
  final WriteBatch batch;
  final bool Function() _online;
  final void Function() _onStalled;
  final Duration _wait;
  Object? readError;

  _BatchTransaction(this.batch, this._online, this._onStalled, this._wait);

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
      DocumentReference<T> documentReference) async {
    final failed = readError;
    if (failed != null) throw failed; // do not wait again for every item
    try {
      if (!_online()) {
        throw FirebaseException(
            plugin: 'cloud_firestore', code: 'unavailable', message: 'Offline');
      }
      return await documentReference
          .get(const GetOptions(source: Source.server))
          .timeout(_wait);
    } catch (e) {
      readError = e;
      if (e is TimeoutException) _onStalled();
      rethrow;
    }
  }

  @override
  Transaction set<T>(DocumentReference<T> documentReference, T data,
      [SetOptions? options]) {
    batch.set(documentReference, data, options);
    return this;
  }

  @override
  Transaction update(
      DocumentReference documentReference, Map<Object, Object?> data) {
    batch.update(documentReference, data);
    return this;
  }

  @override
  Transaction delete(DocumentReference documentReference) {
    batch.delete(documentReference);
    return this;
  }
}
