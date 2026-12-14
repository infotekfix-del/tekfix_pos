import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../main.dart'
    show Db, dtFormat, rs, showItemForm, toast;
import 'purchase_bill_service.dart' show PurchaseBillService;

/// Faulty goods sent back to a vendor for replacement (RMA). No cash ever
/// moves: the vendor balance changes by the price difference when a
/// different product comes back, or by the full amount when the vendor
/// deducts it from our bill instead of sending anything back.
const String boxVendorReturns = 'tek_vendor_returns';

class VendorReturnService {
  static Box get _box => Hive.box(boxVendorReturns);

  static void _ownerOnly() {
    if (!PurchaseBillService.isCallerOwner()) {
      throw StateError('Owner permission required (ഉടമസ്ഥന്റെ അനുമതി ആവശ്യമാണ്)');
    }
  }

  static Future<void> _addStock(dynamic itemKey, int delta, String reason) async {
    final m = Map<String, dynamic>.from(Db.items.get(itemKey) as Map);
    final old = (m['stock'] as num?)?.toInt() ?? 0;
    m['stock'] = old + delta;
    await Db.items.put(itemKey, m);
    await Db.stockMove(itemKey, '${m['name'] ?? 'Item'}', delta, reason);
  }

  /// Sends [qty] of a faulty item to the vendor. Stock goes down, the vendor
  /// balance does not change. Returns the Hive key of the new return.
  static Future<dynamic> send({
    required dynamic vendorKey,
    required dynamic itemKey,
    required int qty,
    required String complaint,
  }) async {
    _ownerOnly();
    if (qty <= 0) throw ArgumentError('Qty must be at least 1');
    final vendor = Db.parties.get(vendorKey);
    final item = Db.items.get(itemKey);
    if (vendor is! Map) throw ArgumentError('Vendor not found');
    if (item is! Map) throw ArgumentError('Item not found');
    final stock = (item['stock'] as num?)?.toInt() ?? 0;
    if (qty > stock) {
      throw ArgumentError('Only $stock in stock (സ്റ്റോക്കിൽ $stock മാത്രം)');
    }
    await _addStock(itemKey, -qty, 'Sent to vendor (RMA) ${vendor['name'] ?? ''}');
    final key = await _box.add({
      'date': DateTime.now().toIso8601String(),
      'vendorKey': vendorKey,
      'vendorId': Db.uidAt(Db.parties, vendorKey),
      'vendorName': '${vendor['name'] ?? ''}',
      'itemKey': itemKey,
      'itemId': Db.uidAt(Db.items, itemKey),
      'itemName': '${item['name'] ?? ''}',
      'qty': qty,
      'unitCost': (item['costPrice'] as num?)?.toDouble() ?? 0.0,
      'complaint': complaint.trim(),
      'status': 'Pending',
    });
    await Db.logAction(
        action: 'Vendor Return Sent', entity: 'VendorReturn', entityId: '$key');
    return key;
  }

