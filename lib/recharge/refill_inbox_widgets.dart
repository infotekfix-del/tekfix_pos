import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../auth/auth_controller.dart';
import '../theme/tek_tokens.dart';
import 'recharge_backend_bridge.dart';
import 'recharge_period_accounting.dart' show formatInrPaise;
import 'refill_inbox_service.dart';
import 'wallet_distributor_dialogs.dart';

/// Quick Recharge: distributor refills read from SMS, waiting for Confirm ✓.
class PendingRefillsCard extends StatelessWidget {
  final VoidCallback onPosted;
  const PendingRefillsCard({super.key, required this.onPosted});

  @override
  Widget build(BuildContext context) {
    if (!AuthController.instance.isOwner) {
      return !kIsWeb && defaultTargetPlatform == TargetPlatform.android
          ? const _StaffPhoneRefillCard()
          : const SizedBox.shrink();
    }
    final svc = RefillInboxService.instance;
    return ListenableBuilder(
      listenable: svc,
      builder: (context, _) {
        final list = svc.pending;
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: TekColors.cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: list.isEmpty ? TekColors.border : const Color(0xFF14B8A6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.sms_rounded, color: Color(0xFF14B8A6), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    list.isEmpty
                        ? 'Refill SMS: ഒന്നും ബാക്കിയില്ല (No refills waiting)'
                        : 'Refill SMS – Confirm ✓ ചെയ്യാനുള്ളവ (${list.length})',
                    style: const TextStyle(color: TekColors.textPrimary, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh_rounded, size: 18, color: TekColors.textMuted),
                  onPressed: svc.sync,
                ),
                PopupMenuButton<String>(
                  tooltip: 'Setup',
                  icon: const Icon(Icons.settings_rounded, size: 18, color: TekColors.textMuted),
                  onSelected: (v) async {
                    if (v == 'android') {
                      final ok = await svc.ensureSmsPermission();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(ok
                                ? 'ഈ ഫോണിൽ Jio / Vi refill SMS വായിക്കും (SMS permission on)'
                                : 'അനുവാദം ചോദിച്ചു: "Allow" അമർത്തുക (Tap Allow)')));
                      }
                    } else {
                      await showIphoneRefillSetup(context);
                    }
                  },
                  itemBuilder: (_) => [
                    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                      const PopupMenuItem(value: 'android', child: Text('ഈ ഫോണിൽ SMS വായിക്കുക (Jio / Vi)')),
                    const PopupMenuItem(value: 'iphone', child: Text('iPhone / Staff ഫോൺ link')),
                  ],
                ),
              ]),
              for (final i in list) _RefillRow(item: i, onPosted: onPosted),
            ],
          ),
        );
      },
    );
  }
}

class _RefillRow extends StatelessWidget {
  final RefillInboxItem item;
  final VoidCallback onPosted;
  const _RefillRow({required this.item, required this.onPosted});

  Future<void> _confirm(BuildContext context) async {
    final r = item.refill!;
    final a = AuthController.instance;
    final ok = await WalletTopUpDialog.show(
      context,
      shopId: a.shopId,
      staffId: a.uid,
      staffName: a.name,
      initialOperator: r.operator,
      initialAmountPaise: r.amountPaise,
      initialCommissionPaise: r.defaultCommissionPaise,
      initialReference: r.reference,
      initialNotes: 'Refill SMS ${r.sender} (${DateFormat('dd MMM, hh:mm a').format(r.receivedAt)})',
    );
    if (ok != true) return;
    await RefillInboxService.instance.markPosted(item);
    onPosted();
  }

  Future<void> _dismiss(BuildContext context) async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Dismiss refill (ഒഴിവാക്കുക)'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'കാരണം (Reason) – e.g. already added manually'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => ctrl.text.trim().length < 3 ? null : Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Dismiss'),
          ),
        ],
      ),
    );
    if (reason == null) return;
    try {
      await RefillInboxService.instance.resolve(item, 'dismissed', note: reason);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Dismiss failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = item.refill!;
    final bal = r.newBalancePaise;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1220),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: TekColors.border),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r.operator.displayName}  ${formatInrPaise(r.amountPaise)}',
                style: const TextStyle(color: TekColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 2),
            Text(
              'Distributor-ന് ${formatInrPaise(r.payablePaise)} · ലാഭം ${formatInrPaise(r.defaultCommissionPaise)}'
              '${bal == null ? '' : ' · SMS balance ${formatInrPaise(bal)}'}',
              style: const TextStyle(color: TekColors.textMuted, fontSize: 12),
            ),
            Text('Ref ${r.reference} · ${DateFormat('dd MMM, hh:mm a').format(r.receivedAt)}',
                style: const TextStyle(color: TekColors.textMuted, fontSize: 11)),
          ]),
        ),
        IconButton(
          tooltip: 'Dismiss',
          icon: const Icon(Icons.close_rounded, color: Color(0xFFF43F5E)),
          onPressed: () => _dismiss(context),
        ),
        FilledButton.icon(
          key: ValueKey('refill-confirm-${item.id}'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF10B981)),
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Confirm'),
          onPressed: () => _confirm(context),
        ),
      ]),
    );
  }
}

