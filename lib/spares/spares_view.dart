// Spares: spare-part items and spare-shop vendors, kept apart from
// accessories (owner request 2026-12-02).
import 'package:flutter/material.dart';

import '../main.dart' show Db, ItemsView, toast;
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
        appBar: const TekAppBar(
          title: Text('സ്പെയർ പാർട്ട്സ് (Spares)'),
          bottom: TabBar(tabs: [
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
