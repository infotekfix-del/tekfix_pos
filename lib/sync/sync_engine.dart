import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';
import '../core/device.dart';
import '../core/hive_safe_open.dart';
import '../firebase_options.dart';
import '../main.dart'
    show
        Db,
        boxItems,
        boxParties,
        boxSales,
        boxPurchases,
        boxExpenses,
        boxStaff,
        boxServices,
        boxStockMoves,
        boxAudit,
        boxBank,
        boxReturns,
        boxPurchaseBills,
        boxVendorPayments;
import '../crm/crm_messaging.dart'
    show kBoxCrmTemplates, kBoxCrmCampaigns, kBoxMessageLog, kBoxCrmSettings;
import 'shop_transaction.dart';

enum SyncState { synced, syncing, offline, error }

/// Firestore keeps a write locally the moment it is made and sends it when
/// the net is back, but its Future only completes once the server answers:
/// never, while offline. Wait a moment at most so screens do not hang.
Future<void> cloudWrite(Future<Object?> write) {
  if (!SyncEngine.instance.online) {
    write.ignore();
    return Future.value();
  }
  // Slow net: carry on; Firestore still sends the write.
  return write.timeout(const Duration(seconds: 4), onTimeout: () => null).then((_) {});
}

class _Col {
  final String box, name;
  final String? counter; // merged with increments, never overwritten
  final bool ownerOnlyRead; // staff devices push but never pull these
  final bool staffOwnRowsOnly; // staff pull only rows with staffId == uid
  final int
      windowDays; // first pull on a new device fetches only this many days (0 = all)
  final bool
      soft; // optional feature collection: a listen error never fails sync
  final bool
      ownerOnlyPush; // staff devices never push these collections to cloud
  const _Col(this.box, this.name,
      {this.counter,
      this.ownerOnlyRead = false,
      this.staffOwnRowsOnly = false,
      this.windowDays = 0,
      this.soft = false,
      this.ownerOnlyPush = false});
}

const _allCols = <_Col>[
  _Col(boxItems, 'items', counter: 'stock'),
  _Col(boxParties, 'parties', counter: 'balance'),
  _Col(boxSales, 'sales', staffOwnRowsOnly: true, windowDays: 90),
  _Col(boxPurchases, 'purchases', ownerOnlyRead: true),
  _Col(boxExpenses, 'expenses', ownerOnlyRead: true),
  _Col(boxStaff, 'staff', ownerOnlyRead: true, ownerOnlyPush: true),
  _Col(boxServices, 'services'),
  _Col(boxStockMoves, 'stock_moves', ownerOnlyRead: true, windowDays: 30),
  _Col(boxAudit, 'activity_logs', ownerOnlyRead: true, windowDays: 30),
  _Col(boxReturns, 'returns'),
  _Col(boxPurchaseBills, 'purchase_bills', ownerOnlyRead: true),
  _Col(boxVendorPayments, 'vendor_payments', ownerOnlyRead: true),
  _Col('tek_vendor_returns', 'vendor_returns', ownerOnlyRead: true),
  // Customer CRM (Phase 5). Boxes are opened by startCustomerCrm().
  _Col(kBoxCrmTemplates, 'message_templates', soft: true, ownerOnlyPush: true),
  _Col(kBoxCrmSettings, 'crm_settings', soft: true, ownerOnlyPush: true),
  _Col(kBoxCrmCampaigns, 'campaigns',
      ownerOnlyRead: true, soft: true, ownerOnlyPush: true),
  _Col(kBoxMessageLog, 'message_log',
      ownerOnlyRead: true, windowDays: 90, soft: true),
];

/// Staff phone, record saved while sync was not running: true when it is only
/// a local copy of shop data (re-downloaded instead of uploaded). Items are
/// never created on staff phones; service jobs made on the phone carry
/// `createdBy`, cached ones do not.
bool staffLegacyIsCloudCopy(String box, Map rec) =>
    box == boxItems || (box == boxServices && rec['createdBy'] == null);

/// Collections whose Hive box is open (a missing optional box never breaks
/// sync).
List<_Col> get _cols => [
      for (final c in _allCols)
        if (Hive.isBoxOpen(c.box)) c
    ];

const _uuid = Uuid();
const _metaKeys = {'_u', '_by', '_st'};

/// Counter (stock, balance) after a cloud update: the cloud value plus this
/// device's change since the last sync (`local - baseline`). Without a
/// baseline the local value is not a pending change: adding it to the cloud
/// value doubled every item's stock (Dec 2026).
@visibleForTesting
num mergeCounter(num remote, num? local, dynamic baseline) {
  if (local == null || baseline is! num) return remote;
  return ((remote + (local - baseline)) * 100).round() / 100;
}

/// Firestore values Hive cannot store (GeoPoint, DocumentReference, Blob)
/// turned into plain values; Timestamp has its own Hive adapter.
@visibleForTesting
dynamic hiveSafe(dynamic v) {
  if (v is Map) return {for (final e in v.entries) '${e.key}': hiveSafe(e.value)};
  if (v is List) return [for (final e in v) hiveSafe(e)];
  if (v is GeoPoint) return {'lat': v.latitude, 'lng': v.longitude};
  if (v is DocumentReference) return v.path;
  if (v is Blob) return v.bytes;
  return v;
}

dynamic _canon(dynamic v) {
  if (v is Map) {
    final ks = v.keys.map((e) => '$e').toList()..sort();
    return {for (final k in ks) k: _canon(v[k])};
  }
  if (v is List) return [for (final e in v) _canon(e)];
  return v;
}

Map<String, dynamic> _asMap(dynamic v) => v is Map
    ? {for (final e in v.entries) '${e.key}': e.value}
    : <String, dynamic>{};

double _num(dynamic v) =>
    v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0.0);

