// ============================================================================
// TEKFIX ERP - ITEMS ON A SERVICE JOB (before billing)
// Parts / accessories can be added to a job while it is being repaired, before
// the customer comes. They are kept on the job (`parts`, same shape the bill
// writes) and pre-filled in the bill when the customer comes to collect.
// Stock is only reduced when the bill is made.
// ============================================================================

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import '../main.dart' show Db;

double _d(dynamic v) =>
    v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0.0);
int _i(dynamic v) => v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);

/// One item on a job.
class JobItem {
  final String? itemId; // inventory item id; null = bought outside / custom
  final String name;
  final String model;
  final String category;
  int quantity;
  double unitPrice; // rupees

  JobItem({
    this.itemId,
    required this.name,
    this.model = '',
    this.category = '',
    this.quantity = 1,
    required this.unitPrice,
  });

  bool get isInventory => itemId != null && itemId!.isNotEmpty;
  double get lineTotal => unitPrice * quantity;

  /// Same keys as the bill's spare map (`toJobSpareMap`).
  Map<String, dynamic> toMap() => {
        'itemId': isInventory ? itemId : null,
        'itemName': name,
        'model': model,
        'category': category,
        'quantity': quantity,
        'unitPricePaise': (unitPrice * 100).round(),
        'totalPricePaise': (lineTotal * 100).round(),
        'source': isInventory ? 'INVENTORY' : 'EXTERNAL',
      };

  factory JobItem.fromMap(Map m) {
    final paise = m['unitPricePaise'];
    final price = paise is num
        ? paise / 100.0
        : _d(m['unitPrice'] ?? m['price']);
    final id = m['itemId'];
    return JobItem(
      itemId: id == null || '$id'.isEmpty ? null : '$id',
      name: '${m['itemName'] ?? m['name'] ?? 'Item'}',
      model: '${m['model'] ?? ''}',
      category: '${m['category'] ?? ''}',
      quantity: _i(m['quantity'] ?? m['qty']) <= 0
          ? 1
          : _i(m['quantity'] ?? m['qty']),
      unitPrice: price,
    );
  }
}

/// Items saved on [job] (empty when none).
List<JobItem> jobItemsOf(Map job) => [
      for (final e in (job['parts'] as List?) ?? const [])
        if (e is Map) JobItem.fromMap(e)
    ];

double jobItemsTotal(List<JobItem> items) =>
    (items.fold<double>(0, (s, e) => s + e.lineTotal) * 100).round() / 100;

/// What the customer will pay at collection: service charge (estimate) +
/// items - advance already paid. Never below 0.
double jobAmountToCollect(Map job, List<JobItem> items) {
  final v = _d(job['estimatedCost']) + jobItemsTotal(items) - _d(job['advance']);
  return v < 0 ? 0 : (v * 100).round() / 100;
}

/// Finds the local Hive key of a job by key or jobId.
dynamic findJobKey(String jobId, {dynamic hint}) {
  if (hint != null && Db.services.containsKey(hint)) {
    final v = Db.services.get(hint);
    if (v is Map && ('${v['jobId']}' == jobId || jobId.isEmpty)) return hint;
  }
  for (final k in Db.services.keys) {
    final v = Db.services.get(k);
    if (v is Map && ('${v['jobId']}' == jobId || '${v['_id']}' == jobId)) {
      return k;
    }
  }
  return null;
}

/// Saves [items] on the job (local first, then the shop's cloud copy).
/// Refuses when the job is already billed.
Future<Map<String, dynamic>> saveJobItems({
  required String shopId,
  required String jobId,
  dynamic hiveKey,
  Map<String, dynamic>? fallbackJob,
  required List<JobItem> items,
  required String staffName,
}) async {
  final key = findJobKey(jobId, hint: hiveKey);
  final current = key != null
      ? Map<String, dynamic>.from(Db.services.get(key) as Map)
      : Map<String, dynamic>.from(fallbackJob ?? {'jobId': jobId});
  if (current['billCreated'] == true) {
    throw StateError('ഈ ജോബിന് ബിൽ ആയിക്കഴിഞ്ഞു (Already billed)');
  }
  final now = DateTime.now().toIso8601String();
  final list = [for (final e in items) e.toMap()];
  final updated = <String, dynamic>{
    ...current,
    'jobId': jobId,
    'parts': list,
    'partsTotal': jobItemsTotal(items),
    'partsUpdatedAt': now,
    'partsUpdatedBy': staffName,
    'updatedAt': now,
  };
  if (key != null) {
    await Db.services.put(key, updated);
  } else {
    await Db.services.add(updated);
  }
  if (shopId.isNotEmpty &&
      !DefaultFirebaseOptions.isUatMode &&
      Firebase.apps.isNotEmpty) {
    try {
      await FirebaseFirestore.instance
          .collection('shops')
          .doc(shopId)
          .collection('services')
          // The synced record's id when known, so the same job is never
          // stored twice in the cloud.
          .doc('${updated['_id'] ?? jobId}')
          // Whole job (like the status update), so a missing cloud copy is
          // never created half-empty.
          .set(updated, SetOptions(merge: true));
    } catch (e) {
      debugPrint('saveJobItems cloud write skipped: $e');
    }
  }
  await Db.logAction(
      action: 'Service Items Updated',
      entity: 'Service Job',
      entityId: jobId,
      newValue: {
        'items': [for (final e in items) '${e.name} x${e.quantity}'],
        'total': jobItemsTotal(items),
        'by': staffName,
      });
  return updated;
}
