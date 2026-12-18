// Spare parts (bought from spare shops) are kept apart from accessories:
// items carry itemGroup 'Spare' / 'Accessory', suppliers vendorGroup 'Spare'.
import '../main.dart' show Db, tekM;

const kItemGroupSpare = 'Spare';
const kItemGroupAccessory = 'Accessory';

/// Item is a spare part. Items never marked count as spares when their
/// category says so ("Spare", "Spares / Display" ...).
bool isSpareItem(Map it) {
  final g = '${it['itemGroup'] ?? ''}'.trim();
  if (g.isNotEmpty) return g == kItemGroupSpare;
  return '${it['category'] ?? ''}'.toLowerCase().contains('spare');
}

/// Supplier is a spare-parts shop.
bool isSpareVendor(Map p) => p['vendorGroup'] == kItemGroupSpare;

/// Marks items as spare parts or accessories.
Future<void> setItemsSpare(Iterable<dynamic> keys, bool spare) async {
  for (final k in keys) {
    final raw = Db.items.get(k);
    if (raw is! Map) continue;
    await Db.items.put(k, {
      ...tekM(raw),
      'itemGroup': spare ? kItemGroupSpare : kItemGroupAccessory,
    });
  }
}

/// Marks a supplier as a spare-parts vendor (or not).
Future<void> setVendorSpare(dynamic key, bool spare) async {
  final raw = Db.parties.get(key);
  if (raw is! Map) return;
  final m = tekM(raw);
  if (spare) {
    m['vendorGroup'] = kItemGroupSpare;
  } else {
    m.remove('vendorGroup');
  }
  await Db.parties.put(key, m);
}

/// Fields for an item created on [vendorKey]'s purchase bill.
Map<String, dynamic> spareGroupFor(dynamic vendorKey) {
  final v = vendorKey == null ? null : Db.parties.get(Db.partyKey(vendorKey));
  return v is Map && isSpareVendor(v)
      ? const {'itemGroup': kItemGroupSpare}
      : const {};
}
