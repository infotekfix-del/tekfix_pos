// ============================================================================
// TEKFIX ERP - OWNER: CONFIRM STAFF RECHARGE ENTRIES (PC)
// Banner on the Quick Recharge screen when staff have recorded recharges.
// Confirm runs the normal owner recharge save; reject debits nothing.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/tek_tokens.dart';
import 'staff_recharge_requests.dart';

String _rs(double v) =>
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0)
        .format(v);

class StaffRechargeRequestsBanner extends StatelessWidget {
  final String shopId;
  final VoidCallback? onChanged; // e.g. reload the dashboard after confirming
  const StaffRechargeRequestsBanner(
      {super.key, required this.shopId, this.onChanged});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<RechargeRequest>>(
      stream: RechargeRequestStore.instance.watch(shopId, pendingOnly: true),
      builder: (context, snap) {
        final list = snap.data ?? const <RechargeRequest>[];
        if (list.isEmpty) return const SizedBox.shrink();
        final total = list.fold<double>(0, (s, r) => s + r.amount);
        return Container(
          key: const ValueKey('staff-recharge-banner'),
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: TekColors.warning.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: TekColors.warning.withValues(alpha: 0.45)),
          ),
          child: Row(children: [
            const Icon(Icons.phone_android_rounded, color: TekColors.warning),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'സ്റ്റാഫ് ഫോണിൽ നിന്ന് ${list.length} റീചാർജ് (${_rs(total)}) സ്ഥിരീകരിക്കാനുണ്ട്',
                style: const TextStyle(
                    color: TekColors.textPrimary, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey('staff-recharge-open'),
              onPressed: () async {
                await showDialog(
                  context: context,
                  builder: (_) => StaffRechargeRequestsDialog(shopId: shopId),
                );
                onChanged?.call();
              },
              child: const Text('നോക്കുക'),
            ),
          ]),
        );
      },
    );
  }
}

class StaffRechargeRequestsDialog extends StatefulWidget {
  final String shopId;
  const StaffRechargeRequestsDialog({super.key, required this.shopId});

  @override
  State<StaffRechargeRequestsDialog> createState() =>
      _StaffRechargeRequestsDialogState();
}

class _StaffRechargeRequestsDialogState
    extends State<StaffRechargeRequestsDialog> {
  final _busy = <String>{};
  String? _error;

  Future<void> _confirm(RechargeRequest r) async {
    setState(() {
      _busy.add(r.id);
      _error = null;
    });
    try {
      await RechargeRequestStore.instance.confirm(widget.shopId, r);
    } catch (e) {
      setState(() => _error = '${r.mobile}: ${'$e'.replaceFirst('Bad state: ', '')}');
    } finally {
      if (mounted) setState(() => _busy.remove(r.id));
    }
  }

  Future<void> _reject(RechargeRequest r) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${r.mobile} – ${_rs(r.amount)} തള്ളണോ?'),
        content: TextField(
          controller: reason,
          decoration: const InputDecoration(labelText: 'കാരണം (ഉദാ: തെറ്റായ എൻട്രി)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('വേണ്ട')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: TekColors.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('തള്ളുക')),
        ],
      ),
    );
    if (ok == true) {
      await RechargeRequestStore.instance
          .reject(widget.shopId, r, reason: reason.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: TekColors.bgCard,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 640),
        child: StreamBuilder<List<RechargeRequest>>(
          stream: RechargeRequestStore.instance
              .watch(widget.shopId, pendingOnly: true),
          builder: (context, snap) {
            final list = snap.data ?? const <RechargeRequest>[];
            return Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const Expanded(
                      child: Text('സ്റ്റാഫ് റീചാർജുകൾ',
                          style: TextStyle(
                              color: TekColors.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w800)),
                    ),
                    IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded)),
                  ]),
                  const Text(
                    'സ്ഥിരീകരിച്ചാൽ റീചാർജ് വാലറ്റിൽ നിന്ന് കുറയും, കണക്കിൽ ചേരും. തള്ളിയാൽ ഒന്നും മാറില്ല.',
                    style: TextStyle(color: TekColors.textMuted, fontSize: 12.5),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!,
                          style: const TextStyle(color: TekColors.error)),
                    ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: list.isEmpty
                        ? const Center(
                            child: Text('എല്ലാം സ്ഥിരീകരിച്ചു ✓',
                                style: TextStyle(color: TekColors.success)))
                        : ListView.separated(
                            itemCount: list.length,
                            separatorBuilder: (_, __) =>
                                const Divider(color: TekColors.border),
                            itemBuilder: (_, i) {
                              final r = list[i];
                              final busy = _busy.contains(r.id);
                              return Row(children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          '${r.mobile} • ${r.operator} ${r.serviceType}',
                                          style: const TextStyle(
                                              color: TekColors.textPrimary,
                                              fontWeight: FontWeight.w700)),
                                      Text(
                                          '${r.staffName} • ${DateFormat('dd MMM, hh:mm a').format(r.createdAt)} • ${r.isCredit ? 'കടം: ${r.customerName}' : r.paymentMode}',
                                          style: const TextStyle(
                                              color: TekColors.textMuted,
                                              fontSize: 12)),
                                    ],
                                  ),
                                ),
                                Text(_rs(r.amount),
                                    style: const TextStyle(
                                        color: TekColors.textPrimary,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800)),
                                const SizedBox(width: 8),
                                IconButton(
                                  tooltip: 'തള്ളുക',
                                  onPressed: busy ? null : () => _reject(r),
                                  icon: const Icon(Icons.close_rounded,
                                      color: TekColors.error),
                                ),
                                FilledButton(
                                  key: ValueKey('staff-recharge-confirm-${r.id}'),
                                  style: FilledButton.styleFrom(
                                      backgroundColor: TekColors.success,
                                      foregroundColor: Colors.black),
                                  onPressed: busy ? null : () => _confirm(r),
                                  child: busy
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2))
                                      : const Text('ശരി'),
                                ),
                              ]);
                            },
                          ),
                  ),
                  if (list.length > 1) ...[
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _busy.isNotEmpty
                          ? null
                          : () async {
                              for (final r in list) {
                                await _confirm(r);
                                if (_error != null) break;
                              }
                            },
                      icon: const Icon(Icons.done_all_rounded),
                      label: Text(
                          'എല്ലാം സ്ഥിരീകരിക്കുക (${list.length} • ${_rs(list.fold<double>(0, (s, r) => s + r.amount))})'),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
