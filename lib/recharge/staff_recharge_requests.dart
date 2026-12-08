// ============================================================================
// TEKFIX ERP - STAFF RECHARGE ENTRIES (owner confirms)
// Staff record a recharge they did (number, operator, amount, how the
// customer paid) from their phone. Nothing touches the recharge wallet until
// the owner confirms it on the PC; confirming runs the normal owner-only
// Quick Recharge save (QuickRechargeDialog.recordRecharge). Staff never see
// wallet balances.
// Cloud: shops/{shop}/recharge_requests/{id}  (shop members may create; the
// real recharge records stay owner-only in the rules).
// ============================================================================

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:uuid/uuid.dart';

import '../crm/customer_crm.dart';
import '../crm/phone_utils.dart';
import '../firebase_options.dart';
import '../main.dart' show Db;
import 'quick_recharge_dialog.dart';
import '../sync/sync_engine.dart' show cloudWrite;

const kRechargeOperators = ['Jio', 'Airtel', 'Vi', 'BSNL', 'Other / DTH'];
const kRechargeServiceTypes = ['Prepaid', 'Postpaid', 'DTH'];
const kRechargePayModes = ['Cash', 'UPI', 'Credit / Due'];
const kRechargeQuickAmounts = [199, 239, 299, 349, 399, 666, 719, 859];

enum RechargeRequestStatus { pending, confirmed, rejected }

class RechargeRequest {
  final String id;
  final String mobile;
  final String operator;
  final String serviceType;
  final double amount;
  final String paymentMode;
  final String customerName; // for Credit / Due
  final String notes;
  final String staffId;
  final String staffName;
  final DateTime createdAt;
  final RechargeRequestStatus status;
  final String? rechargeId;
  final String? reason;

  const RechargeRequest({
    required this.id,
    required this.mobile,
    required this.operator,
    required this.serviceType,
    required this.amount,
    required this.paymentMode,
    this.customerName = '',
    this.notes = '',
    required this.staffId,
    required this.staffName,
    required this.createdAt,
    this.status = RechargeRequestStatus.pending,
    this.rechargeId,
    this.reason,
  });

  bool get isCredit => paymentMode == 'Credit / Due';

  Map<String, dynamic> toMap() => {
        'id': id,
        'mobile': mobile,
        'operator': operator,
        'serviceType': serviceType,
        'amount': amount,
        'paymentMode': paymentMode,
        'customerName': customerName,
        'notes': notes,
        'staffId': staffId,
        'staffName': staffName,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        if (rechargeId != null) 'rechargeId': rechargeId,
        if (reason != null) 'reason': reason,
      };

  factory RechargeRequest.fromMap(Map m) => RechargeRequest(
        id: '${m['id'] ?? ''}',
        mobile: '${m['mobile'] ?? ''}',
        operator: '${m['operator'] ?? 'Jio'}',
        serviceType: '${m['serviceType'] ?? 'Prepaid'}',
        amount: (m['amount'] as num?)?.toDouble() ?? 0,
        paymentMode: '${m['paymentMode'] ?? 'Cash'}',
        customerName: '${m['customerName'] ?? ''}',
        notes: '${m['notes'] ?? ''}',
        staffId: '${m['staffId'] ?? ''}',
        staffName: '${m['staffName'] ?? ''}',
        createdAt: DateTime.tryParse('${m['createdAt'] ?? ''}') ?? DateTime.now(),
        status: RechargeRequestStatus.values.firstWhere(
            (e) => e.name == '${m['status']}',
            orElse: () => RechargeRequestStatus.pending),
        rechargeId: m['rechargeId'] as String?,
        reason: m['reason'] as String?,
      );

  RechargeRequest copyWith(
          {RechargeRequestStatus? status, String? rechargeId, String? reason}) =>
      RechargeRequest.fromMap({
        ...toMap(),
        if (status != null) 'status': status.name,
        if (rechargeId != null) 'rechargeId': rechargeId,
        if (reason != null) 'reason': reason,
      });
}

