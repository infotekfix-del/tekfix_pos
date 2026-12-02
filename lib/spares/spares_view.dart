// Spares: spare-part items and spare-shop vendors, kept apart from
// accessories (owner request 2026-12-02).
import 'package:flutter/material.dart';

import '../main.dart' show Db, ItemsView, tekM, toast;
import '../purchases/purchase_bill_service.dart';
import '../purchases/supplier_payments_screen.dart';
import '../ui/sync_status_icon.dart' show TekAppBar;
import 'spare_groups.dart';

class SparesView extends StatelessWidget {
  const SparesView({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: TekAppBar(
          title: const Text('സ്പെയർ പാർട്ട്സ് (Spares)'),
          actions: [
            Builder(
              builder: (c) => MediaQuery.sizeOf(c).width < 600
                  ? IconButton(
                      key: const ValueKey('move-items-to-spares'),
                      tooltip: 'ഐറ്റങ്ങളിൽ നിന്ന് സ്പെയറിലേക്ക് മാറ്റുക',
                      onPressed: () => pickItemsToSpares(c),
                      icon: const Icon(Icons.move_down_rounded),
                    )
                  : TextButton.icon(
                      key: const ValueKey('move-items-to-spares'),
                      onPressed: () => pickItemsToSpares(c),
                      icon: const Icon(Icons.move_down_rounded, size: 18),
                      label: const Text('ഐറ്റങ്ങളിൽ നിന്ന് മാറ്റുക'),
                    ),
            ),
          ],
          bottom: const TabBar(tabs: [
            Tab(
                icon: Icon(Icons.build_circle_outlined),
                text: 'സ്പെയർ ഐറ്റംസ്'),
            Tab(
                icon: Icon(Icons.storefront_outlined),
                text: 'സ്പെയർ വെണ്ടേഴ്സ്'),
          ]),
        ),
        body: TabBarView(
          physics: const NeverScrollableScrollPhysics(),
          children: [
            const ItemsView(initialGroup: kItemGroupSpare, embedded: true),
            SupplierPaymentsScreen(
              embedded: true,
              vendorGroup: kItemGroupSpare,
              listAction: Builder(
                builder: (c) => IconButton(
                  key: const ValueKey('pick-spare-vendors'),
                  tooltip: 'സ്പെയർ വെണ്ടേഴ്സിനെ തിരഞ്ഞെടുക്കുക',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => pickSpareVendors(c),
                  icon: const Icon(Icons.playlist_add_check_rounded,
                      size: 20, color: Color(0xFF818CF8)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Spare parts that were added as normal items: tick them to move them to
/// the spare stock (their stock count stays the same).
Future<void> pickItemsToSpares(BuildContext context) async {
  final items = [
    for (final k in Db.items.keys)
      if (Db.items.get(k) case final Map m when !isSpareItem(m))
        (k, tekM(m)),
  ]..sort((a, b) => '${a.$2['name']}'
      .toLowerCase()
      .compareTo('${b.$2['name']}'.toLowerCase()));
  final picked = <dynamic>{};
  var q = '';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final shown = items
            .where((e) =>
                '${e.$2['name']} ${e.$2['category'] ?? ''} ${e.$2['model'] ?? ''}'
                    .toLowerCase()
                    .contains(q))
            .toList();
        final allShown =
            shown.isNotEmpty && shown.every((e) => picked.contains(e.$1));
        return AlertDialog(
          title: const Text('സ്പെയറിലേക്ക് മാറ്റുക (Move to Spares)'),
          content: SizedBox(
            width: 480,
            height: 520,
            child: Column(children: [
              const Text(
                  'നോർമൽ ഐറ്റങ്ങളിൽ ചേർത്ത സ്പെയർ പാർട്ടുകൾ തിരഞ്ഞെടുക്കുക. സ്റ്റോക്ക് അതുപോലെ തന്നെ സ്പെയറിലേക്ക് മാറും.',
                  style: TextStyle(fontSize: 12.5)),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('move-spares-search'),
                autofocus: true,
                decoration: const InputDecoration(
                    hintText: 'പേര് / മോഡൽ / വിഭാഗം തിരയുക',
                    prefixIcon: Icon(Icons.search)),
                onChanged: (v) => set(() => q = v.trim().toLowerCase()),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: allShown,
                title: Text('കാണുന്നവ എല്ലാം (${shown.length})'),
                onChanged: (on) => set(() => on == true
                    ? picked.addAll(shown.map((e) => e.$1))
                    : picked.removeAll(shown.map((e) => e.$1))),
              ),
              const Divider(height: 1),
              Expanded(
                child: shown.isEmpty
                    ? const Center(child: Text('ഐറ്റങ്ങൾ ഇല്ല'))
                    : ListView(children: [
                        for (final (k, m) in shown)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: picked.contains(k),
                            title: Text('${m['name']}',
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text([
                              if ('${m['category'] ?? ''}'.isNotEmpty)
                                '${m['category']}',
                              'Stock ${m['stock'] ?? 0}',
                            ].join(' • ')),
                            onChanged: (on) => set(() =>
                                on == true ? picked.add(k) : picked.remove(k)),
                          ),
                      ]),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('റദ്ദാക്കുക')),
            FilledButton(
                onPressed:
                    picked.isEmpty ? null : () => Navigator.pop(ctx, true),
                child: Text('${picked.length} എണ്ണം മാറ്റുക')),
          ],
        );
      },
    ),
  );
  if (ok != true || picked.isEmpty) return;
  await setItemsSpare(picked, true);
  if (context.mounted) {
    toast(context, '${picked.length} ഐറ്റങ്ങൾ സ്പെയറിലേക്ക് മാറ്റി');
  }
}

/// Tick which suppliers are spare-parts shops.
Future<void> pickSpareVendors(BuildContext context) async {
  final vendors = PurchaseBillService.instance.getVendors();
  final picked = <dynamic>{
    for (final v in vendors)
      if (Db.parties.get(v['key']) case final Map p when isSpareVendor(p))
        v['key'],
  };
  final before = {...picked};
  var q = '';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final shown = vendors
            .where((v) => '${v['name']}'.toLowerCase().contains(q))
            .toList();
        return AlertDialog(
          title: const Text('സ്പെയർ വെണ്ടേഴ്സ് (Spare vendors)'),
          content: SizedBox(
            width: 420,
            height: 460,
            child: Column(children: [
              TextField(
                decoration: const InputDecoration(
                    hintText: 'തിരയുക', prefixIcon: Icon(Icons.search)),
                onChanged: (v) => set(() => q = v.trim().toLowerCase()),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: vendors.isEmpty
                    ? const Center(child: Text('സപ്ലയർമാർ ഇല്ല'))
                    : ListView(children: [
                        for (final v in shown)
                          CheckboxListTile(
                            dense: true,
                            value: picked.contains(v['key']),
                            title: Text('${v['name']}'),
                            subtitle: '${v['phone']}'.isEmpty
                                ? null
                                : Text('${v['phone']}'),
                            onChanged: (on) => set(() => on == true
                                ? picked.add(v['key'])
                                : picked.remove(v['key'])),
                          ),
                      ]),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('റദ്ദാക്കുക')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('സേവ്')),
          ],
        );
      },
    ),
  );
  if (ok != true) return;
  for (final v in vendors) {
    final k = v['key'];
    if (picked.contains(k) != before.contains(k)) {
      await setVendorSpare(k, picked.contains(k));
    }
  }
  if (context.mounted) toast(context, '${picked.length} സ്പെയർ വെണ്ടേഴ്സ്');
}
