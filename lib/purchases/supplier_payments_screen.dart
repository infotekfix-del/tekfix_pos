// Supplier payments: what each supplier is owed, how it was paid (at bill
// entry, later, advance), unpaid bills by age, and a Pay action.
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../main.dart'
    show Db, boxParties, boxPurchaseBills, boxVendorPayments, toast;
import '../spares/spare_groups.dart';
import '../ui/dashboard/dashboard_tokens.dart';
import 'purchase_bill_service.dart';
import 'purchase_models.dart';
import 'vendor_ledger_screen.dart';

// ---------------------------------------------------------------------------
// Look
// ---------------------------------------------------------------------------

const _bg = DashboardColors.bgDarkNavyStart;
const _card = DashboardColors.surface;
const _cardAlt = DashboardColors.surfaceAlt;
const _line = DashboardColors.border;
const _text = DashboardColors.textWhite;
const _muted = DashboardColors.textMuted;
const _accent = DashboardColors.neonBlue;
const _primary = DashboardColors.primaryBlue;
const _green = DashboardColors.neonGreen;
const _amber = DashboardColors.neonOrange;
const _red = DashboardColors.neonPink;
const _sky = Color(0xFF38BDF8);

final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
String _rs(num v) => _inr.format(v);
final _d = DateFormat('dd MMM yyyy');
final _dShort = DateFormat('dd MMM');

TextStyle _t(double size,
        {FontWeight w = FontWeight.w400,
        Color c = _text,
        bool num = false,
        double? ls}) =>
    DashboardTypography.inter(
            fontSize: size, fontWeight: w, color: c, letterSpacing: ls)
        .copyWith(
            fontFeatures: num ? const [FontFeature.tabularFigures()] : null);

TextStyle _caps(Color c) => _t(11, w: FontWeight.w600, c: c, ls: 0.6);

BoxDecoration _panel({Color color = _card, double r = 14}) => BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(r),
      border: Border.all(color: _line),
    );

/// Short label + colour for a payment record.
(String, Color) _kind(VendorPaymentRecord p) {
  if (p.isReturn) return ('Return', DashboardColors.neonPurple);
  if (p.isAdvance) return ('Advance', _sky);
  if ((p.notes ?? '').contains('during purchase bill entry')) {
    return ('At bill entry', _accent);
  }
  return ('Bill payment', _green);
}

Color _ageColor(int days) => days > 60
    ? _red
    : days > 30
        ? _amber
        : _muted;

// ---------------------------------------------------------------------------
// Data
// ---------------------------------------------------------------------------

class _Sup {
  final dynamic key;
  final String name, phone;
  final double balance, paid;
  final DateTime? lastPaid;
  final int dueBills, oldestDays;
  _Sup(this.key, this.name, this.phone, this.balance, this.paid, this.lastPaid,
      this.dueBills, this.oldestDays);
}

class _Data {
  final sups = <_Sup>[];
  double totalDue = 0, overdue = 0, paidMonth = 0, advance = 0;
  int suppliersDue = 0, overdueBills = 0, paymentsMonth = 0;
  final aging = [0.0, 0.0, 0.0, 0.0]; // 0-30, 31-60, 61-90, 90+
  final recent = <(VendorPaymentRecord, String)>[];

  /// [group]: kItemGroupSpare for spare-parts vendors only, null for all.
  _Data([String? group]) {
    final svc = PurchaseBillService.instance;
    final now = DateTime.now();
    for (final v in svc.getVendors()) {
      final key = v['key'];
      if (group != null) {
        final raw = Db.parties.get(key);
        final spare = raw is Map && isSpareVendor(raw);
        if (spare != (group == kItemGroupSpare)) continue;
      }
      final name = '${v['name']}';
      final st = svc.getVendorPaymentStatement(key);
      final bal = st['balance'] as double;
      final pays = st['payments'] as List<VendorPaymentRecord>;
      final unpaid = svc.getUnpaidBills(key);
      var oldest = 0;
      for (final b in unpaid) {
        final days = now.difference(b.purchaseDate).inDays;
        if (days > oldest) oldest = days;
        aging[days > 90
            ? 3
            : days > 60
                ? 2
                : days > 30
                    ? 1
                    : 0] += b.balanceDue;
        if (days > 30) {
          overdue += b.balanceDue;
          overdueBills++;
        }
      }
      DateTime? last;
      for (final p in pays) {
        if (p.isReturn) continue;
        last ??= p.paymentDate;
        if (p.paymentDate.year == now.year && p.paymentDate.month == now.month) {
          paidMonth += p.amount;
          paymentsMonth++;
        }
        recent.add((p, name));
      }
      if (bal > 0) {
        totalDue += bal;
        suppliersDue++;
      } else if (bal < 0) {
        advance -= bal;
      }
      sups.add(_Sup(key, name, '${v['phone']}', bal,
          st['totalPaid'] as double, last, unpaid.length, oldest));
    }
    sups.sort((a, b) => b.balance.compareTo(a.balance));
    recent.sort((a, b) => b.$1.paymentDate.compareTo(a.$1.paymentDate));
    if (recent.length > 8) recent.removeRange(8, recent.length);
  }
}

// ---------------------------------------------------------------------------
// Screen
// ---------------------------------------------------------------------------

class SupplierPaymentsScreen extends StatefulWidget {
  /// Inside the Purchase Bills screen (no app bar of its own).
  final bool embedded;
  final dynamic initialVendorKey;

