// Stock check (owner request 2026-12-02): finds items whose stock does not
// match their own history (stock movements) and duplicate copies of an item,
// so wrong stock left by the old sync bugs can be put right.
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../main.dart' show Db, tekM, toast, confirm;

/// One item compared with its stock history.
class StockCheckRow {
  final dynamic key;
  final String name;
  final int stock;

  /// Sum of the item's stock movements (purchases, sales, corrections...).
  final int history;

  /// Number of stock movements found for the item.
  final int moves;

  /// Other items with the same name.
  final int sameName;

  const StockCheckRow(this.key, this.name, this.stock, this.history,
      this.moves, this.sameName);

  bool get mismatch => moves > 0 && stock != history;

  /// A copy with no history of its own while another item has the name:
  /// left by the old phone catalog / purchase-bill cloud copies.
  bool get extraCopy => sameName > 0 && moves == 0;
}

String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

/// Compares every item with its movements. A movement belongs to an item by
/// the item's uid (`itemId`); movements without one use the local key.
List<StockCheckRow> stockCheckRows(
    Map<dynamic, Map> items, Iterable<Map> moves) {
  final keyByUid = <String, dynamic>{};
  for (final e in items.entries) {
    final uid = '${e.value['_id'] ?? ''}';
    if (uid.isNotEmpty) keyByUid[uid] = e.key;
  }
  final sum = <String, int>{};
  final count = <String, int>{};
  for (final m in moves) {
    final uid = '${m['itemId'] ?? ''}';
    final k = uid.isNotEmpty ? keyByUid[uid] : m['itemKey'];
    if (k == null || !items.containsKey(k)) continue;
    sum['$k'] = (sum['$k'] ?? 0) + _int(m['delta']);
    count['$k'] = (count['$k'] ?? 0) + 1;
  }
  final byName = <String, int>{};
  for (final it in items.values) {
    final n = _norm('${it['name'] ?? ''}');
    byName[n] = (byName[n] ?? 0) + 1;
  }
  return [
    for (final e in items.entries)
      StockCheckRow(
        e.key,
        '${e.value['name'] ?? ''}',
        _int(e.value['stock']),
        sum['${e.key}'] ?? 0,
        count['${e.key}'] ?? 0,
        (byName[_norm('${e.value['name'] ?? ''}')] ?? 1) - 1,
      ),
  ];
}

DateTime _at(Map m) =>
    DateTime.tryParse('${m['date']}') ?? DateTime.fromMillisecondsSinceEpoch(0);

/// Stock rebuilt from the item's own history (owner request 2026-12-11, no
/// physical count): the last stock correction's counted value (from its audit
/// entry) plus later movements, else opening/purchases minus sales/usage.
/// Movements are matched by the item's uid only. Null when the history cannot
/// tell: no opening or purchase, a negative result, or a correction whose
/// audit entry is missing.
int? historyStock(
    String uid, dynamic key, Iterable<Map> moves, Iterable<Map> audits) {
  if (uid.isEmpty) return null;
  final l = [
    for (final m in moves)
      if ('${m['itemId'] ?? ''}' == uid) m
  ]..sort((a, b) => _at(a).compareTo(_at(b)));
  final corr = l
      .where((m) => RegExp('correction|stock check', caseSensitive: false)
          .hasMatch('${m['reason']}'))
      .toList();
  int sum(Iterable<Map> ms) => ms.fold(0, (p, m) => p + _int(m['delta']));
  int? r;
  if (corr.isNotEmpty) {
    final at = _at(corr.last);
    Map? audit;
    for (final a in audits) {
      if ('${a['entityId']}' == '$key' &&
          (a['action'] == 'Stock Updated' || a['action'] == 'Stock Checked') &&
          _at(a).difference(at).inSeconds.abs() <= 5) {
        audit = a;
      }
    }
    if (audit == null) return null;
    final nv = audit['newValue'];
    r = _int(nv is Map ? nv['stock'] : nv) +
        sum(l.where((m) => _at(m).isAfter(at)));
  } else if (l.any((m) => RegExp('opening|purchase', caseSensitive: false)
      .hasMatch('${m['reason']}'))) {
    r = sum(l);
  }
  return r == null || r < 0 ? null : r;
}