/// Problems with a staff recharge entry, or null when it can be saved.
String? rechargeRequestError({
  required String mobile,
  required String operator,
  required double amount,
  required String paymentMode,
  String customerName = '',
}) {
  final digits = phoneDigits(mobile);
  if (operator == 'Other / DTH') {
    if (digits.length < 6) return 'നമ്പർ / Customer ID നൽകുക';
  } else if (normalizePhone(mobile) == null) {
    return 'ശരിയായ 10 അക്ക മൊബൈൽ നമ്പർ നൽകുക';
  }
  if (!kRechargeOperators.contains(operator)) return 'ഓപ്പറേറ്റർ തിരഞ്ഞെടുക്കുക';
  if (amount <= 0 || amount > 20000) return 'ശരിയായ തുക നൽകുക';
  if (!kRechargePayModes.contains(paymentMode)) return 'പണം എങ്ങനെ കിട്ടി?';
  if (paymentMode == 'Credit / Due' && customerName.trim().isEmpty) {
    return 'കടത്തിന് കസ്റ്റമറുടെ പേര് നൽകുക';
  }
  return null;
}

/// Where entries are kept: the shop's cloud when signed in, otherwise this
/// device (tests / offline demo).
class RechargeRequestStore {
  RechargeRequestStore._();
  static final RechargeRequestStore instance = RechargeRequestStore._();

  static const _localKey = 'staff_recharge_requests_local';

  bool _cloud(String shopId) =>
      shopId.isNotEmpty &&
      !DefaultFirebaseOptions.isUatMode &&
      Firebase.apps.isNotEmpty;

  CollectionReference<Map<String, dynamic>> _col(String shopId) =>
      FirebaseFirestore.instance
          .collection('shops')
          .doc(shopId)
          .collection('recharge_requests');

  List<RechargeRequest> _local() => [
        for (final e in (Db.settings.get(_localKey) as List?) ?? const [])
          if (e is Map) RechargeRequest.fromMap(e)
      ];

  Future<void> _putLocal(RechargeRequest r) async {
    final list = _local().where((e) => e.id != r.id).toList()..add(r);
    await Db.settings.put(_localKey, [for (final e in list) e.toMap()]);
  }

  Future<void> _write(String shopId, RechargeRequest r) async {
    if (_cloud(shopId)) {
      await cloudWrite(_col(shopId).doc(r.id).set(r.toMap(), SetOptions(merge: true)));
    } else {
      await _putLocal(r);
    }
  }

  /// Newest first. [staffId] = only that staff member's entries.
  Stream<List<RechargeRequest>> watch(String shopId,
      {String? staffId, bool pendingOnly = false}) {
    List<RechargeRequest> filter(Iterable<RechargeRequest> all) {
      final out = all
          .where((r) => staffId == null || r.staffId == staffId)
          .where((r) => !pendingOnly || r.status == RechargeRequestStatus.pending)
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return out;
    }

    if (_cloud(shopId)) {
      Query<Map<String, dynamic>> q = _col(shopId);
      if (staffId != null) {
        q = q.where('staffId', isEqualTo: staffId);
      } else if (pendingOnly) {
        q = q.where('status', isEqualTo: 'pending');
      }
      return q.snapshots().map((s) =>
          filter(s.docs.map((d) => RechargeRequest.fromMap(d.data()))));
    }
    return Stream.multi((c) {
      c.add(filter(_local()));
      final sub = Db.settings
          .watch(key: _localKey)
          .listen((_) => c.add(filter(_local())));
      c.onCancel = sub.cancel;
    });
  }