  /// kItemGroupSpare: only spare-parts vendors (Spares screen).
  final String? vendorGroup;

  /// Extra button in the supplier list header.
  final Widget? listAction;
  const SupplierPaymentsScreen(
      {super.key,
      this.embedded = false,
      this.initialVendorKey,
      this.vendorGroup,
      this.listAction});

  @override
  State<SupplierPaymentsScreen> createState() => _SupplierPaymentsScreenState();
}

class _SupplierPaymentsScreenState extends State<SupplierPaymentsScreen> {
  final _search = TextEditingController();
  dynamic _sel;
  // Spares tab lists every spare vendor; Supplier Payments starts on "To pay".
  late bool _dueOnly = widget.vendorGroup == null;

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

  List<_Sup> _visible(_Data d) {
    final q = _search.text.trim().toLowerCase();
    return d.sups
        .where((s) => !_dueOnly || s.balance > 0)
        .where((s) =>
            q.isEmpty || s.name.toLowerCase().contains(q) || s.phone.contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final body = ColoredBox(
      color: _bg,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          Hive.box(boxPurchaseBills).listenable(),
          Hive.box(boxVendorPayments).listenable(),
          Hive.box(boxParties).listenable(),
        ]),
        builder: (context, _) => LayoutBuilder(builder: (context, c) {
          final d = _Data(widget.vendorGroup);
          final wide = c.maxWidth >= 1000;
          if (_sel != null && !wide) {
            return _Detail(
              key: ValueKey('$_sel'),
              vendorKey: _sel,
              onBack: () => setState(() => _sel = null),
            );
          }
          if (!wide) {
            return ListView(
              padding: const EdgeInsets.all(14),
              children: [
                _Kpis(d: d, columns: 2),
                const SizedBox(height: 14),
                Container(
                  decoration: _panel(),
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    _listHeader(d),
                    for (final s in _visible(d)) _row(s),
                    if (_visible(d).isEmpty) _emptyList(),
                  ]),
                ),
                const SizedBox(height: 14),
                _Overview(d: d, compact: true),
              ],
            );
          }
          final rows = _visible(d);
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Kpis(d: d, columns: 4),
                const SizedBox(height: 16),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        width: 360,
                        decoration: _panel(),
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          _listHeader(d),
                          Expanded(
                            child: rows.isEmpty
                                ? _emptyList()
                                : ListView.builder(
                                    itemCount: rows.length,
                                    itemBuilder: (_, i) => _row(rows[i]),
                                  ),
                          ),
                        ]),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Container(
                          decoration: _panel(),
                          clipBehavior: Clip.antiAlias,
                          child: _sel == null
                              ? SingleChildScrollView(
                                  padding: const EdgeInsets.all(22),
                                  child: _Overview(d: d),
                                )
                              : _Detail(
                                  key: ValueKey('$_sel'),
                                  vendorKey: _sel,
                                  onBack: () => setState(() => _sel = null),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _card,
        foregroundColor: _text,
        title: Text('Supplier Payments',
            style: _t(17, w: FontWeight.w700)),
      ),
      body: body,
    );
  }

  Widget _listHeader(_Data d) {
    final dueCount = d.sups.where((s) => s.balance > 0).length;
    Widget seg(String label, bool on) => Expanded(
          child: GestureDetector(
            onTap: () => setState(() => _dueOnly = on),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: _dueOnly == on ? _cardAlt : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: _dueOnly == on ? _line : Colors.transparent),
              ),
              alignment: Alignment.center,
              child: Text(label,
                  style: _t(12.5,
                      w: FontWeight.w600,
                      c: _dueOnly == on ? _text : _muted)),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: _line))),
      child: Column(children: [
        Row(children: [
          Flexible(
            child: Text(
                widget.vendorGroup == kItemGroupSpare
                    ? 'Spare vendors'
                    : 'Suppliers',
                overflow: TextOverflow.ellipsis,
                style: _t(15, w: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
          Text('${d.sups.length}', style: _t(13, c: _muted, num: true)),
          const Spacer(),
          if (widget.listAction != null) widget.listAction!,
        ]),
        const SizedBox(height: 10),
        SizedBox(
          height: 38,
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            style: _t(13.5),
            decoration: InputDecoration(
              hintText: 'Search name or phone',
              hintStyle: _t(13.5, c: _muted),
              prefixIcon:
                  const Icon(Icons.search_rounded, size: 18, color: _muted),
              filled: true,
              fillColor: _bg,
              contentPadding: EdgeInsets.zero,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(9),
                  borderSide: const BorderSide(color: _line)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(9),
                  borderSide: const BorderSide(color: _line)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
              color: _bg, borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            seg('To pay · $dueCount', true),
            seg('All · ${d.sups.length}', false),
          ]),
        ),
      ]),
    );
  }

  Widget _emptyList() => Padding(
        padding: const EdgeInsets.all(28),
        child: Center(
          child: Text(
              _dueOnly ? 'Nothing to pay. All settled.' : 'No suppliers found',
              style: _t(13, c: _muted)),
        ),
      );

  Widget _row(_Sup s) {
    final sel = '${s.key}' == '$_sel';
    final String status;
    final Color statusColor;
    if (s.balance > 0) {
      status = s.oldestDays > 30
          ? '${s.dueBills} bill${s.dueBills == 1 ? '' : 's'} · ${s.oldestDays}d old'
          : s.dueBills > 0
              ? '${s.dueBills} bill${s.dueBills == 1 ? '' : 's'} due'
              : 'Opening balance';
      statusColor = s.oldestDays > 30 ? _ageColor(s.oldestDays) : _muted;
    } else if (s.balance < 0) {
      status = 'Advance';
      statusColor = _green;
    } else {
      status = 'Settled';
      statusColor = _muted;
    }
    return Material(
      color: sel ? _accent.withValues(alpha: 0.08) : Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _sel = sel ? null : s.key),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                  color: sel ? _accent : Colors.transparent, width: 3),
              bottom: const BorderSide(color: _line, width: 0.6),
            ),
          ),
          child: Row(children: [
            _Initials(s.name, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _t(14, w: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(
                      s.lastPaid == null
                          ? 'No payments yet'
                          : 'Last paid ${_dShort.format(s.lastPaid!)}',
                      style: _t(12, c: _muted)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(s.balance == 0 ? '—' : _rs(s.balance.abs()),
                    style: _t(14,
                        w: FontWeight.w700,
                        c: s.balance < 0
                            ? _green
                            : s.balance == 0
                                ? _muted
                                : _text,
                        num: true)),
                const SizedBox(height: 3),
                Text(status, style: _t(11.5, c: statusColor)),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

class _Initials extends StatelessWidget {
  final String name;
  final double size;
  const _Initials(this.name, {this.size = 36});
  @override
  Widget build(BuildContext context) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final ini = parts.isEmpty
        ? '?'
        : (parts.length == 1
                ? parts.first.substring(0, 1)
                : '${parts[0][0]}${parts[1][0]}')
            .toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _cardAlt,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: _line),
      ),
      child: Text(ini,
          style: _t(size * 0.36, w: FontWeight.w700, c: DashboardColors.textLight)),
    );
  }
}

// ---------------------------------------------------------------------------
// KPI tiles
// ---------------------------------------------------------------------------

class _Kpis extends StatelessWidget {
  final _Data d;
  final int columns;
  const _Kpis({required this.d, required this.columns});

  @override
  Widget build(BuildContext context) {
    final full = columns == 4; // phones get the short captions only
    final tiles = [
      _Kpi(Icons.account_balance_wallet_outlined, 'BALANCE DUE', d.totalDue,
          '${full ? 'ഇനി കൊടുക്കാനുള്ളത് · ' : ''}${d.suppliersDue} suppliers',
          _text),
      _Kpi(Icons.schedule_rounded, full ? 'OVERDUE 30+ DAYS' : 'OVERDUE',
          d.overdue, '${d.overdueBills} bills over 30 days',
          d.overdue > 0 ? _amber : _text),
      _Kpi(Icons.north_east_rounded, full ? 'PAID THIS MONTH' : 'THIS MONTH',
          d.paidMonth,
          '${full ? 'ഈ മാസം കൊടുത്തത് · ' : ''}${d.paymentsMonth} payments',
          _text),
      _Kpi(Icons.savings_outlined, full ? 'ADVANCE WITH SUPPLIERS' : 'ADVANCE',
          d.advance, full ? 'അഡ്വാൻസ് കൊടുത്തത്' : 'Paid in advance', _text),
    ];
    if (columns == 4) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: tiles[i]),
            ],
          ],
        ),
      );
    }
    return Column(children: [
      for (var r = 0; r < 2; r++) ...[
        if (r > 0) const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: tiles[r * 2]),
            const SizedBox(width: 10),
            Expanded(child: tiles[r * 2 + 1]),
          ]),
        ),
      ],
    ]);
  }
}

