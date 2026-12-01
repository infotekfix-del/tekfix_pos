// സപ്ലയർ പേയ്മെന്റ്: every supplier's purchases, payments (at bill entry,
// later, advance), returns and balance, with a Pay button.
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../main.dart' show boxParties, boxPurchaseBills, boxVendorPayments, toast;
import '../ui/dashboard/dashboard_tokens.dart';
import 'purchase_bill_service.dart';
import 'purchase_models.dart';
import 'vendor_ledger_screen.dart';

final _money = NumberFormat('#,##0.00');
String _rs(num v) => '₹${_money.format(v)}';
final _day = DateFormat('dd MMM yyyy');

class SupplierPaymentsScreen extends StatefulWidget {
  /// Inside the Purchase Bills screen (no app bar of its own).
  final bool embedded;
  final dynamic initialVendorKey;
  const SupplierPaymentsScreen(
      {super.key, this.embedded = false, this.initialVendorKey});

  @override
  State<SupplierPaymentsScreen> createState() => _SupplierPaymentsScreenState();
}

class _SupplierPaymentsScreenState extends State<SupplierPaymentsScreen> {
  final _svc = PurchaseBillService.instance;
  final _search = TextEditingController();
  dynamic _sel;
  bool _onlyDue = false;

  @override
  void initState() {
    super.initState();
    _sel = widget.initialVendorKey;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<_Row> _rows() {
    final q = _search.text.trim().toLowerCase();
    final rows = <_Row>[];
    for (final v in _svc.getVendors()) {
      final name = '${v['name']}';
      final phone = '${v['phone']}';
      if (q.isNotEmpty &&
          !name.toLowerCase().contains(q) &&
          !phone.contains(q)) {
        continue;
      }
      final st = _svc.getVendorPaymentStatement(v['key']);
      final bal = st['balance'] as double;
      if (_onlyDue && bal <= 0) continue;
      final pays = (st['payments'] as List<VendorPaymentRecord>)
          .where((p) => !p.isReturn);
      rows.add(_Row(v['key'], name, phone, bal, st['totalPaid'] as double,
          pays.isEmpty ? null : pays.first.paymentDate));
    }
    rows.sort((a, b) => b.balance.compareTo(a.balance));
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final body = ListenableBuilder(
      listenable: Listenable.merge([
        Hive.box(boxPurchaseBills).listenable(),
        Hive.box(boxVendorPayments).listenable(),
        Hive.box(boxParties).listenable(),
      ]),
      builder: (context, _) => LayoutBuilder(builder: (context, c) {
        final rows = _rows();
        final wide = c.maxWidth >= 900;
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 360, child: _list(rows)),
              const VerticalDivider(width: 1, color: DashboardColors.border),
              Expanded(
                child: _sel == null
                    ? const _Hint()
                    : _Detail(
                        key: ValueKey('$_sel'),
                        vendorKey: _sel,
                        onPay: _pay,
                      ),
              ),
            ],
          );
        }
        if (_sel != null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _sel = null),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('എല്ലാ സപ്ലയർമാരും'),
                ),
              ),
              Expanded(
                  child: _Detail(
                      key: ValueKey('$_sel'), vendorKey: _sel, onPay: _pay)),
            ],
          );
        }
        return _list(rows);
      }),
    );
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: DashboardColors.bgDarkNavyStart,
      appBar: AppBar(
        backgroundColor: DashboardColors.surface,
        title: const Text('സപ്ലയർ പേയ്മെന്റ് (Supplier Payments)'),
      ),
      body: body,
    );
  }

  Widget _list(List<_Row> rows) {
    final totalDue =
        rows.fold<double>(0, (s, r) => s + (r.balance > 0 ? r.balance : 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: DashboardColors.alertOrange.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: DashboardColors.alertOrange.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.account_balance_wallet_rounded,
                    color: DashboardColors.alertOrange),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('എല്ലാ സപ്ലയർമാർക്കും ഇനി കൊടുക്കാനുള്ളത്',
                      style: TextStyle(
                          color: DashboardColors.textLight, fontSize: 12.5)),
                ),
                Text(_rs(totalDue),
                    style: const TextStyle(
                        color: DashboardColors.alertOrange,
                        fontSize: 16,
                        fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'സപ്ലയർ തിരയുക (name / phone)',
              hintStyle: const TextStyle(color: DashboardColors.textMuted),
              prefixIcon: const Icon(Icons.search_rounded,
                  color: DashboardColors.textMuted),
              filled: true,
              fillColor: DashboardColors.surfaceAlt,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Wrap(spacing: 8, children: [
            ChoiceChip(
              label: const Text('എല്ലാം'),
              selected: !_onlyDue,
              onSelected: (_) => setState(() => _onlyDue = false),
            ),
            ChoiceChip(
              label: const Text('കൊടുക്കാനുള്ളവർ മാത്രം'),
              selected: _onlyDue,
              onSelected: (_) => setState(() => _onlyDue = true),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: rows.isEmpty
              ? const Center(
                  child: Text('സപ്ലയർമാർ ഇല്ല',
                      style: TextStyle(color: DashboardColors.textMuted)))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 20),
                  itemCount: rows.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) => _rowTile(rows[i]),
                ),
        ),
      ],
    );
  }

  Widget _rowTile(_Row r) {
    final sel = '${r.key}' == '$_sel';
    final (label, color) = _balanceLabel(r.balance);
    return Material(
      color: sel
          ? DashboardColors.accentBg
          : DashboardColors.surface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _sel = r.key),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withValues(alpha: 0.15),
                child: Text(
                    r.name.isEmpty ? '?' : r.name[0].toUpperCase(),
                    style:
                        TextStyle(color: color, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 14)),
                    Text(
                      [
                        'കൊടുത്തത് ${_rs(r.paid)}',
                        if (r.lastPaid != null)
                          'അവസാനം ${_day.format(r.lastPaid!)}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: DashboardColors.textMuted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(r.balance == 0 ? '—' : _rs(r.balance.abs()),
                      style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w800,
                          fontSize: 14)),
                  Text(label,
                      style: TextStyle(color: color, fontSize: 10.5)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pay(dynamic vendorKey, {PurchaseBill? bill}) async {
    final res = await showDialog<Map<String, double>>(
      context: context,
      builder: (_) => _PayDialog(vendorKey: vendorKey, bill: bill),
    );
    if (res == null || !mounted) return;
    final parts = res.entries
        .map((e) =>
            '${e.key == 'ADVANCE' ? 'അഡ്വാൻസ്' : e.key}: ${_rs(e.value)}')
        .join(', ');
    toast(context, 'പണം കൊടുത്തത് രേഖപ്പെടുത്തി — $parts');
    setState(() {});
  }
}

(String, Color) _balanceLabel(double bal) {
  if (bal > 0) return ('ഇനി കൊടുക്കാൻ', DashboardColors.alertOrange);
  if (bal < 0) return ('അഡ്വാൻസ് ഉണ്ട്', DashboardColors.neonGreen);
  return ('തീർന്നു', DashboardColors.textMuted);
}

class _Row {
  final dynamic key;
  final String name, phone;
  final double balance, paid;
  final DateTime? lastPaid;
  _Row(this.key, this.name, this.phone, this.balance, this.paid,
      this.lastPaid);
}

class _Hint extends StatelessWidget {
  const _Hint();
  @override
  Widget build(BuildContext context) => const Center(
        child: Text('ഇടതു വശത്ത് നിന്ന് ഒരു സപ്ലയറെ തിരഞ്ഞെടുക്കുക',
            style: TextStyle(color: DashboardColors.textMuted)),
      );
}

// ---------------------------------------------------------------------------
// One supplier
// ---------------------------------------------------------------------------

class _Detail extends StatelessWidget {
  final dynamic vendorKey;
  final Future<void> Function(dynamic vendorKey, {PurchaseBill? bill}) onPay;
  const _Detail({super.key, required this.vendorKey, required this.onPay});

  @override
  Widget build(BuildContext context) {
    final svc = PurchaseBillService.instance;
    final v = svc.getVendors().cast<Map<String, dynamic>?>().firstWhere(
        (e) => '${e?['key']}' == '$vendorKey',
        orElse: () => null);
    if (v == null) return const _Hint();
    final st = svc.getVendorPaymentStatement(vendorKey);
    final pays = st['payments'] as List<VendorPaymentRecord>;
    final unpaid = svc.getUnpaidBills(vendorKey);
    final bal = st['balance'] as double;
    final opening = st['opening'] as double;
    final (balLabel, balColor) = _balanceLabel(bal);

    double sumKind(bool Function(VendorPaymentRecord) f) =>
        pays.where(f).fold(0.0, (s, p) => s + p.amount);
    final atEntry = sumKind((p) =>
        !p.isReturn &&
        !p.isAdvance &&
        (p.notes ?? '').contains('during purchase bill entry'));
    final advance = sumKind((p) => p.isAdvance && !p.isReturn);
    final later = (st['totalPaid'] as double) - atEntry - advance;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Header
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${v['name']}',
                    style: DashboardTypography.poppins(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: Colors.white)),
                if ('${v['phone']}'.isNotEmpty)
                  Text('📞 ${v['phone']}',
                      style: const TextStyle(
                          color: DashboardColors.textMuted, fontSize: 12.5)),
              ],
            ),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: DashboardColors.neonGreen,
                  foregroundColor: Colors.black,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                ),
                onPressed: () => onPay(vendorKey),
                icon: const Icon(Icons.payments_rounded),
                label: const Text('പണം കൊടുക്കുക (Pay)',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: DashboardColors.neonPurple,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => VendorLedgerScreen(
                          vendorKey: vendorKey, vendorName: '${v['name']}')),
                ),
                icon: const Icon(Icons.menu_book_rounded, size: 18),
                label: const Text('ലെഡ്ജർ'),
              ),
            ]),
          ],
        ),
        const SizedBox(height: 14),

        // Big balance
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: balColor.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: balColor.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  bal < 0
                      ? 'അഡ്വാൻസ് ഉണ്ട് (we paid extra)'
                      : 'ഇനി കൊടുക്കാനുള്ളത് (Balance to pay)',
                  style: const TextStyle(
                      color: DashboardColors.textLight, fontSize: 13.5),
                ),
              ),
              Text(bal == 0 ? '₹0.00 ✓' : _rs(bal.abs()),
                  style: TextStyle(
                      color: balColor,
                      fontSize: 22,
                      fontWeight: FontWeight.w900)),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // How the balance is made
        _Card(
          title: 'കണക്ക് (How the balance comes)',
          child: Column(children: [
            if (opening != 0)
              _line('പഴയ ബാക്കി (Opening balance)', opening),
            _line('ആകെ വാങ്ങിയത് (Purchases)', st['totalPurchases'] as double),
            _line('ആകെ കൊടുത്തത് (Paid)', -(st['totalPaid'] as double),
                color: DashboardColors.neonGreen),
            Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Column(children: [
                _line('• ബിൽ ചേർത്തപ്പോൾ കൊടുത്തത്', atEntry,
                    small: true),
                _line('• ബില്ലിന് പിന്നീട് കൊടുത്തത്', later, small: true),
                _line('• അഡ്വാൻസ് / വേറെ കൊടുത്തത്', advance, small: true),
              ]),
            ),
            if ((st['totalReturns'] as double) > 0)
              _line('റിട്ടേൺ (Returns)', -(st['totalReturns'] as double),
                  color: DashboardColors.neonPurple),
            const Divider(color: DashboardColors.border),
            _line(balLabel, bal.abs(), color: balColor, bold: true),
          ]),
        ),
        const SizedBox(height: 12),

        // Unpaid bills
        _Card(
          title: 'കൊടുക്കാനുള്ള ബില്ലുകൾ (Unpaid bills) — ${unpaid.length}',
          child: unpaid.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('എല്ലാ ബില്ലുകളും അടച്ചു ✓',
                      style: TextStyle(color: DashboardColors.neonGreen)),
                )
              : Column(
                  children: [
                    for (final b in unpaid)
                      _billTile(context, b),
                  ],
                ),
        ),
        const SizedBox(height: 12),

        // Payment history
        _Card(
          title: 'പണം കൊടുത്ത ചരിത്രം (Payment history) — ${pays.length}',
          child: pays.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('ഇതുവരെ പണം കൊടുത്തിട്ടില്ല',
                      style: TextStyle(color: DashboardColors.textMuted)),
                )
              : Column(children: [for (final p in pays) _payTile(p)]),
        ),
        const SizedBox(height: 30),
      ],
    );
  }

  Widget _line(String label, double v,
      {Color? color, bool bold = false, bool small = false}) {
    final style = TextStyle(
      color: color ?? (small ? DashboardColors.textMuted : DashboardColors.textLight),
      fontSize: small ? 12 : (bold ? 15 : 13.5),
      fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(child: Text(label, style: style)),
        Text(v < 0 ? '− ${_rs(-v)}' : _rs(v), style: style),
      ]),
    );
  }

  Widget _billTile(BuildContext context, PurchaseBill b) {
    final days = DateTime.now().difference(b.purchaseDate).inDays;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DashboardColors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  b.vendorInvoiceNumber.isNotEmpty
                      ? 'ബിൽ ${b.vendorInvoiceNumber} (${b.billNumber})'
                      : b.billNumber,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700),
                ),
                Text(
                  '${_day.format(b.purchaseDate)} · $days ദിവസം · '
                  'ആകെ ${_rs(b.grandTotal)} · കൊടുത്തത് ${_rs(b.paidAmount)}',
                  style: const TextStyle(
                      color: DashboardColors.textMuted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_rs(b.balanceDue),
                  style: const TextStyle(
                      color: DashboardColors.alertOrange,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              SizedBox(
                height: 30,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: DashboardColors.neonGreen,
                    side: const BorderSide(color: DashboardColors.neonGreen),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: () => onPay(vendorKey, bill: b),
                  child: const Text('Pay'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _payTile(VendorPaymentRecord p) {
    final c = p.isReturn
        ? DashboardColors.neonPurple
        : (p.isAdvance ? DashboardColors.neonBlue : DashboardColors.neonGreen);
    final ref = p.transactionReference.trim();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DashboardColors.surfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border(left: BorderSide(color: c, width: 3)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(_day.format(p.paymentDate),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(PurchaseBillService.paymentKind(p),
                    style: TextStyle(color: c, fontSize: 12)),
                Text(
                  [
                    if (!p.isReturn) p.paymentMethod,
                    if (p.billNumber.isNotEmpty && p.billNumber != 'ADVANCE')
                      p.billNumber,
                    if (ref.isNotEmpty && !ref.startsWith('Payment for'))
                      'Ref: $ref',
                  ].join(' · '),
                  style: const TextStyle(
                      color: DashboardColors.textMuted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          Text(_rs(p.amount),
              style: TextStyle(
                  color: c, fontWeight: FontWeight.w800, fontSize: 14)),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final String title;
  final Widget child;
  const _Card({required this.title, required this.child});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: DashboardColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: DashboardColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14)),
            const SizedBox(height: 8),
            child,
          ],
        ),
      );
}

// ---------------------------------------------------------------------------
// Pay dialog
// ---------------------------------------------------------------------------

class _PayDialog extends StatefulWidget {
  final dynamic vendorKey;
  final PurchaseBill? bill;
  const _PayDialog({required this.vendorKey, this.bill});
  @override
  State<_PayDialog> createState() => _PayDialogState();
}

class _PayDialogState extends State<_PayDialog> {
  final _svc = PurchaseBillService.instance;
  final _amount = TextEditingController();
  final _ref = TextEditingController();
  final _notes = TextEditingController();
  // 'auto' = oldest bills first, 'advance', or a bill key.
  late String _target;
  String _method = 'Cash';
  DateTime _date = DateTime.now();
  bool _saving = false;
  late final List<PurchaseBill> _unpaid;
  late final double _balance;
  late final String _vendorName;

  @override
  void initState() {
    super.initState();
    _unpaid = _svc.getUnpaidBills(widget.vendorKey);
    _balance =
        _svc.getVendorPaymentStatement(widget.vendorKey)['balance'] as double;
    final v = _svc.getVendors().cast<Map<String, dynamic>?>().firstWhere(
        (e) => '${e?['key']}' == '${widget.vendorKey}',
        orElse: () => null);
    _vendorName = '${v?['name'] ?? ''}';
    _target = widget.bill != null ? '${widget.bill!.key}' : 'auto';
    final pre = widget.bill?.balanceDue ?? (_balance > 0 ? _balance : 0);
    if (pre > 0) _amount.text = pre.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _amount.dispose();
    _ref.dispose();
    _notes.dispose();
    super.dispose();
  }

  double get _amt => double.tryParse(_amount.text.trim()) ?? 0;

  /// What will happen with the typed amount, in words.
  String _preview() {
    var left = (_amt * 100).round();
    if (left <= 0) return '';
    final out = <String>[];
    if (_target != 'advance') {
      for (final b in _unpaid) {
        if (_target != 'auto' && '${b.key}' != _target) continue;
        if (left <= 0) break;
        final p = left < b.balanceDuePaise ? left : b.balanceDuePaise;
        out.add('${b.vendorInvoiceNumber.isNotEmpty ? b.vendorInvoiceNumber : b.billNumber}: ${_rs(p / 100)}'
            '${p == b.balanceDuePaise ? ' (മുഴുവൻ)' : ''}');
        left -= p;
      }
    }
    if (left > 0) out.add('അഡ്വാൻസ് / വേറെ: ${_rs(left / 100)}');
    return out.join('\n');
  }

  Future<void> _save() async {
    if (_amt <= 0) {
      toast(context, 'തുക ചേർക്കുക', error: true);
      return;
    }
    setState(() => _saving = true);
    final auth = context.read<AuthController>();
    try {
      final res = await _svc.payVendor(
        vendorKey: widget.vendorKey,
        vendorName: _vendorName,
        amount: _amt,
        paymentDate: _date,
        paymentMethod: _method,
        transactionReference: _ref.text.trim(),
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        staffId: auth.uid,
        staffName: auth.name.isNotEmpty ? auth.name : 'Owner',
        billKey: _target == 'auto' || _target == 'advance' ? null : _target,
        advanceOnly: _target == 'advance',
      );
      if (mounted) Navigator.pop(context, res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      toast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview();
    InputDecoration dec(String label, IconData icon) => InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: DashboardColors.textMuted),
          prefixIcon: Icon(icon, color: DashboardColors.neonBlue, size: 20),
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.05),
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        );
    return AlertDialog(
      backgroundColor: DashboardColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
      title: Text('$_vendorName — പണം കൊടുക്കുക',
          style: const TextStyle(color: Colors.white, fontSize: 17)),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _balance >= 0
                    ? 'ഇനി കൊടുക്കാനുള്ളത്: ${_rs(_balance)}'
                    : 'ഇപ്പോൾ അഡ്വാൻസ് ഉണ്ട്: ${_rs(-_balance)}',
                style: const TextStyle(
                    color: DashboardColors.alertOrange,
                    fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amount,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: Colors.white, fontSize: 18),
                onChanged: (_) => setState(() {}),
                decoration: dec('തുക (Amount ₹) *', Icons.currency_rupee),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _target,
                isExpanded: true,
                dropdownColor: DashboardColors.surfaceAlt,
                style: const TextStyle(color: Colors.white),
                decoration: dec('എന്തിന് (Pay towards)', Icons.receipt_long),
                items: [
                  const DropdownMenuItem(
                      value: 'auto',
                      child: Text('പഴയ ബില്ലുകൾ ആദ്യം (Oldest bills first)')),
                  for (final b in _unpaid)
                    DropdownMenuItem(
                      value: '${b.key}',
                      child: Text(
                        '${b.vendorInvoiceNumber.isNotEmpty ? b.vendorInvoiceNumber : b.billNumber}'
                        ' · ${_day.format(b.purchaseDate)} · ബാക്കി ${_rs(b.balanceDue)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const DropdownMenuItem(
                      value: 'advance',
                      child: Text('അഡ്വാൻസ് / ബില്ലില്ലാതെ (Advance)')),
                ],
                onChanged: (v) => setState(() => _target = v ?? 'auto'),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in const [
                    'Cash',
                    'UPI',
                    'Bank Transfer',
                    'Cheque',
                    'Card',
                    'Other'
                  ])
                    ChoiceChip(
                      label: Text(m),
                      selected: _method == m,
                      onSelected: (_) => setState(() => _method = m),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now().add(const Duration(days: 1)),
                  );
                  if (d != null) setState(() => _date = d);
                },
                icon: const Icon(Icons.event_rounded, size: 18),
                label: Text('തീയതി: ${_day.format(_date)}'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ref,
                style: const TextStyle(color: Colors.white),
                decoration: dec('UPI / ചെക്ക് / Ref നമ്പർ', Icons.tag),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _notes,
                style: const TextStyle(color: Colors.white),
                decoration: dec('കുറിപ്പ് (Note)', Icons.notes),
              ),
              if (preview.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: DashboardColors.neonGreen.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('ഇങ്ങനെ രേഖപ്പെടുത്തും:\n$preview',
                      style: const TextStyle(
                          color: DashboardColors.textLight, fontSize: 12.5)),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('റദ്ദാക്കുക'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: DashboardColors.neonGreen,
              foregroundColor: Colors.black),
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.check_rounded),
          label: const Text('സേവ് ചെയ്യുക',
              style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }
}
