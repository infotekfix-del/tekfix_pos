// ============================================================================
// TEKFIX ERP - STAFF CREDIT BOOK SCREEN (കടം)
// Staff phone tab: who owes the shop and how much, add a credit entry,
// collect a payment, send a WhatsApp reminder. Rules in staff_credit.dart.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../crm/customer_crm.dart';
import '../main.dart' show Db, toast;
import '../pos/whatsapp_invoice_message.dart' show whatsAppInvoiceUri;
import '../theme/tek_tokens.dart';
import 'staff_credit.dart';
import 'staff_ui.dart';

class StaffCreditScreen extends StatefulWidget {
  final String shopId;
  final String staffId;
  final String staffName;

  /// Opens the Sales tab (credit for stock items is billed there).
  final VoidCallback? onOpenSales;

  /// Opens the automatic WhatsApp / SMS reminders screen.
  final VoidCallback? onOpenReminders;

  const StaffCreditScreen({
    super.key,
    required this.shopId,
    required this.staffId,
    required this.staffName,
    this.onOpenSales,
    this.onOpenReminders,
  });

  @override
  State<StaffCreditScreen> createState() => _StaffCreditScreenState();
}

class _StaffCreditScreenState extends State<StaffCreditScreen> {
  final _search = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String get _shopName => Db.setting('shop_name', 'TEKFIX DIGITAL');

