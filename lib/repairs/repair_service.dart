import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../firebase_options.dart';
import '../main.dart' show Db;
import '../utils/tek_helpers.dart';
import 'repair_models.dart';
import '../sync/sync_engine.dart' show cloudWrite;

class RepairService {
  RepairService._();
  static final RepairService instance = RepairService._();

  /// Live list of all repairs, read from this device's copy (Db.services).
  /// The sync engine already keeps that copy in step with the cloud. Reading
  /// Firestore here as well and writing it back made the two fight over the
  /// same jobs (endless re-writes / re-uploads: the Service screen froze).
  Stream<List<RepairJob>> streamRepairs(String shopId) {
    late final StreamController<List<RepairJob>> c;
    StreamSubscription? sub;
    Timer? t;
    c = StreamController<List<RepairJob>>(
      onListen: () {
        c.add(_getLocalRepairs());
        sub = Db.services.watch().listen((_) {
          // One refresh per burst of writes (a sync download writes many).
          t?.cancel();
          t = Timer(const Duration(milliseconds: 300), () {
            if (!c.isClosed) c.add(_getLocalRepairs());
          });
        });
      },
      onCancel: () {
        t?.cancel();
        return sub?.cancel();
      },
    );
    return c.stream;
  }

  /// Synchronously get cached repairs from Hive
  List<RepairJob> _getLocalRepairs() {
    try {
      final list = <RepairJob>[];
      for (final key in Db.services.keys) {
        final val = Db.services.get(key);
        if (val != null) {
          final m = tekM(val);
          list.add(RepairJob.fromMap(key, m));
        }
      }
      list.sort((a, b) {
        final dtA = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final dtB = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return dtB.compareTo(dtA);
      });
      return list;
    } catch (e) {
      debugPrint('Error getting local repairs: $e');
      return [];
    }
  }

  /// Direct status update helper that records history and preserves all financial/billing information
  Future<void> updateRepairStatus({
    required String shopId,
    required String jobId,
    dynamic hiveKey,
    required String newStatus,
    String notes = '',
    required String staffName,
    required String staffId,
  }) =>
      updateRepairStatusAndNotes(
        shopId: shopId,
        jobId: jobId,
        hiveKey: hiveKey,
        newStatus: newStatus,
        notes: notes,
        staffName: staffName,
        staffId: staffId,
      );

  /// Staff action to update repair status and internal technician notes
  /// Strictly syncs with both Firestore server and local Hive database
  Future<void> updateRepairStatusAndNotes({
    required String shopId,
    required String jobId,
    dynamic hiveKey,
    required String newStatus,
    required String notes,
    required String staffName,
    required String staffId,
  }) async {
    final now = DateTime.now();
    final nowIso = now.toIso8601String();

    // 1. Fetch current job state from Hive or Firestore
    Map<String, dynamic> currentData = {};
    dynamic keyToUpdate = hiveKey;

    if (keyToUpdate != null) {
      final v = Db.services.get(keyToUpdate);
      if (v != null) currentData = tekM(v);
    } else {
      for (final k in Db.services.keys) {
        final v = Db.services.get(k);
        if (v != null) {
          final m = tekM(v);
          if ('${m['jobId']}' == jobId || '${m['_id']}' == jobId) {
            currentData = m;
            keyToUpdate = k;
            break;
          }
        }
      }
    }

    final oldStatus = '${currentData['status'] ?? 'Received'}';
    final history = ((currentData['statusHistory'] as List?) ?? []).toList();

    // Append new status history entry if status changed or notes added
    history.add({
      'date': nowIso,
      'status': newStatus,
      'user': staffName.isNotEmpty ? staffName : 'Staff ($staffId)',
      'notes': notes.trim(),
    });

    final updatedPayload = <String, dynamic>{
      ...currentData,
      'jobId': jobId,
      'status': newStatus,
      'notes': notes.trim(),
      'updatedAt': nowIso,
      'statusHistory': history,
    };

    // 2. Persist locally to Hive first (instant UI update)
    if (keyToUpdate != null) {
      await Db.services.put(keyToUpdate, updatedPayload);
    } else {
      await Db.services.add(updatedPayload);
    }

    // 3. Persist directly to Firestore collection `shops/{shopId}/services`
    if (shopId.isNotEmpty && !DefaultFirebaseOptions.isUatMode && Firebase.apps.isNotEmpty) {
      try {
        final docRef = FirebaseFirestore.instance
            .collection('shops')
            .doc(shopId)
            .collection('services')
            // Synced record's id when known (one cloud record per job).
            .doc('${updatedPayload['_id'] ?? jobId}');

        await cloudWrite(docRef.set(updatedPayload, SetOptions(merge: true)));

        // 4. Also broadcast a notification in `shops/{shopId}/notifications` for Owner and team
        final notifRef = FirebaseFirestore.instance
            .collection('shops')
            .doc(shopId)
            .collection('notifications')
            .doc();

        final notifPayload = {
          'id': notifRef.id,
          'shopId': shopId,
          'type': 'repair_update',
          'title': 'Repair #$jobId: $newStatus',
          'message':
              '$staffName updated #$jobId (${currentData['brandModel'] ?? 'Device'}) status to "$newStatus". Notes: ${notes.isEmpty ? 'None' : notes}',
          'priority': (newStatus == 'Ready' || newStatus == 'Waiting for Parts')
              ? 'urgent'
              : 'normal',
          'sender': staffName.isNotEmpty ? staffName : 'Staff',
          'staffId': staffId,
          'jobId': jobId,
          'status': newStatus,
          'createdAt': FieldValue.serverTimestamp(),
          'readBy': [staffId],
        };

        await cloudWrite(notifRef.set(notifPayload));

        // 5. Append to activity_logs for audit trail
        final logRef = FirebaseFirestore.instance
            .collection('shops')
            .doc(shopId)
            .collection('activity_logs')
            .doc();

        await cloudWrite(logRef.set({
          'action': 'Service Status & Notes Updated',
          'entity': 'Service Job',
          'entityId': jobId,
          'staffId': staffId,
          'staffName': staffName,
          'oldStatus': oldStatus,
          'newStatus': newStatus,
          'notes': notes.trim(),
          'timestamp': FieldValue.serverTimestamp(),
        }));
      } catch (e) {
        debugPrint(
            'Firestore repair sync error: $e. SyncEngine will push on reconnect.');
      }
    }
  }
}