/// Two 32-bit FNV-1a hashes -> 16 hex chars. Ignores sync metadata.
String _hash(Map<String, dynamic> rec) {
  final c = _canon({
    for (final e in rec.entries)
      if (!_metaKeys.contains(e.key)) e.key: e.value
  });
  String s;
  try {
    s = jsonEncode(c);
  } catch (_) {
    s = c.toString();
  }
  var a = 0x811c9dc5, b = 0x01000193 ^ 0x5bd1e995;
  for (final u in s.codeUnits) {
    a = ((a ^ u) * 0x01000193) & 0xffffffff;
    b = ((b ^ u) * 0x0100019b) & 0xffffffff;
  }
  return a.toRadixString(16).padLeft(8, '0') +
      b.toRadixString(16).padLeft(8, '0');
}

/// Batch hash calculation that runs in Flutter worker Isolate (compute) to prevent main-thread lag.
Map<String, String> _computeHashBatch(List<Map<String, dynamic>> records) {
  final out = <String, String>{};
  for (final rec in records) {
    final uid = rec['_id'] as String?;
    if (uid != null) {
      out[uid] = _hash(rec);
    }
  }
  return out;
}

/// Offline-first sync:  Hive (source of truth on device)  <->  Firestore.
///
///  * every local write is detected through Box.watch(), stamped with a uuid
///    (`_id`) and put in a persistent outbox -> pushed in batches when online
///  * remote changes arrive through incremental snapshot listeners
///  * stock / party balance / cash balances are merged as DELTAS
///    (FieldValue.increment) so two devices selling the same item offline
///    never overwrite each other
class SyncEngine extends ChangeNotifier {
  SyncEngine._();
  static final SyncEngine instance = SyncEngine._();

  late Box _meta, _outbox;
  bool _boxesOpen = false;
  FirebaseFirestore get _fs => FirebaseFirestore.instance;

  String? _shop;
  String _uid = '';
  bool _owner = false, _online = true, _flushing = false, _running = false;

  /// False while the device has no network. Screens use it to skip waiting
  /// for the cloud. (Firestore's own network is never switched off: Android
  /// can report "no network" wrongly at start, which left the app dead.)
  bool get online => _online;

  /// Running and listening to the cloud: local edits now reach the cloud
  /// (edits made before this can be undone by the cloud copy).
  bool get live =>
      _running && _listening && _boxesOpen && _meta.get('seed_done') == true;
  SyncState _state = SyncState.offline;
  DateTime? lastSyncAt;
  String? lastError;
  bool needsSeedDecision = false;

  final _subs = <StreamSubscription>[];
  StreamSubscription? _connSub;
  Timer? _kick, _retry;
  final _keyToUid = <String, String>{}; // 'box|key' -> uid
  final _uidToKey = <String, dynamic>{}; // 'box|uid' -> key
  final _hashes = <String, String>{}; // 'box|uid' -> content hash
  final _remoteDel = <String>{};
  final _remoteApplying =
      <String>{}; // 'box|uid' -> actively being applied from remote

  SyncState get state => _state;
  int get pending => _boxesOpen ? _outbox.length : 0;

  /// One line for a screenshot when sync is stuck on a phone (no adb there).
  String get debugLine =>
      'fb:${Firebase.apps.length} shop:${_shop ?? '-'} run:$_running seed:${_boxesOpen ? _meta.get('seed_done') : '-'} '
      'listen:$_listening online:$_online pending:$pending '
      'rejected:${rejected.length} err:${lastError ?? '-'}';

  /// Asks the server how many service jobs the shop has and which are newest,
  /// next to this device's count: shows whether jobs ever reach the cloud.
  Future<String> checkServicesInCloud() async {
    if (_shop == null) return 'Not signed in to a shop';
    final local = Hive.isBoxOpen(boxServices) ? Hive.box(boxServices).length : 0;
    try {
      final col = _fs.collection('shops/$_shop/services');
      final n = (await col.count().get(source: AggregateSource.server)).count;
      final last = await col
          .orderBy('_st', descending: true)
          .limit(5)
          .get(const GetOptions(source: Source.server));
      final ids = [for (final d in last.docs) '${d.data()['jobId'] ?? d.id}'];
      return 'Cloud jobs: $n · This device: $local\nNewest in cloud: ${ids.join(', ')}';
    } catch (e) {
      return 'Cloud check failed: $e · This device: $local';
    }
  }

  /// Records the cloud refused (permission-denied): "box|id -> time error".
  Map<String, String> get rejected => !_boxesOpen
      ? const {}
      : {
          for (final k in _meta.keys)
            if ('$k'.startsWith('rej:')) '$k'.substring(4): '${_meta.get(k)}'
        };

  /// Sets the optimistic baseline for a counter field (e.g. stock) when it was
  /// already updated in a direct Firestore transaction, preventing double decrement.
  Future<void> setCounterBaseline(String key, dynamic value) async {
    if (_boxesOpen && Hive.isBoxOpen('tek_sync_meta')) {
      await _meta.put(key, value);
    }
  }

  /// Call in main() right after Hive.initFlutter(). Separate boxes, so the
  /// existing backup/restore (allBoxes) is untouched.
  Future<void> openBoxes() async {
    if (_boxesOpen) return;
    try {
      _meta = Hive.isBoxOpen('tek_sync_meta')
          ? Hive.box('tek_sync_meta')
          : await Hive.openBox('tek_sync_meta');
      _outbox = Hive.isBoxOpen('tek_sync_outbox')
          ? Hive.box('tek_sync_outbox')
          : await Hive.openBox('tek_sync_outbox');
      _boxesOpen = true;
    } catch (e) {
      debugPrint(
          '[TekFix SyncEngine] openBoxes error ($e). Auto-recovering sync boxes...');
      // The outbox can hold changes not yet sent to the server: never drop
      // it blindly. Locked -> another TekFix is running, leave it alone;
      // unreadable -> back it up first (see core/hive_safe_open.dart).
      try {
        _meta = await openBoxSafely('tek_sync_meta');
        _outbox = await openBoxSafely('tek_sync_outbox');
        _boxesOpen = true;
      } catch (e2) {
        debugPrint(
            '[TekFix SyncEngine] Fatal: could not recover sync boxes: $e2');
      }
    }
  }

