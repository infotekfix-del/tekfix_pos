// ============================================================================
// TEKFIX ERP - STAFF QUICK RECHARGE (phone)
// Staff write down a recharge they did; the owner confirms it on the PC.
// No wallet balances are shown here. Rules: staff_recharge_requests.dart.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../crm/customer_crm.dart';
import '../main.dart' show toast;
import '../staff/staff_ui.dart';
import '../theme/tek_tokens.dart';
import 'staff_recharge_requests.dart';

class StaffRechargeScreen extends StatefulWidget {
  final String shopId;
  final String staffId;
  final String staffName;
  const StaffRechargeScreen({
    super.key,
    required this.shopId,
    required this.staffId,
    required this.staffName,
  });

  @override
  State<StaffRechargeScreen> createState() => _StaffRechargeScreenState();
}

class _StaffRechargeScreenState extends State<StaffRechargeScreen> {
  final _mobile = TextEditingController();
  final _amount = TextEditingController();
  final _customer = TextEditingController();
  final _notes = TextEditingController();
  String _operator = 'Jio';
  String _type = 'Prepaid';
  String _pay = 'Cash';
  String? _error;
  bool _saving = false;
  late final Stream<List<RechargeRequest>> _mine = RechargeRequestStore
      .instance
      .watch(widget.shopId, staffId: widget.staffId);

  @override
  void initState() {
    super.initState();
    _mobile.addListener(() {
      final c = CustomerCrm.maybeInstance?.lookupByPhone(_mobile.text);
      if (c != null && _customer.text.trim().isEmpty) _customer.text = c.name;
    });
  }