  /// Marks a pending return as received. Same product back when
  /// [newItemKey] is null; otherwise [newPrice] (per unit) is compared with
  /// the original cost and the difference is posted to the vendor balance.
  /// With [credit] nothing comes back: the vendor cut that amount from our
  /// bill, so it comes off what we owe and stock stays as it is.
  /// Returns that difference (positive = we owe the vendor more).
  static Future<double> receive(dynamic returnKey,
      {dynamic newItemKey, double? newPrice, double? credit}) async {
    _ownerOnly();
    final rec = Map<String, dynamic>.from(_box.get(returnKey) as Map);
    if (rec['status'] != 'Pending') throw StateError('Already received');
    final qty = (rec['qty'] as num).toInt();
    final itemKey = newItemKey ?? Db.refKey(Db.items, rec, 'itemKey', 'itemId');
    if (credit == null && (itemKey == null || Db.items.get(itemKey) is! Map)) {
      throw ArgumentError('Item not found');
    }
    var diff = 0.0;
    if (credit != null) {
      if (credit <= 0) throw ArgumentError('Enter the amount deducted');
      diff = -(credit * 100).roundToDouble() / 100;
      rec['credit'] = -diff;
    } else if (newItemKey != null) {
      if (newPrice == null || newPrice < 0) {
        throw ArgumentError('Enter the replacement price');
      }
      final cost = (rec['unitCost'] as num?)?.toDouble() ?? 0.0;
      diff = ((newPrice - cost) * qty * 100).roundToDouble() / 100;
      final item = Db.items.get(newItemKey) as Map;
      rec['replacementItemKey'] = newItemKey;
      rec['replacementItemId'] = Db.uidAt(Db.items, newItemKey);
      rec['replacementItemName'] = '${item['name'] ?? ''}';
      rec['replacementPrice'] = newPrice;
      rec['diff'] = diff;
    }
    if (credit == null) {
      await _addStock(
          itemKey, qty, 'Received from vendor (RMA) ${rec['vendorName']}');
    }
    // Supplier balance is negative while we owe (same as purchase bills).
    if (diff != 0) {
      await Db.adjustParty(
          Db.refKey(Db.parties, rec, 'vendorKey', 'vendorId'), -diff);
    }
    rec['status'] = 'Received';
    rec['receivedDate'] = DateTime.now().toIso8601String();
    await _box.put(returnKey, rec);
    await Db.logAction(
        action: 'Vendor Return Received',
        entity: 'VendorReturn',
        entityId: '$returnKey',
        newValue: {'diff': diff});
    return diff;
  }
}

class VendorReturnScreen extends StatelessWidget {
  const VendorReturnScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Vendor Return (വെണ്ടർ റിട്ടേൺ)'),
          bottom: const TabBar(tabs: [
            Tab(text: 'Pending (കാത്തിരിക്കുന്നു)'),
            Tab(text: 'Received (തിരികെ കിട്ടി)'),
          ]),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _sendDialog(context),
          icon: const Icon(Icons.outbox_rounded),
          label: const Text('Send to Vendor'),
        ),
        body: ValueListenableBuilder(
          valueListenable: Hive.box(boxVendorReturns).listenable(),
          builder: (context, Box box, _) {
            final all = box.toMap().entries
                .where((e) => e.value is Map)
                .toList()
                .reversed
                .toList();
            Widget list(String status) {
              final rows = all.where((e) => e.value['status'] == status).toList();
              if (rows.isEmpty) {
                return const Center(child: Text('Nothing here'));
              }
              return ListView.separated(
                padding: const EdgeInsets.only(bottom: 80),
                itemCount: rows.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final r = rows[i].value as Map;
                  final diff = (r['diff'] as num?)?.toDouble() ?? 0;
                  final back = r['credit'] != null
                      ? '\nബില്ലിൽ കുറച്ചു: ${rs(r['credit'] as num)}'
                      : r['replacementItemName'] != null
                      ? '\nGot: ${r['replacementItemName']} @ ${rs(r['replacementPrice'] as num)}'
                          '${diff == 0 ? '' : ' • diff ${diff > 0 ? '+' : ''}${rs(diff)}'}'
                      : (status == 'Received' ? '\nGot: same product' : '');
                  return ListTile(
                    title: Text('${r['itemName']} × ${r['qty']} → ${r['vendorName']}'),
                    subtitle: Text(
                        '${dtFormat.format(DateTime.parse(r['date']))} • ${r['complaint']}$back'),
                    isThreeLine: back.isNotEmpty,
                    trailing: status == 'Pending'
                        ? FilledButton(
                            onPressed: () =>
                                _receiveDialog(context, rows[i].key, r),
                            child: const Text('Receive'))
                        : null,
                  );
                },
              );
            }

            return TabBarView(children: [list('Pending'), list('Received')]);
          },
        ),
      ),
    );
  }
}

Future<void> _run(BuildContext ctx, Future<void> Function() action) async {
  try {
    await action();
    if (ctx.mounted) Navigator.pop(ctx);
  } catch (e) {
    if (ctx.mounted) toast(ctx, '$e', error: true);
  }
}

