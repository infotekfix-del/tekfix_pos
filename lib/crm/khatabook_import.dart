import 'dart:io' show File, Platform;

import 'package:flutter/foundation.dart';

import '../main.dart' show Db;
import '../sync/sync_engine.dart';
import 'customer_crm.dart';
import 'customer_models.dart';
import 'phone_utils.dart';

/// One-time import of customers exported from Khatabook. The list itself
/// stays on the shop PC (customer data is not kept in the source code):
/// Documents\tekfix_khatabook_import.tsv, one "name<TAB>phone<TAB>balance"
/// per line. Balance: + = we get (due), - = we give (advance).
const kKhatabookFile = 'tekfix_khatabook_import.tsv';

List<(String, String, double)> parseKhatabookTsv(String text) => [
      for (final line in text.split(RegExp(r'\r?\n')))
        if (line.trim().isNotEmpty)
          if (line.split('\t') case [final n, final p, final b]
              when n.trim().isNotEmpty && double.tryParse(b.trim()) != null)
            (n.trim().toUpperCase(), p.trim(), double.parse(b.trim())),
    ];

/// Adds the customers. A phone already in TekFix is skipped, so existing
/// balances are never touched. Returns how many were added.
Future<int> importKhatabookCustomers(List<(String, String, double)> rows) async {
  final crm = CustomerCrm.maybeInstance;
  if (crm == null) return 0; // needs the phone index to skip existing customers
  var added = 0;
  for (final (name, phone, balance) in rows) {
    if (phone.isEmpty &&
        Db.parties.values.any((p) =>
            p is Map && '${p['name']}'.toUpperCase().trim() == name)) {
      continue;
    }
    Map<String, dynamic> payload;
    try {
      payload = crm.prepareCustomerParty({
        'name': name,
        'phone': phone,
        'type': 'Customer',
        'balance': balance,
        'remindersDisabled': false,
        'promisedDate': '',
        'reminderCount': 0,
        'notes': 'Khatabook import',
      });
    } on DuplicatePhoneException {
      continue;
    } on FormatException {
      continue;
    }
    final k = await Db.parties.add(payload);
    await Db.logAction(
        action: 'Party Added',
        entity: 'Party',
        entityId: '$k',
        newValue: payload);
    added++;
  }
  return added;
}

Future<void> importKhatabookCustomersOnce() async {
  const flag = 'import_khatabook_customers_20261222';
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
  if (Db.settings.get(flag) == true) return;
  final home = Platform.environment['USERPROFILE'] ?? '';
  final file = File('$home\\Documents\\$kKhatabookFile');
  if (home.isEmpty || !file.existsSync()) return;
  for (var i = 0; i < 90 && !SyncEngine.instance.live; i++) {
    await Future.delayed(const Duration(seconds: 10));
  }
  if (!SyncEngine.instance.live) return; // next start
  await Future.delayed(const Duration(seconds: 30)); // first cloud pull
  if (Db.settings.get(flag) == true || CustomerCrm.maybeInstance == null) return;
  await Db.settings.put(flag, true);
  final rows = parseKhatabookTsv(await file.readAsString());
  debugPrint('[TekFix] Khatabook customers added: '
      '${await importKhatabookCustomers(rows)} of ${rows.length}');
}

/// Owner chose the Khatabook balance for customers already in TekFix.
/// Documents\tekfix_khatabook_balances.tsv: "phone<TAB>old<TAB>new" per line.
/// A customer whose balance is no longer [old] (a sale or payment since the
/// check) is skipped, so nothing newer is overwritten.
const kKhatabookBalancesFile = 'tekfix_khatabook_balances.tsv';

List<(String, double, double)> parseBalanceTsv(String text) => [
      for (final line in text.split(RegExp(r'\r?\n')))
        if (line.split('\t') case [final p, final o, final n]
            when double.tryParse(o.trim()) != null &&
                double.tryParse(n.trim()) != null)
          (p.trim(), double.parse(o.trim()), double.parse(n.trim())),
    ];

double _r2(num v) => (v * 100).roundToDouble() / 100;

/// Returns (changed, skipped phones).
Future<(int, List<String>)> applyKhatabookBalances(
    List<(String, double, double)> rows) async {
  var changed = 0;
  final skipped = <String>[];
  for (final (phone, oldBal, newBal) in rows) {
    final keys = [
      for (final k in Db.parties.keys)
        if (Db.parties.get(k) case final Map p
            when '${p['type']}' != 'Supplier' &&
                normalizePhone('${p['phone'] ?? ''}') == phone)
          k
    ];
    if (keys.length != 1) {
      skipped.add(phone);
      continue;
    }
    final party = Map<String, dynamic>.from(Db.parties.get(keys.first) as Map);
    final cur = (party['balance'] as num?)?.toDouble() ?? 0;
    if (_r2(cur) != _r2(oldBal)) {
      skipped.add(phone);
      continue;
    }
    final updated = {...party, 'balance': newBal};
    await Db.parties.put(keys.first, updated);
    await Db.logAction(
        action: 'Party Updated',
        entity: 'Party',
        entityId: '${keys.first}',
        oldValue: party,
        newValue: updated);
    changed++;
  }
  return (changed, skipped);
}

Future<void> applyKhatabookBalancesOnce() async {
  const flag = 'khatabook_balances_20261222';
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
  if (Db.settings.get(flag) == true) return;
  final home = Platform.environment['USERPROFILE'] ?? '';
  final file = File('$home\\Documents\\$kKhatabookBalancesFile');
  if (home.isEmpty || !file.existsSync()) return;
  for (var i = 0; i < 90 && !SyncEngine.instance.live; i++) {
    await Future.delayed(const Duration(seconds: 10));
  }
  if (!SyncEngine.instance.live) return; // next start
  await Future.delayed(const Duration(seconds: 40)); // first cloud pull
  if (Db.settings.get(flag) == true) return;
  await Db.settings.put(flag, true);
  final (changed, skipped) =
      await applyKhatabookBalances(parseBalanceTsv(await file.readAsString()));
  await Db.settings.put('${flag}_skipped', skipped);
  debugPrint('[TekFix] Khatabook balances set: $changed, skipped: $skipped');
}