class _Kpi extends StatelessWidget {
  final IconData icon;
  final String label, caption;
  final double value;
  final Color valueColor;
  const _Kpi(this.icon, this.label, this.value, this.caption, this.valueColor);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: _panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 15, color: _muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _caps(_muted)),
            ),
          ]),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(_rs(value),
                style: _t(22, w: FontWeight.w700, c: valueColor, num: true)),
          ),
          const SizedBox(height: 4),
          Text(caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: _t(11.5, c: _muted)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Overview (no supplier picked)
// ---------------------------------------------------------------------------

class _Overview extends StatelessWidget {
  final _Data d;
  final bool compact;
  const _Overview({required this.d, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final maxAge = d.aging.fold<double>(0, (m, v) => v > m ? v : m);
    const ageLabels = ['0–30 days', '31–60 days', '61–90 days', '90+ days'];
    const ageColors = [_accent, _amber, Color(0xFFF97316), _red];

    final aging = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle('Unpaid bills by age', 'ബില്ലുകൾ എത്ര പഴയത്'),
        const SizedBox(height: 14),
        for (var i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              SizedBox(
                  width: 92, child: Text(ageLabels[i], style: _t(12.5, c: _muted))),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Stack(children: [
                    Container(height: 8, color: _cardAlt),
                    FractionallySizedBox(
                      widthFactor: maxAge == 0 ? 0 : d.aging[i] / maxAge,
                      child: Container(height: 8, color: ageColors[i]),
                    ),
                  ]),
                ),
              ),
              SizedBox(
                width: 120,
                child: Text(_rs(d.aging[i]),
                    textAlign: TextAlign.right,
                    style: _t(13,
                        w: FontWeight.w600,
                        c: d.aging[i] == 0 ? _muted : _text,
                        num: true)),
              ),
            ]),
          ),
      ],
    );

    final recent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle('Recent payments', 'അവസാനം കൊടുത്തവ'),
        const SizedBox(height: 8),
        if (d.recent.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text('No payments recorded yet', style: _t(13, c: _muted)),
          ),
        for (final (p, name) in d.recent)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: _line, width: 0.6))),
            child: Row(children: [
              SizedBox(
                  width: 62,
                  child: Text(_dShort.format(p.paymentDate),
                      style: _t(12.5, c: _muted, num: true))),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _t(13.5, w: FontWeight.w600)),
                    Text('${p.paymentMethod} · ${_kind(p).$1}',
                        style: _t(12, c: _muted)),
                  ],
                ),
              ),
              Text(_rs(p.amount),
                  style: _t(13.5, w: FontWeight.w600, num: true)),
            ]),
          ),
      ],
    );

    if (compact) {
      return Column(children: [
        Container(
            padding: const EdgeInsets.all(16), decoration: _panel(), child: aging),
        const SizedBox(height: 14),
        Container(
            padding: const EdgeInsets.all(16), decoration: _panel(), child: recent),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Overview', style: _t(20, w: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('Pick a supplier on the left to see their bills, payments and to pay.',
            style: _t(13, c: _muted)),
        const SizedBox(height: 26),
        aging,
        const SizedBox(height: 26),
        recent,
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title, ml;
  const _SectionTitle(this.title, this.ml);
  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(title, style: _t(15, w: FontWeight.w700)),
          const SizedBox(width: 8),
          Flexible(
              child: Text(ml,
                  overflow: TextOverflow.ellipsis, style: _t(12, c: _muted))),
        ],
      );
}