  // ---------------------------------------------------------------- lifecycle
  Future<void> start(
      {required String shopId,
      required String uid,
      required bool isOwner}) async {
    if (DefaultFirebaseOptions.isUatMode) {
      debugPrint('[SyncEngine] Staging UAT mode: Cloud Firestore sync disabled for production isolation.');
      _state = SyncState.synced;
      notifyListeners();
      return;
    }
    if (_running && _shop == shopId && _uid == uid && _owner == isOwner) return;
    await stop();
    _shop = shopId;
    _uid = uid;
    _owner = isOwner;
    _running = true;
    final c = await Connectivity().checkConnectivity();
    _online = !c.contains(ConnectivityResult.none);
    _connSub = Connectivity().onConnectivityChanged.listen((r) {
      final on = !r.contains(ConnectivityResult.none);
      if (on != _online) {
        _online = on;
        if (on) {
          _begin();
          _schedule();
        }
        _refreshState();
      }
    });
    await _buildIndex();
    _watchLocal();
    _refreshState();
    await _begin();
  }

  Future<void> stop() async {
    _running = false;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _connSub?.cancel();
    _connSub = null;
    _kick?.cancel();
    _retry?.cancel();
    _keyToUid.clear();
    _uidToKey.clear();
    _hashes.clear();
    _remoteApplying.clear();
    _listening = false;
    _state = SyncState.offline;
    notifyListeners();
  }

  bool _listening = false;

  /// Seed check, then pull listeners, then first push.
  Future<void> _begin() async {
    if (!_running || _shop == null) return;
    try {
      // Not gated on connectivity_plus: some Android phones report "no
      // network" while online, and sync then never started. Real offline
      // shows up as a transient error (-> _fail retries every 20 s).
      // Only an owner device can be the first one, which uploads its balance.
      if (!_owner) await _ensureBankBaseline();
      if (_meta.get('seed_done') != true) await _ensureSeed();
      if (_owner && _meta.get('seed_done') == true) await _ensureBankBaseline();
      if (_meta.get('seed_done') == true && !_listening) {
        _listening = true;
        _listenRemote();
      }
    } catch (e) {
      _fail(e);
    }
    _schedule();
  }

  /// A reinstalled phone has no baseline for the cash and bank balance, so its
  /// first sale REPLACED the shop's balance with that phone's own small total
  /// (28-12-2026: cash became 480). Start from what is already on the
  /// device, minus moves the cloud has not seen (no `_id` yet).
  Future<void> _ensureBankBaseline() async {
    final log = Db.bank.get('txn_log');
    for (final (k, account) in const [
      ('cash_in_hand', 'Cash'),
      ('bank_balance', 'Bank')
    ]) {
      if (_meta.containsKey('ls:bank|$k') || _outbox.containsKey('bank|$k')) {
        continue;
      }
      final unsent = [
        if (log is List)
          for (final e in log.map(_asMap))
            if (e['_id'] == null && e['account'] == account) _num(e['amount'])
      ].fold<double>(0, (a, b) => a + b);
      final base = _r(_num(Db.bank.get(k)) - unsent);
      await _meta.put('ls:bank|$k', base);
      if (unsent != 0) _enqueueRaw('bank', k, 'upsert');
    }
  }

  @visibleForTesting
  Future<void> ensureBankBaselineForTesting() => _ensureBankBaseline();

  /// The FIRST device that owns real data uploads it. Any other device with
  /// old, unstamped local data must choose: discard local + pull from cloud.
  Future<void> _ensureSeed() async {
    final ref = _fs.doc('shops/$_shop/meta/seed');
    final hasLegacy = _hasUnstamped();
    var created = false;
    final snap = await ref.get();
    if (!snap.exists && _owner) {
      await runShopTransaction(_fs, (tx) async {
        final s = await tx.get(ref);
        if (!s.exists) {
          tx.set(
              ref, {'by': DeviceInfo.id, 'at': FieldValue.serverTimestamp()});
          created = true;
        }
      });
    }
    if (created) {
      _stampLegacyAndQueue();
      await _meta.put('is_seed', true);
      await _meta.put('seed_done', true);
    } else if (snap.exists || !_owner) {
      if (!snap.exists) return; // staff device waiting for the owner to seed
      if (hasLegacy) {
        if (!_owner) {
          // Staff phones never stop and wait for a choice (the staff app has
          // no screen for it, so sync used to stay stuck and the phone never
          // received customer balances). Copies of shop data are downloaded
          // again; work done on this phone is kept and uploaded.
          await _resolveStaffLegacy();
        } else if (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS) {
          // Owner phone: waiting for a choice stopped ALL uploads, so job
          // cards saved meanwhile (no sync id yet) never reached the PC.
          // Unstamped records here are work done on this phone: upload them,
          // but never push this phone's cash counters over the PC's.
          _stampLegacyAndQueue(bank: false);
        } else {
          needsSeedDecision = true;
          notifyListeners();
          return;
        }
      }
      await _meta.put('seed_done', true);
    }
    needsSeedDecision = false;
  }

  /// UI action for a second device that has old local data.
  Future<void> discardLocalAndPull() async {
    for (final c in _cols) {
      await Hive.box(c.box).clear();
    }
    await Db.bank.delete('cash_in_hand');
    await Db.bank.delete('bank_balance');
    await Db.bank.delete('txn_log');
    await Db.bank.delete('txn_log_archive');
    await _meta.clear();
    await _outbox.clear();
    _keyToUid.clear();
    _uidToKey.clear();
    _hashes.clear();
    await _meta.put('seed_done', true);
    needsSeedDecision = false;
    _listening = false;
    await _begin();
  }

  bool _hasUnstamped() {
    for (final c in _cols) {
      for (final k in Hive.box(c.box).keys) {
        if (_asMap(Hive.box(c.box).get(k))['_id'] == null) return true;
      }
    }
    return false;
  }