/// Sets an item's stock and records the change as a movement, so the cloud
/// and the history agree afterwards.
Future<void> setCheckedStock(dynamic key, int newStock, String reason) async {
  final raw = Db.items.get(key);
  if (raw is! Map) return;
  final it = tekM(raw);
  final delta = newStock - _int(it['stock']);
  if (delta == 0) return;
  it['stock'] = newStock;
  await Db.items.put(key, it);
  await Db.stockMove(key, '${it['name']}', delta, reason);
  await Db.logAction(
      action: 'Stock Checked',
      entity: 'Stock',
      entityId: '$key',
      newValue: {'stock': newStock, 'delta': delta, 'reason': reason});
}

class StockCheckView extends StatefulWidget {
  const StockCheckView({super.key});
  @override
  State<StockCheckView> createState() => _StockCheckViewState();
}

class _StockCheckViewState extends State<StockCheckView> {
  int _tab = 0; // 0 mismatch, 1 extra copies

  /// Items whose history gives LOWER stock than shown. Only lowering: the old
  /// sync bugs only ever added stock, so a higher history value is left for
  /// the owner to look at.
  List<(dynamic, String, int)> _inflated() {
    final moves = [for (final m in Db.stockMoves.values) if (m is Map) m];
    final audits = [for (final a in Db.audit.values) if (a is Map) a];
    return [
      for (final k in Db.items.keys)
        if (tekM(Db.items.get(k)) case final it)
          if (historyStock('${it['_id'] ?? ''}', k, moves, audits)
              case final h?)
            if (h < _int(it['stock'])) (k, '${it['name']}', h)
    ];
  }

  Future<void> _fixInflated() async {
    final rows = _inflated();
    if (rows.isEmpty) {
      toast(context, 'കൂടുതലായി കാണിക്കുന്ന ഇനങ്ങളില്ല ✓');
      return;
    }
    if (!await confirm(context,
        '${rows.length} ഇനങ്ങളുടെ സ്റ്റോക്ക് ചരിത്രം അനുസരിച്ച് (ആദ്യ സ്റ്റോക്ക് + വാങ്ങൽ − വിൽപ്പന) കുറയ്ക്കണോ?\n'
        '(Lower ${rows.length} items to the stock their history gives?)')) {
      return;
    }
    for (final (k, _, h) in rows) {
      await setCheckedStock(k, h, 'Stock check: rebuilt from history');
    }
    if (mounted) toast(context, '${rows.length} ഇനങ്ങൾ ശരിയാക്കി');
  }

  List<StockCheckRow> _rows() => stockCheckRows(
        {for (final k in Db.items.keys) k: tekM(Db.items.get(k))},
        [for (final m in Db.stockMoves.values) if (m is Map) m],
      );

  Future<void> _fixAll(List<StockCheckRow> rows) async {
    if (!await confirm(context,
        '${rows.length} ഇനങ്ങളുടെ സ്റ്റോക്ക് ചരിത്രം അനുസരിച്ച് ശരിയാക്കണോ?\n'
        '(Set ${rows.length} items to the stock their history gives?)')) {
      return;
    }
    for (final r in rows) {
      await setCheckedStock(r.key, r.history, 'Stock check: set to history');
    }
    if (mounted) toast(context, '${rows.length} ഇനങ്ങൾ ശരിയാക്കി');
  }