  // ---------------------------------------------------------------- add
  Future<void> _addCredit() async {
    final phone = TextEditingController();
    final name = TextEditingController();
    final what = TextEditingController();
    final amount = TextEditingController();
    final paid = TextEditingController();
    final note = TextEditingController();
    var mode = 'Cash';
    String? error;
    var saving = false;

    void onPhone() {
      final c = CustomerCrm.maybeInstance?.lookupByPhone(phone.text);
      if (c != null && name.text.trim().isEmpty) name.text = c.name;
    }

    phone.addListener(onPhone);
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: TekColors.bgMain,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        final amt = double.tryParse(amount.text.trim()) ?? 0;
        final pd = double.tryParse(paid.text.trim()) ?? 0;
        final due = amt - pd;
        return Padding(
          padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            children: [
              Row(children: [
                const Expanded(
                  child: Text('കടം ചേർക്കുക',
                      style: TextStyle(
                          color: TekColors.textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w800)),
                ),
                IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded,
                        color: TekColors.textSecondary)),
              ]),
              if (widget.onOpenSales != null)
                StaffCard(
                  color: TekColors.info.withValues(alpha: 0.10),
                  padding: const EdgeInsets.all(12),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onOpenSales!();
                    toast(context,
                        'സാധനം കാർട്ടിൽ ചേർത്ത് ചെക്ക്ഔട്ടിൽ "കടം" തിരഞ്ഞെടുക്കുക');
                  },
                  child: const Row(children: [
                    Icon(Icons.point_of_sale_rounded, color: TekColors.info),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                          'സ്റ്റോക്കിലുള്ള സാധനമാണോ? സെയിൽസിൽ ബിൽ ചെയ്ത് "കടം" തിരഞ്ഞെടുക്കുക (സ്റ്റോക്ക് കുറയും)',
                          style: TextStyle(
                              color: TekColors.textPrimary, fontSize: 12.5)),
                    ),
                    Icon(Icons.chevron_right_rounded,
                        color: TekColors.textSecondary),
                  ]),
                ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('credit-phone'),
                controller: phone,
                keyboardType: TextInputType.phone,
                style: staffText,
                decoration: staffInput('ഫോൺ നമ്പർ *', icon: Icons.phone_rounded),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('credit-name'),
                controller: name,
                textCapitalization: TextCapitalization.words,
                style: staffText,
                decoration:
                    staffInput('കസ്റ്റമറുടെ പേര് *', icon: Icons.person_rounded),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('credit-what'),
                controller: what,
                style: staffText,
                decoration: staffInput('എന്ത് വാങ്ങി? *',
                    icon: Icons.shopping_bag_rounded,
                    hint: 'ഉദാ: Charger, Recharge, Display മാറ്റി'),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('credit-amount'),
                    controller: amount,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: staffText,
                    onChanged: (_) => set(() {}),
                    decoration: staffInput('ആകെ തുക *', prefix: '₹ '),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const ValueKey('credit-paid'),
                    controller: paid,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    style: staffText,
                    onChanged: (_) => set(() {}),
                    decoration: staffInput('ഇപ്പോൾ തന്നത്', prefix: '₹ '),
                  ),
                ),
              ]),
              if (pd > 0) ...[
                const SizedBox(height: 8),
                StaffModeChips(value: mode, onChanged: (v) => set(() => mode = v)),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: note,
                style: staffText,
                decoration: staffInput('കുറിപ്പ് (ഉദാ: ശനിയാഴ്ച തരും)',
                    icon: Icons.notes_rounded),
              ),
              const SizedBox(height: 12),
              if (amt > 0)
                StaffCard(
                  color: TekColors.error.withValues(alpha: 0.10),
                  child: Row(children: [
                    const Expanded(
                        child: Text('കടമായി എഴുതുന്നത്',
                            style: TextStyle(color: TekColors.textSecondary))),
                    Text(staffRs(due > 0 ? due : 0),
                        style: const TextStyle(
                            color: TekColors.error,
                            fontSize: 20,
                            fontWeight: FontWeight.w800)),
                  ]),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(error!,
                      style: const TextStyle(color: TekColors.error)),
                ),
              const SizedBox(height: 14),
              FilledButton.icon(
                key: const ValueKey('credit-save'),
                style: FilledButton.styleFrom(
                  backgroundColor: TekColors.error,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: saving
                    ? null
                    : () async {
                        final e = creditEntryError(
                            name: name.text,
                            phone: phone.text,
                            what: what.text,
                            amount: amt,
                            paidNow: pd);
                        if (e != null) {
                          set(() => error = e);
                          return;
                        }
                        set(() => saving = true);
                        try {
                          await recordCreditSale(
                            name: name.text,
                            phone: phone.text,
                            what: what.text,
                            amount: amt,
                            paidNow: pd,
                            mode: mode,
                            note: note.text,
                            shopId: widget.shopId,
                            staffId: widget.staffId,
                            staffName: widget.staffName,
                          );
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          set(() {
                            saving = false;
                            error = '$e'.replaceFirst('FormatException: ', '');
                          });
                        }
                      },
                icon: const Icon(Icons.save_rounded),
                label: const Text('കടം സേവ് ചെയ്യുക',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        );
      }),
    );
    phone.removeListener(onPhone);
    if (saved == true && mounted) {
      toast(context, '${name.text.trim()}: കടം ചേർത്തു');
    }
  }

  // ------------------------------------------------------------ details
  Future<void> _openCustomer(DueCustomer c) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: TekColors.bgMain,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => ValueListenableBuilder(
        valueListenable: Db.parties.listenable(keys: [c.key]),
        builder: (ctx, _, __) {
          final fresh = dueCustomers(Db.parties)
              .where((e) => e.key == c.key)
              .firstOrNull;
          final cur = fresh ??
              DueCustomer(
                  key: c.key,
                  id: c.id,
                  name: c.name,
                  phone: c.phone,
                  balance: 0);
          final bills = creditBillsOf(Db.sales, cur);
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.75,
            maxChildSize: 0.95,
            builder: (ctx, scroll) => ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                Text(cur.name,
                    style: const TextStyle(
                        color: TekColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800)),
                if (cur.phone.isNotEmpty)
                  Text(cur.phone,
                      style: const TextStyle(color: TekColors.textMuted)),
                const SizedBox(height: 12),
                StaffCard(
                  color: (cur.balance > 0 ? TekColors.error : TekColors.success)
                      .withValues(alpha: 0.10),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                          cur.balance > 0 ? 'തരാനുള്ളത് (Balance)' : 'എല്ലാം തീർത്തു ✓',
                          style:
                              const TextStyle(color: TekColors.textSecondary)),
                    ),
                    Text(staffRs(cur.balance),
                        style: TextStyle(
                            color: cur.balance > 0
                                ? TekColors.error
                                : TekColors.success,
                            fontSize: 24,
                            fontWeight: FontWeight.w800)),
                  ]),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: const ValueKey('credit-collect'),
                      style: FilledButton.styleFrom(
                        backgroundColor: TekColors.success,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      onPressed: cur.balance > 0 ? () => _collect(cur) : null,
                      icon: const Icon(Icons.payments_rounded),
                      label: const Text('പണം വാങ്ങുക',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFF25D366)),
                          padding: const EdgeInsets.symmetric(vertical: 12)),
                      onPressed: cur.phone.isEmpty || cur.balance <= 0
                          ? null
                          : () => launchUrl(
                              whatsAppInvoiceUri(cur.phone,
                                  dueReminderText(cur, shopName: _shopName)),
                              mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.chat_rounded,
                          color: Color(0xFF25D366)),
                      label: const Text('ഓർമ്മിപ്പിക്കുക',
                          style: TextStyle(color: TekColors.textPrimary)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: TekColors.border),
                          padding: const EdgeInsets.symmetric(vertical: 12)),
                      onPressed: cur.phone.isEmpty
                          ? null
                          : () => launchUrl(Uri(scheme: 'tel', path: cur.phone)),
                      icon: const Icon(Icons.call_rounded,
                          color: TekColors.textSecondary),
                      label: const Text('വിളിക്കുക',
                          style: TextStyle(color: TekColors.textPrimary)),
                    ),
                  ),
                ]),
                const SizedBox(height: 18),
                const Text('കടം ബില്ലുകൾ',
                    style: TextStyle(
                        color: TekColors.textSecondary,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                if (bills.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('ഈ ഫോണിൽ ബില്ലുകൾ ഇല്ല (പഴയ കടം ആകാം)',
                        style: TextStyle(color: TekColors.textMuted)),
                  ),
                for (final b in bills)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: StaffCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      child: Row(children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ((b['items'] as List?) ?? const [])
                                    .map((e) => '${(e as Map)['name']}')
                                    .join(', '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: staffText,
                              ),
                              Text(
                                '${_date(b['saleDate'] ?? b['createdAt'])} • ${b['invoice'] ?? ''}',
                                style: const TextStyle(
                                    color: TekColors.textMuted, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        Text(staffRs((b['due'] as num?) ?? 0),
                            style: const TextStyle(
                                color: TekColors.error,
                                fontWeight: FontWeight.w800)),
                      ]),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _date(dynamic v) {
    final d = DateTime.tryParse('${v ?? ''}');
    return d == null ? '' : DateFormat('dd MMM yyyy').format(d.toLocal());
  }

  Future<void> _collect(DueCustomer c) async {
    final amt = TextEditingController(
        text: c.balance == c.balance.roundToDouble()
            ? c.balance.toStringAsFixed(0)
            : c.balance.toStringAsFixed(2));
    var mode = 'Cash';
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          backgroundColor: TekColors.bgCard,
          title: Text('${c.name}: പണം വാങ്ങുക',
              style: const TextStyle(color: TekColors.textPrimary)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('ബാക്കി: ${staffRs(c.balance)}',
                style: const TextStyle(color: TekColors.textSecondary)),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('collect-amount'),
              controller: amt,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: staffText,
              decoration: staffInput('വാങ്ങിയ തുക', prefix: '₹ ', error: error),
            ),
            const SizedBox(height: 10),
            StaffModeChips(value: mode, onChanged: (v) => set(() => mode = v)),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('റദ്ദാക്കുക')),
            FilledButton(
              key: const ValueKey('collect-save'),
              onPressed: () async {
                try {
                  await collectDue(
                      partyKey: c.key,
                      amount: double.tryParse(amt.text.trim()) ?? 0,
                      mode: mode,
                      staffName: widget.staffName);
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } on FormatException catch (e) {
                  set(() => error = e.message);
                }
              },
              child: const Text('സേവ്'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && mounted) toast(context, '${c.name}: പണം വാങ്ങി');
  }

  // --------------------------------------------------------------- build
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TekColors.bgMain,
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('credit-add'),
        elevation: 2,
        backgroundColor: TekColors.error,
        foregroundColor: Colors.white,
        onPressed: _addCredit,
        icon: const Icon(Icons.add_rounded),
        label: const Text('കടം ചേർക്കുക',
            style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: SafeArea(
        bottom: false,
        child: ValueListenableBuilder(
          valueListenable: Db.parties.listenable(),
          builder: (context, _, __) {
            final all = dueCustomers(Db.parties);
            final list = _q.isEmpty ? all : dueCustomers(Db.parties, query: _q);
            return CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: StaffPageHeader(
                  'കടം (Credit)',
                  subtitle: 'ആരൊക്കെ എത്ര തരാനുണ്ട്',
                  trailing: widget.onOpenReminders == null
                      ? null
                      : TextButton.icon(
                          key: const ValueKey('credit-reminders'),
                          onPressed: widget.onOpenReminders,
                          icon: const Icon(Icons.mark_chat_unread_rounded,
                              color: Color(0xFF25D366)),
                          label: const Text('ഓർമ്മിപ്പിക്കൽ',
                              style: TextStyle(color: TekColors.textPrimary)),
                        ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                  child: StaffCard(
                    color: TekColors.error.withValues(alpha: 0.10),
                    child: Row(children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('ആകെ കിട്ടാനുള്ളത്',
                                style: TextStyle(
                                    color: TekColors.textSecondary)),
                            Text('${all.length} പേർ',
                                style: const TextStyle(
                                    color: TekColors.textMuted, fontSize: 12)),
                          ],
                        ),
                      ),
                      Text(staffRs(totalDue(all)),
                          key: const ValueKey('credit-total'),
                          style: const TextStyle(
                              color: TekColors.error,
                              fontSize: 24,
                              fontWeight: FontWeight.w800)),
                    ]),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: _search,
                    style: staffText,
                    onChanged: (v) => setState(() => _q = v.trim()),
                    decoration: staffInput('പേര് അല്ലെങ്കിൽ ഫോൺ തിരയുക',
                        icon: Icons.search_rounded),
                  ),
                ),
              ),
              if (list.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                        all.isEmpty ? 'ആരും കടം തരാനില്ല 👍' : 'ഒന്നും കണ്ടില്ല',
                        style:
                            const TextStyle(color: TekColors.textSecondary)),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 90),
                  sliver: SliverList.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final c = list[i];
                      return StaffCard(
                        key: ValueKey('credit-row-${c.key}'),
                        onTap: () => _openCustomer(c),
                        child: Row(children: [
                          CircleAvatar(
                            backgroundColor:
                                TekColors.error.withValues(alpha: 0.15),
                            child: Text(
                                c.name.isEmpty ? '?' : c.name[0].toUpperCase(),
                                style: const TextStyle(
                                    color: TekColors.error,
                                    fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(c.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: TekColors.textPrimary,
                                        fontWeight: FontWeight.w700)),
                                Text(c.phone,
                                    style: const TextStyle(
                                        color: TekColors.textMuted,
                                        fontSize: 12)),
                              ],
                            ),
                          ),
                          Text(staffRs(c.balance),
                              style: const TextStyle(
                                  color: TekColors.error,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800)),
                        ]),
                      );
                    },
                  ),
                ),
            ]);
          },
        ),
      ),
    );
  }
}