// ---------------------------------------------------------------------------
// One supplier
// ---------------------------------------------------------------------------

class _Detail extends StatefulWidget {
  final dynamic vendorKey;
  final VoidCallback onBack;
  const _Detail({super.key, required this.vendorKey, required this.onBack});
  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  int _tab = 0; // 0 bills, 1 payments

  Future<void> _pay({PurchaseBill? bill}) async {
    final res = await showDialog<Map<String, double>>(
      context: context,
      builder: (_) => _PayDialog(vendorKey: widget.vendorKey, bill: bill),
    );
    if (res == null || !mounted) return;
    final total = res.values.fold<double>(0, (s, v) => s + v);
    toast(context, 'Payment of ${_rs(total)} saved');
    setState(() => _tab = 1);
  }

  @override
  Widget build(BuildContext context) {
    final svc = PurchaseBillService.instance;
    final v = svc.getVendors().cast<Map<String, dynamic>?>().firstWhere(
        (e) => '${e?['key']}' == '${widget.vendorKey}',
        orElse: () => null);
    if (v == null) {
      return Center(child: Text('Supplier not found', style: _t(13, c: _muted)));
    }
    final name = '${v['name']}';
    final phone = '${v['phone']}';
    final st = svc.getVendorPaymentStatement(widget.vendorKey);
    final pays = st['payments'] as List<VendorPaymentRecord>;
    final unpaid = svc.getUnpaidBills(widget.vendorKey);
    final bal = st['balance'] as double;
    final opening = st['opening'] as double;
    final returns = st['totalReturns'] as double;

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 720;
      final pad = wide ? 24.0 : 14.0;
      return ListView(
        padding: EdgeInsets.fromLTRB(pad, wide ? 20 : 8, pad, 28),
        children: [
          if (!wide || MediaQuery.sizeOf(context).width < 1000)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: widget.onBack,
                style: TextButton.styleFrom(
                    foregroundColor: _muted, padding: EdgeInsets.zero),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: Text('All suppliers', style: _t(13, c: _muted)),
              ),
            ),
          _header(name, phone, wide),
          const SizedBox(height: 18),
          _balanceStrip(st, bal, returns, wide),
          const SizedBox(height: 14),
          _paidBreakdown(pays, opening),
          const SizedBox(height: 22),
          _tabs(unpaid.length, pays.length),
          const SizedBox(height: 4),
          if (_tab == 0) _billsTable(unpaid, wide) else _paysTable(pays, wide),
        ],
      );
    });
  }

  Widget _header(String name, String phone, bool wide) {
    final statementBtn = OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: DashboardColors.textLight,
          side: const BorderSide(color: _line),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => VendorLedgerScreen(
                  vendorKey: widget.vendorKey, vendorName: name)),
        ),
        icon: const Icon(Icons.description_outlined, size: 17),
        label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Statement',
                style: _t(13.5,
                    w: FontWeight.w600, c: DashboardColors.textLight))),
      );
    final payBtn = FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: _primary,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        onPressed: () => _pay(),
        icon: const Icon(Icons.add_rounded, size: 19, color: Colors.white),
        label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('പണം കൊടുക്കുക',
                style: _t(14, w: FontWeight.w700, c: Colors.white))),
      );
    final actions = Row(mainAxisSize: MainAxisSize.min, children: [
      statementBtn,
      const SizedBox(width: 10),
      payBtn,
    ]);
    final id = Row(children: [
      _Initials(name, size: 46),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _t(20, w: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(phone.isEmpty ? 'Supplier' : 'Supplier · $phone',
                style: _t(13, c: _muted)),
            const SizedBox(height: 4),
            _spareToggle(),
          ],
        ),
      ),
    ]);
    if (wide) {
      return Row(children: [Expanded(child: id), actions]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      id,
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: payBtn),
        const SizedBox(width: 10),
        statementBtn,
      ]),
    ]);
  }

  /// Marks this supplier as a spare-parts vendor (Spares screen).
  Widget _spareToggle() {
    final raw = Db.parties.get(widget.vendorKey);
    final on = raw is Map && isSpareVendor(raw);
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () async {
        await setVendorSpare(widget.vendorKey, !on);
        if (mounted) setState(() {});
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: on ? _amber.withValues(alpha: 0.12) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: on ? _amber : _line),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(on ? Icons.check_rounded : Icons.add_rounded,
              size: 14, color: on ? _amber : _muted),
          const SizedBox(width: 4),
          Text(on ? 'Spare vendor' : 'Mark as spare vendor',
              style: _t(11.5, w: FontWeight.w600, c: on ? _amber : _muted)),
        ]),
      ),
    );
  }

  Widget _balanceStrip(
      Map<String, dynamic> st, double bal, double returns, bool wide) {
    final cells = <Widget>[
      _stat('PURCHASES', 'ആകെ വാങ്ങിയത്', st['totalPurchases'] as double, _text),
      _stat('PAID', 'കൊടുത്തത്', st['totalPaid'] as double, _text),
      if (returns > 0) _stat('RETURNS', 'റിട്ടേൺ', returns, _text),
      _stat(
          bal < 0 ? 'ADVANCE' : 'BALANCE DUE',
          bal < 0 ? 'അഡ്വാൻസ് ഉണ്ട്' : 'ഇനി കൊടുക്കാനുള്ളത്',
          bal.abs(),
          bal > 0
              ? _amber
              : bal < 0
                  ? _green
                  : _text,
          big: true),
    ];
    return Container(
      decoration: _panel(color: _bg, r: 12),
      child: wide
          ? IntrinsicHeight(
              child: Row(children: [
                for (var i = 0; i < cells.length; i++) ...[
                  if (i > 0) const VerticalDivider(width: 1, color: _line),
                  Expanded(child: cells[i]),
                ],
              ]),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                cells.last,
                const Divider(height: 1, color: _line),
                IntrinsicHeight(
                  child: Row(children: [
                    for (var i = 0; i < cells.length - 1; i++) ...[
                      if (i > 0) const VerticalDivider(width: 1, color: _line),
                      Expanded(child: cells[i]),
                    ],
                  ]),
                ),
              ],
            ),
    );
  }

  Widget _stat(String label, String ml, double v, Color color,
          {bool big = false}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: _caps(_muted)),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(_rs(v),
                  style: _t(big ? 21 : 17,
                      w: FontWeight.w700, c: color, num: true)),
            ),
            const SizedBox(height: 2),
            Text(ml,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _t(11.5, c: _muted)),
          ],
        ),
      );

  Widget _paidBreakdown(List<VendorPaymentRecord> pays, double opening) {
    final sums = <String, double>{
      'At bill entry': 0,
      'Bill payment': 0,
      'Advance': 0,
    };
    for (final p in pays) {
      if (p.isReturn) continue;
      final k = _kind(p).$1;
      sums[k] = (sums[k] ?? 0) + p.amount;
    }
    final total = sums.values.fold<double>(0, (s, v) => s + v);
    const colors = {
      'At bill entry': _accent,
      'Bill payment': _green,
      'Advance': _sky,
    };
    const ml = {
      'At bill entry': 'ബിൽ ചേർത്തപ്പോൾ',
      'Bill payment': 'പിന്നീട് കൊടുത്തത്',
      'Advance': 'അഡ്വാൻസ് / വേറെ',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('HOW IT WAS PAID', style: _caps(_muted)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 8,
            child: total == 0
                ? Container(color: _cardAlt)
                : Row(children: [
                    for (final e in sums.entries)
                      if (e.value > 0)
                        Expanded(
                          flex: (e.value / total * 1000).round().clamp(1, 1000),
                          child: Container(color: colors[e.key]),
                        ),
                  ]),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 22, runSpacing: 10, children: [
          for (final e in sums.entries)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                      color: colors[e.key], shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_rs(e.value),
                        style: _t(13.5, w: FontWeight.w600, num: true)),
                    Text('${e.key} · ${ml[e.key]}',
                        overflow: TextOverflow.ellipsis,
                        style: _t(11.5, c: _muted)),
                  ],
                ),
              ),
            ]),
          if (opening != 0)
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.info_outline_rounded, size: 14, color: _muted),
              const SizedBox(width: 6),
              Flexible(
                child: Text('Opening balance ${_rs(opening)} included',
                    overflow: TextOverflow.ellipsis,
                    style: _t(12, c: _muted)),
              ),
            ]),
        ]),
      ],
    );
  }

  Widget _tabs(int bills, int pays) {
    Widget tab(int i, String label, int n) {
      final on = _tab == i;
      return InkWell(
        onTap: () => setState(() => _tab = i),
        child: Container(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 10),
          margin: const EdgeInsets.only(right: 26),
          decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(
                    color: on ? _accent : Colors.transparent, width: 2)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label,
                style: _t(14, w: FontWeight.w600, c: on ? _text : _muted)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(
                  color: on ? _accent.withValues(alpha: 0.18) : _cardAlt,
                  borderRadius: BorderRadius.circular(20)),
              child: Text('$n',
                  style: _t(11.5,
                      w: FontWeight.w700, c: on ? _accent : _muted, num: true)),
            ),
          ]),
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: _line))),
      child: Wrap(children: [
        tab(0, 'Unpaid bills', bills),
        tab(1, 'Payments', pays),
      ]),
    );
  }

  Widget _th(String s, {int flex = 1, bool right = false}) => Expanded(
        flex: flex,
        child: Text(s,
            textAlign: right ? TextAlign.right : TextAlign.left,
            style: _caps(_muted)),
      );

  Widget _empty(IconData icon, String msg) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Column(children: [
          Icon(icon, color: _muted, size: 30),
          const SizedBox(height: 10),
          Text(msg, style: _t(13, c: _muted)),
        ]),
      );

  Widget _billsTable(List<PurchaseBill> bills, bool wide) {
    if (bills.isEmpty) {
      return _empty(Icons.check_circle_outline_rounded,
          'All bills are paid · എല്ലാ ബില്ലുകളും അടച്ചു');
    }
    final now = DateTime.now();
    Widget ageChip(int days) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: _ageColor(days).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text('${days}d',
              style: _t(11.5, w: FontWeight.w600, c: _ageColor(days), num: true)),
        );
    String billNo(PurchaseBill b) =>
        b.vendorInvoiceNumber.isNotEmpty ? b.vendorInvoiceNumber : b.billNumber;
    Widget payBtn(PurchaseBill b) => TextButton(
          style: TextButton.styleFrom(
            foregroundColor: _accent,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            minimumSize: const Size(0, 34),
          ),
          onPressed: () => _pay(bill: b),
          child: Text('Pay', style: _t(13, w: FontWeight.w700, c: _accent)),
        );

    if (!wide) {
      return Column(children: [
        for (final b in bills)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: _line, width: 0.6))),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Flexible(
                        child: Text(billNo(b),
                            overflow: TextOverflow.ellipsis,
                            style: _t(14, w: FontWeight.w600)),
                      ),
                      const SizedBox(width: 8),
                      ageChip(now.difference(b.purchaseDate).inDays),
                    ]),
                    const SizedBox(height: 3),
                    Text(
                        '${_d.format(b.purchaseDate)} · Total ${_rs(b.grandTotal)}',
                        style: _t(12, c: _muted)),
                  ],
                ),
              ),
              Text(_rs(b.balanceDue),
                  style: _t(14, w: FontWeight.w700, num: true)),
              payBtn(b),
            ]),
          ),
      ]);
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 14, 0, 8),
        child: Row(children: [
          _th('BILL', flex: 3),
          _th('DATE', flex: 2),
          _th('AGE'),
          _th('TOTAL', flex: 2, right: true),
          _th('PAID', flex: 2, right: true),
          _th('DUE', flex: 2, right: true),
          const SizedBox(width: 70),
        ]),
      ),
      for (final b in bills)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: _line, width: 0.6))),
          child: Row(children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(billNo(b),
                      overflow: TextOverflow.ellipsis,
                      style: _t(13.5, w: FontWeight.w600)),
                  if (b.vendorInvoiceNumber.isNotEmpty)
                    Text(b.billNumber, style: _t(11.5, c: _muted)),
                ],
              ),
            ),
            Expanded(
                flex: 2,
                child: Text(_d.format(b.purchaseDate),
                    style: _t(13, c: DashboardColors.textLight, num: true))),
            Expanded(
                child: Align(
                    alignment: Alignment.centerLeft,
                    child: ageChip(now.difference(b.purchaseDate).inDays))),
            Expanded(
                flex: 2,
                child: Text(_rs(b.grandTotal),
                    textAlign: TextAlign.right,
                    style: _t(13, c: DashboardColors.textLight, num: true))),
            Expanded(
                flex: 2,
                child: Text(_rs(b.paidAmount),
                    textAlign: TextAlign.right,
                    style: _t(13, c: _muted, num: true))),
            Expanded(
                flex: 2,
                child: Text(_rs(b.balanceDue),
                    textAlign: TextAlign.right,
                    style: _t(13.5, w: FontWeight.w700, num: true))),
            SizedBox(
                width: 70,
                child: Align(alignment: Alignment.centerRight, child: payBtn(b))),
          ]),
        ),
    ]);
  }

  Widget _paysTable(List<VendorPaymentRecord> pays, bool wide) {
    if (pays.isEmpty) {
      return _empty(Icons.receipt_long_outlined,
          'No payments yet · ഇതുവരെ കൊടുത്തിട്ടില്ല');
    }
    String refOf(VendorPaymentRecord p) {
      final r = p.transactionReference.trim();
      return r.isEmpty || r.startsWith('Payment for') ? '' : r;
    }

    String billOf(VendorPaymentRecord p) =>
        p.billNumber.isEmpty || p.billNumber == 'ADVANCE' ? '—' : p.billNumber;
    Widget kind(VendorPaymentRecord p) {
      final (label, color) = _kind(p);
      return Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 8),
        Flexible(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: _t(13, c: DashboardColors.textLight))),
      ]);
    }

    if (!wide) {
      return Column(children: [
        for (final p in pays)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: _line, width: 0.6))),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    kind(p),
                    const SizedBox(height: 3),
                    Text(
                      [
                        _d.format(p.paymentDate),
                        if (!p.isReturn) p.paymentMethod,
                        if (billOf(p) != '—') billOf(p),
                        if (refOf(p).isNotEmpty) refOf(p),
                      ].join(' · '),
                      style: _t(12, c: _muted),
                    ),
                  ],
                ),
              ),
              Text((p.isReturn ? '− ' : '') + _rs(p.amount),
                  style: _t(14, w: FontWeight.w700, num: true)),
            ]),
          ),
      ]);
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(0, 14, 0, 8),
        child: Row(children: [
          _th('DATE', flex: 2),
          _th('TYPE', flex: 3),
          _th('METHOD', flex: 2),
          _th('BILL', flex: 2),
          _th('REFERENCE', flex: 3),
          _th('AMOUNT', flex: 2, right: true),
        ]),
      ),
      for (final p in pays)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: _line, width: 0.6))),
          child: Row(children: [
            Expanded(
                flex: 2,
                child: Text(_d.format(p.paymentDate),
                    style: _t(13, c: DashboardColors.textLight, num: true))),
            Expanded(flex: 3, child: kind(p)),
            Expanded(
                flex: 2,
                child: Text(p.isReturn ? '—' : p.paymentMethod,
                    style: _t(13, c: DashboardColors.textLight))),
            Expanded(
                flex: 2,
                child: Text(billOf(p),
                    overflow: TextOverflow.ellipsis,
                    style: _t(13, c: _muted))),
            Expanded(
                flex: 3,
                child: Text(refOf(p).isEmpty ? '—' : refOf(p),
                    overflow: TextOverflow.ellipsis,
                    style: _t(13, c: _muted))),
            Expanded(
                flex: 2,
                child: Text((p.isReturn ? '− ' : '') + _rs(p.amount),
                    textAlign: TextAlign.right,
                    style: _t(13.5, w: FontWeight.w700, num: true))),
          ]),
        ),
    ]);
  }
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
  late String _mode; // auto | bill | advance
  String? _billKey;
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
    if (widget.bill != null) {
      _mode = 'bill';
      _billKey = '${widget.bill!.key}';
      _amount.text = widget.bill!.balanceDue.toStringAsFixed(2);
    } else {
      _mode = _unpaid.isEmpty ? 'advance' : 'auto';
      _billKey = _unpaid.isEmpty ? null : '${_unpaid.first.key}';
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _ref.dispose();
    _notes.dispose();
    super.dispose();
  }

  double get _amt => double.tryParse(_amount.text.replaceAll(',', '').trim()) ?? 0;

  PurchaseBill? get _chosenBill => _unpaid
      .cast<PurchaseBill?>()
      .firstWhere((b) => '${b!.key}' == _billKey, orElse: () => null);

  double get _fullAmount => _mode == 'bill'
      ? (_chosenBill?.balanceDue ?? 0)
      : (_balance > 0 ? _balance : 0);

  String _billNo(PurchaseBill b) =>
      b.vendorInvoiceNumber.isNotEmpty ? b.vendorInvoiceNumber : b.billNumber;

  /// How the typed amount will be recorded.
  List<(String, double, bool)> _allocation() {
    var left = (_amt * 100).round();
    final out = <(String, double, bool)>[];
    if (left <= 0) return out;
    if (_mode != 'advance') {
      for (final b in _unpaid) {
        if (_mode == 'bill' && '${b.key}' != _billKey) continue;
        if (left <= 0) break;
        final p = left < b.balanceDuePaise ? left : b.balanceDuePaise;
        out.add(('Bill ${_billNo(b)}', p / 100, p == b.balanceDuePaise));
        left -= p;
      }
    }
    if (left > 0) out.add(('Advance (no bill)', left / 100, false));
    return out;
  }

  Future<void> _save() async {
    if (_amt <= 0) {
      toast(context, 'Enter the amount · തുക ചേർക്കുക', error: true);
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
        billKey: _mode == 'bill' ? _billKey : null,
        advanceOnly: _mode == 'advance',
      );
      if (mounted) Navigator.pop(context, res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      toast(context, '$e', error: true);
    }
  }

  InputDecoration _dec(String hint, {Widget? prefix}) => InputDecoration(
        hintText: hint,
        hintStyle: _t(13.5, c: _muted),
        prefixIcon: prefix,
        filled: true,
        fillColor: _bg,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _line)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _line)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _accent)),
      );

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 18),
        child: Text(s, style: _caps(_muted)),
      );

  Widget _option(String mode, String title, String sub) {
    final on = _mode == mode;
    return GestureDetector(
      onTap: () => setState(() => _mode = mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(
          color: on ? _accent.withValues(alpha: 0.08) : _bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: on ? _accent : _line),
        ),
        child: Row(children: [
          Icon(on ? Icons.radio_button_checked : Icons.radio_button_off,
              size: 18, color: on ? _accent : _muted),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _t(13.5, w: FontWeight.w600)),
                Text(sub, style: _t(12, c: _muted)),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final alloc = _allocation();
    final narrow = MediaQuery.sizeOf(context).width < 560;
    return Dialog(
      backgroundColor: _card,
      insetPadding: EdgeInsets.symmetric(
          horizontal: narrow ? 10 : 40, vertical: narrow ? 16 : 32),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: _line)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 10, 14),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Record payment', style: _t(18, w: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(
                          '$_vendorName · ${_balance >= 0 ? 'due ${_rs(_balance)}' : 'advance ${_rs(-_balance)}'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _t(13, c: _muted)),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded, color: _muted),
                ),
              ]),
            ),
            const Divider(height: 1, color: _line),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _label('AMOUNT · തുക'),
                    TextField(
                      controller: _amount,
                      autofocus: true,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: _t(24, w: FontWeight.w700, num: true),
                      onChanged: (_) => setState(() {}),
                      decoration: _dec('0.00',
                          prefix: Padding(
                            padding: const EdgeInsets.only(left: 14, right: 6),
                            child: Text('₹',
                                style: _t(22, w: FontWeight.w600, c: _muted)),
                          )).copyWith(
                        prefixIconConstraints:
                            const BoxConstraints(minWidth: 0, minHeight: 0),
                        suffixIcon: _fullAmount > 0
                            ? Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: TextButton(
                                  onPressed: () => setState(() => _amount.text =
                                      _fullAmount.toStringAsFixed(2)),
                                  child: Text('Full ${_rs(_fullAmount)}',
                                      style: _t(12.5,
                                          w: FontWeight.w600, c: _accent)),
                                ),
                              )
                            : null,
                      ),
                    ),
                    _label('APPLY TO · എന്തിന്'),
                    if (_unpaid.isNotEmpty) ...[
                      _option('auto', 'Oldest bills first',
                          'Clears ${_unpaid.length} unpaid bill${_unpaid.length == 1 ? '' : 's'} from the oldest'),
                      _option('bill', 'A specific bill', 'Choose one bill'),
                      if (_mode == 'bill')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8, left: 28),
                          child: DropdownButtonFormField<String>(
                            initialValue: _billKey,
                            isExpanded: true,
                            dropdownColor: _cardAlt,
                            style: _t(13.5),
                            decoration: _dec(''),
                            items: [
                              for (final b in _unpaid)
                                DropdownMenuItem(
                                  value: '${b.key}',
                                  child: Text(
                                    '${_billNo(b)} · ${_dShort.format(b.purchaseDate)} · due ${_rs(b.balanceDue)}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (v) => setState(() => _billKey = v),
                          ),
                        ),
                    ],
                    _option('advance', 'Advance / on account',
                        'Not for a bill · ബില്ലില്ലാതെ'),
                    _label('PAID BY'),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final m in const [
                        'Cash',
                        'UPI',
                        'Bank Transfer',
                        'Cheque',
                        'Card',
                        'Other'
                      ])
                        GestureDetector(
                          onTap: () => setState(() => _method = m),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 120),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: _method == m
                                  ? _accent.withValues(alpha: 0.12)
                                  : _bg,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                  color: _method == m ? _accent : _line),
                            ),
                            child: Text(m == 'Bank Transfer' ? 'Bank' : m,
                                style: _t(13,
                                    w: FontWeight.w600,
                                    c: _method == m ? _text : _muted)),
                          ),
                        ),
                    ]),
                    _label('DATE & REFERENCE'),
                    Flex(
                      direction: narrow ? Axis.vertical : Axis.horizontal,
                      crossAxisAlignment: narrow
                          ? CrossAxisAlignment.stretch
                          : CrossAxisAlignment.center,
                      children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _text,
                          side: const BorderSide(color: _line),
                          backgroundColor: _bg,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 15),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: _date,
                            firstDate: DateTime(2020),
                            lastDate:
                                DateTime.now().add(const Duration(days: 1)),
                          );
                          if (d != null) setState(() => _date = d);
                        },
                        icon: const Icon(Icons.event_outlined,
                            size: 17, color: _muted),
                        label: Text(_d.format(_date), style: _t(13.5)),
                      ),
                      const SizedBox(width: 10, height: 10),
                      if (narrow)
                        TextField(
                          controller: _ref,
                          style: _t(13.5),
                          decoration: _dec('UPI / cheque / ref no.'),
                        )
                      else
                        Expanded(
                          child: TextField(
                            controller: _ref,
                            style: _t(13.5),
                            decoration: _dec('UPI / cheque / ref no.'),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _notes,
                      style: _t(13.5),
                      decoration: _dec('Note (optional)'),
                    ),
                    if (alloc.isNotEmpty) ...[
                      _label('WILL BE RECORDED AS'),
                      Container(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                        decoration: _panel(color: _bg, r: 10),
                        child: Column(children: [
                          for (final (label, amt, full) in alloc)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(children: [
                                Expanded(
                                    child: Text(label,
                                        overflow: TextOverflow.ellipsis,
                                        style: _t(13.5,
                                            c: DashboardColors.textLight))),
                                if (full)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 10),
                                    child: Text('fully paid',
                                        style: _t(11.5,
                                            w: FontWeight.w600, c: _green)),
                                  ),
                                Text(_rs(amt),
                                    style: _t(13.5,
                                        w: FontWeight.w700, num: true)),
                              ]),
                            ),
                        ]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: _line),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Row(children: [
                TextButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: Text('Cancel', style: _t(14, c: _muted)),
                ),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _primary,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : Text(
                          _amt > 0 ? 'Save payment · ${_rs(_amt)}' : 'Save payment',
                          style: _t(14, w: FontWeight.w700, c: Colors.white)),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
