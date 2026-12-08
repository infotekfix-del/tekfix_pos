import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_controller.dart';
import '../main.dart' show Db;
import 'recharge_backend_bridge.dart';
import 'refill_sms_parser.dart';

/// One SMS in the server inbox, with what the parser read from it.
class RefillInboxItem {
  final int id;
  final String status; // pending | confirmed | dismissed
  final String sender;
  final String body;
  final DateTime receivedAt;
  final DetectedRefill? refill; // null = not a refill SMS
  const RefillInboxItem(this.id, this.status, this.sender, this.body, this.receivedAt, this.refill);

  static RefillInboxItem fromRow(Map<String, dynamic> r) {
    final at = DateTime.tryParse('${r['received_at']}')?.toLocal() ?? DateTime.now();
    final sender = '${r['sender'] ?? ''}';
    final body = '${r['body'] ?? ''}';
    return RefillInboxItem((r['id'] as num).toInt(), '${r['status']}', sender, body, at,
        RefillSmsParser.parse(sender, body, at));
  }
}

/// Pending rows that repeat an earlier row's refill (same operator and
/// reference, any status). Only the first copy may ever be confirmed.
Set<int> duplicateIds(List<RefillInboxItem> items) {
  final seen = <String>{};
  final out = <int>{};
  for (final i in [...items]..sort((a, b) => a.id.compareTo(b.id))) {
    final key = i.refill?.dedupeKey;
    if (key == null) continue;
    if (!seen.add(key) && i.status == 'pending') out.add(i.id);
  }
  return out;
}

/// Distributor refill SMS → pending list on every owner device.
///  * Android: uploads the SMS the phone's receiver queued (Jio / Vi SIMs).
///  * iPhone (Airtel SIM): a Shortcut posts to the server directly.
///  * Every 30 s (and when the app comes back to the front) the list is
///    refreshed; a new refill shows an alert on that device.
/// Nothing here moves money: Confirm ✓ goes through "Add Balance".
class RefillInboxService extends ChangeNotifier with WidgetsBindingObserver {
  RefillInboxService._();
  static final RefillInboxService instance = RefillInboxService._();

  /// Lets the alert show on whatever screen is open.
  static final messengerKey = GlobalKey<ScaffoldMessengerState>();
  static const _sms = MethodChannel('com.example.tekfix_pos/sms');

  List<RefillInboxItem> items = const [];
  final Set<int> _alerted = {};
  final Set<int> _dupes = {}; // same refill seen twice (receiver + inbox scan)
  bool _firstLoad = true;
  bool _busy = false;
  Timer? _timer;

  List<RefillInboxItem> get pending => items
      .where((i) => i.status == 'pending' && i.refill != null && !_posted.contains(i.id) && !_dupes.contains(i.id))
      .toList();

  /// Refills already posted on this device. Kept so a refill whose "confirmed"
  /// mark failed to reach the server (offline) is never offered again here.
  Set<int> get _posted =>
      ((Db.settings.get('refill_posted_ids') as List?) ?? const []).map((e) => (e as num).toInt()).toSet();

  /// Call right after "Add Balance" saved the refill, before telling the server.
  Future<void> markPosted(RefillInboxItem i) async {
    await Db.settings.put('refill_posted_ids', [..._posted, i.id].toList());
    notifyListeners();
    try {
      await resolve(i, 'confirmed', note: 'Posted via Add Balance');
    } catch (_) {} // retried on the next sync
  }

