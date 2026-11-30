// ============================================================================
// TEKFIX ERP - STAFF CREDIT BOOK (കടം) rules
// Who owes the shop money, adding a credit entry, and collecting a payment.
// Uses the same records as the PC: the customer party's `balance` (positive =
// customer owes us) and a sale record with `due` for every credit given, so
// the owner's Parties, Sales and Reminders screens show the same numbers.
// ============================================================================

import 'package:hive/hive.dart';
import 'package:intl/intl.dart';

import '../crm/customer_crm.dart';
import '../crm/customer_models.dart' show CrmCustomer, isCustomerParty;
import '../crm/phone_utils.dart';
import '../main.dart' show Db;
import '../pos/daily_register_models.dart' show kCashCatCustomerDue;
import '../pos/pos_service.dart';

double _d(dynamic v) =>
    v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0.0);
double _r2(double v) => (v * 100).round() / 100;

/// One customer who still owes the shop.
class DueCustomer {
  final dynamic key;
  final String id;
  final String name;
  final String phone;
  final double balance;
  final DateTime? lastCreditAt;
  const DueCustomer({
    required this.key,
    required this.id,
    required this.name,
    required this.phone,
    required this.balance,
    this.lastCreditAt,
  });
}

/// Customers with balance > 0, matching every word of [query] (name or
/// phone). Largest balance first.
List<DueCustomer> dueCustomers(Box parties, {String query = ''}) {
  final words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final out = <DueCustomer>[];
  for (final k in parties.keys) {
    final raw = parties.get(k);
    if (raw is! Map || !isCustomerParty(raw)) continue;
    final bal = _r2(_d(raw['balance']));
    if (bal <= 0) continue;
    final name = '${raw['name'] ?? ''}'.trim();
    final phone = '${raw['phone'] ?? ''}'.trim();
    final hay = '$name $phone'.toLowerCase();
    if (!words.every(hay.contains)) continue;
    out.add(DueCustomer(
      key: k,
      id: '${raw['_id'] ?? ''}',
      name: name.isEmpty ? phone : name,
      phone: phone,
      balance: bal,
      lastCreditAt: DateTime.tryParse('${raw['lastCreditAt'] ?? ''}'),
    ));
  }
  out.sort((a, b) => b.balance.compareTo(a.balance));
  return out;
}

double totalDue(List<DueCustomer> list) =>
    _r2(list.fold(0.0, (s, c) => s + c.balance));

/// Credit bills of this customer (sales with an unpaid part), newest first.
List<Map<String, dynamic>> creditBillsOf(Box sales, DueCustomer c,
    {int limit = 30}) {
  final ph = normalizePhone(c.phone);
  final out = <Map<String, dynamic>>[];
  for (final v in sales.values) {
    if (v is! Map) continue;
    if (_d(v['due']) <= 0) continue;
    final sameId = c.id.isNotEmpty && '${v['customerId'] ?? ''}' == c.id;
    final samePhone =
        ph != null && normalizePhone('${v['customerPhone'] ?? ''}') == ph;
    if (!sameId && !samePhone) continue;
    out.add(Map<String, dynamic>.from(v));
  }
  out.sort((a, b) => '${b['saleDate'] ?? b['createdAt'] ?? ''}'
      .compareTo('${a['saleDate'] ?? a['createdAt'] ?? ''}'));
  return out.length > limit ? out.sublist(0, limit) : out;
}

/// Problems with a credit entry, or null when it can be saved.
String? creditEntryError({
  required String name,
  required String phone,
  required String what,
  required double amount,
  required double paidNow,
}) {
  if (phoneDigits(phone).isEmpty) {
    return 'കസ്റ്റമറുടെ ഫോൺ നമ്പർ നൽകുക (കടത്തിന് നിർബന്ധം)';
  }
  final pe = phoneError(phone);
  if (pe != null) return pe;
  if (name.trim().isEmpty) return 'കസ്റ്റമറുടെ പേര് നൽകുക';
  if (what.trim().isEmpty) return 'എന്ത് സാധനം / സർവീസ് എന്ന് എഴുതുക';
  if (amount <= 0) return 'ശരിയായ തുക നൽകുക';
  if (paidNow < 0 || paidNow >= amount) {
    return 'ഇപ്പോൾ തന്ന തുക ആകെ തുകയേക്കാൾ കുറവായിരിക്കണം';
  }
  return null;
}

