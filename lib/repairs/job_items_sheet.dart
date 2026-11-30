// ============================================================================
// TEKFIX ERP - "ADD ITEMS TO JOB" SHEET (PC and staff phone)
// Search stock items or write an outside part, set qty / price, see what the
// customer will pay, save on the job. Billing later pre-fills these items.
// ============================================================================

import 'package:flutter/material.dart';

import '../main.dart' show toast;
import '../pos/pos_models.dart';
import '../pos/pos_service.dart';
import '../staff/staff_price_lookup.dart' show searchPriceItems;
import '../staff/staff_ui.dart';
import '../theme/tek_tokens.dart';
import 'job_items.dart';

/// Opens the sheet. Returns true when items were saved.
Future<bool> showJobItemsSheet(
  BuildContext context, {
  required String shopId,
  required String jobId,
  dynamic hiveKey,
  required Map<String, dynamic> job,
  required String staffName,
  List<PosItem>? catalog, // tests
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: TekColors.bgMain,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 640),
      child: _JobItemsSheet(
        shopId: shopId,
        jobId: jobId,
        hiveKey: hiveKey,
        job: job,
        staffName: staffName,
        catalog: catalog,
      ),
    ),
  );
  return saved == true;
}

class _JobItemsSheet extends StatefulWidget {
  final String shopId;
  final String jobId;
  final dynamic hiveKey;
  final Map<String, dynamic> job;
  final String staffName;
  final List<PosItem>? catalog;
  const _JobItemsSheet({
    required this.shopId,
    required this.jobId,
    required this.hiveKey,
    required this.job,
    required this.staffName,
    this.catalog,
  });

  @override
  State<_JobItemsSheet> createState() => _JobItemsSheetState();
}

class _JobItemsSheetState extends State<_JobItemsSheet> {
  late final List<JobItem> _items = jobItemsOf(widget.job);
  late final List<PosItem> _catalog =
      widget.catalog ?? PosService.instance.getCatalogItems();
  final _search = TextEditingController();
  String _q = '';
  bool _saving = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _addStock(PosItem it) {
    setState(() {
      final i = _items.indexWhere((e) => e.itemId == it.id);
      if (i >= 0) {
        _items[i].quantity++;
      } else {
        _items.add(JobItem(
            itemId: it.id,
            name: it.name,
            category: it.category,
            unitPrice: it.sellingPrice));
      }
      _search.clear();
      _q = '';
    });
    FocusScope.of(context).unfocus();
  }

