// Brand + model suggestions for the service job sheet. A built-in list of
// phones sold in India, plus every brand/model typed in earlier jobs, so the
// list grows with the shop. Type "Samsung" in Brand, then "A2" in Model ->
// Galaxy A20, A21s, A22...
import 'package:flutter/material.dart';

const Map<String, List<String>> kPhoneModels = {
  'Samsung': [
    'Galaxy A03', 'Galaxy A03s', 'Galaxy A04', 'Galaxy A04e', 'Galaxy A05',
    'Galaxy A05s', 'Galaxy A06', 'Galaxy A10', 'Galaxy A10s', 'Galaxy A11',
    'Galaxy A12', 'Galaxy A13', 'Galaxy A14', 'Galaxy A14 5G', 'Galaxy A15',
    'Galaxy A15 5G', 'Galaxy A16', 'Galaxy A20', 'Galaxy A20s', 'Galaxy A21s',
    'Galaxy A22', 'Galaxy A23', 'Galaxy A24', 'Galaxy A25', 'Galaxy A30',
    'Galaxy A30s', 'Galaxy A31', 'Galaxy A32', 'Galaxy A33', 'Galaxy A34',
    'Galaxy A35', 'Galaxy A50', 'Galaxy A50s', 'Galaxy A51', 'Galaxy A52',
    'Galaxy A52s', 'Galaxy A53', 'Galaxy A54', 'Galaxy A55', 'Galaxy A56',
    'Galaxy A70', 'Galaxy A71', 'Galaxy A72', 'Galaxy A73',
    'Galaxy M01', 'Galaxy M02', 'Galaxy M02s', 'Galaxy M04', 'Galaxy M10',
    'Galaxy M11', 'Galaxy M12', 'Galaxy M13', 'Galaxy M14', 'Galaxy M15',
    'Galaxy M20', 'Galaxy M21', 'Galaxy M30', 'Galaxy M30s', 'Galaxy M31',
    'Galaxy M31s', 'Galaxy M32', 'Galaxy M33', 'Galaxy M34', 'Galaxy M35',
    'Galaxy M51', 'Galaxy M52', 'Galaxy M53', 'Galaxy M55',
    'Galaxy F02s', 'Galaxy F12', 'Galaxy F13', 'Galaxy F14', 'Galaxy F15',
    'Galaxy F22', 'Galaxy F23', 'Galaxy F34', 'Galaxy F41', 'Galaxy F54',
    'Galaxy F62',
    'Galaxy J2', 'Galaxy J2 Pro', 'Galaxy J4', 'Galaxy J6', 'Galaxy J7',
    'Galaxy J7 Prime', 'Galaxy On5', 'Galaxy On7',
    'Galaxy S9', 'Galaxy S10', 'Galaxy S10 Lite', 'Galaxy S20 FE',
    'Galaxy S21', 'Galaxy S21 FE', 'Galaxy S21 Ultra', 'Galaxy S22',
    'Galaxy S22 Ultra', 'Galaxy S23', 'Galaxy S23 FE', 'Galaxy S23 Ultra',
    'Galaxy S24', 'Galaxy S24 FE', 'Galaxy S24 Ultra', 'Galaxy S25',
    'Galaxy S25 Ultra', 'Galaxy Note 9', 'Galaxy Note 10', 'Galaxy Note 10 Lite',
    'Galaxy Note 20', 'Galaxy Note 20 Ultra', 'Galaxy Z Flip 5',
    'Galaxy Z Flip 6', 'Galaxy Z Fold 5', 'Galaxy Z Fold 6',
    'Galaxy Tab A7', 'Galaxy Tab A8', 'Galaxy Tab A9', 'Galaxy Tab S6 Lite',
    'Galaxy Tab S9 FE',
  ],
  'Apple': [
    'iPhone 6', 'iPhone 6s', 'iPhone 6s Plus', 'iPhone 7', 'iPhone 7 Plus',
    'iPhone 8', 'iPhone 8 Plus', 'iPhone X', 'iPhone XR', 'iPhone XS',
    'iPhone XS Max', 'iPhone 11', 'iPhone 11 Pro', 'iPhone 11 Pro Max',
    'iPhone SE (2020)', 'iPhone SE (2022)', 'iPhone 12', 'iPhone 12 mini',
    'iPhone 12 Pro', 'iPhone 12 Pro Max', 'iPhone 13', 'iPhone 13 mini',
    'iPhone 13 Pro', 'iPhone 13 Pro Max', 'iPhone 14', 'iPhone 14 Plus',
    'iPhone 14 Pro', 'iPhone 14 Pro Max', 'iPhone 15', 'iPhone 15 Plus',
    'iPhone 15 Pro', 'iPhone 15 Pro Max', 'iPhone 16', 'iPhone 16 Plus',
    'iPhone 16 Pro', 'iPhone 16 Pro Max', 'iPhone 16e', 'iPhone 17',
    'iPhone 17 Pro', 'iPhone 17 Pro Max', 'iPhone Air',
    'iPad (9th gen)', 'iPad (10th gen)', 'iPad Air', 'iPad mini', 'iPad Pro',
  ],
  'Redmi': [
    'Redmi 5A', 'Redmi 6', 'Redmi 6A', 'Redmi 6 Pro', 'Redmi 7', 'Redmi 7A',
    'Redmi 8', 'Redmi 8A', 'Redmi 8A Dual', 'Redmi 9', 'Redmi 9A',
    'Redmi 9A Sport', 'Redmi 9i', 'Redmi 9 Power', 'Redmi 9 Prime',
    'Redmi 10', 'Redmi 10A', 'Redmi 10 Prime', 'Redmi 10 Power', 'Redmi 11 Prime',
    'Redmi 12', 'Redmi 12 5G', 'Redmi 12C', 'Redmi 13', 'Redmi 13 5G',
    'Redmi 13C', 'Redmi 13C 5G', 'Redmi 14C', 'Redmi A1', 'Redmi A2',
    'Redmi A3', 'Redmi A4', 'Redmi Y2', 'Redmi Y3', 'Redmi Go',
    'Redmi Note 5', 'Redmi Note 5 Pro', 'Redmi Note 6 Pro', 'Redmi Note 7',
    'Redmi Note 7 Pro', 'Redmi Note 7S', 'Redmi Note 8', 'Redmi Note 8 Pro',
    'Redmi Note 9', 'Redmi Note 9 Pro', 'Redmi Note 9 Pro Max',
    'Redmi Note 10', 'Redmi Note 10S', 'Redmi Note 10 Pro',
    'Redmi Note 10 Pro Max', 'Redmi Note 10T 5G', 'Redmi Note 11',
    'Redmi Note 11S', 'Redmi Note 11T 5G', 'Redmi Note 11 Pro',
    'Redmi Note 11 Pro+', 'Redmi Note 12', 'Redmi Note 12 5G',
    'Redmi Note 12 Pro', 'Redmi Note 12 Pro+', 'Redmi Note 13',
    'Redmi Note 13 5G', 'Redmi Note 13 Pro', 'Redmi Note 13 Pro+',
    'Redmi Note 14', 'Redmi Note 14 Pro', 'Redmi Note 14 Pro+',
    'Redmi K20', 'Redmi K20 Pro', 'Redmi K50i', 'Redmi Pad', 'Redmi Pad SE',
  ],
  'Xiaomi': [
    'Mi A1', 'Mi A2', 'Mi A3', 'Mi 10', 'Mi 10i', 'Mi 11 Lite', 'Mi 11X',
    'Mi 11X Pro', 'Xiaomi 11i', 'Xiaomi 11 Lite NE', 'Xiaomi 12 Pro',
    'Xiaomi 13 Pro', 'Xiaomi 14', 'Xiaomi 14 Civi', 'Xiaomi 14 Ultra',
    'Xiaomi 15', 'Xiaomi Pad 5', 'Xiaomi Pad 6',
  ],
  'POCO': [
    'POCO F1', 'POCO X2', 'POCO X3', 'POCO X3 Pro', 'POCO X4 Pro',
    'POCO X5', 'POCO X5 Pro', 'POCO X6', 'POCO X6 Pro', 'POCO X7',
    'POCO X7 Pro', 'POCO M2', 'POCO M2 Pro', 'POCO M3', 'POCO M3 Pro',
    'POCO M4 Pro', 'POCO M4 5G', 'POCO M5', 'POCO M6', 'POCO M6 Pro',
    'POCO M6 Plus', 'POCO M7', 'POCO M7 Pro', 'POCO C3', 'POCO C31',
    'POCO C50', 'POCO C51', 'POCO C55', 'POCO C61', 'POCO C65', 'POCO C75',
    'POCO F3 GT', 'POCO F4', 'POCO F5', 'POCO F6', 'POCO F7',
  ],
  'Vivo': [
    'Y11', 'Y12', 'Y12s', 'Y15', 'Y15s', 'Y16', 'Y17', 'Y18', 'Y19', 'Y20',
    'Y20G', 'Y21', 'Y21s', 'Y22', 'Y27', 'Y28', 'Y29', 'Y30', 'Y31', 'Y33s',
    'Y35', 'Y36', 'Y51', 'Y53s', 'Y55', 'Y56', 'Y58', 'Y73', 'Y75', 'Y91',
    'Y91i', 'Y93', 'Y95', 'Y100', 'Y200', 'Y300',
    'T1', 'T1 Pro', 'T2', 'T2x', 'T3', 'T3x', 'T3 Lite', 'T4', 'T4x',
    'V15', 'V17', 'V19', 'V20', 'V21', 'V23', 'V25', 'V27', 'V29', 'V30',
    'V40', 'V50', 'X50', 'X60', 'X70 Pro', 'X80', 'X90', 'X100', 'X200',
    'S1', 'U10', 'Z1 Pro',
  ],
  'Oppo': [
    'A3s', 'A5', 'A5s', 'A7', 'A9 2020', 'A11k', 'A12', 'A15', 'A15s', 'A16',
    'A16k', 'A17', 'A17k', 'A18', 'A31', 'A33', 'A38', 'A53', 'A54', 'A57',
    'A58', 'A59', 'A74', 'A77', 'A78', 'A79', 'A3 Pro', 'A3x', 'A5 Pro',
    'F7', 'F9', 'F11', 'F11 Pro', 'F15', 'F17', 'F17 Pro', 'F19', 'F19 Pro',
    'F21 Pro', 'F23', 'F25 Pro', 'F27', 'F27 Pro+', 'F29',
    'Reno 2', 'Reno 3 Pro', 'Reno 5 Pro', 'Reno 6', 'Reno 7', 'Reno 8',
    'Reno 8T', 'Reno 10', 'Reno 11', 'Reno 12', 'Reno 13', 'K10',
  ],
  'Realme': [
    'Realme 1', 'Realme 2', 'Realme 2 Pro', 'Realme 3', 'Realme 3 Pro',
    'Realme 5', 'Realme 5i', 'Realme 5 Pro', 'Realme 6', 'Realme 6 Pro',
    'Realme 7', 'Realme 7i', 'Realme 7 Pro', 'Realme 8', 'Realme 8i',
    'Realme 8 Pro', 'Realme 9', 'Realme 9i', 'Realme 9 Pro', 'Realme 10',
    'Realme 10 Pro', 'Realme 11', 'Realme 11x', 'Realme 11 Pro', 'Realme 12',
    'Realme 12x', 'Realme 12 Pro', 'Realme 13', 'Realme 13 Pro', 'Realme 14x',
    'Realme 14 Pro', 'Realme GT', 'Realme GT 2', 'Realme GT 6',
    'Realme C1', 'Realme C2', 'Realme C3', 'Realme C11', 'Realme C12',
    'Realme C15', 'Realme C20', 'Realme C21', 'Realme C21Y', 'Realme C25',
    'Realme C30', 'Realme C31', 'Realme C33', 'Realme C35', 'Realme C51',
    'Realme C53', 'Realme C55', 'Realme C61', 'Realme C63', 'Realme C65',
    'Realme C67', 'Realme C75', 'Realme Narzo 10', 'Realme Narzo 20',
    'Realme Narzo 30', 'Realme Narzo 50', 'Realme Narzo 50A', 'Realme Narzo 60',
    'Realme Narzo 70', 'Realme Narzo N53', 'Realme Narzo N55', 'Realme Narzo N61',
    'Realme Narzo N65', 'Realme P1', 'Realme P2 Pro', 'Realme P3',
  ],
  'OnePlus': [
    'OnePlus 6', 'OnePlus 6T', 'OnePlus 7', 'OnePlus 7T', 'OnePlus 7 Pro',
    'OnePlus 8', 'OnePlus 8T', 'OnePlus 8 Pro', 'OnePlus 9', 'OnePlus 9R',
    'OnePlus 9 Pro', 'OnePlus 10R', 'OnePlus 10 Pro', 'OnePlus 10T',
    'OnePlus 11', 'OnePlus 11R', 'OnePlus 12', 'OnePlus 12R', 'OnePlus 13',
    'OnePlus 13R', 'OnePlus Nord', 'OnePlus Nord 2', 'OnePlus Nord 2T',
    'OnePlus Nord 3', 'OnePlus Nord 4', 'OnePlus Nord CE', 'OnePlus Nord CE 2',
    'OnePlus Nord CE 2 Lite', 'OnePlus Nord CE 3', 'OnePlus Nord CE 3 Lite',
    'OnePlus Nord CE 4', 'OnePlus Nord CE 4 Lite', 'OnePlus Nord N20',
  ],
  'Motorola': [
    'Moto E5', 'Moto E6s', 'Moto E7 Plus', 'Moto E13', 'Moto E32', 'Moto E40',
    'Moto G5', 'Moto G5s Plus', 'Moto G6', 'Moto G7', 'Moto G8', 'Moto G9',
    'Moto G10', 'Moto G13', 'Moto G14', 'Moto G24', 'Moto G30', 'Moto G31',
    'Moto G32', 'Moto G34', 'Moto G35', 'Moto G40', 'Moto G45', 'Moto G52',
    'Moto G54', 'Moto G60', 'Moto G62', 'Moto G64', 'Moto G71', 'Moto G72',
    'Moto G73', 'Moto G82', 'Moto G84', 'Moto G85', 'Edge 20', 'Edge 30',
    'Edge 40', 'Edge 40 Neo', 'Edge 50', 'Edge 50 Fusion', 'Edge 50 Pro',
    'Edge 60 Fusion', 'Razr 40', 'Razr 50',
  ],
  'iQOO': [
    'iQOO 3', 'iQOO 7', 'iQOO 9', 'iQOO 11', 'iQOO 12', 'iQOO 13',
    'iQOO Neo 6', 'iQOO Neo 7', 'iQOO Neo 9 Pro', 'iQOO Neo 10R',
    'iQOO Z3', 'iQOO Z5', 'iQOO Z6', 'iQOO Z6 Lite', 'iQOO Z7', 'iQOO Z7s',
    'iQOO Z9', 'iQOO Z9x', 'iQOO Z9s', 'iQOO Z10', 'iQOO Z10x',
  ],
  'Nokia': [
    'Nokia 1', 'Nokia 2.1', 'Nokia 2.3', 'Nokia 3.1', 'Nokia 5.1 Plus',
    'Nokia 5.3', 'Nokia 6.1 Plus', 'Nokia 7.1', 'Nokia 7.2', 'Nokia C01 Plus',
    'Nokia C12', 'Nokia C20', 'Nokia C21 Plus', 'Nokia C22', 'Nokia C32',
    'Nokia G11 Plus', 'Nokia G21', 'Nokia G42', 'Nokia 105', 'Nokia 110',
    'Nokia 2660 Flip',
  ],
  'Infinix': [
    'Hot 8', 'Hot 9', 'Hot 10', 'Hot 10 Play', 'Hot 11', 'Hot 11S', 'Hot 12',
    'Hot 12 Play', 'Hot 20', 'Hot 30', 'Hot 30i', 'Hot 40i', 'Hot 50',
    'Smart 4', 'Smart 5', 'Smart 6', 'Smart 7', 'Smart 8', 'Smart 9',
    'Note 7', 'Note 10', 'Note 11', 'Note 12', 'Note 30', 'Note 40',
    'Zero 30', 'GT 20 Pro',
  ],
  'Tecno': [
    'Spark 4', 'Spark 5', 'Spark 6', 'Spark 7', 'Spark 8', 'Spark 9',
    'Spark 10', 'Spark 20', 'Spark Go', 'Spark Go 2024', 'Pop 5', 'Pop 6',
    'Pop 7', 'Pop 8', 'Pop 9', 'Camon 18', 'Camon 19', 'Camon 20',
    'Camon 30', 'Pova 2', 'Pova 3', 'Pova 5', 'Pova 6',
  ],
  'Google': [
    'Pixel 3a', 'Pixel 4a', 'Pixel 6', 'Pixel 6a', 'Pixel 6 Pro', 'Pixel 7',
    'Pixel 7a', 'Pixel 7 Pro', 'Pixel 8', 'Pixel 8a', 'Pixel 8 Pro',
    'Pixel 9', 'Pixel 9a', 'Pixel 9 Pro', 'Pixel 9 Pro XL',
  ],
  'Honor': ['Honor 8X', 'Honor 9 Lite', 'Honor 9N', 'Honor X9b', 'Honor 90'],
  'Huawei': ['P20 Lite', 'P30 Lite', 'Y9 Prime', 'Nova 3i', 'Nova 5T'],
  'Lava': [
    'Agni 2', 'Agni 3', 'Blaze', 'Blaze 2', 'Blaze 5G', 'Yuva 2', 'Yuva 3',
    'Storm', 'O2', 'Z2', 'A1',
  ],
  'Nothing': ['Phone (1)', 'Phone (2)', 'Phone (2a)', 'Phone (3a)', 'CMF Phone 1'],
  'Micromax': ['IN 1', 'IN 1b', 'IN Note 1', 'IN Note 2'],
  'Asus': ['Zenfone Max M1', 'Zenfone Max Pro M1', 'Zenfone Max Pro M2', 'ROG Phone 5'],
  'Lenovo': ['K8 Note', 'K10 Note', 'Tab M8', 'Tab M10', 'IdeaPad'],
  'HP': ['Laptop 15s', 'Pavilion', 'Victus', 'EliteBook'],
  'Dell': ['Inspiron', 'Vostro', 'Latitude'],
  'Acer': ['Aspire 3', 'Aspire 5', 'Aspire 7', 'Nitro 5', 'Extensa'],
};