/// Saves a credit given at the counter: a sale for [what] of [amount], of
/// which [paidNow] was paid by [mode]; the rest goes on the customer's
/// balance. Returns the sale record.
Future<Map<String, dynamic>> recordCreditSale({
  required String name,
  required String phone,
  required String what,
  required double amount,
  double paidNow = 0,
  String mode = 'Cash',
  String note = '',
  required String shopId,
  required String staffId,
  required String staffName,
  DateTime? now,
}) async {
  final err = creditEntryError(
      name: name, phone: phone, what: what, amount: amount, paidNow: paidNow);
  if (err != null) throw FormatException(err);
  final at = now ?? DateTime.now();
  final total = _r2(amount);
  final paid = _r2(paidNow);
  final due = _r2(total - paid);
  final ph = normalizePhone(phone)!;

  // Find or create the customer (same rules as the POS).
  final crm = CustomerCrm.maybeInstance;
  CrmCustomer? c;
  if (crm != null) c = await crm.resolveForBill(phoneRaw: ph, name: name);
  dynamic partyKey = c?.key;
  if (partyKey == null) {
    // CRM not open (tests / first start): fall back to a plain party.
    for (final k in Db.parties.keys) {
      final p = Db.parties.get(k);
      if (p is Map && normalizePhone('${p['phone'] ?? ''}') == ph) {
        partyKey = k;
        break;
      }
    }
    partyKey ??= await Db.parties.add({
      '_id': CustomerCrm.newId(),
      'name': name.trim(),
      'phone': ph,
      'type': 'Customer',
      'balance': 0.0,
      'createdAt': at.toUtc().toIso8601String(),
    });
  }

  final invoice = await PosService.instance.generateStaffInvoiceId(shopId, staffName);
  final sale = <String, dynamic>{
    'invoice': invoice,
    'saleDate': at.toUtc().toIso8601String(),
    'createdAt': at.toUtc().toIso8601String(),
    'isBackdated': false,
    'customerName': name.trim(),
    'customerPhone': ph,
    ...CustomerCrm.saleFields(c, name: name.trim()),
    '_id': CustomerCrm.newId(),
    'items': [
      {
        'itemId': '',
        'name': what.trim(),
        'sku': '',
        'qty': 1,
        'mrp': total,
        'unitPrice': total,
        'lineTotal': total,
      }
    ],
    'subtotal': total,
    'discount': 0.0,
    'total': total,
    'cash': mode == 'Cash' ? paid : 0.0,
    'upi': mode == 'Cash' ? 0.0 : paid,
    'card': 0.0,
    'due': due,
    'costComplete': false,
    'status': 'SOLD',
    'creditEntry': true,
    if (note.trim().isNotEmpty) 'note': note.trim(),
    'staffId': staffId,
    'staffName': staffName,
  };
  final saleKey = await Db.sales.add(sale);
  try {
    await crm?.indexSaleNow(saleKey, sale);
  } catch (_) {}
  await Db.adjustParty(partyKey, due);
  final p = Db.parties.get(partyKey);
  if (p is Map) {
    await Db.parties.put(partyKey, {
      ...Map<String, dynamic>.from(p),
      'lastCreditAt': at.toIso8601String(),
    });
  }
  if (paid > 0) {
    await Db.moveMoney(mode, paid, 'Sale $invoice');
  }
  await Db.logAction(
      action: 'Credit Sale',
      entity: 'Party',
      entityId: '$partyKey',
      newValue: {
        'invoice': invoice,
        'what': what.trim(),
        'total': total,
        'paid': paid,
        'due': due,
        'by': staffName,
      });
  return sale;
}

/// Customer pays back (part of) what they owe. Same as the PC's
/// "കസ്റ്റമറിൽ നിന്ന് പണം വാങ്ങുക".
Future<void> collectDue({
  required dynamic partyKey,
  required double amount,
  required String mode,
  required String staffName,
}) async {
  final raw = Db.parties.get(partyKey);
  if (raw is! Map) throw const FormatException('കസ്റ്റമറെ കണ്ടില്ല');
  final bal = _r2(_d(raw['balance']));
  final a = _r2(amount);
  if (a <= 0) throw const FormatException('ശരിയായ തുക നൽകുക');
  if (a > bal + 0.009) {
    throw const FormatException('ബാക്കി തുകയേക്കാൾ കൂടുതൽ വാങ്ങാൻ പറ്റില്ല');
  }
  await Db.adjustParty(partyKey, -a);
  await Db.moveMoney(mode, a, 'Received from ${raw['name']}',
      category: kCashCatCustomerDue);
  await Db.logAction(
      action: 'Customer Payment',
      entity: 'Party',
      entityId: '$partyKey',
      newValue: {'amount': a, 'mode': mode, 'by': staffName});
}

/// Polite WhatsApp reminder for a customer who owes money.
String dueReminderText(DueCustomer c, {String shopName = 'TEKFIX DIGITAL'}) {
  final amt = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0)
      .format(c.balance);
  return 'നമസ്കാരം ${c.name},\n'
      '$shopName-ൽ നിങ്ങളുടെ ബാക്കി തുക $amt ആണ്. സൗകര്യം പോലെ അടയ്ക്കാൻ അപേക്ഷ.\n'
      'Your pending balance at $shopName is $amt. Thank you!';
}
