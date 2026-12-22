// Model Finder: type a phone model, see which other models take the same
// tempered glass and the same pouch (back cover). Data is bundled in
// assets/compat (shop-published compatibility lists, see the file headers);
// it is separate from stock on purpose.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

/// One group of models that share a glass or a pouch.
/// kind: 'N' normal glass, 'B' borderless glass, 'V' UV glass,
/// 'U' universal (approx) glass,
/// 'P' pouch.
class CompatGroup {
  final String kind;
  final List<String> models;
  const CompatGroup(this.kind, this.models);
}

/// Lower-case, brand aliases merged, punctuation dropped:
/// "Xiaomi Redmi Note 9 Pro+" -> "redmi note 9 pro plus".
String normModel(String s) {
  var t = s.toLowerCase().replaceAll('+', ' plus ');
  t = t.replaceAll(RegExp(r'[^a-z0-9 ]'), ' ');
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  for (final (a, b) in const [
    ('xiaomi redmi ', 'redmi '),
    ('xiaomi poco ', 'poco '),
    ('mi redmi ', 'redmi '),
    ('vivo iqoo ', 'iqoo '),
    ('vivo iq00 ', 'iqoo '),
    ('iq00 ', 'iqoo '),
    ('samsung galaxy ', 'samsung '),
    ('motorola ', 'moto '),
    ('viv ', 'vivo '),
    ('inifinix ', 'infinix '),
    ('realme norzo ', 'realme narzo '),
    ('apple iphone ', 'iphone '),
  ]) {
    if (t.startsWith(a)) t = b + t.substring(a.length);
  }
  return t;
}

class CompatData {
  final List<CompatGroup> groups;
  CompatData(this.groups);

  /// glass.txt: "<N|V|U>\t<model> | <model>..."; pouch.txt: "<model> | ...".
  /// Lines starting with # are comments.
  factory CompatData.parse(String glass, String pouch) {
    List<String> split(String s) => [
          for (final m in s.split('|'))
            if (m.trim().isNotEmpty) m.trim()
        ];
    final out = <CompatGroup>[];
    for (final l in glass.split('\n')) {
      final t = l.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      final i = t.indexOf('\t');
      if (i < 0) continue;
      out.add(CompatGroup(t.substring(0, i), split(t.substring(i + 1))));
    }
    for (final l in pouch.split('\n')) {
      final t = l.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      out.add(CompatGroup('P', split(t)));
    }
    return CompatData(out);
  }

  static Future<CompatData>? _loading;
  static Future<CompatData> load() => _loading ??= () async {
        final g = await rootBundle.loadString('assets/compat/glass.txt');
        final p = await rootBundle.loadString('assets/compat/pouch.txt');
        return CompatData.parse(g, p);
      }();

  /// Every distinct model name (first spelling wins), keyed by [normModel].
  late final Map<String, String> models = {
    for (final g in groups)
      for (final m in g.models) normModel(m): m,
  }..removeWhere((k, _) => k.isEmpty);

  /// Models matching [query]: every typed word must start a word of the
  /// model. Exact match first, then shorter names.
  List<String> search(String query, {int limit = 40}) {
    final q = normModel(query).split(' ').where((w) => w.isNotEmpty).toList();
    if (q.isEmpty) return const [];
    final hits = <String>[];
    for (final k in models.keys) {
      final words = k.split(' ');
      // A word without a brand (e.g. "5i") may match any word of the model.
      if (q.every((w) => words.any((x) => x.startsWith(w)))) hits.add(k);
    }
    final exact = normModel(query);
    hits.sort((a, b) {
      if (a == exact) return -1;
      if (b == exact) return 1;
      final c = a.length.compareTo(b.length);
      return c != 0 ? c : a.compareTo(b);
    });
    return [for (final k in hits.take(limit)) models[k]!];
  }

  /// Groups of [kinds] that contain [model].
  List<CompatGroup> groupsFor(String model, Set<String> kinds) {
    final n = normModel(model);
    return [
      for (final g in groups)
        if (kinds.contains(g.kind) && g.models.any((m) => normModel(m) == n)) g
    ];
  }

  /// The other models of [found] groups, without [model] itself, A to Z.
  static List<String> others(String model, List<CompatGroup> found) {
    final n = normModel(model);
    final seen = <String, String>{};
    for (final g in found) {
      for (final m in g.models) {
        final k = normModel(m);
        if (k != n) seen.putIfAbsent(k, () => m);
      }
    }
    return seen.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }
}

class ModelFinderScreen extends StatefulWidget {
  const ModelFinderScreen({super.key});

  @override
  State<ModelFinderScreen> createState() => _ModelFinderScreenState();
}