  // ------------------------------------------------------------ local -> outbox
  Future<void> _buildIndex() async {
    for (final c in _cols) {
      if (!Hive.isBoxOpen(c.box)) continue;
      final box = Hive.box(c.box);
      final recordsToHash = <Map<String, dynamic>>[];

      for (final k in box.keys) {
        final rec = _asMap(box.get(k));
        final uid = (rec['_id'] ?? rec['id']) as String?;
        if (uid == null) {
          continue; // legacy: stamped by _ensureSeed on the seed device
        }
        final kk = '${c.box}|$uid';
        _keyToUid['${c.box}|$k'] = uid;
        _uidToKey[kk] = k;
        recordsToHash.add(rec);
      }

      if (recordsToHash.isEmpty) {
        await Future.delayed(const Duration(milliseconds: 2));
        continue;
      }

      // If more than 50 records in this collection, offload hash calculations to worker Isolate!
      Map<String, String> hashedBatch;
      if (recordsToHash.length >= 50) {
        try {
          hashedBatch = await compute(_computeHashBatch, recordsToHash);
        } catch (_) {
          hashedBatch = _computeHashBatch(recordsToHash);
        }
      } else {
        hashedBatch = _computeHashBatch(recordsToHash);
      }

      int procCount = 0;
      for (final entry in hashedBatch.entries) {
        final uid = entry.key;
        final h = entry.value;
        final kk = '${c.box}|$uid';
        _hashes[kk] = h;
        if (_meta.get('ph:$kk') != h) {
          _enqueueRaw(c.box, uid, 'upsert'); // edited while engine was off
        }
        procCount++;
        if (procCount % 35 == 0) {
          // Yield to Flutter event loop so frame rendering and touch events are processed!
          await Future.delayed(const Duration(milliseconds: 6));
        }
      }

      // Yield after each box
      await Future.delayed(const Duration(milliseconds: 10));
    }
    // bank counters + txn log
    if (Hive.isBoxOpen(boxBank)) {
      for (final k in const ['cash_in_hand', 'bank_balance']) {
        if (_meta.containsKey('ls:bank|$k') &&
            _num(Db.bank.get(k)) != _num(_meta.get('ls:bank|$k'))) {
          _enqueueRaw('bank', k, 'upsert');
        }
      }
      _stampTxnLog();
    }
    _schedule();
    _refreshState();
  }

  /// Staff device with records that were saved while sync was not running.
  ///  * items, and service jobs the staff app only cached from the cloud
  ///    (no `createdBy`): local copies -> removed, the cloud copy is pulled.
  ///  * owner-only collections staff never push (staff list, CRM settings):
  ///    left as they are (offline staff login uses the staff box).
  ///  * everything else (sales, credit, jobs made on the phone, stock moves,
  ///    logs...): stamped and uploaded, so nothing done on the phone is lost.
  Future<void> _resolveStaffLegacy() async {
    var removed = 0, kept = 0;
    for (final c in _cols) {
      if (c.ownerOnlyPush) continue;
      final box = Hive.box(c.box);
      for (final k in box.keys.toList()) {
        final rec = _asMap(box.get(k));
        if (rec['_id'] != null) continue;
        if (staffLegacyIsCloudCopy(c.box, rec)) {
          await box.delete(k);
          removed++;
          continue;
        }
        final uid = _uuid.v4();
        rec['_id'] = uid;
        rec['_u'] = DateTime.now().millisecondsSinceEpoch;
        rec['_by'] = DeviceInfo.id;
        final kk = '${c.box}|$uid';
        _hashes[kk] = _hash(rec);
        _keyToUid['${c.box}|$k'] = uid;
        _uidToKey[kk] = k;
        await box.put(k, rec);
        _enqueue(c.box, uid, 'upsert');
        kept++;
      }
    }
    debugPrint('[SyncEngine] staff device: $removed local copies re-downloaded, '
        '$kept unsynced records uploaded');
  }

  void _stampLegacyAndQueue({bool bank = true}) {
    for (final c in _cols) {
      final box = Hive.box(c.box);
      for (final k in box.keys.toList()) {
        final rec = _asMap(box.get(k));
        if (rec['_id'] != null) continue;
        final uid = _uuid.v4();
        rec['_id'] = uid;
        rec['_u'] = DateTime.now().millisecondsSinceEpoch;
        rec['_by'] = DeviceInfo.id;
        final kk = '${c.box}|$uid';
        _hashes[kk] = _hash(rec);
        _keyToUid['${c.box}|$k'] = uid;
        _uidToKey[kk] = k;
        box.put(k, rec);
        _enqueue(c.box, uid, 'upsert');
      }
    }
    if (!bank) return;
    for (final k in const ['cash_in_hand', 'bank_balance']) {
      if (Db.bank.containsKey(k)) _enqueue('bank', k, 'upsert');
    }
    _stampTxnLog(all: true);
  }

  void _watchLocal() {
    for (final c in _cols) {
      _subs.add(Hive.box(c.box).watch().listen((e) => _onLocal(c, e)));
    }
    _subs.add(Db.bank.watch().listen(_onBank));
  }

  Future<void> _onLocal(_Col c, BoxEvent e) async {
    if (!_running || _meta.get('seed_done') != true) return;
    final ck = '${c.box}|${e.key}';
    if (e.deleted) {
      final uid = _keyToUid.remove(ck);
      if (uid == null) return;
      final kk = '${c.box}|$uid';
      _uidToKey.remove(kk);
      _hashes.remove(kk);
      if (_remoteDel.remove(kk)) return;
      _enqueue(c.box, uid, 'delete');
      return;
    }
    final rec = _asMap(e.value);
    var uid = (rec['_id'] ?? rec['id'] ?? _keyToUid[ck]) as String?;
    if (uid != null && _remoteApplying.contains('${c.box}|$uid')) {
      return; // Remote write actively in progress, bypass duplicate hashing and enqueue
    }
    uid ??= _uuid.v4();
    final kk = '${c.box}|$uid';
    final h = _hash(rec);
    _keyToUid[ck] = uid;
    _uidToKey[kk] = e.key;
    if (_hashes[kk] == h && rec['_id'] == uid) {
      return; // remote-applied or our own stamp
    }
    rec['_id'] = uid;
    rec['_u'] = DateTime.now().millisecondsSinceEpoch;
    rec['_by'] = DeviceInfo.id;
    _hashes[kk] = h;
    await Hive.box(c.box).put(e.key, rec); // re-emits; filtered by hash above
    _enqueue(c.box, uid, 'upsert');
  }

