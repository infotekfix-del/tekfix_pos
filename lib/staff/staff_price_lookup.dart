// ============================================================================
// TEKFIX ERP - STAFF PRICE LOOKUP (വില നോക്കുക)
// Phone tab for staff: search an item by name, SKU or barcode and see its
// selling price, the lowest price allowed without owner approval, and stock.
// Cost price is never shown (PosItem does not carry it).
// ============================================================================

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../main.dart' show Db, toast;
import '../scan/camera_scanner.dart';
import '../pos/pos_models.dart';
import '../pos/pos_service.dart';
import '../pos/whatsapp_invoice_message.dart' show whatsAppInvoiceUri;
import '../theme/tek_tokens.dart';

final _money = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

String priceText(double v) => v == v.roundToDouble()
    ? _money.format(v)
    : NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2)
        .format(v);

/// Every word of [query] must appear in the name, SKU, barcode or category.
/// In-stock items first, then by name. Empty query = all items.
List<PosItem> searchPriceItems(List<PosItem> items, String query) {
  final words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final out = items.where((it) {
    if (words.isEmpty) return true;
    final hay =
        '${it.name} ${it.sku} ${it.barcode} ${it.category}'.toLowerCase();
    return words.every(hay.contains);
  }).toList();
  out.sort((a, b) {
    final s = (a.isOutOfStock ? 1 : 0).compareTo(b.isOutOfStock ? 1 : 0);
    if (s != 0) return s;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}

/// Text a staff member can send a customer who asked for a price.
String priceShareText(PosItem it, {String shopName = 'TEKFIX DIGITAL'}) =>
    '${it.name}\nവില (Price): ${priceText(it.sellingPrice)}\n'
    '${it.isOutOfStock ? 'ഇപ്പോൾ സ്റ്റോക്കില്ല (Out of stock)' : 'സ്റ്റോക്കുണ്ട് (In stock)'}\n– $shopName';

Color stockColorOf(PosItem it) => it.isOutOfStock
    ? TekColors.error
    : it.isLowStock
        ? TekColors.warning
        : TekColors.success;

/// Full details of one item (price, lowest price, stock, codes). [banner]
/// shows a line on top (e.g. "added to the bill"); [actionLabel] adds a
/// primary button.
Future<void> showItemDetailsSheet(
  BuildContext context,
  PosItem it, {
  String? banner,
  String? actionLabel,
  IconData actionIcon = Icons.add_shopping_cart_rounded,
  VoidCallback? onAction,
}) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: TekColors.bgCard,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) {
      Widget row(String k, String v, {Color? color, bool bold = false}) =>
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Expanded(
                  child: Text(k,
                      style: const TextStyle(
                          color: TekColors.textSecondary, fontSize: 13.5))),
              Text(v,
                  style: TextStyle(
                      color: color ?? TekColors.textPrimary,
                      fontSize: bold ? 18 : 14,
                      fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
            ]),
          );
      return Padding(
        key: const ValueKey('item-details-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (banner != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: TekColors.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(banner,
                    style: const TextStyle(
                        color: TekColors.success, fontWeight: FontWeight.w700)),
              ),
            Text(it.name,
                style: const TextStyle(
                    color: TekColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(it.category,
                style: const TextStyle(color: TekColors.textMuted)),
            const Divider(height: 22, color: TekColors.border),
            row('വില (Selling price)', priceText(it.sellingPrice),
                color: TekColors.success, bold: true),
            if (it.minPrice > 0 && it.minPrice < it.sellingPrice)
              row('കുറഞ്ഞ വില (ഇതിൽ താഴെ Owner അനുമതി)',
                  priceText(it.minPrice),
                  color: TekColors.warning),
            row('സ്റ്റോക്ക്', it.isOutOfStock ? 'ഇല്ല' : '${it.stock}',
                color: stockColorOf(it)),
            if (it.sku.isNotEmpty) row('SKU', it.sku),
            if (it.barcode.isNotEmpty && it.barcode != it.sku)
              row('Barcode', it.barcode),
            const SizedBox(height: 14),
            if (actionLabel != null && onAction != null) ...[
              FilledButton.icon(
                key: const ValueKey('item-details-action'),
                style: FilledButton.styleFrom(
                  backgroundColor: TekColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                icon: Icon(actionIcon),
                label: Text(actionLabel,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                onPressed: () {
                  Navigator.pop(ctx);
                  onAction();
                },
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton.icon(
              key: const ValueKey('price-share-whatsapp'),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFF25D366)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.send_rounded, color: Color(0xFF25D366)),
              label: const Text('വില WhatsApp-ൽ അയക്കുക',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: TekColors.textPrimary)),
              onPressed: () => launchUrl(
                whatsAppInvoiceUri(
                    '',
                    priceShareText(it,
                        shopName: Db.setting('shop_name', 'TEKFIX DIGITAL'))),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ],
        ),
      );
    },
  );
}

class StaffPriceLookupScreen extends StatefulWidget {
  final String shopId;