Widget _itemPicker(void Function(dynamic key) onPick) => Autocomplete<MapEntry>(
      optionsBuilder: (v) {
        final q = v.text.toLowerCase();
        return Db.items.toMap().entries.where((e) =>
            e.value is Map &&
            '${e.value['name']}'.toLowerCase().contains(q));
      },
      displayStringForOption: (e) =>
          '${e.value['name']} (stock ${e.value['stock'] ?? 0})',
      onSelected: (e) => onPick(e.key),
      fieldViewBuilder: (context, c, f, _) => TextField(
          controller: c,
          focusNode: f,
          decoration: const InputDecoration(labelText: 'Item (സാധനം) *')),
    );

Future<void> _sendDialog(BuildContext context) async {
  final vendors = Db.parties.toMap().entries
      .where((e) => e.value is Map && e.value['type'] == 'Supplier')
      .toList();
  dynamic vendorKey, itemKey;
  final qty = TextEditingController(text: '1');
  final complaint = TextEditingController();
  await showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Send faulty item to vendor'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<dynamic>(
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Vendor (വെണ്ടർ) *'),
            items: [
              for (final v in vendors)
                DropdownMenuItem(value: v.key, child: Text('${v.value['name']}')),
            ],
            onChanged: (v) => vendorKey = v,
          ),
          _itemPicker((k) => itemKey = k),
          TextField(
              controller: qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Qty *')),
          TextField(
              controller: complaint,
              decoration:
                  const InputDecoration(labelText: 'Complaint (പരാതി) *')),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => _run(ctx, () async {
            if (vendorKey == null || itemKey == null) {
              throw ArgumentError('Pick vendor and item');
            }
            if (complaint.text.trim().isEmpty) {
              throw ArgumentError('Enter the complaint');
            }
            await VendorReturnService.send(
                vendorKey: vendorKey,
                itemKey: itemKey,
                qty: int.tryParse(qty.text.trim()) ?? 0,
                complaint: complaint.text);
          }),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

Future<void> _receiveDialog(BuildContext context, dynamic key, Map r) async {
  var mode = 'same';
  dynamic newItemKey;
  final price = TextEditingController();
  final qty = (r['qty'] as num?) ?? 0;
  final amount = TextEditingController(
      text: (((r['unitCost'] as num?) ?? 0) * qty).toStringAsFixed(0));
  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text('Receive: ${r['itemName']} × ${r['qty']}'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<String>(
              segments: const [
                // Short labels: three segments must fit a phone dialog.
                ButtonSegment(value: 'same', label: Text('Same')),
                ButtonSegment(value: 'other', label: Text('Other item')),
                ButtonSegment(value: 'cash', label: Text('Cash cut')),
              ],
              selected: {mode},
              onSelectionChanged: (s) => setD(() => mode = s.first),
            ),
            if (mode == 'cash')
              TextField(
                controller: amount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Amount deducted (കുറച്ച തുക ₹) *',
                    helperText:
                        'Vendor-ന് കൊടുക്കാനുള്ളതിൽ നിന്ന് കുറയും. Stock മാറില്ല.'),
              ),
            if (mode == 'other') ...[
              _itemPicker((k) => newItemKey = k),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => showItemForm(ctx),
                  icon: const Icon(Icons.add),
                  label: const Text('New item'),
                ),
              ),
              TextField(
                controller: price,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    labelText: 'New product price per unit (₹) *',
                    helperText:
                        'Old cost ${rs((r['unitCost'] as num?) ?? 0)} — difference goes to vendor account'),
              ),
            ],
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => _run(ctx, () async {
              if (mode == 'cash') {
                final c = double.tryParse(amount.text.trim());
                if (c == null) throw ArgumentError('Enter the amount deducted');
                await VendorReturnService.receive(key, credit: c);
                return;
              }
              final other = mode == 'other';
              if (other && newItemKey == null) {
                throw ArgumentError('Pick the new item');
              }
              await VendorReturnService.receive(key,
                  newItemKey: other ? newItemKey : null,
                  newPrice: other ? double.tryParse(price.text.trim()) : null);
            }),
            child: const Text('Received'),
          ),
        ],
      ),
    ),
  );
}