  void _onBank(BoxEvent e) {
    if (!_running || _meta.get('seed_done') != true) return;
    if (e.key == 'cash_in_hand' || e.key == 'bank_balance') {
      _enqueue('bank', '${e.key}', 'upsert');
    } else if (e.key == 'txn_log') {
      _stampTxnLog();
    }
  }

  void _stampTxnLog({bool all = false}) {
    final raw = Db.bank.get('txn_log');
    if (raw is! List) return;
    var changed = false;
    final out = <dynamic>[];
    for (final e in raw) {
      final m = _asMap(e);
      if (m['_id'] == null) {
        m['_id'] = _uuid.v4();
        _enqueue('bank_txn', '${m['_id']}', 'upsert');
        changed = true;
      } else if (all && _meta.get('ph:bank_txn|${m['_id']}') == null) {
        _enqueue('bank_txn', '${m['_id']}', 'upsert');
      }
      out.add(m);
    }
    if (changed) Db.bank.put('txn_log', out);
  }

  void _enqueueRaw(String box, String id, String op) {
    if (!_owner) {
      final col = _allCols.where((c) => c.box == box).firstOrNull;
      if (col != null && col.ownerOnlyPush) return;
    }
    final k = '$box|$id';
    final prev = _outbox.get(k);
    if (prev is Map && prev['op'] == 'delete' && op == 'upsert') return;
    _outbox.put(k, {'op': op, 't': DateTime.now().millisecondsSinceEpoch});
  }

  void _enqueue(String box, String id, String op) {
    _enqueueRaw(box, id, op);
    _schedule();
    _refreshState();
  }

  void _schedule() {
    _kick?.cancel();
    _kick = Timer(const Duration(milliseconds: 700), _flush);
  }

  // ---------------------------------------------------------------- push
  Future<void> _flush() async {
    if (!_running ||
        _flushing ||
        _shop == null ||
        _meta.get('seed_done') != true) {
      _refreshState();
      return;
    }
    _flushing = true;
    _refreshState();
    try {
      while (_outbox.isNotEmpty && _running) {
        final keys = _outbox.keys.take(150).toList(); // < 500 writes per batch
        final seen = {for (final k in keys) k: _asMap(_outbox.get(k))['t']};
        final batch = _fs.batch();
        final restoreLs = <String, dynamic>{};
        final donePh = <String, String>{};
        for (final k in keys) {
          final op = _asMap(_outbox.get(k))['op'];
          final parts = '$k'.split('|');
          final box = parts[0], id = parts.sublist(1).join('|');
          if (box == 'bank') {
            final cur = _num(Db.bank.get(id));
            final lsKey = 'ls:bank|$id';
            final base = _meta.containsKey(lsKey);
            final delta = _r(cur - _num(_meta.get(lsKey)));
            if (delta != 0 || !base) {
              restoreLs[lsKey] = _meta.get(lsKey);
              _meta.put(lsKey, cur);
              batch.set(
                  _fs.doc('shops/$_shop/bank/$id'),
                  {
                    // No baseline: send the value, never add it again.
                    'v': base ? FieldValue.increment(delta) : cur,
                    '_by': DeviceInfo.id,
                    '_st': FieldValue.serverTimestamp()
                  },
                  SetOptions(merge: true));
            }
            continue;
          }
          if (box == 'bank_txn') {
            final raw = Db.bank.get('txn_log');
            final m = raw is List
                ? raw.map(_asMap).firstWhere((e) => e['_id'] == id,
                    orElse: () => <String, dynamic>{})
                : <String, dynamic>{};
            if (m.isNotEmpty) {
              final txn = Map<String, dynamic>.from(_canon(m) as Map)
                ..['_by'] = DeviceInfo.id
                ..['_st'] = FieldValue.serverTimestamp();
              batch.set(_fs.doc('shops/$_shop/bank_txns/$id'), txn,
                  SetOptions(merge: true));
              donePh['ph:bank_txn|$id'] = '1';
            }
            continue;
          }
          final col = _cols.firstWhere((c) => c.box == box);
          if (!_owner && col.ownerOnlyPush) {
            continue;
          }
          final kk = '$box|$id';
          final ref = _fs.doc('shops/$_shop/${col.name}/$id');
          if (op == 'delete') {
            batch.set(
                ref,
                {
                  '_del': true,
                  '_u': DateTime.now().millisecondsSinceEpoch,
                  '_by': DeviceInfo.id,
                  '_st': FieldValue.serverTimestamp()
                },
                SetOptions(merge: true));
            continue;
          }
          final key = _uidToKey[kk];
          final raw = key == null ? null : Hive.box(box).get(key);
          if (raw == null) continue;
          final rec = _asMap(raw);
          final h = _hash(rec);
          final data = Map<String, dynamic>.from(_canon(rec) as Map)
            ..remove('_st');
          var delta = 0.0;
          if (col.counter != null) {
            final cur = _num(rec[col.counter]);
            final lsKey = 'ls:$kk';
            final base = _meta.containsKey(lsKey);
            delta = _r(cur - _num(_meta.get(lsKey)));
            data.remove(col.counter);
            if (delta != 0 || (!base && _owner)) {
              // No baseline (new record, or sync meta lost): send the value
              // itself. An increment of the whole value doubled stock.
              // Staff phones skip that: their copy may be weeks old.
              data[col.counter!] = base ? FieldValue.increment(delta) : cur;
              restoreLs[lsKey] = _meta.get(lsKey);
              _meta.put(lsKey, cur);
            }
          }
          if (delta == 0 && _meta.get('ph:$kk') == h) {
            continue; // nothing new -> saves bandwidth
          }
          data['_st'] = FieldValue.serverTimestamp();
          batch.set(ref, data, SetOptions(merge: true));
          donePh['ph:$kk'] = h;
        }
        try {
          // After the PC sleeps the cloud connection can stay dead and this never
          // completes. Keep waiting (sending again would count money twice) but
          // open a new connection. Once only, and not on phones: cutting a slow
          // upload again and again would never let it finish.
          final stalled = defaultTargetPlatform == TargetPlatform.windows
              ? Timer(const Duration(seconds: 90), reconnectCloud)
              : null;
          try {
            await batch.commit();
          } finally {
            stalled?.cancel();
          }
        } catch (e) {
          // revert optimistic counter baselines so deltas are re-sent
          restoreLs
              .forEach((k, v) => v == null ? _meta.delete(k) : _meta.put(k, v));
          if (_isPermDenied(e)) {
            debugPrint(
                '[SyncEngine] Batch failed with permission-denied. Resolving items individually to unblock outbox...');
            await _flushIndividually(keys, seen);
            continue;
          }
          rethrow;
        }
        await _meta.putAll(donePh);
        for (final pk in donePh.keys) {
          if (pk.startsWith('ph:')) await _meta.delete('rej:${pk.substring(3)}');
        }
        for (final k in keys) {
          // keep entries that were edited again while the batch was in flight
          if (_asMap(_outbox.get(k))['t'] == seen[k]) await _outbox.delete(k);
          await _meta.delete('rej:$k');
        }
        // Yield 25ms to let Flutter process user input and render frames smoothly
        await Future.delayed(const Duration(milliseconds: 25));
      }
      lastSyncAt = DateTime.now();
      // Alert the user instead of silently losing refused changes.
      lastError = rejected.isEmpty
          ? null
          : '${rejected.length} change(s) refused by cloud (permission-denied) '
              '— kept for retry. Sign in again / check staff access, then Retry.';
    } catch (e) {
      _fail(e);
    } finally {
      _flushing = false;
      _refreshState();
    }
  }