  void start() {
    if (_timer != null) return;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => sync());
    Future.delayed(const Duration(seconds: 5), sync);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) sync();
  }

  bool get _ready {
    final a = AuthController.instance;
    return a.isOwner && a.shopId.isNotEmpty && RechargeBackendBridge.supabaseClient != null;
  }

  /// Staff-login phone: the owner's private link (same as the iPhone one).
  String get staffLink => '${Db.settings.get('refill_staff_link') ?? ''}';
  Future<void> setStaffLink(String v) => Db.settings.put('refill_staff_link', v.trim());

  Future<void> sync() async {
    if (_busy || (!_ready && staffLink.isEmpty)) return;
    _busy = true;
    try {
      await _uploadQueued();
      if (_ready) await refresh();
    } catch (e) {
      debugPrint('[RefillInbox] sync failed: $e');
    } finally {
      _busy = false;
    }
  }

  /// Android: send the refill SMS this phone received (kept until uploaded).
  Future<void> _uploadQueued() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final q = (await _sms.invokeListMethod<Map>('peekRefillSms')) ?? const [];
    var sent = 0;
    for (final m in q) {
      await _submit(m);
      sent++;
    }
    if (sent > 0) await _sms.invokeMethod('removeRefillSms', {'count': sent});
    await _scanInbox();
  }

  /// Backup for phones that stop the SMS receiver in the background: on every
  /// sync, refill SMS already in the phone's inbox are sent too (the server
  /// ignores ones it already has).
  Future<void> _scanInbox() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // First run looks back one day, so a refill missed today still arrives.
    final since = (Db.settings.get('refill_inbox_scan_ms') as num?)?.toInt() ?? now - 86400000;
    final list = (await _sms.invokeListMethod<Map>('readRefillInbox', {'sinceMs': since})) ?? const [];
    var last = since;
    for (final m in list) {
      await _submit(m);
      final at = (m['receivedAt'] as num?)?.toInt() ?? since;
      if (at > last) last = at;
    }
    if (last > since) await Db.settings.put('refill_inbox_scan_ms', last);
  }

  Future<void> _submit(Map m) async {
    if (!_ready) {
      final res = await http.post(Uri.parse(staffLink),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'sender': '${m['sender']}',
            'body': '${m['body']}',
            'source': 'android',
            'receivedAt': (m['receivedAt'] as num?)?.toInt(),
          }));
      if (res.statusCode != 200) throw Exception('refill link ${res.statusCode}');
      return;
    }
    await RechargeBackendBridge.supabaseClient!.refillSubmit(
      shopId: AuthController.instance.shopId,
      sender: '${m['sender']}',
      body: '${m['body']}',
      receivedAtMs: (m['receivedAt'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> refresh() async {
    if (!_ready) return;
    final shop = AuthController.instance.shopId;
    final rows = await RechargeBackendBridge.supabaseClient!.refillList(shop);
    items = rows.map(RefillInboxItem.fromRow).toList();
    for (final i in items.where((i) => i.status == 'pending' && _posted.contains(i.id))) {
      try {
        await RechargeBackendBridge.supabaseClient!
            .refillResolve(shopId: shop, id: i.id, status: 'confirmed', note: 'Posted via Add Balance');
      } catch (_) {}
    }
    // Other SMS from the same senders (offers, customer recharges) are filed
    // away so only real refills wait for the owner.
    for (final i in items.where((i) => i.status == 'pending' && i.refill == null)) {
      try {
        await RechargeBackendBridge.supabaseClient!
            .refillResolve(shopId: shop, id: i.id, status: 'dismissed', note: 'Not a refill SMS (auto)');
      } catch (_) {}
    }
    // The same refill can arrive twice (receiver + inbox scan, slightly
    // different text). Only the first copy may ever be confirmed.
    final dup = duplicateIds(items);
    for (final i in items.where((i) => dup.contains(i.id))) {
      _dupes.add(i.id);
      try {
        await RechargeBackendBridge.supabaseClient!
            .refillResolve(shopId: shop, id: i.id, status: 'dismissed', note: 'Duplicate SMS (auto)');
      } catch (_) {}
    }
    final fresh = pending.where((i) => !_alerted.contains(i.id)).toList();
    _alerted.addAll(pending.map((i) => i.id));
    if (!_firstLoad) {
      for (final i in fresh) {
        _alert(i.refill!);
      }
    } else if (fresh.isNotEmpty) {
      _alert(null, count: fresh.length);
    }
    _firstLoad = false;
    notifyListeners();
  }

  void _alert(DetectedRefill? r, {int count = 1}) {
    final text = r == null
        ? '$count wallet refill(s) waiting for Confirm ✓ (Quick Recharge)'
        : 'New Refill Detected: ₹${(r.amountPaise / 100).toStringAsFixed(2)} from ${r.operator.displayName} – Confirm ✓ in Quick Recharge';
    messengerKey.currentState?.showSnackBar(SnackBar(
      content: Text(text),
      duration: const Duration(seconds: 8),
      backgroundColor: const Color(0xFF0F766E),
    ));
  }

  Future<void> resolve(RefillInboxItem i, String status, {String note = ''}) async {
    await RechargeBackendBridge.supabaseClient!
        .refillResolve(shopId: AuthController.instance.shopId, id: i.id, status: status, note: note);
    await refresh();
  }

  /// Android: ask once for "Receive SMS" (+ notifications).
  Future<bool> ensureSmsPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    if (await _sms.invokeMethod<bool>('hasRefillSmsPermission') == true) return true;
    await _sms.invokeMethod('requestRefillSmsPermission');
    return false;
  }

  Future<String> newIphoneToken() =>
      RechargeBackendBridge.supabaseClient!.refillToken(AuthController.instance.shopId);
}
