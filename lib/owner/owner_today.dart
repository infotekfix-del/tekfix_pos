// ============================================================================
// TEKFIX ERP - OWNER PHONE: TODAY'S FIGURES
// Same rules as the PC dashboard (returned bills skipped, returned amount
// taken off, business day = saleDate, else createdAt, in local time).
// ============================================================================

double _d(dynamic v) =>
    v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0.0);
double _r2(double v) => (v * 100).round() / 100;

DateTime? _day(dynamic raw) {
  final p = DateTime.tryParse('${raw ?? ''}');
  if (p == null) return null;
  final l = p.toLocal();
  return DateTime(l.year, l.month, l.day);
}

bool _returned(Map s) =>
    s['returned'] == true || '${s['status'] ?? ''}'.toUpperCase() == 'RETURNED';

class OwnerToday {
  final double sales;
  final int bills;
  final double yesterdaySales;
  final double cashIn; // cash paid for today's bills
  final double upiIn; // UPI / card paid for today's bills
  final double creditGiven; // today's bills left unpaid
  final double expenses;
  final double cashInHand;
  final double bank;
  final double receivable; // all customers who owe the shop
  final int customersOwing;
  final int staffPresent;
  final int staffTotal;

  const OwnerToday({
    required this.sales,
    required this.bills,
    required this.yesterdaySales,
    required this.cashIn,
    required this.upiIn,
    required this.creditGiven,
    required this.expenses,
    required this.cashInHand,
    required this.bank,
    required this.receivable,
    required this.customersOwing,
    required this.staffPresent,
    required this.staffTotal,
  });

  /// "+12%" / "-5%" against yesterday, or null when yesterday had no sales.
  String? get changeVsYesterday {
    if (yesterdaySales <= 0) return null;
    final pct = (sales - yesterdaySales) / yesterdaySales * 100;
    return '${pct >= 0 ? '+' : '-'}${pct.abs().toStringAsFixed(0)}%';
  }
}

OwnerToday computeOwnerToday({
  required Iterable<dynamic> sales,
  required Iterable<dynamic> expenses,
  required Iterable<dynamic> parties,
  required Iterable<dynamic> staff,
  required double cashInHand,
  required double bank,
  DateTime? now,
}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final yesterday = today.subtract(const Duration(days: 1));
  final todayKey =
      '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

  var total = 0.0, yTotal = 0.0, cash = 0.0, upi = 0.0, due = 0.0;
  var bills = 0;
  for (final v in sales) {
    if (v is! Map || _returned(v)) continue;
    final day = _day(v['saleDate'] ?? v['createdAt']);
    if (day == null) continue;
    final amt = _d(v['total']) - _d(v['returnedAmount']);
    if (day == today) {
      total += amt > 0 ? amt : 0;
      bills++;
      cash += _d(v['cash']);
      upi += _d(v['upi']) + _d(v['card']);
      due += _d(v['due']);
    } else if (day == yesterday) {
      yTotal += amt > 0 ? amt : 0;
    }
  }

  var exp = 0.0;
  for (final v in expenses) {
    if (v is! Map) continue;
    if (_day(v['date'] ?? v['createdAt']) == today) exp += _d(v['amount']);
  }

  var receivable = 0.0;
  var owing = 0;
  for (final v in parties) {
    if (v is! Map || '${v['type'] ?? 'Customer'}' == 'Supplier') continue;
    final bal = _d(v['balance']);
    if (bal > 0.005) {
      receivable += bal;
      owing++;
    }
  }

  var present = 0, staffCount = 0;
  for (final v in staff) {
    if (v is! Map || v['active'] == false) continue;
    staffCount++;
    final mark = '${((v['attendance'] as Map?) ?? const {})[todayKey] ?? ''}';
    if (mark.isNotEmpty && mark != 'Absent') present++;
  }

  return OwnerToday(
    sales: _r2(total),
    bills: bills,
    yesterdaySales: _r2(yTotal),
    cashIn: _r2(cash),
    upiIn: _r2(upi),
    creditGiven: _r2(due),
    expenses: _r2(exp),
    cashInHand: _r2(cashInHand),
    bank: _r2(bank),
    receivable: _r2(receivable),
    customersOwing: owing,
    staffPresent: present,
    staffTotal: staffCount,
  );
}