class _ModelFinderScreenState extends State<ModelFinderScreen> {
  final _q = TextEditingController();
  String? _picked;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('മോഡൽ ഫൈൻഡർ (Glass / Pouch)')),
      body: FutureBuilder<CompatData>(
        future: CompatData.load(),
        builder: (context, snap) {
          final data = snap.data;
          if (data == null) {
            return Center(
                child: snap.hasError
                    ? Text('ലിസ്റ്റ് തുറക്കാൻ പറ്റിയില്ല: ${snap.error}')
                    : const CircularProgressIndicator());
          }
          final hits = _picked == null ? data.search(_q.text) : const <String>[];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                key: const ValueKey('model-finder-search'),
                controller: _q,
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  labelText: 'മോഡൽ അടിക്കുക (eg: Realme 5, iPhone 13, A15)',
                  border: const OutlineInputBorder(),
                  suffixIcon: _q.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() {
                                _q.clear();
                                _picked = null;
                              })),
                ),
                onChanged: (_) => setState(() => _picked = null),
              ),
              const SizedBox(height: 8),
              if (_picked == null && _q.text.trim().isNotEmpty && hits.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('ഈ മോഡൽ ലിസ്റ്റിൽ ഇല്ല'),
                ),
              for (final m in hits)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.phone_android_rounded),
                  title: Text(m),
                  onTap: () => setState(() {
                    _picked = m;
                    _q.text = m;
                    FocusScope.of(context).unfocus();
                  }),
                ),
              if (_picked != null) ..._result(context, data, _picked!),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _result(BuildContext context, CompatData d, String model) {
    final exact = d.groupsFor(model, const {'N'});
    final uv = d.groupsFor(model, const {'V'});
    final border = d.groupsFor(model, const {'B'});
    final uni = d.groupsFor(model, const {'U'});
    final pouch = d.groupsFor(model, const {'P'});
    return [
      Text(model, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 4),
      const Text('ലിസ്റ്റ് കടകൾ പ്രസിദ്ധീകരിച്ചതാണ്: വിൽക്കുന്നതിന് മുമ്പ് ഒത്തുനോക്കുക',
          style: TextStyle(fontSize: 12)),
      const SizedBox(height: 12),
      _Section(
          icon: Icons.smartphone_rounded,
          title: 'ടെമ്പേർഡ് ഗ്ലാസ് – ഇതേ ഗ്ലാസ് പറ്റുന്നവ',
          found: exact.isNotEmpty,
          models: CompatData.others(model, exact)),
      if (border.isNotEmpty)
        _Section(
            icon: Icons.crop_free_rounded,
            title: 'Borderless ഗ്ലാസ് – ഇതേ ഗ്ലാസ് പറ്റുന്നവ',
            found: true,
            models: CompatData.others(model, border)),
      if (uv.isNotEmpty)
        _Section(
            icon: Icons.light_mode_rounded,
            title: 'UV ഗ്ലാസ് – ഇതേ ഗ്ലാസ് പറ്റുന്നവ',
            found: true,
            models: CompatData.others(model, uv)),
      if (uni.isNotEmpty)
        _Section(
            icon: Icons.all_inclusive_rounded,
            title: 'Universal / Combo ഗ്ലാസ് (ഏകദേശം പറ്റും)',
            found: true,
            models: CompatData.others(model, uni),
            collapsed: true),
      _Section(
          icon: Icons.phone_iphone_rounded,
          title: 'പൗച്ച് (Back cover) – ഇതേ പൗച്ച് പറ്റുന്നവ',
          found: pouch.isNotEmpty,
          models: CompatData.others(model, pouch)),
    ];
  }
}

class _Section extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool found;
  final List<String> models;
  final bool collapsed;
  const _Section(
      {required this.icon,
      required this.title,
      required this.found,
      required this.models,
      this.collapsed = false});

  @override
  Widget build(BuildContext context) {
    final body = !found
        ? const Text('ലിസ്റ്റിൽ ഇല്ല (ഈ മോഡലിന് സ്വന്തം ഐറ്റം വേണം)')
        : models.isEmpty
            ? const Text('ഈ മോഡലിന് മാത്രം (വേറെ മോഡൽ ഇല്ല)')
            : Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in models)
                  Chip(label: Text(m), visualDensity: VisualDensity.compact)
              ]);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: collapsed
          ? ExpansionTile(
              leading: Icon(icon),
              title: Text('$title (${models.length})'),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              children: [Align(alignment: Alignment.centerLeft, child: body)],
            )
          : Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Icon(icon, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(title,
                            style: const TextStyle(fontWeight: FontWeight.w700))),
                  ]),
                  const SizedBox(height: 8),
                  body,
                ],
              ),
            ),
    );
  }
}