  /// Staff: save a new entry and tell the owner.
  Future<RechargeRequest> submit({
    required String shopId,
    required String mobile,
    required String operator,
    required String serviceType,
    required double amount,
    required String paymentMode,
    String customerName = '',
    String notes = '',
    required String staffId,
    required String staffName,
  }) async {
    final err = rechargeRequestError(
        mobile: mobile,
        operator: operator,
        amount: amount,
        paymentMode: paymentMode,
        customerName: customerName);
    if (err != null) throw FormatException(err);
    final r = RechargeRequest(
      id: const Uuid().v4(),
      mobile: normalizePhone(mobile) ?? phoneDigits(mobile),
      operator: operator,
      serviceType: serviceType,
      amount: (amount * 100).round() / 100,
      paymentMode: paymentMode,
      customerName: customerName.trim(),
      notes: notes.trim(),
      staffId: staffId,
      staffName: staffName,
      createdAt: DateTime.now(),
    );
    await _write(shopId, r);
    if (_cloud(shopId)) {
      try {
        await cloudWrite(FirebaseFirestore.instance
            .collection('shops')
            .doc(shopId)
            .collection('notifications')
            .add({
          'shopId': shopId,
          'type': 'systemAlert',
          'title': 'സ്റ്റാഫ് റീചാർജ്: ₹${r.amount.toStringAsFixed(0)} ${r.operator}',
          'message':
              '$staffName ${r.mobile} ന് റീചാർജ് ചെയ്തു (${r.paymentMode}). PC-യിൽ സ്ഥിരീകരിക്കുക.',
          'priority': 'normal',
          'sender': staffName,
          'createdAt': FieldValue.serverTimestamp(),
          'metadata': {'action': 'recharge_requests', 'id': r.id},
        }));
      } catch (_) {}
    }
    await Db.logAction(
        action: 'Staff Recharge Entry',
        entity: 'Recharge',
        entityId: r.id,
        newValue: r.toMap());
    return r;
  }

  /// Owner: does the real recharge save, then marks the entry confirmed.
  /// [record] is injectable for tests.
  Future<RechargeRequest> confirm(
    String shopId,
    RechargeRequest r, {
    Future<Map<String, dynamic>> Function({
      required String mobile,
      required String operator,
      required String serviceType,
      required double retailAmount,
      required double costPrice,
      required String paymentMode,
      dynamic partyKey,
      String partyName,
      String notes,
      String? customIdempotencyKey,
    })? record,
  }) async {
    if (r.status != RechargeRequestStatus.pending) return r;
    dynamic partyKey;
    var partyName = '';
    if (r.isCredit) {
      final c = await CustomerCrm.maybeInstance
          ?.resolveForBill(phoneRaw: r.mobile, name: r.customerName);
      if (c == null) {
        throw StateError('കടത്തിന് കസ്റ്റമറെ കണ്ടെത്താനായില്ല (${r.mobile})');
      }
      partyKey = c.key;
      partyName = c.name;
    }
    final save = record ??
        ({
          required String mobile,
          required String operator,
          required String serviceType,
          required double retailAmount,
          required double costPrice,
          required String paymentMode,
          dynamic partyKey,
          String partyName = '',
          String notes = '',
          String? customIdempotencyKey,
        }) =>
            QuickRechargeDialog.recordRecharge(
              mobile: mobile,
              operator: operator,
              serviceType: serviceType,
              retailAmount: retailAmount,
              costPrice: costPrice,
              paymentMode: paymentMode,
              partyKey: partyKey,
              partyName: partyName,
              notes: notes,
              customIdempotencyKey: customIdempotencyKey,
            );
    final entry = await save(
      mobile: r.mobile,
      operator: r.operator,
      serviceType: r.serviceType,
      retailAmount: r.amount,
      costPrice: r.amount,
      paymentMode: r.paymentMode,
      partyKey: partyKey,
      partyName: partyName,
      notes: 'Staff: ${r.staffName}${r.notes.isEmpty ? '' : ' • ${r.notes}'}',
      // Same id as the entry: confirming twice can never debit twice.
      customIdempotencyKey: r.id,
    );
    final done = r.copyWith(
        status: RechargeRequestStatus.confirmed,
        rechargeId: '${entry['id'] ?? r.id}');
    await _write(shopId, done);
    return done;
  }

  /// Owner: not a real recharge (wrong entry). Nothing is debited.
  Future<RechargeRequest> reject(String shopId, RechargeRequest r,
      {String reason = ''}) async {
    final done =
        r.copyWith(status: RechargeRequestStatus.rejected, reason: reason);
    await _write(shopId, done);
    await Db.logAction(
        action: 'Staff Recharge Rejected',
        entity: 'Recharge',
        entityId: r.id,
        newValue: {'reason': reason, 'by': 'owner'});
    return done;
  }
}