  Future<void> _count(StockCheckRow r) async {
    final c = TextEditingController(text: '${r.stock}');
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(r.name),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'എണ്ണി നോക്കിയ സ്റ്റോക്ക് (Counted stock)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('റദ്ദാക്കുക')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, int.tryParse(c.text.trim())),
              child: const Text('സേവ്')),
        ],
      ),
    );
    c.dispose();
    if (v == null || v < 0) return;
    await setCheckedStock(r.key, v, 'Stock check: counted');
  }

  Future<void> _deleteCopy(StockCheckRow r) async {
    if (!await confirm(context,
        '"${r.name}" — ഇതിന്റെ ഒരു അധിക കോപ്പി (സ്റ്റോക്ക് ${r.stock}) ഡിലീറ്റ് ചെയ്യണോ?\n'
        'ഇതിന് വാങ്ങലോ വിൽപ്പനയോ ഒന്നും ഇല്ല.')) {
      return;
    }
    final old = tekM(Db.items.get(r.key));
    await Db.items.delete(r.key);
    await Db.logAction(
        action: 'Duplicate Item Removed',
        entity: 'Product',
        entityId: '${r.key}',
        oldValue: old,
        reason: 'Stock check: extra copy with no history');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('സ്റ്റോക്ക് പരിശോധന (Stock Check)')),
      body: ListenableBuilder(
        listenable: Listenable.merge(
            [Db.items.listenable(), Db.stockMoves.listenable()]),
        builder: (context, _) {
          final all = _rows();
          final mismatch = all.where((r) => r.mismatch).toList()
            ..sort((a, b) => (b.stock - b.history)
                .abs()
                .compareTo((a.stock - a.history).abs()));
          final copies = all.where((r) => r.extraCopy).toList()
            ..sort((a, b) => a.name.compareTo(b.name));
          final rows = _tab == 0 ? mismatch : copies;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text(
                  _tab == 0
                      ? 'ഓരോ ഇനത്തിന്റെയും വാങ്ങൽ, വിൽപ്പന, തിരുത്തലുകൾ കൂട്ടി കിട്ടുന്ന സ്റ്റോക്കും ഇപ്പോഴത്തെ സ്റ്റോക്കും ചേരാത്തവ. '
                          'സംശയമുള്ളവ എണ്ണി നോക്കി "എണ്ണം" കൊടുക്കുക.'
                      : 'ഒരേ പേരിൽ ഉള്ള, വാങ്ങലോ വിൽപ്പനയോ ഇല്ലാത്ത അധിക കോപ്പികൾ (പഴയ സിങ്ക് പിഴവ് കാരണം വന്നത്).',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  ChoiceChip(
                    label: Text('സ്റ്റോക്ക് വ്യത്യാസം (${mismatch.length})'),
                    selected: _tab == 0,
                    onSelected: (_) => setState(() => _tab = 0),
                  ),
                  ChoiceChip(
                    label: Text('അധിക കോപ്പികൾ (${copies.length})'),
                    selected: _tab == 1,
                    onSelected: (_) => setState(() => _tab = 1),
                  ),
                  if (_tab == 0)
                    FilledButton.icon(
                      key: const ValueKey('fix-inflated'),
                      onPressed: _fixInflated,
                      icon: const Icon(Icons.history_rounded, size: 18),
                      label: const Text('ചരിത്രം അനുസരിച്ച് കൂടുതലുള്ളത് കുറയ്ക്കുക'),
                    ),
                  if (_tab == 0 && mismatch.isNotEmpty)
                    FilledButton.icon(
                      onPressed: () => _fixAll(mismatch),
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                      label: const Text('എല്ലാം ചരിത്രം അനുസരിച്ച് ശരിയാക്കുക'),
                    ),
                ]),
              ),
              Expanded(
                child: rows.isEmpty
                    ? const Center(child: Text('പ്രശ്നങ്ങളൊന്നുമില്ല ✓'))
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: rows.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final r = rows[i];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(r.name,
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(_tab == 0
                                ? 'ഇപ്പോൾ ${r.stock} • ചരിത്രം പ്രകാരം ${r.history} • ${r.moves} entries'
                                : 'സ്റ്റോക്ക് ${r.stock} • ചരിത്രമില്ല • ഒരേ പേരിൽ ${r.sameName} എണ്ണം കൂടി'),
                            trailing: Wrap(spacing: 4, children: [
                              if (_tab == 0)
                                TextButton(
                                  onPressed: () => setCheckedStock(r.key,
                                      r.history, 'Stock check: set to history'),
                                  child: Text('${r.history} ആക്കുക'),
                                ),
                              if (_tab == 0)
                                TextButton(
                                  onPressed: () => _count(r),
                                  child: const Text('എണ്ണം'),
                                ),
                              if (_tab == 1)
                                TextButton.icon(
                                  onPressed: () => _deleteCopy(r),
                                  icon: const Icon(Icons.delete_outline, size: 18),
                                  label: const Text('ഡിലീറ്റ്'),
                                ),
                            ]),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