  @override
  void dispose() {
    for (final c in [_mobile, _amount, _customer, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final amt = double.tryParse(_amount.text.trim()) ?? 0;
    final e = rechargeRequestError(
        mobile: _mobile.text,
        operator: _operator,
        amount: amt,
        paymentMode: _pay,
        customerName: _customer.text);
    if (e != null) {
      setState(() => _error = e);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final r = await RechargeRequestStore.instance.submit(
        shopId: widget.shopId,
        mobile: _mobile.text,
        operator: _operator,
        serviceType: _type,
        amount: amt,
        paymentMode: _pay,
        customerName: _customer.text,
        notes: _notes.text,
        staffId: widget.staffId,
        staffName: widget.staffName,
      );
      if (!mounted) return;
      toast(context,
          '${staffRs(r.amount)} ${r.operator} റീചാർജ് രേഖപ്പെടുത്തി ✓');
      setState(() {
        _saving = false;
        _mobile.clear();
        _amount.clear();
        _customer.clear();
        _notes.clear();
        _pay = 'Cash';
      });
    } catch (e) {
      setState(() {
        _saving = false;
        _error = '$e'.replaceFirst('FormatException: ', '');
      });
    }
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
        child: Text(t,
            style: const TextStyle(
                color: TekColors.textSecondary,
                fontWeight: FontWeight.w700,
                fontSize: 13)),
      );

  Widget _chips(List<String> values, String selected, ValueChanged<String> on,
          {String keyPrefix = '', Map<String, String> labels = const {}}) =>
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final v in values)
          ChoiceChip(
            key: ValueKey('$keyPrefix$v'),
            label: Text(labels[v] ?? v),
            selected: selected == v,
            onSelected: (_) => on(v),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final isDth = _operator == 'Other / DTH' || _type == 'DTH';
    return Scaffold(
      backgroundColor: TekColors.bgMain,
      appBar: AppBar(
        backgroundColor: TekColors.bgMain,
        foregroundColor: TekColors.textPrimary,
        title: const Text('റീചാർജ്',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          TextField(
            key: const ValueKey('rc-mobile'),
            controller: _mobile,
            keyboardType: TextInputType.phone,
            style: const TextStyle(
                color: TekColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: 1),
            decoration: staffInput(
                isDth ? 'നമ്പർ / Customer ID' : 'മൊബൈൽ നമ്പർ',
                icon: Icons.phone_android_rounded),
          ),
          _label('ഓപ്പറേറ്റർ'),
          _chips(kRechargeOperators, _operator,
              (v) => setState(() {
                    _operator = v;
                    if (v == 'Other / DTH') _type = 'DTH';
                    if (v != 'Other / DTH' && _type == 'DTH') _type = 'Prepaid';
                  }),
              keyPrefix: 'rc-op-'),
          const SizedBox(height: 8),
          _chips(kRechargeServiceTypes, _type, (v) => setState(() => _type = v),
              keyPrefix: 'rc-type-'),
          _label('തുക'),
          TextField(
            key: const ValueKey('rc-amount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            style: const TextStyle(
                color: TekColors.textPrimary,
                fontSize: 20,
                fontWeight: FontWeight.w800),
            decoration: staffInput('റീചാർജ് തുക', prefix: '₹ '),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final a in kRechargeQuickAmounts)
              ActionChip(
                key: ValueKey('rc-amt-$a'),
                label: Text('₹$a'),
                onPressed: () => setState(() => _amount.text = '$a'),
              ),
          ]),
          _label('കസ്റ്റമർ പണം തന്നത്'),
          _chips(kRechargePayModes, _pay, (v) => setState(() => _pay = v),
              keyPrefix: 'rc-pay-',
              labels: const {
                'Cash': 'Cash',
                'UPI': 'UPI / GPay',
                'Credit / Due': 'കടം',
              }),
          if (_pay == 'Credit / Due') ...[
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('rc-customer'),
              controller: _customer,
              textCapitalization: TextCapitalization.words,
              style: staffText,
              decoration: staffInput('കസ്റ്റമറുടെ പേര് (കടം)',
                  icon: Icons.person_rounded),
            ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _notes,
            style: staffText,
            decoration: staffInput('കുറിപ്പ് (ഇല്ലെങ്കിൽ ഒഴിവാക്കാം)',
                icon: Icons.notes_rounded),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_error!,
                  key: const ValueKey('rc-error'),
                  style: const TextStyle(color: TekColors.error)),
            ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const ValueKey('rc-save'),
            style: FilledButton.styleFrom(
              backgroundColor: TekColors.primary,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.bolt_rounded),
            label: Text(
                (double.tryParse(_amount.text.trim()) ?? 0) > 0
                    ? 'റീചാർജ് രേഖപ്പെടുത്തുക ${staffRs(double.parse(_amount.text.trim()))}'
                    : 'റീചാർജ് രേഖപ്പെടുത്തുക',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'ഉടമ PC-യിൽ സ്ഥിരീകരിക്കുമ്പോൾ മാത്രമേ റീചാർജ് കണക്കിൽ ചേരൂ.',
              textAlign: TextAlign.center,
              style: TextStyle(color: TekColors.textMuted, fontSize: 12),
            ),
          ),
          _label('ഇന്ന് ഞാൻ ചെയ്തത്'),
          StreamBuilder<List<RechargeRequest>>(
            stream: _mine,
            builder: (context, snap) {
              final now = DateTime.now();
              final today = (snap.data ?? const <RechargeRequest>[])
                  .where((r) => DateUtils.isSameDay(r.createdAt, now))
                  .toList();
              if (today.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text('ഇന്ന് ഒന്നുമില്ല',
                      style: TextStyle(color: TekColors.textMuted)),
                );
              }
              return Column(children: [
                for (final r in today)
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
                              Text('${r.mobile} • ${r.operator}',
                                  style: staffText),
                              Text(
                                  '${DateFormat('hh:mm a').format(r.createdAt)} • ${r.paymentMode == 'Credit / Due' ? 'കടം' : r.paymentMode}',
                                  style: const TextStyle(
                                      color: TekColors.textMuted,
                                      fontSize: 12)),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(staffRs(r.amount),
                                style: const TextStyle(
                                    color: TekColors.textPrimary,
                                    fontWeight: FontWeight.w800)),
                            _status(r.status),
                          ],
                        ),
                      ]),
                    ),
                  ),
              ]);
            },
          ),
        ],
      ),
    );
  }

  Widget _status(RechargeRequestStatus s) {
    final (label, color) = switch (s) {
      RechargeRequestStatus.pending => ('കാത്തിരിക്കുന്നു', TekColors.warning),
      RechargeRequestStatus.confirmed => ('സ്ഥിരീകരിച്ചു ✓', TekColors.success),
      RechargeRequestStatus.rejected => ('തള്ളി', TekColors.error),
    };
    return Text(label,
        style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w700));
  }
}