  bool _isPermDenied(dynamic e) {
    if (e == null) return false;
    final s = '$e'.toLowerCase();
    return s.contains('permission-denied') ||
        s.contains('insufficient permissions') ||
        (e is FirebaseException && e.code == 'permission-denied');
  }

  /// permission-denied may be transient (expired token, role doc not yet
  /// synced), so a refused change is never just dropped: it moves out of the
  /// outbox into a 'rej:' quarantine the user sees and can retry.
  Future<void> _quarantine(dynamic k, String op, Object e) async {
    debugPrint('[SyncEngine] Permission denied for $k -> quarantined for retry.');
    await _meta.put('rej:$k', '${DateTime.now().toIso8601String()} op=$op $e');
    await _outbox.delete(k);
  }

  /// Outbox op stored in a quarantine note.
  @visibleForTesting
  static String rejectedOp(String note) =>
      note.contains(' op=delete') ? 'delete' : 'upsert';

  Future<int> _flushIndividually(
      List<dynamic> keys, Map<dynamic, dynamic> seen) async {
    var droppedCount = 0;
    for (final k in keys) {
      final op = _asMap(_outbox.get(k))['op'];
      final parts = '$k'.split('|');
      final box = parts[0], id = parts.sublist(1).join('|');

      if (box == 'bank') {
        final cur = _num(Db.bank.get(id));
        final lsKey = 'ls:bank|$id';
        final base = _meta.containsKey(lsKey);
        final delta = _r(cur - _num(_meta.get(lsKey)));
        if (delta != 0 || !base) {
          try {
            await _fs.doc('shops/$_shop/bank/$id').set({
              'v': base ? FieldValue.increment(delta) : cur,
              '_by': DeviceInfo.id,
              '_st': FieldValue.serverTimestamp()
            }, SetOptions(merge: true));
            await _meta.put(lsKey, cur);
            if (_asMap(_outbox.get(k))['t'] == seen[k]) await _outbox.delete(k);
          } catch (e) {
            if (_isPermDenied(e)) {
              await _quarantine(k, 'upsert', e);
              droppedCount++;
            }
          }
        } else {
          if (_asMap(_outbox.get(k))['t'] == seen[k]) await _outbox.delete(k);
        }
        continue;
      }

      if (box == 'bank_txn') {
        final raw = Db.bank.get('txn_log');
        final m = raw is List
            ? raw.map(_asMap).firstWhere((e) => e['_id'] == id,
                orElse: () => <String, dynamic>{})
            : <String, dynamic>{};
        if (m.isNotEmpty) {
          final txn = Map<String, dynamic>.from(_canon(m) as Map)
            ..['_by'] = DeviceInfo.id
            ..['_st'] = FieldValue.serverTimestamp();
          try {
            await _fs
                .doc('shops/$_shop/bank_txns/$id')
                .set(txn, SetOptions(merge: true));
            await _meta.put('ph:bank_txn|$id', '1');
            if (_asMap(_outbox.get(k))['t'] == seen[k]) await _outbox.delete(k);
          } catch (e) {
            if (_isPermDenied(e)) {
              await _quarantine(k, 'upsert', e);
              droppedCount++;
            }
          }
        } else {
          if (_asMap(_outbox.get(k))['t'] == seen[k]) await _outbox.delete(k);
        }
        continue;
      }

      final col = _cols.firstWhere((c) => c.box == box,
          orElse: () => const _Col('', ''));
      if (col.box.isEmpty || (!_owner && col.ownerOnlyPush)) {
        // Unknown box / legacy queue item / owner-only push on staff -> safe drop to avoid blocking
        await _outbox.delete(k);
        droppedCount++;
        continue;
      }

      final kk = '$box|$id';
      final ref = _fs.doc('shops/$_shop/${col.name}/$id');

      if (op == 'delete') {
        try {
          await ref.set({
            '_del': true,
            '_u': DateTime.now().millisecondsSinceEpoch,
            '_by': DeviceInfo.id,
            '_st': FieldValue.serverTimestamp()
          }, SetOptions(merge: true));
          if (_asMap(_outbox.get(k))['t'] == seen[k]) await _outbox.delete(k);
        } catch (e) {
          if (_isPermDenied(e)) {
            await _quarantine(k, 'delete', e);
            droppedCount++;
          }
        }
        continue;
      }

      final key = _uidToKey[kk];
      final raw = key == null
          ? null
          : (Hive.isBoxOpen(box) ? Hive.box(box).get(key) : null);
      if (raw == null) {
        await _outbox.delete(k);
        continue;
      }

      final rec = _asMap(raw);
      final h = _hash(rec);
      final data = Map<String, dynamic>.from(_canon(rec) as Map)..remove('_st');
      var delta = 0.0;
      final lsKey = 'ls:$kk';
      if (col.counter != null) {
        final cur = _num(rec[col.counter]);
        final oldLs = _meta.get(lsKey);
        delta = _r(cur - _num(oldLs));
        data.remove(col.counter);
        if (delta != 0 || (!_meta.containsKey(lsKey) && _owner)) {
          // Staff phones never send an absolute value: their copy may be stale.
          data[col.counter!] = _meta.containsKey(lsKey)
              ? FieldValue.increment(delta)
              : _num(rec[col.counter]);
        }
      }

      if (delta == 0 && _meta.get('ph:$kk') == h) {
        if (_asMap(_outbox.get(k))['t'] == seen[k]) await _outbox.delete(k);
        continue;
      }

      data['_st'] = FieldValue.serverTimestamp();
      try {
        await ref.set(data, SetOptions(merge: true));
        if (col.counter != null &&
            (delta != 0 || (!_meta.containsKey(lsKey) && _owner))) {
          await _meta.put(lsKey, _num(rec[col.counter]));
        }
        await _meta.put('ph:$kk', h);
        await _meta.delete('rej:$kk');
        if (_asMap(_outbox.get(k))['t'] == seen[k]) await _outbox.delete(k);
      } catch (e) {
        if (_isPermDenied(e)) {
          // Visible in the sync sheet; retried by recoverSyncQueue and on the
          // next start (_buildIndex re-queues records never uploaded).
          await _quarantine(k, 'upsert', e);
          droppedCount++;
        }
      }
    }
    return droppedCount;
  }