  Future<void> _addCustom() async {
    final name = TextEditingController(text: _q);
    final price = TextEditingController();
    final qty = TextEditingController(text: '1');
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          backgroundColor: TekColors.bgCard,
          title: const Text('പുറത്തുനിന്ന് / മറ്റ് ഐറ്റം',
              style: TextStyle(color: TekColors.textPrimary)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              key: const ValueKey('job-item-custom-name'),
              controller: name,
              autofocus: true,
              style: staffText,
              decoration: staffInput('ഐറ്റത്തിന്റെ പേര്',
                  hint: 'ഉദാ: Display combo (outside)'),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                flex: 2,
                child: TextField(
                  key: const ValueKey('job-item-custom-price'),
                  controller: price,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: staffText,
                  decoration: staffInput('വില', prefix: '₹ ', error: err),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: qty,
                  keyboardType: TextInputType.number,
                  style: staffText,
                  decoration: staffInput('എണ്ണം'),
                ),
              ),
            ]),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('റദ്ദാക്കുക')),
            FilledButton(
              key: const ValueKey('job-item-custom-add'),
              onPressed: () {
                final p = double.tryParse(price.text.trim()) ?? -1;
                if (name.text.trim().isEmpty || p < 0) {
                  set(() => err = 'പേരും വിലയും നൽകുക');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('ചേർക്കുക'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() {
      _items.add(JobItem(
        name: name.text.trim(),
        quantity: (int.tryParse(qty.text.trim()) ?? 1).clamp(1, 999),
        unitPrice: double.tryParse(price.text.trim()) ?? 0,
      ));
      _search.clear();
      _q = '';
    });
  }

  Future<void> _editPrice(JobItem e) async {
    final c = TextEditingController(
        text: e.unitPrice == e.unitPrice.roundToDouble()
            ? e.unitPrice.toStringAsFixed(0)
            : e.unitPrice.toStringAsFixed(2));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: TekColors.bgCard,
        title: Text(e.name, style: const TextStyle(color: TekColors.textPrimary)),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: staffText,
          decoration: staffInput('വില (ഒന്നിന്)', prefix: '₹ '),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('റദ്ദാക്കുക')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, double.tryParse(c.text.trim())),
              child: const Text('ശരി')),
        ],
      ),
    );
    if (v != null && v >= 0) setState(() => e.unitPrice = v);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await saveJobItems(
        shopId: widget.shopId,
        jobId: widget.jobId,
        hiveKey: widget.hiveKey,
        fallbackJob: widget.job,
        items: _items,
        staffName: widget.staffName,
      );
      if (!mounted) return;
      toast(context, 'ജോബ് #${widget.jobId}: ${_items.length} ഐറ്റം സേവ് ചെയ്തു');
      Navigator.pop(context, true);
    } catch (e) {
      setState(() => _saving = false);
      if (mounted) {
        toast(context, '$e'.replaceFirst('Bad state: ', ''), error: true);
      }
    }
  }

  Widget _line(String k, String v, {Color? color, bool big = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(
              child: Text(k,
                  style: TextStyle(
                      color: big
                          ? TekColors.textPrimary
                          : TekColors.textSecondary,
                      fontWeight: big ? FontWeight.w700 : FontWeight.normal))),
          Text(v,
              style: TextStyle(
                  color: color ?? TekColors.textPrimary,
                  fontSize: big ? 20 : 14,
                  fontWeight: big ? FontWeight.w800 : FontWeight.w600)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final results =
        _q.isEmpty ? const <PosItem>[] : searchPriceItems(_catalog, _q).take(6).toList();
    final est = (widget.job['estimatedCost'] as num?)?.toDouble() ?? 0;
    final adv = (widget.job['advance'] as num?)?.toDouble() ?? 0;
    final itemsTotal = jobItemsTotal(_items);
    final collect = jobAmountToCollect(widget.job, _items);
    final sub = [
      '#${widget.jobId}',
      '${widget.job['customerName'] ?? ''}',
      '${widget.job['brandModel'] ?? ''}',
    ].where((e) => e.trim().isNotEmpty && e != '#').join(' • ');

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.9,
        maxChildSize: 0.95,
        minChildSize: 0.5,
        builder: (context, scroll) => Column(children: [
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              children: [
                Row(children: [
                  const Expanded(
                    child: Text('ജോബിലേക്ക് ഐറ്റം ചേർക്കുക',
                        style: TextStyle(
                            color: TekColors.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                      onPressed: () => Navigator.pop(context, false),
                      icon: const Icon(Icons.close_rounded,
                          color: TekColors.textSecondary)),
                ]),
                Text(sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: TekColors.textMuted)),
                const SizedBox(height: 4),
                const Text(
                    'കസ്റ്റമർ വരുമ്പോൾ ബില്ലിൽ ഇവ തനിയെ വരും. സ്റ്റോക്ക് ബില്ല് ചെയ്യുമ്പോൾ മാത്രം കുറയും.',
                    style: TextStyle(color: TekColors.textMuted, fontSize: 12)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('job-item-search'),
                      controller: _search,
                      style: staffText,
                      onChanged: (v) => setState(() => _q = v.trim()),
                      decoration: staffInput('സ്റ്റോക്കിൽ തിരയുക',
                          icon: Icons.search_rounded,
                          hint: 'പേര്, മോഡൽ, ബാർകോഡ്'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    key: const ValueKey('job-item-custom'),
                    tooltip: 'പുറത്തുനിന്ന് / മറ്റ് ഐറ്റം',
                    onPressed: _addCustom,
                    icon: const Icon(Icons.edit_note_rounded),
                  ),
                ]),
                if (_q.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  for (final it in results)
                    ListTile(
                      key: ValueKey('job-item-result-${it.id}'),
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                      leading: const Icon(Icons.inventory_2_outlined,
                          color: TekColors.info),
                      title: Text(it.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: staffText),
                      subtitle: Text(
                          it.isOutOfStock ? 'സ്റ്റോക്കില്ല' : 'സ്റ്റോക്ക്: ${it.stock}',
                          style: TextStyle(
                              color: it.isOutOfStock
                                  ? TekColors.error
                                  : TekColors.textMuted,
                              fontSize: 12)),
                      trailing: Text(staffRs(it.sellingPrice),
                          style: const TextStyle(
                              color: TekColors.success,
                              fontWeight: FontWeight.w800)),
                      onTap: () => _addStock(it),
                    ),
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    leading: const Icon(Icons.add_circle_outline_rounded,
                        color: TekColors.warning),
                    title: Text(
                        results.isEmpty
                            ? '"$_q" സ്റ്റോക്കിൽ ഇല്ല – പുറത്തുനിന്ന് ചേർക്കുക'
                            : 'പുറത്തുനിന്ന് / മറ്റ് ഐറ്റം ചേർക്കുക',
                        style: const TextStyle(color: TekColors.warning)),
                    onTap: _addCustom,
                  ),
                  const Divider(color: TekColors.border),
                ],
                const SizedBox(height: 8),
                if (_items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text('ഐറ്റം ഒന്നും ചേർത്തിട്ടില്ല',
                          style: TextStyle(color: TekColors.textMuted)),
                    ),
                  ),
                for (var i = 0; i < _items.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: StaffCard(
                      key: ValueKey('job-item-row-$i'),
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                      child: Row(children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_items[i].name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: TekColors.textPrimary,
                                      fontWeight: FontWeight.w700)),
                              InkWell(
                                onTap: () => _editPrice(_items[i]),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 2),
                                  child: Row(children: [
                                    Text(staffRs(_items[i].unitPrice),
                                        style: const TextStyle(
                                            color: TekColors.textSecondary,
                                            fontSize: 12.5)),
                                    const SizedBox(width: 3),
                                    const Icon(Icons.edit_rounded,
                                        size: 12, color: TekColors.textMuted),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                          _items[i].isInventory
                                              ? 'സ്റ്റോക്ക്'
                                              : 'പുറത്തുനിന്ന്',
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              color: TekColors.textMuted,
                                              fontSize: 12)),
                                    ),
                                  ]),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() {
                            if (_items[i].quantity > 1) {
                              _items[i].quantity--;
                            } else {
                              _items.removeAt(i);
                            }
                          }),
                          icon: Icon(
                              _items[i].quantity > 1
                                  ? Icons.remove_circle_outline_rounded
                                  : Icons.delete_outline_rounded,
                              color: TekColors.error),
                        ),
                        Text('${_items[i].quantity}',
                            style: const TextStyle(
                                color: TekColors.textPrimary,
                                fontWeight: FontWeight.w800)),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              setState(() => _items[i].quantity++),
                          icon: const Icon(Icons.add_circle_outline_rounded,
                              color: TekColors.success),
                        ),
                        SizedBox(
                          width: 70,
                          child: Text(staffRs(_items[i].lineTotal),
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                  color: TekColors.textPrimary,
                                  fontWeight: FontWeight.w800)),
                        ),
                        const SizedBox(width: 8),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
          // Summary + save, always visible.
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: const BoxDecoration(
              color: TekColors.bgCard,
              border: Border(top: BorderSide(color: TekColors.border)),
            ),
            child: SafeArea(
              top: false,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _line('സർവീസ് ചാർജ് (എസ്റ്റിമേറ്റ്)', staffRs(est)),
                _line('ഐറ്റങ്ങൾ (${_items.length})', staffRs(itemsTotal)),
                if (adv > 0)
                  _line('അഡ്വാൻസ് കിട്ടിയത്', '- ${staffRs(adv)}',
                      color: TekColors.info),
                const Divider(height: 12, color: TekColors.border),
                _line('കസ്റ്റമർ തരേണ്ടത്', staffRs(collect),
                    color: TekColors.success, big: true),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('job-items-save'),
                    style: FilledButton.styleFrom(
                      backgroundColor: TekColors.primary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.save_rounded),
                    label: const Text('ജോബിൽ സേവ് ചെയ്യുക',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