/// Creates the iPhone Shortcut link (new secret; the old link stops working)
/// and shows the setup steps.
Future<void> showIphoneRefillSetup(BuildContext context) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('iPhone / Staff ഫോൺ link'),
      content: const Text(
          'iPhone Shortcut-നും staff login ഉള്ള Android ഫോണിനും ഒരു പുതിയ link ഉണ്ടാക്കും. പഴയ link ഉണ്ടെങ്കിൽ അത് പ്രവർത്തിക്കില്ല (എല്ലായിടത്തും പുതിയത് വീണ്ടും ഇടണം).\n'
          '(Creates a new link for the iPhone Shortcut and staff phones; any old link stops working.)'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create link')),
      ],
    ),
  );
  if (go != true || !context.mounted) return;
  String link;
  try {
    final token = await RefillInboxService.instance.newIphoneToken();
    link = '${RechargeBackendBridge.supabaseClient!.edgeFunctionBaseUrl}/refill-inbox?t=$token';
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not create link: $e')));
    }
    return;
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('iPhone Shortcut steps'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            const Text('ഈ link രഹസ്യമാണ്: ആർക്കും അയയ്ക്കരുത്. (Keep this link private.)',
                style: TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            SelectableText(link, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            const Text(
              'Staff Android ഫോൺ: ആ ഫോണിൽ Quick Recharge → Refill SMS card → "Link paste ചെയ്യുക" → ഈ link ഇടുക.\n\n'
              'iPhone:\n'
              '1. iPhone-ൽ Shortcuts app → Automation → "+" → Message.\n'
              '2. "Message Contains" → collected against purchase  എന്ന് ടൈപ്പ് ചെയ്യുക.\n'
              '3. "Run Immediately" തിരഞ്ഞെടുക്കുക → Next → New Blank Automation.\n'
              '4. "Get Contents of URL" action ചേർക്കുക → URL-ൽ മുകളിലെ link paste ചെയ്യുക.\n'
              '5. "Show More" → Method: POST → Request Body: JSON.\n'
              '6. Field 1: Text, key "sender", value AIRTEL-S\n'
              '7. Field 2: Text, key "body", value → Shortcut Input → Content.\n'
              '8. Done. അടുത്ത Airtel refill SMS വരുമ്പോൾ ഇവിടെ Confirm ✓ കാണിക്കും.',
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: link)),
          child: const Text('Copy link'),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ],
    ),
  );
}

/// Staff login on an Android phone with an operator SIM: reads refill SMS
/// and forwards them with the owner's link. Confirm ✓ stays owner-only.
class _StaffPhoneRefillCard extends StatefulWidget {
  const _StaffPhoneRefillCard();
  @override
  State<_StaffPhoneRefillCard> createState() => _StaffPhoneRefillCardState();
}

class _StaffPhoneRefillCardState extends State<_StaffPhoneRefillCard> {
  final svc = RefillInboxService.instance;

  Future<void> _pasteLink() async {
    final ctrl = TextEditingController(text: svc.staffLink);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Owner-ന്റെ refill link'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'Link (…/refill-inbox?t=…)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (v == null) return;
    final ok = v.isEmpty || (v.startsWith('https://') && v.contains('/refill-inbox?t='));
    if (ok) await svc.setStaffLink(v);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok ? 'Link സേവ് ചെയ്തു (Saved)' : 'ഇത് ശരിയായ link അല്ല (Not a refill link)')));
    if (ok) svc.sync();
  }

  @override
  Widget build(BuildContext context) {
    final linked = svc.staffLink.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: TekColors.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: TekColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.sms_rounded, color: Color(0xFF14B8A6), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              linked ? 'Refill SMS: ഈ ഫോൺ owner-ന് അയയ്ക്കുന്നു' : 'Refill SMS: link ഇട്ടിട്ടില്ല (not set up)',
              style: const TextStyle(color: TekColors.textPrimary, fontWeight: FontWeight.w700),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.sms_outlined, size: 18),
            label: const Text('SMS permission'),
            onPressed: () async {
              final ok = await svc.ensureSmsPermission();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text(ok ? 'SMS permission on' : 'അനുവാദം ചോദിച്ചു: "Allow" അമർത്തുക (Tap Allow)')));
            },
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.link_rounded, size: 18),
            label: Text(linked ? 'Link മാറ്റുക' : 'Link paste ചെയ്യുക'),
            onPressed: _pasteLink,
          ),
        ]),
      ]),
    );
  }
}