  double _r(double v) => (v * 100).round() / 100;

  // ---------------------------------------------------------------- pull
  void _listenRemote() {
    for (final c in _cols) {
      if (c.ownerOnlyRead && !_owner) continue;
      Query<Map<String, dynamic>> q = _fs.collection('shops/$_shop/${c.name}');
      if (c.staffOwnRowsOnly && !_owner) {
        q = q.where('staffId', isEqualTo: _uid);
      }
      final curKey = 'cur:${c.name}';
      var cursor = (_meta.get(curKey) as int?) ??
          (c.windowDays > 0 && _meta.get('is_seed') != true
              ? DateTime.now()
                  .subtract(Duration(days: c.windowDays))
                  .millisecondsSinceEpoch
              : 0);
      q = q
          .where('_st',
              isGreaterThan: Timestamp.fromMillisecondsSinceEpoch(cursor))
          .orderBy('_st');
      _subs.add(q.snapshots().listen((snap) async {
        var maxMs = cursor;
        var changeCount = 0;
        for (final ch in snap.docChanges) {
          final d = ch.doc;
          if (d.metadata.hasPendingWrites) continue; // our own unsent write
          final data = d.data();
          if (data == null) continue;
          try {
            await _apply(c, d.id, data);
          } catch (e) {
            // One unreadable record used to stop this whole collection: the
            // rest were never applied and the cursor never moved.
            debugPrint('[SyncEngine] ${c.name}/${d.id} not applied: $e');
            lastError = '${c.name}/${d.id}: $e';
            _refreshState(error: true);
          }
          final st = data['_st'];
          if (st is Timestamp && st.millisecondsSinceEpoch > maxMs) {
            maxMs = st.millisecondsSinceEpoch;
          }
          changeCount++;
          if (changeCount % 15 == 0) {
            // Yield to main UI thread to process events and render smoothly
            await Future.delayed(const Duration(milliseconds: 10));
          }
        }
        if (maxMs > cursor) {
          // small overlap protects against listener restarts; _apply is idempotent
          cursor = maxMs;
          await _meta.put(curKey, maxMs - 2000);
        }
        if (!snap.metadata.isFromCache) {
          lastSyncAt = DateTime.now();
          _refreshState();
        }
      }, onError: (e) {
        if (c.soft) {
          debugPrint('[SyncEngine] optional ${c.name} not synced: $e');
          return;
        }
        // A failed Firestore listener is closed: let the retry listen again.
        _listening = false;
        _fail('${c.name}: $e');
      }));
    }
    if (_owner) _listenBank();
  }

  void _listenBank() {
    for (final id in const ['cash_in_hand', 'bank_balance']) {
      _subs.add(_fs.doc('shops/$_shop/bank/$id').snapshots().listen((d) async {
        if (d.metadata.hasPendingWrites || !d.exists) return;
        final remote = _num(d.data()!['v']);
        final lsKey = 'ls:bank|$id';
        final local = _num(Db.bank.get(id));
        await Db.bank.put(
            id,
            _meta.containsKey(lsKey)
                ? _r(remote + (local - _num(_meta.get(lsKey))))
                : remote);
        await _meta.put(lsKey, remote);
      }, onError: _fail));
    }
    _subs.add(_fs
        .collection('shops/$_shop/bank_txns')
        .where('_st',
            isGreaterThan: Timestamp.fromMillisecondsSinceEpoch(
                (_meta.get('cur:bank_txns') as int?) ?? 0))
        .orderBy('_st')
        .snapshots()
        .listen((snap) async {
      final raw = Db.bank.get('txn_log');
      final log =
          (raw is List ? raw.map(_asMap).toList() : <Map<String, dynamic>>[]);
      final have = {for (final e in log) e['_id']};
      var changed = false;
      var maxMs = 0;
      for (final ch in snap.docChanges) {
        final data = ch.doc.data();
        if (data == null || ch.doc.metadata.hasPendingWrites) continue;
        final st = data['_st'];
        if (st is Timestamp && st.millisecondsSinceEpoch > maxMs) {
          maxMs = st.millisecondsSinceEpoch;
        }
        if (have.contains(data['_id'])) continue;
        data.remove('_st');
        log.add(data);
        changed = true;
      }
      if (changed) {
        log.sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
        await Db.bank.put('txn_log', await Db.capTxnLog(log));
      }
      if (maxMs > 0) await _meta.put('cur:bank_txns', maxMs - 2000);
    }, onError: _fail));
  }