  /// For tests: a fixed list instead of the live catalog.
  final Stream<List<PosItem>>? catalog;

  /// Opened as its own page (back button in an app bar).
  final bool asPage;

  const StaffPriceLookupScreen(
      {super.key, required this.shopId, this.catalog, this.asPage = false});

  @override
  State<StaffPriceLookupScreen> createState() => _StaffPriceLookupScreenState();
}

class _StaffPriceLookupScreenState extends State<StaffPriceLookupScreen> {
  final _search = TextEditingController();
  late final Stream<List<PosItem>> _stream;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _stream = widget.catalog ??
        PosService.instance.streamCatalogItems(widget.shopId);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Color _stockColor(PosItem it) => stockColorOf(it);

  String _stockLabel(PosItem it) => it.isOutOfStock
      ? 'സ്റ്റോക്കില്ല'
      : it.isLowStock
          ? 'കുറവ്: ${it.stock}'
          : 'സ്റ്റോക്ക്: ${it.stock}';

  void _openDetails(PosItem it) => showItemDetailsSheet(context, it);

  void _onScanned(List<PosItem> all, String code) {
    final it = findItemByCode(all, code);
    if (it != null) {
      showItemDetailsSheet(context, it);
    } else {
      setState(() {
        _search.text = code;
        _q = code;
      });
      toast(context, 'ഈ ബാർകോഡ് സ്റ്റോക്കിൽ ഇല്ല ($code)', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TekColors.bgMain,
      appBar: widget.asPage
          ? AppBar(
              backgroundColor: TekColors.bgMain,
              foregroundColor: TekColors.textPrimary,
              title: const Text('വില നോക്കുക',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: StreamBuilder<List<PosItem>>(
          stream: _stream,
          builder: (context, snap) {
            final all = snap.data ?? PosService.instance.getCatalogItems();
            final list = searchPriceItems(all, _q);
            final shown = list.length > 200 ? list.sublist(0, 200) : list;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!widget.asPage)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 14, 16, 2),
                    child: Text('വില നോക്കുക (Price check)',
                        style: TextStyle(
                            color: TekColors.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w800)),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: TextField(
                    key: const ValueKey('price-search'),
                    controller: _search,
                    style: const TextStyle(color: TekColors.textPrimary),
                    textInputAction: TextInputAction.search,
                    onChanged: (v) => setState(() => _q = v.trim()),
                    decoration: InputDecoration(
                      hintText: 'പേര്, മോഡൽ അല്ലെങ്കിൽ ബാർകോഡ്...',
                      hintStyle: const TextStyle(color: TekColors.textMuted),
                      prefixIcon: const Icon(Icons.search_rounded,
                          color: TekColors.textSecondary),
                      suffixIcon: _q.isEmpty
                          ? ScanButton(
                              key: const ValueKey('price-scan'),
                              color: TekColors.primaryLight,
                              title: 'വില നോക്കാൻ സ്കാൻ ചെയ്യുക',
                              onScanned: (code) => _onScanned(all, code))
                          : IconButton(
                              icon: const Icon(Icons.close_rounded,
                                  color: TekColors.textSecondary),
                              onPressed: () => setState(() {
                                _search.clear();
                                _q = '';
                              }),
                            ),
                      filled: true,
                      fillColor: TekColors.bgCard,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: TekColors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: TekColors.border),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Text(
                    list.isEmpty
                        ? ''
                        : '${list.length} ഇനങ്ങൾ${list.length > shown.length ? ' (ആദ്യ ${shown.length})' : ''}',
                    style: const TextStyle(
                        color: TekColors.textMuted, fontSize: 12),
                  ),
                ),
                Expanded(
                  child: shown.isEmpty
                      ? Center(
                          child: Text(
                            all.isEmpty
                                ? 'ഐറ്റങ്ങൾ ലോഡ് ചെയ്യുന്നു...'
                                : 'ഒന്നും കണ്ടില്ല',
                            style: const TextStyle(
                                color: TekColors.textSecondary),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 100),
                          itemCount: shown.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 6),
                          itemBuilder: (_, i) {
                            final it = shown[i];
                            final c = _stockColor(it);
                            return Material(
                              color: TekColors.bgCard,
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                key: ValueKey('price-item-${it.id}'),
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => _openDetails(it),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 12),
                                  child: Row(children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(it.name,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  color: TekColors.textPrimary,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 14.5)),
                                          const SizedBox(height: 3),
                                          Text(
                                            [
                                              it.category,
                                              if (it.sku.isNotEmpty) it.sku,
                                            ].join(' • '),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                color: TekColors.textMuted,
                                                fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(priceText(it.sellingPrice),
                                            style: const TextStyle(
                                                color: TekColors.success,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 16)),
                                        const SizedBox(height: 4),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: c.withValues(alpha: 0.14),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(_stockLabel(it),
                                              style: TextStyle(
                                                  color: c,
                                                  fontSize: 11,
                                                  fontWeight:
                                                      FontWeight.w700)),
                                        ),
                                      ],
                                    ),
                                  ]),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