/// "Samsung" + "Galaxy A20" -> "Samsung Galaxy A20"; a model that already
/// starts with the brand ("Redmi Note 12") is kept as it is.
String joinBrandModel(String brand, String model) {
  final b = brand.trim(), m = model.trim();
  if (b.isEmpty) return m;
  if (m.isEmpty) return b;
  return m.toLowerCase().startsWith(b.toLowerCase()) ? m : '$b $m';
}

/// Brands (built-in + typed before) matching [q].
List<String> brandSuggestions(String q, {Iterable<Map> jobs = const []}) {
  final all = <String>{...kPhoneModels.keys};
  for (final j in jobs) {
    final b = '${j['brand'] ?? ''}'.trim();
    if (b.isNotEmpty) all.add(b);
  }
  return _match(all, q);
}

/// Models of [brand] (built-in + typed before) matching [q]. With no brand,
/// every model is searched.
List<String> modelSuggestions(String brand, String q,
    {Iterable<Map> jobs = const []}) {
  final b = brand.trim().toLowerCase();
  final all = <String>{};
  kPhoneModels.forEach((k, v) {
    // Brand typed as a model prefix ("iphone" -> Apple, "galaxy" -> Samsung).
    if (b.isEmpty ||
        k.toLowerCase() == b ||
        v.any((m) => m.toLowerCase().startsWith(b))) {
      all.addAll(v);
    }
  });
  for (final j in jobs) {
    final jb = '${j['brand'] ?? ''}'.trim().toLowerCase();
    final m = '${j['model'] ?? ''}'.trim();
    if (m.isNotEmpty && (b.isEmpty || jb == b)) all.add(m);
  }
  return _match(all, q);
}