  Future<void> _apply(_Col c, String uid, Map<String, dynamic> data) async {
    final box = Hive.box(c.box);
    final kk = '${c.box}|$uid';
    final key = _uidToKey[kk];
    if (data['_del'] == true) {
      if (key != null) {
        _remoteDel.add(kk);
        await box.delete(key);
      }
      return;
    }
    final rec = Map<String, dynamic>.from(hiveSafe(data) as Map)
      ..remove('_st');
    final local = key == null ? null : _asMap(box.get(key));
    // A device that was offline for weeks re-sends its old copy (old _u)
    // after it comes back; it must not overwrite this device's newer edit.
    final stale = local != null && _num(local['_u']) > _num(rec['_u']);
    if (local != null &&
        (stale ||
            (_outbox.containsKey(kk) && _num(local['_u']) >= _num(rec['_u'])))) {
      // we have a newer edit: keep our field values (last-writer-wins)
      for (final e in local.entries) {
        if (e.key != c.counter) rec[e.key] = e.value;
      }
    }
    if (c.counter != null) {
      final remote = _num(data[c.counter]);
      final lsKey = 'ls:$kk';
      final localV = local == null ? null : _num(local[c.counter]);
      var base = _meta.get(lsKey);
      // Stock 0 over a negative cloud value is the clamp below, not a local
      // +N: counting it turned -1 -> 0 in the cloud into a phantom 1.
      if (c.counter == 'stock' && localV == 0 && base is num && base < 0) {
        base = 0;
      }
      final merged = mergeCounter(remote, localV, base);
      rec[c.counter!] = c.counter == 'stock'
          ? (merged.round() < 0 ? 0 : merged.round())
          : merged;
      await _meta.put(lsKey, remote);
    }
    rec['_id'] = uid;
    final h = _hash(rec);
    if (local != null && _hash(local) == h) {
      _hashes[kk] = h;
      return; // idempotent re-delivery
    }
    _hashes[kk] = h; // set BEFORE write so the watcher treats it as remote
    _remoteApplying.add(kk);
    await _meta.put('ph:$kk', h);
    try {
      if (key != null) {
        await box.put(key, rec);
      } else {
        final nk = await box.add(rec);
        _uidToKey[kk] = nk;
        _keyToUid['${c.box}|$nk'] = uid;
      }
    } finally {
      Future.delayed(const Duration(milliseconds: 100), () {
        _remoteApplying.remove(kk);
      });
    }
    if (stale) {
      // Put our newer copy back in the cloud so other devices get it too.
      await _meta.delete('ph:$kk');
      _enqueueRaw(c.box, uid, 'upsert');
    }
  }

  // ---------------------------------------------------------------- status
  void _fail(Object e) {
    final s = '$e';
    final transient = s.contains('unavailable') ||
        s.contains('network') ||
        s.contains('timeout') ||
        s.contains('deadline');
    if (transient) {
      _online =
          false; // connectivity_plus only knows "has network", not "has internet"
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 20), () {
        _online = true;
        _begin();
      });
    } else {
      lastError = s;
    }
    _refreshState(error: !transient);
  }

  void _refreshState({bool error = false}) {
    if (!_running) return;
    final next = error || lastError != null
        ? SyncState.error
        : !_online
            ? SyncState.offline
            : (_flushing || (_boxesOpen && _outbox.isNotEmpty))
                ? SyncState.syncing
                : SyncState.synced;
    if (next != _state) {
      _state = next;
      notifyListeners();
    }
  }

  DateTime? _lastReconnect;

  /// Drops a dead Firestore connection and opens a new one. Unsent writes stay
  /// queued.
  Future<void> reconnectCloud() async {
    final now = DateTime.now();
    final last = _lastReconnect;
    if (last != null && now.difference(last).inSeconds.abs() < 90) return;
    _lastReconnect = now;
    await cycleNetwork(_fs);
  }

  /// Always switches the network on again, also when switching it off failed.
  @visibleForTesting
  static Future<void> cycleNetwork(FirebaseFirestore fs,
      {Duration wait = const Duration(seconds: 5)}) async {
    for (final step in [fs.disableNetwork, fs.enableNetwork]) {
      try {
        await step().timeout(wait);
      } catch (e) {
        debugPrint('[SyncEngine] reconnect: $e');
      }
    }
  }

  Future<void> syncNow() async {
    lastError = null;
    _online = true;
    await _begin();
    await _flush();
  }

  /// Clears all pending writes in the local sync outbox without modifying
  /// any local records stored in Hive boxes. Unblocks frozen sync engines.
  Future<void> clearOutbox() async {
    if (!_boxesOpen) return;
    await _outbox.clear();
    lastError = null;
    _refreshState();
    notifyListeners();
  }

  /// Recovers the sync queue by clearing stuck error states and triggering
  /// an immediate resilient synchronization pass.
  Future<void> recoverSyncQueue() async {
    lastError = null;
    // Retry records the cloud refused before.
    for (final r in rejected.entries) {
      final kk = r.key, i = kk.indexOf('|');
      if (i > 0) {
        _enqueueRaw(kk.substring(0, i), kk.substring(i + 1), rejectedOp(r.value));
      }
    }
    _online = true;
    _refreshState();
    if (_boxesOpen && _outbox.isNotEmpty) {
      await _flush();
    } else {
      await syncNow();
    }
  }

  /// Applies a cloud document as the listener would.
  @visibleForTesting
  Future<void> applyForTesting(
      String box, String uid, Map<String, dynamic> data) async {
    await _buildIndex();
    await _apply(_cols.firstWhere((c) => c.box == box), uid, data);
  }

  @visibleForTesting
  Future<void> initForTesting({required bool isOwner}) async {
    await openBoxes();
    await _meta.put('seed_done', true);
    _owner = isOwner;
    _running = true;
    _watchLocal();
  }
}