/// Technician names: staff list + everyone who made or did a job before, so a
/// new staff member shows up after their first job card.
List<String> technicianSuggestions(String q,
    {Iterable<Map> jobs = const [], Iterable<Map> staff = const []}) {
  final all = <String>{};
  void add(dynamic v) {
    final s = '${v ?? ''}'.trim();
    if (s.isNotEmpty && s.toLowerCase() != 'admin') all.add(s);
  }
  for (final s in staff) {
    add(s['name']);
  }
  for (final j in jobs) {
    add(j['technician']);
    add(j['createdBy']);
  }
  return _match(all, q);
}

/// Contains-match ignoring case and spaces ("a20" finds "Galaxy A20");
/// names starting with the text come first.
List<String> _match(Iterable<String> all, String q) {
  String n(String s) => s.toLowerCase().replaceAll(' ', '');
  final t = n(q);
  final w = q.trim().toLowerCase();
  int rank(String s) =>
      s.toLowerCase().split(' ').any((x) => x.startsWith(w)) ? 0 : 1;
  final hits = all.where((s) => n(s).contains(t)).toList()
    ..sort((a, b) {
      final r = rank(a) - rank(b);
      if (r != 0) return r;
      return a.length != b.length ? a.length - b.length : a.compareTo(b);
    });
  return hits.take(40).toList();
}

/// A text field with a drop-down of [options] for what is typed.
class SuggestField extends StatefulWidget {
  final TextEditingController controller;
  final List<String> Function(String text) options;
  final InputDecoration decoration;
  final TextStyle? style;
  const SuggestField({
    super.key,
    required this.controller,
    required this.options,
    required this.decoration,
    this.style,
  });

  @override
  State<SuggestField> createState() => _SuggestFieldState();
}

class _SuggestFieldState extends State<SuggestField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawAutocomplete<String>(
        textEditingController: widget.controller,
        focusNode: _focus,
        optionsBuilder: (v) => widget.options(v.text),
        fieldViewBuilder: (context, c, f, onSubmit) => TextField(
          controller: c,
          focusNode: f,
          style: widget.style,
          decoration: widget.decoration,
          onSubmitted: (_) => onSubmit(),
        ),
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260, maxWidth: 340),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  for (final o in options)
                    ListTile(dense: true, title: Text(o), onTap: () => onSelected(o)),
                ],
              ),
            ),
          ),
        ),
      );
}
