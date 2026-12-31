// =============================================================================
// TEKFIX ERP & POS  —  single-file Flutter app (Hive storage)  •  v2
// (Dark-theme fixed: all text/background colors now follow the active theme)
// =============================================================================
import 'dart:async';
import 'dart:io' show Platform, exit;
import 'dart:math' as math;
import 'dart:convert';
import 'dart:ui';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'core/hive_safe_open.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'auth/auth_controller.dart';
import 'auth/login_gate.dart';
import 'core/device.dart';
import 'recharge/recharge_backend_bridge.dart';
import 'recharge/refill_inbox_service.dart';
import 'recharge/recharge_recovery_engine.dart';
import 'recharge/quick_recharge_screen.dart';
import 'recharge/supabase_recharge_bridge_client.dart';
import 'security/device_security_service.dart';
import 'security/staging_identity_service.dart';
import 'staff/activity_log.dart';
import 'staff/staff_accounts_view.dart';
import 'staff/staff_tracking_view.dart';
import 'sync/sync_engine.dart';
import 'ui/sync_status_icon.dart';
import 'attendance/attendance_models.dart';
import 'attendance/attendance_service.dart';
import 'attendance/owner_attendance_dashboard.dart';
import 'attendance/owner_attendance_approvals_view.dart';
import 'attendance/staff_attendance_screen.dart';
import 'orders/owner_orders_view.dart';
import 'reminders/reminder_service.dart';
import 'reminders/reminders_screen.dart';
import 'reminders/followups_screen.dart';
import 'package:geolocator/geolocator.dart';
import 'update/app_update_management_view.dart';
import 'utils/tek_helpers.dart';
import 'utils/timestamp_adapter.dart';
import 'theme/tek_tokens.dart';
import 'orders/order_service.dart';
import 'orders/order_models.dart';
import 'pos/invoice_pdf.dart';
import 'ui/tek_feedback.dart';
import 'ui/tek_global_search_dialog.dart';
import 'ui/dashboard/dashboard_tokens.dart';
import 'ui/dashboard/dashboard_screen.dart';
import 'ui/dashboard/sidebar.dart';
import 'inventory/consumables_service.dart';
import 'ui/dashboard/top_bar.dart';
import 'notifications/notification_service.dart';
import 'notifications/tek_notification_panel.dart';
import 'returns/returns_dashboard_view.dart';
import 'purchases/purchase_bills_dashboard_view.dart';
import 'purchases/vendor_return.dart';
import 'recharge/agent_visit_calendar.dart' show boxAgentVisits;
import 'purchases/purchase_bill_service.dart' show PurchaseBillService;
import 'pos/daily_sales_ledger_view.dart';
import 'pos/daily_register_service.dart';
import 'pos/shift_sales_date_dialog.dart';
import 'staff/salary_calculator.dart';
import 'staff/staff_board.dart';
import 'staff/staff_payroll.dart'
    show applyStaffEdit, kDefaultShiftHours, payrollFor, shiftHoursOf, validateStaffForm;
import 'staff/staff_salary_report.dart';
import 'expenses/expense_management_screen.dart';
import 'expenses/expense_service.dart';
import 'expenses/expense_models.dart';
import 'expenses/expense_cleanup_dialog.dart';
import 'rent/daily_rent_history_view.dart';
import 'owner/owner_ledger_view.dart';
import 'barcode/barcode_print_dialog.dart';
import 'barcode/barcode_label_service.dart';
import 'spares/spare_groups.dart';
import 'spares/spares_view.dart';
import 'inventory/stock_check.dart';
import 'repairs/service_bill_dialog.dart';
import 'migration/feature_upgrade_migration.dart';
import 'crm/crm_app.dart';
import 'crm/customer_crm.dart';
import 'crm/khatabook_import.dart';
import 'crm/customer_models.dart';
import 'crm/pos_customer_panel.dart';
import 'crm/customer_history_screen.dart';
import 'crm/customer_search.dart';
import 'crm/crm_messaging_screen.dart';
import 'pos/whatsapp_invoice_message.dart';
import 'crm/phone_utils.dart' show normalizePhone, phoneError;
import 'repairs/job_intake.dart' show jobReadyMessage, jobReceivedMessage;
import 'repairs/job_intake_actions.dart';
import 'repairs/job_photos.dart';
import 'repairs/device_models.dart';
import 'repairs/job_sheet_pdf.dart';
import 'update/forced_update_gate.dart' show ForcedUpdateGate;
import 'settings/shop_branding.dart'
    show BrandImage, ShopBrandingCard, brandImageBytes;
import 'owner/owner_mobile_shell.dart' show OwnerMobileShell;
import 'repairs/job_items.dart' show jobItemsOf, jobItemsTotal;
import 'repairs/job_items_sheet.dart' show showJobItemsSheet;
import 'pos/new_pos/pos_theme.dart';
import 'pos/new_pos/pos_discovery.dart';
import 'pos/new_pos/pos_customer_logic.dart';
import 'pos/new_pos/pos_cart_logic.dart';
import 'pos/new_pos/pos_payment_logic.dart';
import 'pos/new_pos/customer_display.dart';
import 'pos/new_pos/pos_pin.dart';
import 'pos/new_pos/pos_kiosk_window.dart';
import 'pos/new_pos/customer_display_window.dart';
import 'pos/new_pos/pos_hold_logic.dart';
import 'security/auto_lock_service.dart';
import 'security/admin_pass.dart';
import 'reports/profit_loss_view.dart';
import 'ui/stable_stream_builder.dart';
export 'utils/tek_helpers.dart';
export 'theme/tek_tokens.dart';
export 'ui/dashboard/dashboard_screen.dart';

// New POS UI (feature flag "Use new POS"): drives the same _SaleViewState.
part 'pos/new_pos/new_pos_shell.dart';
part 'pos/new_pos/new_pos_catalog.dart';
part 'pos/new_pos/new_pos_customer.dart';
part 'pos/new_pos/new_pos_cart.dart';
part 'pos/new_pos/new_pos_payment.dart';
part 'pos/new_pos/new_pos_privacy.dart';
part 'pos/new_pos/new_pos_extras.dart';

// -----------------------------------------------------------------------------
// CONSTANTS, FORMATTERS & SMALL HELPERS
// -----------------------------------------------------------------------------
const String boxItems = 'tek_items';
const String boxParties = 'tek_parties';
const String boxSales = 'tek_sales';
const String boxPurchases = 'tek_purchases';
const String boxExpenses = 'tek_expenses';
const String boxBank = 'tek_bank';
const String boxStaff = 'tek_staff';
const String boxSettings = 'tek_settings';
const String boxAudit = 'tek_audit_logs';
const String boxServices = 'tek_service_jobs';
const String boxStockMoves = 'tek_stock_movements';
const String boxSyncQueue = 'tek_sync_queue';
const String boxReturns = 'tek_returns';
const String boxPurchaseBills = 'tek_purchase_bills';
const String boxVendorPayments = 'tek_vendor_payments';
const String boxRecharges = 'tek_recharges';
const String boxRechargeQueue = 'tek_recharge_queue';
const String boxRechargeDeadLetter = 'tek_recharge_dead_letter';
const String boxRechargeReconciliation = 'tek_recharge_reconciliation';
const String boxRechargeWalletLedger = 'tek_recharge_wallet_ledger';
const List<String> allBoxes = [
  boxItems,
  boxParties,
  boxSales,
  boxPurchases,
  boxExpenses,
  boxBank,
  boxStaff,
  boxSettings,
  boxAudit,
  boxServices,
  boxStockMoves,
  boxSyncQueue,
  boxReturns,
  boxPurchaseBills,
  boxVendorPayments,
  boxRecharges,
  boxRechargeQueue,
  boxRechargeDeadLetter,
  boxRechargeReconciliation,
  boxRechargeWalletLedger,
  boxVendorReturns,
  boxAgentVisits,
];

const Color kPrimary = Color(0xFF4F46E5);
const Color kInk = Color(0xFF111827);
const Color kBorder = Color(0xFFE5E7EB);

/// Theme-aware colors (work in both light and dark mode).
Color _muted(BuildContext c) => Theme.of(c).colorScheme.onSurfaceVariant;
Color _line(BuildContext c) => Theme.of(c).colorScheme.outlineVariant;
Color _surface(BuildContext c) => Theme.of(c).colorScheme.surface;

final _rs0 =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _rs2 =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
final _plain = NumberFormat('#,##0.00', 'en_IN');
final dtFormat = DateFormat('dd MMM yyyy, hh:mm a');
final dayFormat = DateFormat('dd MMM yyyy');
final _keyDay = DateFormat('yyyy-MM-dd');
final _keyMonth = DateFormat('yyyy-MM');

String rs(num v) =>
    (v - v.roundToDouble()).abs() < 0.005 ? _rs0.format(v) : _rs2.format(v);
double _d(dynamic v) => tekD(v);
int _i(dynamic v) => tekI(v);
double _r2(double v) => tekR2(v);
DateTime _dt(dynamic v) => tekDt(v);
Map<String, dynamic> _m(dynamic v) => tekM(v);

String _numText(dynamic v) {
  if (v == null) return '';
  final x = _d(v);
  return x == x.roundToDouble() ? x.toStringAsFixed(0) : x.toString();
}

bool _isToday(DateTime d) {
  final n = DateTime.now();
  return d.year == n.year && d.month == n.month && d.day == n.day;
}

bool _isReturned(Map s) => isSaleReturned(s);

/// Cash / UPI actually collected on an invoice (legacy invoices had no split).
double _billCash(Map s) =>
    s.containsKey('cash') ? _d(s['cash']) : _d(s['total']);

// -----------------------------------------------------------------------------
// DATABASE LAYER
// -----------------------------------------------------------------------------
class Db {
  static Box get items => Hive.box(boxItems);
  static Box get parties => Hive.box(boxParties);
  static Box get sales => Hive.box(boxSales);
  static Box get purchases => Hive.box(boxPurchases);
  static Box get expenses => Hive.box(boxExpenses);
  static Box get bank => Hive.box(boxBank);
  static Box get staff => Hive.box(boxStaff);
  static Box get settings => Hive.box(boxSettings);
  static Box get audit => Hive.box(boxAudit);
  static Box get services => Hive.box(boxServices);
  static Box get stockMoves => Hive.box(boxStockMoves);
  static Box get syncQueue => Hive.box(boxSyncQueue);
  static Box get returns => Hive.box(boxReturns);
  static Box get purchaseBills => Hive.box(boxPurchaseBills);
  static Box get vendorPayments => Hive.box(boxVendorPayments);
  static Box get recharges => Hive.box(boxRecharges);
  static Box get rechargeQueue => Hive.box(boxRechargeQueue);
  static Box get rechargeDeadLetter => Hive.box(boxRechargeDeadLetter);
  static Box get rechargeReconciliation => Hive.box(boxRechargeReconciliation);
  static Box get rechargeWalletLedger => Hive.box(boxRechargeWalletLedger);

  // ---- Cross-device references ---------------------------------------------
  // Hive keys (0,1,2...) differ on every device; the `_id` stamped by the sync
  // engine is the same everywhere, so references are stored and resolved by it.
  static String? uidAt(Box b, dynamic key) {
    if (key == null) return null;
    final r = b.get(key);
    return r is Map ? r['_id'] as String? : null;
  }

  static dynamic keyByUid(Box b, dynamic uid) {
    if (uid == null) return null;
    for (final k in b.keys) {
      final r = b.get(k);
      if (r is Map && r['_id'] == uid) return k;
    }
    return null;
  }

  /// uuid first; the old local key is used only for records that have no uuid.
  static dynamic refKey(Box b, Map rec, String keyField, String uidField) {
    if (rec[uidField] != null) return keyByUid(b, rec[uidField]);
    return rec[keyField];
  }

  /// Every significant action is recorded with timestamp, staff, role,
  /// action type, device and details (see staff/activity_log.dart).
  static Future<void> logAction({
    required String action,
    required String entity,
    String entityId = '',
    dynamic oldValue,
    dynamic newValue,
    String reason = '',
    String user = '',
  }) =>
      ActivityLog.record(
          action: action,
          entity: entity,
          entityId: entityId,
          oldValue: oldValue,
          newValue: newValue,
          reason: reason,
          user: user);

  static double get cash => _d(bank.get('cash_in_hand'));
  static double get bankBalance => _d(bank.get('bank_balance'));

  static String setting(String key, [String def = '']) =>
      (settings.get(key, defaultValue: def) ?? def).toString();

  /// [category] tags drawer-cash movements the Daily Register adds up
  /// (see kCashCat* in pos/daily_register_models.dart).
  static Future<void> moveMoney(String mode, double amount, String note,
      {String? date, String? category}) async {
    if (amount == 0) return;
    final isCash = mode == 'Cash';
    final key = isCash ? 'cash_in_hand' : 'bank_balance';
    await bank.put(key, _r2(_d(bank.get(key)) + amount));
    final log = ((bank.get('txn_log') as List?) ?? []).toList();
    final effectiveDate = date ?? DateTime.now().toIso8601String();
    log.add({
      'date': effectiveDate,
      'account': isCash ? 'Cash' : 'Bank',
      'amount': amount,
      'note': note,
      if (category != null) 'category': category,
    });
    await bank.put('txn_log', await capTxnLog(log));
    await logAction(
        action: amount >= 0 ? 'Money In' : 'Money Out',
        entity: 'Account',
        entityId: isCash ? 'Cash' : 'Bank',
        newValue: {
          'amount': amount,
          'note': note,
          if (date != null) 'date': date,
        });
  }

  /// Keeps 'txn_log' near 500 entries without losing history: overflow moves
  /// to 'txn_log_archive', and entries from the last 62 days always stay live
  /// so a (backdated) EOD never loses its register cash / refund rows.
  static Future<List> capTxnLog(List log) async {
    final excess = log.length - 500;
    if (excess <= 0) return log;
    final cutoff = DateTime.now()
        .subtract(const Duration(days: 62))
        .toIso8601String()
        .substring(0, 10);
    final keep = [], old = [];
    for (final e in log) {
      final d = '${(e is Map ? e['date'] : null) ?? ''}';
      (old.length < excess && d.compareTo(cutoff) < 0 ? old : keep).add(e);
    }
    if (old.isNotEmpty) {
      await bank.put('txn_log_archive',
          [...((bank.get('txn_log_archive') as List?) ?? const []), ...old]);
    }
    return keep;
  }

  /// Archived + live cash log, oldest first.
  static List get fullTxnLog => [
        ...((bank.get('txn_log_archive') as List?) ?? const []),
        ...((bank.get('txn_log') as List?) ?? const []),
      ];

  /// Moves money between Bank and Cash in Hand (bank withdrawal or deposit).
  /// It is neither income nor expense, and the counter drawer counted in the
  /// Daily Register does not change ('transfer' entries are not counted).
  static Future<void> transferMoney(
      {required bool toCash,
      required double amount,
      String note = '',
      String? date}) async {
    final a = _r2(amount);
    if (a <= 0) throw ArgumentError('Amount must be more than zero');
    final label = toCash ? 'Bank → Cash in Hand' : 'Cash in Hand → Bank';
    final n = note.trim().isEmpty ? label : '$label · ${note.trim()}';
    await moveMoney(toCash ? 'Bank' : 'Cash', -a, n,
        date: date, category: 'transfer');
    await moveMoney(toCash ? 'Cash' : 'Bank', a, n,
        date: date, category: 'transfer');
  }

  /// Party box key for [key]: bills store the vendor key as text ("47")
  /// while the parties box uses the number 47.
  static dynamic partyKey(dynamic key) {
    if (key == null || parties.containsKey(key)) return key;
    final n = int.tryParse('$key');
    return n != null && parties.containsKey(n) ? n : key;
  }

  static Future<void> adjustParty(dynamic key, double delta) async {
    if (key == null) return;
    key = partyKey(key);
    final raw = parties.get(key);
    if (raw == null) return;
    final p = _m(raw);
    p['balance'] = _r2(_d(p['balance']) + delta);
    await parties.put(key, p);
  }

  static Future<void> stockMove(
      dynamic itemKey, String name, int delta, String reason,
      {String? date}) async {
    if (delta == 0) return;
    await stockMoves.add({
      'date': date ?? DateTime.now().toIso8601String(),
      'itemKey': itemKey,
      'itemId': uidAt(items, itemKey),
      'itemName': name,
      'delta': delta,
      'reason': reason,
    });
  }

  static Future<String> nextInvoice() async {
    final n = _i(settings.get('invoice_seq', defaultValue: 0)) + 1;
    await settings.put('invoice_seq', n);
    return '${setting('invoice_prefix', 'INV')}-${DeviceInfo.counterCode}${n.toString().padLeft(4, '0')}';
  }

  static Future<String> nextJobId() async {
    final n = _i(settings.get('job_seq', defaultValue: 0)) + 1;
    await settings.put('job_seq', n);
    return 'SRV-${DateFormat('yyyyMMdd').format(DateTime.now())}-${DeviceInfo.counterCode}${n.toString().padLeft(3, '0')}';
  }

  static Future<void> _restoreStock(
      Map<String, dynamic> s, String reason) async {
    for (final e in (s['items'] as List?) ?? const []) {
      final line = _m(e);
      final k = refKey(items, line, 'key', 'itemId');
      if (k == null) continue;
      final cur = items.get(k);
      if (cur != null) {
        final it = _m(cur);
        it['stock'] = _i(it['stock']) + _i(line['qty']);
        await items.put(k, it);
        await stockMove(k, '${it['name']}', _i(line['qty']), reason);
      }
    }
  }

  /// The customer (party) a bill's due was added to. Phone / staff bills
  /// saved only the CRM customerId, which is the party's uid.
  static dynamic billPartyKey(Map<String, dynamic> s) =>
      refKey(parties, s, 'partyKey', 'partyId') ??
      keyByUid(parties, s['customerId']);

  static Future<void> _refundSale(Map<String, dynamic> s, String note) async {
    final cash = _billCash(s);
    final upi = _d(s['upi']);
    final card = _d(s['card']);
    if (cash > 0) await moveMoney('Cash', -cash, '$note ${s['invoice']}');
    if (upi > 0) await moveMoney('UPI', -upi, '$note ${s['invoice']}');
    if (card > 0) await moveMoney('Card', -card, '$note ${s['invoice']}');
    if (_d(s['due']) > 0) {
      await adjustParty(billPartyKey(s), -_d(s['due']));
    }
  }

  static Future<void> cancelSale(dynamic key) async {
    final raw = sales.get(key);
    if (raw == null) return;
    final s = _m(raw);
    final alreadyReturned = _isReturned(s);
    // A returned bill has already had stock + money reversed.
    if (!alreadyReturned) {
      await _restoreStock(s, 'Cancelled ${s['invoice']}');
      await _refundSale(s, 'Cancelled');
    }
    await logAction(
        action: 'Invoice Deleted/Cancelled',
        entity: 'Invoice',
        entityId: '${s['invoice'] ?? key}',
        oldValue: s,
        reason: 'Admin-approved invoice deletion');
    await sales.delete(key);
  }

  static Future<void> returnSale(dynamic key) async {
    final raw = sales.get(key);
    if (raw == null) return;
    final s = _m(raw);
    if (_isReturned(s)) return;

    await _restoreStock(s, 'Sales return ${s['invoice']}');
    await _refundSale(s, 'Sales return');

    s['returned'] = true;
    s['status'] = 'RETURNED';
    s['returnedAt'] = DateTime.now().toIso8601String();
    await sales.put(key, s);
    await logAction(
        action: 'Sales Return',
        entity: 'Invoice',
        entityId: '${s['invoice'] ?? key}',
        oldValue: {'status': 'SOLD', 'total': s['total']},
        newValue: {'status': 'RETURNED', 'total': s['total']});
  }

  /// Undo a service bill made by mistake ("Sale to Customer" on the wrong
  /// job): the bill becomes a sales return (stock + money reversed) and the
  /// job goes back to Ready, unbilled. The job's advance stays with the job.
  static Future<void> undoServiceBill(dynamic jobKey) async {
    final j = _m(services.get(jobKey));
    final inv = '${j['invoice'] ?? ''}';
    if (j['billCreated'] != true || inv.isEmpty) {
      throw StateError('ഈ ജോബിന് ബിൽ ഇല്ല');
    }
    dynamic saleKey;
    for (final k in sales.keys) {
      if ('${_m(sales.get(k))['invoice']}' == inv) saleKey = k;
    }
    // Never reopen the job without reversing the money.
    if (saleKey == null) {
      throw StateError('ബിൽ $inv ഈ ഉപകരണത്തിൽ കണ്ടില്ല (sync കഴിഞ്ഞ് വീണ്ടും ശ്രമിക്കുക)');
    }
    await returnSale(saleKey);
    final old = {'status': j['status'], 'invoice': inv};
    j
      ..['billCreated'] = false
      ..['invoice'] = null
      ..['status'] = 'Ready'
      ..['deliveryStatus'] = null
      ..['deliveredAt'] = null
      ..['warrantyStart'] = null
      ..['warrantyEnd'] = null
      ..['paidAmount'] = 0
      ..['advanceApplied'] = 0;
    await services.put(jobKey, j);
    await logAction(
        action: 'Service Bill Undone',
        entity: 'Service',
        entityId: '${j['jobId'] ?? jobKey}',
        oldValue: old,
        newValue: {'status': 'Ready', 'returnedInvoice': inv});
  }

  // ---- Backup / restore ----------------------------------------------------
  static String exportAll() {
    final boxes = <String, dynamic>{};
    for (final name in allBoxes) {
      if (name == boxSyncQueue) continue;
      final b = Hive.box(name);
      boxes[name] = [
        for (final k in b.keys) {'k': k, 'v': b.get(k)}
      ];
    }
    return const JsonEncoder.withIndent(' ').convert({
      'app': 'tekfix',
      'version': 2,
      'exportedAt': DateTime.now().toIso8601String(),
      'boxes': boxes,
    });
  }

  /// Returns number of records restored. Validates everything before touching data.
  static Future<int> importAll(String text) async {
    final data = jsonDecode(text);
    if (data is! Map || data['app'] != 'tekfix' || data['boxes'] is! Map) {
      throw const FormatException('ഇത് സാധുവായ TekFix ബാക്കപ്പ് അല്ല');
    }
    final boxes = data['boxes'] as Map;
    for (final name in allBoxes) {
      if (name == boxSyncQueue) continue;
      if (boxes[name] is! List) {
        throw FormatException('ബാക്കപ്പിൽ "$name" ഇല്ല');
      }
    }
    var n = 0;
    for (final name in allBoxes) {
      if (name == boxSyncQueue) continue;
      final b = Hive.box(name);
      final entries = <dynamic, dynamic>{};
      for (final e in boxes[name] as List) {
        final m = _m(e);
        if (m['k'] == null) continue;
        entries[m['k']] = m['v'];
        n++;
      }
      await b.clear();
      await b.putAll(entries);
    }
    return n;
  }
}

/// Confirm + admin password. Use for every destructive action.
Future<bool> guardedDelete(BuildContext c, String msg,
    {String yes = 'ഡിലീറ്റ്'}) async {
  if (!await confirm(c, msg, yes: yes)) return false;
  if (!c.mounted) return false;
  return askPin(c);
}

// -----------------------------------------------------------------------------
// APP ENTRY
// -----------------------------------------------------------------------------
/// Shown instead of the app when another TekFix already has the data open.
/// Nothing was opened or changed by this copy.
class TekFixAlreadyRunningApp extends StatelessWidget {
  const TekFixAlreadyRunningApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TekFix ERP & POS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_clock_rounded, color: Colors.amberAccent, size: 56),
                  const SizedBox(height: 16),
                  const Text('TekFix ഇതിനകം തുറന്നിട്ടുണ്ട്',
                      key: ValueKey('already-running-title'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  const Text('TekFix is already open on this computer.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 16),
                  const Text(
                    'ഒരേ സമയം രണ്ട് TekFix തുറക്കാൻ പറ്റില്ല. ഡാറ്റ സുരക്ഷിതമാണ്, ഒന്നും മാറ്റിയിട്ടില്ല.\n'
                    'ആദ്യം തുറന്ന TekFix ഉപയോഗിക്കുക (ടാസ്ക്ബാറിലോ ക്ലോക്കിന് അടുത്തോ നോക്കുക), '
                    'അല്ലെങ്കിൽ അത് അടച്ച ശേഷം വീണ്ടും തുറക്കുക.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.5),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () => exit(0),
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('ഈ വിൻഡോ അടയ്ക്കുക (Close)'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> main() async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // Customer display window (second monitor): a small read-only app in
    // its own engine. It skips everything below (no Firebase / Hive / login).
    if (await runCustomerDisplayWindowIfNeeded()) return;

    // Ensure logs are forwarded to Android logcat in release builds
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) {
        // ignore: avoid_print
        print(message);
      }
    };

    // 1. Hook FlutterError.onError so errors show on screen / in logs instead of crashing
    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      debugPrint('[TekFix FlutterError] ${details.exceptionAsString()}');
      debugPrint('[TekFix FlutterError Stack] ${details.stack}');
    };

    // PlatformDispatcher error hook for uncaught async platform errors
    PlatformDispatcher.instance.onError = (error, stack) {
      debugPrint('[TekFix PlatformError] $error');
      debugPrint('[TekFix PlatformError Stack] $stack');
      return true; // prevent app process termination
    };

    debugPrint('[TekFix Startup] 1. Flutter engine binding initialized');

    // 2. Firebase / Staging Backend Initialization
    if (DefaultFirebaseOptions.isUatMode) {
      debugPrint('[TekFix Startup] 2. STAGING UAT ISOLATION ACTIVE');
      debugPrint('[TekFix Startup] 2. Production Firebase (tekfix-45b38) strictly BLOCKED.');
      debugPrint('[TekFix Startup] 2. Initializing Supabase Recharge Bridge client for ap-south-1 Mumbai...');
      DefaultFirebaseOptions.validateStagingSupabaseReference(DefaultFirebaseOptions.expectedSupabaseEdgeUrl);
      final stagingClient = SupabaseRechargeBridgeClient(
        edgeFunctionBaseUrl: DefaultFirebaseOptions.expectedSupabaseEdgeUrl,
        getFirebaseIdToken: () async => StagingIdentityService.getOptionAToken(
          edgeFunctionBaseUrl: DefaultFirebaseOptions.expectedSupabaseEdgeUrl,
          shopId: AuthController.instance.shopId,
          ownerUid: AuthController.instance.uid,
          deviceId: DeviceSecurityService.instance.deviceId,
        ),
      );
      RechargeBackendBridge.configure(
        mode: RechargeBackendMode.supabaseEdgeFunction,
        supabaseClient: stagingClient,
      );
      debugPrint('[TekFix Startup] 2. Supabase Recharge Bridge configured successfully');
    } else {
      try {
        DefaultFirebaseOptions.enforceProductionIsolation(
          projectId: DefaultFirebaseOptions.currentPlatform.projectId,
        );
        final fbInit = Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
        AuthController.firebaseInit = fbInit;
        await fbInit.timeout(const Duration(seconds: 3));

        FirebaseFirestore.instance.settings = const Settings(
          persistenceEnabled: true,
          cacheSizeBytes: 100 * 1024 * 1024,
        );
        debugPrint(
            '[TekFix Startup] 2. Firebase initialized with offline persistence');

        // Configure Supabase Recharge Bridge for Production using genuine Firebase Auth ID Tokens
        try {
          final prodEdgeUrl = DefaultFirebaseOptions.productionSupabaseEdgeUrl;
          final prodClient = SupabaseRechargeBridgeClient(
            edgeFunctionBaseUrl: prodEdgeUrl,
            getFirebaseIdToken: () async {
              final user = FirebaseAuth.instance.currentUser;
              if (user == null) return null;
              return await user.getIdToken();
            },
          );
          RechargeBackendBridge.configure(
            mode: RechargeBackendMode.supabaseEdgeFunction,
            supabaseClient: prodClient,
          );
          debugPrint('[TekFix Startup] 2. Production Supabase Recharge Bridge configured successfully ($prodEdgeUrl)');
        } on StateError catch (se) {
          debugPrint('[TekFix Startup] 2. Production Supabase Recharge Bridge configuration warning: $se');
        } catch (bridgeErr) {
          debugPrint('[TekFix Startup] 2. Production Supabase Recharge Bridge initialization failed: $bridgeErr');
        }
      } on StateError catch (se) {
        debugPrint('[TekFix Startup] 2. CRITICAL PRODUCTION FAILURE: $se');
        rethrow;
      } catch (e) {
        debugPrint('[TekFix Startup] 2. Firebase init skipped or failed: $e');
      }
    }

    // 3. Hive Initialization with Corrupt Box Recovery
    debugPrint('[TekFix Startup] 3. Initializing Hive storage...');
    try {
      // UAT/staging builds keep their local data in a separate folder
      // (Documents\tekfix_uat_data) so they can never open the real shop's
      // tek_*.hive files. Production builds are unchanged (null = default).
      await Hive.initFlutter(
          DefaultFirebaseOptions.isUatMode ? 'tekfix_uat_data' : null);
      if (!Hive.isAdapterRegistered(42)) {
        Hive.registerAdapter(TimestampAdapter());
      }
    } catch (e) {
      debugPrint('[TekFix Startup] Hive.initFlutter warning: $e');
    }

    final allTargetBoxes = [
      ...allBoxes,
      'tek_sync_meta',
      'tek_sync_outbox',
    ];

    try {
      for (final b in allTargetBoxes) {
        await openBoxSafely(b);
      }
    } on TekFixAlreadyRunningException catch (e) {
      // Another TekFix owns the data: change nothing, just say so.
      debugPrint('[TekFix Startup] $e');
      try {
        await Hive.close();
      } catch (_) {}
      runApp(const TekFixAlreadyRunningApp());
      return;
    }

    try {
      await SyncEngine.instance.openBoxes();
    } catch (e) {
      debugPrint('[TekFix Startup] SyncEngine.openBoxes error: $e');
    }

    debugPrint('[TekFix Startup] 3. Hive initialized & all boxes verified');

    // 4. Default Settings Seeding
    const defaults = <String, dynamic>{
      'shop_name': 'TEKFIX',
      'shop_address': 'Irumbuzhi, Kerala 676509',
      'shop_phone': '7034093101',
      'shop_email': 'INFOTEKFIX@GMAIL.COM',
      'active_user': 'Admin',
      'invoice_prefix': 'INV',
      'gst_rate': '0',
      'gstin': '',
      'invoice_footer': 'Thank you for your business!',
    };
    try {
      if (Hive.isBoxOpen(boxSettings)) {
        final s = Hive.box(boxSettings);
        for (final e in defaults.entries) {
          if (!s.containsKey(e.key)) await s.put(e.key, e.value);
        }
      }
    } catch (e) {
      debugPrint('[TekFix Startup] Settings seeding warning: $e');
    }
    try {
      await AdminPass.migrate(); // plaintext admin_pass -> salted hash
    } catch (e) {
      debugPrint('[TekFix Startup] admin_pass migration warning: $e');
    }

    // 5. AuthController Init
    debugPrint('[TekFix Startup] 4. Initializing AuthController...');
    try {
      await AuthController.instance.init().timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('[TekFix Startup] AuthController init warning: $e');
    }

    // 5.1 DeviceSecurityService Init & Staging Trusted Device Auto-Enrollment
    debugPrint('[TekFix Startup] 4.1 Initializing DeviceSecurityService...');
    try {
      final sec = DeviceSecurityService.instance;
      await sec.init();
      debugPrint('[TekFix Startup] 4.1 Staging UAT: Device ${sec.deviceId} initialized.');
      debugPrint('[TekFix Startup] 4.1 Staging UAT Public Key:\n${sec.publicKeyPem}');
      if (DefaultFirebaseOptions.isUatMode) {
        // In Staging UAT mode, auto-enroll the active authorized device for Owner
        if (!sec.isEnrolledLocally) {
          await sec.setEnrolledLocally(true);
          debugPrint('[TekFix Startup] 4.1 Staging UAT: Device ${sec.deviceId} auto-enrolled locally.');
        }
      }
    } catch (e) {
      debugPrint('[TekFix Startup] DeviceSecurityService init warning: $e');
    }

    // 4.2 Run RechargeRecoveryEngine startup reconciliation
    try {
      debugPrint('[TekFix Startup] 4.2 Running RechargeRecoveryEngine pending settlement reconciliation...');
      final recovered = await RechargeRecoveryEngine.reconcilePendingSettlements();
      debugPrint('[TekFix Startup] 4.2 RechargeRecoveryEngine reconciled $recovered pending item(s)');
    } catch (e) {
      debugPrint('[TekFix Startup] RechargeRecoveryEngine reconciliation warning: $e');
    }

    // 4.3 Run One-Time Feature Upgrade Migration with Safety Backup
    try {
      debugPrint('[TekFix Startup] 4.3 Running FeatureUpgradeMigration...');
      await FeatureUpgradeMigration.runIfNeeded();
      debugPrint('[TekFix Startup] 4.3 FeatureUpgradeMigration check finished');
    } catch (e) {
      debugPrint('[TekFix Startup] FeatureUpgradeMigration warning: $e');
    }

    // 4.3b One-time fix: duplicate G NEXT VENGARA payment of 17 Dec 2026.
    // Not awaited: it waits for sync to be live.
    PurchaseBillService.instance.repairM32DisplayBillOnce().catchError(
        (e) => debugPrint('[TekFix Startup] M32 bill repair warning: $e'));
    PurchaseBillService.instance.repairSpareVendorItemsOnce().catchError(
        (e) => debugPrint('[TekFix Startup] spare items repair warning: $e'));
    PurchaseBillService.instance.repairGnextDuplicatePayment().catchError(
        (e) => debugPrint('[TekFix Startup] G NEXT payment repair warning: $e'));
    importKhatabookCustomersOnce().catchError(
        (e) => debugPrint('[TekFix Startup] Khatabook import warning: $e'));
    applyKhatabookBalancesOnce().catchError(
        (e) => debugPrint('[TekFix Startup] Khatabook balances warning: $e'));

    // 4.4 Customer CRM: phone -> customer indexes (local, rebuildable)
    try {
      await startCustomerCrm();
      debugPrint('[TekFix Startup] 4.4 Customer CRM indexes ready');
    } catch (e) {
      debugPrint('[TekFix Startup] Customer CRM warning: $e');
    }

    // 6. Custom on-screen error builder
    ErrorWidget.builder = (details) => Material(
          color: const Color(0xFF0F172A),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.error_outline_rounded,
                      size: 52, color: Colors.amberAccent),
                  const SizedBox(height: 12),
                  const Text(
                    'ഒരു തകരാർ സംഭവിച്ചു (An Error Occurred)',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          '${details.exception}\n\n${details.stack}',
                          style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              fontFamily: 'monospace'),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('ആപ്പ് വീണ്ടും തുറക്കുക (Reload App)'),
                    onPressed: () => runApp(const TekFixApp()),
                  ),
                ],
              ),
            ),
          ),
        );

    debugPrint('[TekFix Startup] 5. Launching TekFixApp UI...');
    AutoLockService.instance.startMonitoring();
    RefillInboxService.instance.start(); // owner devices: distributor refill SMS alerts
    runApp(const TekFixApp());
  }, (error, stack) {
    // Hive also reports a lock failure as an uncaught error: that only means
    // another TekFix is open. Show that, never the crash screen.
    if (error is TekFixAlreadyRunningException || isHiveLockError(error)) {
      debugPrint('[TekFix Startup] Another TekFix holds the data: $error');
      return;
    }
    debugPrint('[TekFix FATAL Uncaught Zone Error] $error');
    debugPrint('[TekFix FATAL StackTrace] $stack');
    try {
      runApp(TekFixStartupErrorApp(error: error, stackTrace: stack));
    } catch (e) {
      debugPrint('[TekFix FATAL Startup Error App Mount Failed] $e');
    }
  });
}

ThemeData _buildTheme([Brightness b = Brightness.light]) {
  if (b == Brightness.dark) {
    return TekTheme.darkTheme;
  }
  final dark = b == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(seedColor: kPrimary, brightness: b).copyWith(
    surface: dark ? const Color(0xFF1A2438) : Colors.white,
    onSurface: dark ? Colors.white : kInk,
    onSurfaceVariant: dark ? Colors.white70 : Colors.black54,
    outline: dark ? Colors.white38 : Colors.black26,
    outlineVariant: dark ? const Color(0xFF334155) : kBorder,
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: scheme.outlineVariant),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor:
        dark ? const Color(0xFF0B1220) : const Color(0xFFF4F6FA),
    textTheme: ThemeData(brightness: b).textTheme.apply(
          bodyColor: scheme.onSurface,
          displayColor: scheme.onSurface,
        ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
      titleTextStyle: TextStyle(
          color: scheme.onSurface, fontSize: 18, fontWeight: FontWeight.w700),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
    ),
    navigationBarTheme:
        NavigationBarThemeData(backgroundColor: scheme.surface, height: 66),
  );
}

class TekFixApp extends StatelessWidget {
  const TekFixApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: AuthController.instance),
        ChangeNotifierProvider.value(value: SyncEngine.instance),
        ChangeNotifierProvider.value(value: AutoLockService.instance),
      ],
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => AutoLockService.instance.recordActivity(),
        onPointerMove: (_) => AutoLockService.instance.recordActivity(),
        child: MaterialApp(
          title: 'TekFix ERP & POS',
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: RefillInboxService.messengerKey,
          theme: _buildTheme(),
          darkTheme: _buildTheme(Brightness.dark),
          // Enterprise dark theme as primary
          themeMode: ThemeMode.dark,
          home: const AuthGate(),
          onGenerateRoute: (settings) {
            if (settings.name == '/parties-ledger' ||
                settings.name == '/parties') {
              final args = settings.arguments as Map<String, dynamic>?;
              return MaterialPageRoute(
                builder: (_) => PartiesView(
                  initialType: args?['initialType'] as String?,
                  filterDueOnly: args?['filterDueOnly'] as bool? ?? false,
                ),
                settings: settings,
              );
            }
            return null;
          },
        ),
      ),
    );
  }
}

/// Fallback Startup Error App that prevents a blank white screen when an unhandled
/// exception or platform failure occurs during startup initialization.
class TekFixStartupErrorApp extends StatelessWidget {
  final Object error;
  final StackTrace? stackTrace;

  const TekFixStartupErrorApp({
    super.key,
    required this.error,
    this.stackTrace,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TekFix ERP & POS - Startup Error',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
      ),
      home: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.amberAccent,
                  size: 56,
                ),
                const SizedBox(height: 16),
                const Text(
                  'ആപ്പ് ആരംഭിക്കുന്നതിൽ തകരാർ സംഭവിച്ചു',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'TekFix ERP Startup Initialization Error',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 20),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        '$error\n\n${stackTrace ?? ""}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text(
                    'വീണ്ടും ശ്രമിക്കുക (Retry Startup)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  onPressed: () => main(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// SHARED UI WIDGETS & DIALOG HELPERS
// -----------------------------------------------------------------------------
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final VoidCallback? onTap;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin = EdgeInsets.zero,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: _surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _line(context)),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  final String title, value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  const StatCard(this.title, this.value, this.icon, this.color,
      {super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                    color: color.withAlpha(28),
                    borderRadius: BorderRadius.circular(9)),
                child: Icon(icon, color: color, size: 18),
              ),
              const Spacer(),
              if (onTap != null)
                Icon(Icons.chevron_right_rounded,
                    size: 18, color: _muted(context)),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: TextStyle(
                    color: color, fontSize: 19, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 2),
          Text(title, style: TextStyle(color: _muted(context), fontSize: 12.5)),
        ],
      ),
    );
  }
}

Widget statGrid(List<Widget> cards) => LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 560 ? 3 : 2);
      final w = (c.maxWidth - 12 * (cols - 1)) / cols;
      return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [for (final s in cards) SizedBox(width: w, child: s)]);
    });

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyState(this.icon, this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(text,
                textAlign: TextAlign.center,
                style: TextStyle(color: _muted(context))),
          ],
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
      child: Row(
        children: [
          Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.onSurface))),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  const Pill(this.text, this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
          color: color.withAlpha(28), borderRadius: BorderRadius.circular(20)),
      child: Text(text,
          style: TextStyle(
              color: color, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

class ModeSelector extends StatelessWidget {
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;
  const ModeSelector(
      {super.key,
      required this.value,
      required this.onChanged,
      this.options = const ['Cash', 'UPI']});

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<String>(
      showSelectedIcon: false,
      segments: [
        for (final o in options) ButtonSegment(value: o, label: Text(o))
      ],
      selected: {value},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

void toast(BuildContext c, String msg, {bool error = false}) {
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(msg),
      behavior: SnackBarBehavior.floating,
      backgroundColor: error ? Colors.red.shade700 : null,
    ));
}

Widget tf(
  TextEditingController c,
  String label, {
  bool number = false,
  bool phone = false,
  bool obscure = false,
  int lines = 1,
  String? prefix,
  ValueChanged<String>? onChanged,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      obscureText: obscure,
      maxLines: obscure ? 1 : lines,
      onChanged: onChanged,
      keyboardType: number
          ? const TextInputType.numberWithOptions(decimal: true)
          : phone
              ? TextInputType.phone
              : null,
      decoration: InputDecoration(labelText: label, prefixText: prefix),
    ),
  );
}

Future<bool> confirm(BuildContext c, String msg,
    {String yes = 'ഡിലീറ്റ്'}) async {
  final r = await showDialog<bool>(
    context: c,
    builder: (ctx) => AlertDialog(
      title: const Text('ഉറപ്പാണോ?'),
      content: Text(msg),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('വേണ്ട')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
      ],
    ),
  );
  return r ?? false;
}

Future<bool> askPin(BuildContext c) async {
  final ctrl = TextEditingController();
  String? err;
  final ok = await showDialog<bool>(
    context: c,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('അഡ്മിൻ പാസ്‌വേഡ്'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              obscureText: true,
              autofocus: true,
              decoration:
                  InputDecoration(labelText: 'Password', errorText: err),
              onSubmitted: (_) {
                if (AdminPass.verify(ctrl.text)) {
                  Navigator.pop(ctx, true);
                } else {
                  set(() => err = 'പാസ്‌വേഡ് തെറ്റാണ്');
                }
              },
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('റദ്ദാക്കുക')),
          FilledButton(
            onPressed: () {
              if (AdminPass.verify(ctrl.text)) {
                Navigator.pop(ctx, true);
              } else {
                set(() => err = 'പാസ്‌വേഡ് തെറ്റാണ്');
              }
            },
            child: const Text('ശരി'),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
  return ok ?? false;
}

Future<void> formDialog(
  BuildContext context, {
  required String title,
  required Widget Function(StateSetter set) body,
  required Future<String?> Function() onSave,
  String saveLabel = 'സേവ്',
}) {
  String? error;
  var saving = false; // a double tap must not save twice
  return showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                body(set),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(error!,
                        style: TextStyle(
                            color: Colors.red.shade400, fontSize: 13)),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('റദ്ദാക്കുക')),
          FilledButton(
            onPressed: () async {
              if (saving) return;
              saving = true;
              try {
                final e = await onSave();
                if (e == null) {
                  if (ctx.mounted) Navigator.pop(ctx);
                } else {
                  set(() => error = e);
                }
              } finally {
                saving = false;
              }
            },
            child: Text(saveLabel),
          ),
        ],
      ),
    ),
  );
}

// -----------------------------------------------------------------------------
// APP SHELL
// -----------------------------------------------------------------------------
class AppModule {
  final String label;
  final IconData icon;
  final Widget view;
  const AppModule(this.label, this.icon, this.view);
}

class NavCategory {
  final String title;
  final IconData icon;
  final List<AppModule> items;
  const NavCategory({
    required this.title,
    required this.icon,
    required this.items,
  });
}

List<NavCategory> getNavCategories(String shopId, {bool isOwner = false}) => [
      NavCategory(
        title: 'Core POS & Operations',
        icon: Icons.storefront_rounded,
        items: [
          const AppModule('Home', Icons.dashboard_rounded, HomeView()),
          const AppModule(
              'Sale / POS', Icons.point_of_sale_rounded, SaleView()),
          AppModule('Daily Sales & EOD', Icons.receipt_long_rounded,
              DailySalesLedgerView(shopId: shopId)),
          if (isOwner)
            const AppModule('Quick Recharge', Icons.flash_on_rounded,
                QuickRechargeScreen()),
          const AppModule(
              'Items / Stock', Icons.inventory_2_rounded, ItemsView()),
          const AppModule('Spares', Icons.build_circle_rounded, SparesView()),
          const AppModule(
              'Services / Repairs', Icons.build_circle_rounded, ServicesView()),
          const AppModule('Customer Returns', Icons.assignment_return_rounded,
              ReturnsDashboardView()),
          const AppModule('Purchase Bills', Icons.receipt_long_rounded,
              PurchaseBillsDashboardView()),
          if (isOwner)
            const AppModule('Vendor Return', Icons.swap_horiz_rounded,
                VendorReturnScreen()),
        ],
      ),
      NavCategory(
        title: 'Finance & Accounts',
        icon: Icons.account_balance_wallet_rounded,
        items: [
          AppModule('Expenses', Icons.receipt_long_rounded,
              ExpenseManagementScreen(shopId: shopId)),
          AppModule('Daily Rent Ledger', Icons.calendar_today_rounded,
              DailyRentHistoryView(shopId: shopId)),
          AppModule('Owner Salary & Drawings', Icons.account_circle_rounded,
              OwnerLedgerView(shopId: shopId)),
          const AppModule('Purchase & Expense', Icons.shopping_bag_rounded,
              PurchaseExpenseView()),
          const AppModule('Parties', Icons.groups_rounded, PartiesView()),
          const AppModule(
              'Cash & Bank', Icons.account_balance_rounded, CashBankView()),
          const AppModule('Reports', Icons.bar_chart_rounded, ReportsView()),
          if (isOwner)
            const AppModule(
                'Profit & Loss', Icons.insights_rounded, ProfitLossView()),
        ],
      ),
      NavCategory(
        title: 'Staff Management',
        icon: Icons.people_alt_rounded,
        items: [
          const AppModule(
              'Staff & Attendance', Icons.badge_rounded, StaffView()),
          AppModule('Attendance Approvals', Icons.fact_check_rounded,
              OwnerAttendanceApprovalsView(shopId: shopId)),
          AppModule('Attendance Dashboard', Icons.co_present_rounded,
              OwnerAttendanceDashboard(shopId: shopId)),
          const AppModule('Staff Live Tracking', Icons.monitor_heart_rounded,
              StaffTrackingView()),
          const AppModule('Staff Logins', Icons.manage_accounts_rounded,
              StaffAccountsView()),
          AppModule('Staff Orders', Icons.shopping_basket_rounded,
              OwnerOrdersView(shopId: shopId)),
        ],
      ),
      NavCategory(
        title: 'Customer Management',
        icon: Icons.support_agent_rounded,
        items: [
          const AppModule('Payment Reminders',
              Icons.notification_important_rounded, RemindersScreen()),
          const AppModule('After-Sales Follow-ups', Icons.mark_chat_read_rounded,
              FollowupsScreen()),
          if (isOwner)
            const AppModule('Customer Offers (WhatsApp)', Icons.campaign_rounded,
                CrmMessagingScreen()),
          if (isOwner)
            const AppModule('Customer CRM Tools', Icons.manage_search_rounded,
                CrmToolsScreen()),
        ],
      ),
      NavCategory(
        title: 'Settings & System',
        icon: Icons.settings_suggest_rounded,
        items: [
          const AppModule('App Updates & Releases', Icons.system_update_rounded,
              AppUpdateManagementView()),
          const AppModule(
              'Backup & Sync', Icons.cloud_sync_rounded, BackupSyncView()),
          const AppModule(
              'Audit / Change History', Icons.history_rounded, AuditLogView()),
          const AppModule('Settings & Print', Icons.settings_rounded, SettingsView()),
          // Trusted Devices module removed (owner decision 2026-11-18): device gate is off server-side.
        ],
      ),
    ];

class _AppShellPendingBadge extends StatefulWidget {
  final String shopId;
  final bool iconOnly;
  const _AppShellPendingBadge({required this.shopId, this.iconOnly = false});

  @override
  State<_AppShellPendingBadge> createState() => _AppShellPendingBadgeState();
}

class _AppShellPendingBadgeState extends State<_AppShellPendingBadge> {
  late Stream<List<AttendanceRecord>> _stream;

  @override
  void initState() {
    super.initState();
    _stream = AttendanceService.instance.streamPendingApprovals(widget.shopId);
  }

  @override
  void didUpdateWidget(covariant _AppShellPendingBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shopId != widget.shopId) {
      _stream =
          AttendanceService.instance.streamPendingApprovals(widget.shopId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AttendanceRecord>>(
      stream: _stream,
      builder: (context, snap) {
        final count = snap.data?.length ?? 0;
        if (count == 0) return const SizedBox.shrink();
        if (widget.iconOnly) {
          return const TekRedSignalBadge(count: 1, pulse: true, size: 8);
        }
        return TekRedSignalBadge(count: count, pulse: true, size: 18);
      },
    );
  }
}

class _AppShellOrdersBadge extends StatefulWidget {
  final String shopId;
  final bool iconOnly;
  const _AppShellOrdersBadge({required this.shopId, this.iconOnly = false});

  @override
  State<_AppShellOrdersBadge> createState() => _AppShellOrdersBadgeState();
}

class _AppShellOrdersBadgeState extends State<_AppShellOrdersBadge> {
  late Stream<List<StaffOrder>> _stream;

  @override
  void initState() {
    super.initState();
    _stream = OrderService.instance.streamAllOrders(widget.shopId);
  }

  @override
  void didUpdateWidget(covariant _AppShellOrdersBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shopId != widget.shopId) {
      _stream = OrderService.instance.streamAllOrders(widget.shopId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<StaffOrder>>(
      stream: _stream,
      builder: (context, snap) {
        final orders = snap.data ?? [];
        final count = orders
            .where((o) =>
                o.status == StaffOrderStatus.submitted ||
                o.status == StaffOrderStatus.pending)
            .length;
        if (count == 0) return const SizedBox.shrink();
        if (widget.iconOnly) {
          return const TekRedSignalBadge(count: 1, pulse: true, size: 8);
        }
        return TekRedSignalBadge(count: count, pulse: true, size: 18);
      },
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    AutoLockService.instance.addListener(_onAutoLockChanged);
  }

  @override
  void dispose() {
    AutoLockService.instance.removeListener(_onAutoLockChanged);
    super.dispose();
  }

  void _onAutoLockChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lockSvc = AutoLockService.instance;
    final auth = context.watch<AuthController>();
    final owner = auth.isOwner;
    // Owner screens only; staff attendance devices are never locked.
    if (lockSvc.isLocked && owner) {
      return _buildAutoLockScreen(context, auth);
    }
    if (!owner) {
      // Staff phones open only on the latest version.
      return ForcedUpdateGate(
        child: StaffAttendanceScreen(
          shopId: auth.shopId,
          staffId: auth.uid,
          staffName: auth.name,
        ),
      );
    }
    // Owner on an Android phone: phone-first owner app (☰ menu has every
    // PC screen). The PC keeps the full desktop layout.
    if (!kIsWeb && Platform.isAndroid) {
      return ForcedUpdateGate(
        child: OwnerMobileShell(
            categories: getNavCategories(auth.shopId, isOwner: true)),
      );
    }

    final categories = getNavCategories(auth.shopId, isOwner: owner);
    final mods = categories.expand((c) => c.items).toList();
    final wide = MediaQuery.of(context).size.width >= 900;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () {
          TekGlobalSearchDialog.show(context,
              onNavigate: (idx) => setState(() => _index = idx));
        },
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () {
          TekGlobalSearchDialog.show(context,
              onNavigate: (idx) => setState(() => _index = idx));
        },
      },
      child: Focus(
        autofocus: true,
        child: wide ? _wideLayout(mods, categories) : _mobileLayout(mods),
      ),
    );
  }

  final _lockPinCtrl = TextEditingController();
  String? _lockErr;

  Widget _buildAutoLockScreen(BuildContext context, AuthController auth) {
    void submit() {
      final err = AutoLockService.instance.tryUnlock(_lockPinCtrl.text);
      _lockPinCtrl.clear();
      setState(() => _lockErr = err);
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: Center(
        child: Container(
          width: 420,
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_clock_rounded, color: Colors.amberAccent, size: 54),
              const SizedBox(height: 16),
              const Text('App Locked (ആപ്പ് ലോക്ക്)',
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text(
                'Locked after inactivity. Enter your lock PIN.\n(ഉപയോഗിക്കാതിരുന്നതിനാൽ ലോക്ക് ആയി. ലോക്ക് PIN നൽകുക)',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 24),
              TextField(
                key: const ValueKey('autolock-unlock-pin'),
                controller: _lockPinCtrl,
                obscureText: true,
                autofocus: true,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'PIN',
                  labelStyle: const TextStyle(color: Colors.white70),
                  errorText: _lockErr,
                  filled: true,
                  fillColor: const Color(0x26000000),
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton.icon(
                  onPressed: submit,
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text('Unlock (തുറക്കുക)'),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () async {
                  // Forgotten PIN: sign out; signing in again proves identity.
                  AutoLockService.instance.resetForSignOut();
                  await auth.signOut();
                },
                child: const Text('Forgot PIN? Sign out (PIN മറന്നോ? സൈൻ ഔട്ട്)',
                    style: TextStyle(color: Colors.white70)),
              ),
            ],
          ),
        ),
      ),
    );
  }


  Widget _mobileLayout(List<AppModule> mods) {
    final tabs = [
      mods[0],
      mods[1],
      mods[2],
      mods[8]
    ]; // Home, Sale, Stock, Staff Tracking
    final more = mods.where((m) => !tabs.contains(m)).toList();
    final idx = _index >= tabs.length ? tabs.length : _index;

    return Scaffold(
      backgroundColor: TekColors.mainBg,
      body: IndexedStack(
        index: idx,
        children: [
          for (final m in tabs) m.view,
          MoreView(modules: more),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: TekColors.sidebarBg,
        selectedIndex: idx,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final m in tabs)
            NavigationDestination(
              icon: Icon(m.icon),
              label: m.label.split(' ').first,
            ),
          const NavigationDestination(
            icon: Icon(Icons.apps_rounded),
            label: 'More',
          ),
        ],
      ),
    );
  }

  String _getSidebarActiveLabel(int index, [List<AppModule>? mods]) {
    if (mods != null && index >= 0 && index < mods.length) {
      final label = mods[index].label;
      if (label == 'Home') return 'Dashboard';
      if (label == 'Staff & Attendance') return 'Staff Management';
      if (label == 'Parties') return 'Customer Management';
      return label;
    }
    switch (index) {
      case 0:
        return 'Dashboard';
      case 1:
        return 'Sale / POS';
      case 2:
        return 'Daily Sales & EOD';
      case 3:
        return 'Quick Recharge';
      case 4:
        return 'Items / Stock';
      case 5:
        return 'Services / Repairs';
      case 6:
        return 'Customer Returns';
      case 7:
        return 'Purchase Bills';
      case 8:
        return 'Expenses';
      case 9:
        return 'Daily Rent Ledger';
      case 10:
        return 'Owner Salary & Drawings';
      case 11:
        return 'Purchase & Expense';
      case 12:
        return 'Parties';
      case 13:
        return 'Cash & Bank';
      case 14:
        return 'Reports';
      default:
        return '';
    }
  }

  int _getSidebarItemIndex(String item, [List<AppModule>? mods]) {
    if (mods != null) {
      final exactIdx = mods.indexWhere(
          (m) => m.label.trim().toLowerCase() == item.trim().toLowerCase());
      if (exactIdx != -1) return exactIdx;

      final target = switch (item) {
        'Dashboard' || 'Home' => 'Home',
        'Daily Sales Ledger / Orders' || 'Daily Sales & EOD' => 'Daily Sales & EOD',
        'Quick Recharge' => 'Quick Recharge',
        'Customer Management' || 'Parties' => 'Parties',
        'Staff Management' || 'Staff & Attendance' => 'Staff & Attendance',
        'Shop Rent' || 'Daily Rent Ledger' => 'Daily Rent Ledger',
        'Owner Drawings' || 'Owner Salary & Drawings' => 'Owner Salary & Drawings',
        'System Settings' || 'Settings & Print' => 'Settings & Print',
        _ => '',
      };
      if (target.isNotEmpty) {
        final aliasIdx = mods.indexWhere((m) => m.label == target);
        if (aliasIdx != -1) return aliasIdx;
      }
    }

    switch (item) {
      case 'Dashboard':
      case 'Home':
        return 0;
      case 'Sale / POS':
        return 1;
      case 'Daily Sales & EOD':
      case 'Daily Sales Ledger / Orders':
        return 2;
      case 'Quick Recharge':
        return 3;
      case 'Items / Stock':
        return 4;
      case 'Services / Repairs':
        return 5;
      case 'Customer Returns':
        return 6;
      case 'Purchase Bills':
        return 7;
      case 'Expenses':
        return 8;
      case 'Daily Rent Ledger':
      case 'Shop Rent':
        return 9;
      case 'Owner Salary & Drawings':
      case 'Owner Drawings':
        return 10;
      case 'Purchase & Expense':
        return 11;
      case 'Customer Management':
      case 'Parties':
        return 12;
      case 'Cash & Bank':
        return 13;
      case 'Reports':
        return 14;
      default:
        return 0;
    }
  }

  Widget _wideLayout(List<AppModule> mods, List<NavCategory> categories) {
    final safeIndex = _index < mods.length ? _index : 0;
    final auth = context.watch<AuthController>();

    return StableStreamBuilder<List<AttendanceRecord>>(
      id: auth.shopId,
      create: () =>
          AttendanceService.instance.streamPendingApprovals(auth.shopId),
      builder: (context, attendanceSnap) {
        final pendingAttendance = attendanceSnap.data?.length ?? 0;

        return StableStreamBuilder<int>(
          id: '${auth.shopId}|${auth.uid}',
          create: () => NotificationService.instance
              .streamUnreadCount(auth.shopId, auth.uid),
          builder: (context, notifSnap) {
            final unreadNotifs = notifSnap.data ?? 0;

            return ValueListenableBuilder(
              valueListenable: Db.parties.listenable(),
              builder: (context, Box partiesBox, _) {
                int overdueReminders = 0;
                for (final v in partiesBox.values) {
                  if (v is! Map) continue;
                  final p = tekM(v);
                  if (tekD(p['balance']) > 0) {
                    final eval =
                        ReminderService.instance.evaluateCustomerReminder(p);
                    if (eval['isDue'] == true) overdueReminders++;
                  }
                }

                return Scaffold(
                  backgroundColor: DashboardColors.bgDarkNavyStart,
                  body: Container(
                    decoration: const BoxDecoration(
                      gradient: DashboardColors.backgroundGradient,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Left Fixed Sidebar
                        TekSidebar(
                          activeItem: _getSidebarActiveLabel(safeIndex, mods),
                          onItemSelected: (item) {
                            final idx = _getSidebarItemIndex(item, mods);
                            setState(() => _index = idx);
                          },
                          pendingAttendanceCount: pendingAttendance,
                          overdueRemindersCount: overdueReminders,
                        ),

                        // Main Content (Top Bar + Active View)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TekTopBar(
                                unreadNotificationsCount: unreadNotifs,
                                userName:
                                    auth.name.isNotEmpty ? auth.name : 'Tekfix',
                                shopName:
                                    '${Db.setting('shop_name', 'TEKFIX DIGITAL')} · Shop ID: ${auth.shopId}',
                                onSearchTap: () => TekGlobalSearchDialog.show(
                                  context,
                                  onNavigate: (idx) =>
                                      setState(() => _index = idx),
                                ),
                                onNotificationsTap: () =>
                                    TekNotificationPanel.show(
                                  context,
                                  shopId: auth.shopId,
                                  staffId: auth.uid,
                                  onNavigateModule: (idx) =>
                                      setState(() => _index = idx),
                                ),
                                onProfileTap: () {
                                  // Was a hard-coded index (21) that pointed
                                  // at a different module depending on role.
                                  final i = mods.indexWhere(
                                      (m) => m.label == 'Settings & Print');
                                  if (i != -1) setState(() => _index = i);
                                },
                                onSignOut: () => auth.signOut(),
                              ),
                              Expanded(
                                child: ClipRect(
                                  child: KeyedSubtree(
                                    key: ValueKey(
                                        'page_${mods[safeIndex].label}'),
                                    child: mods[safeIndex].view,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}

Future<void> _showOwnerSignOutDialog(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: TekColors.bgCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Row(
        children: [
          Icon(Icons.logout_rounded, color: Color(0xFFEF4444), size: 24),
          SizedBox(width: 10),
          Text(
            'ലോഗൗട്ട് ചെയ്യണോ?',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ],
      ),
      content: const Text(
        'സെഷൻ അവസാനിപ്പിച്ച് ലോഗിൻ സ്‌ക്രീനിലേക്ക് മടങ്ങാൻ ആഗ്രഹിക്കുന്നുവോ?',
        style: TextStyle(color: Colors.white70, fontSize: 14),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel (റദ്ദാക്കുക)', style: TextStyle(color: Colors.white60)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFEF4444),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Sign Out (ലോഗൗട്ട്)', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
        ),
      ],
    ),
  );

  if (confirmed == true && context.mounted) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    await AuthController.instance.signOut();
  }
}

class MoreView extends StatelessWidget {
  final List<AppModule> modules;
  const MoreView({super.key, required this.modules});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final isOwner = auth.isOwner;

    return Scaffold(
      appBar: TekAppBar(
        title: const Text('More modules'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                'TEKFIX ERP & POS',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. Top Owner Profile Card (Only for verified Owner)
          if (isOwner) ...[
            AppCard(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: Colors.amber.withAlpha(35),
                    child: const Icon(Icons.person_rounded, color: Colors.amber, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              auth.name.isNotEmpty ? auth.name : 'Owner',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.withAlpha(30),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: Colors.amber.withAlpha(90)),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.shield_rounded, size: 12, color: Colors.amber),
                                  SizedBox(width: 4),
                                  Text(
                                    'OWNER',
                                    style: TextStyle(
                                      color: Colors.amber,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 10,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          Db.setting('shop_name', 'TEKFIX DIGITAL'),
                          style: TextStyle(fontSize: 12, color: _muted(context)),
                        ),
                        if (auth.email.isNotEmpty)
                          Text(
                            auth.email,
                            style: TextStyle(fontSize: 11, color: _muted(context)),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.logout_rounded, color: Color(0xFFEF4444)),
                    tooltip: 'Sign Out (ലോഗൗട്ട്)',
                    onPressed: () => _showOwnerSignOutDialog(context),
                  ),
                ],
              ),
            ),
          ],

          for (final m in modules)
            AppCard(
              margin: const EdgeInsets.only(bottom: 10),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => m.view)),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: kPrimary.withAlpha(25),
                    child: Icon(m.icon,
                        color: Theme.of(context).colorScheme.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                      child: Text(m.label,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 15))),
                  Icon(Icons.chevron_right_rounded, color: _muted(context)),
                ],
              ),
            ),

          // 3. Bottom Red Logout Card (Only for verified Owner)
          if (isOwner) ...[
            const SizedBox(height: 12),
            Container(
              margin: const EdgeInsets.only(bottom: 24),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withAlpha(18),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFEF4444).withAlpha(80)),
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _showOwnerSignOutDialog(context),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: Color(0x33EF4444),
                          child: Icon(Icons.logout_rounded, color: Color(0xFFEF4444)),
                        ),
                        SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'ലോഗൗട്ട് ചെയ്യുക (Sign Out)',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: Color(0xFFEF4444),
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'സെഷൻ അവസാനിപ്പിച്ച് ലോഗിൻ സ്‌ക്രീനിലേക്ക് മടങ്ങുക',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0xFFEF4444)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 1. HOME DASHBOARD
// -----------------------------------------------------------------------------

/// Navigation helper. GoRouter-ലേക്ക് മാറിയാൽ ഇവിടെ മാത്രം മാറ്റിയാൽ മതി.
// ignore: unused_element
void _open(BuildContext context, Widget page) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

class HomeView extends StatelessWidget {
  const HomeView({super.key});

  @override
  Widget build(BuildContext context) {
    return const TekDashboardContent();
  }
}

// -----------------------------------------------------------------------------
// 2. SALE / POS
// -----------------------------------------------------------------------------
class SaleView extends StatefulWidget {
  /// Pre-fills the customer phone (e.g. "New bill" from customer history).
  final String? initialPhone;
  const SaleView({super.key, this.initialPhone});

  @override
  State<SaleView> createState() => _SaleViewState();
}

class _SaleViewState extends State<SaleView> {
  final _search = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _discount = TextEditingController();
  final _cashCtrl = TextEditingController();
  final _upiCtrl = TextEditingController();
  final List<Map<String, dynamic>> _cart = [];
  dynamic _partyKey;
  dynamic _partyId;
  String _q = '';
  bool _busy = false;
  DateTime _saleDate = DateTime.now();

  // Customer CRM: phone lookup + auto-fill (lib/crm/pos_customer_panel.dart)
  late final PosCustomerController _crmCtrl = PosCustomerController(
    name: _name,
    phone: _phone,
    onLinked: (c, prevId) {
      if (!mounted) return;
      setState(() {
        if (c != null) {
          _partyKey = c.key;
          _partyId = c.id;
        } else if (prevId != null && _partyId == prevId) {
          _partyKey = null;
          _partyId = null;
        }
      });
    },
  );

  @override
  void initState() {
    super.initState();
    final ph = widget.initialPhone;
    if (ph != null && ph.isNotEmpty) {
      _phone.text = ph;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => mounted ? _crmCtrl.lookupNow() : null);
    }
  }

  @override
  void dispose() {
    AutoLockService.instance.setPosSaleInProgress(false);
    _crmCtrl.dispose();
    for (final c in [_search, _name, _phone, _discount, _cashCtrl, _upiCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  double get _subtotal =>
      _cart.fold<double>(0, (s, i) => s + _d(i['price']) * _i(i['qty']));
  double get _cost =>
      _cart.fold<double>(0, (s, i) => s + _d(i['cost']) * _i(i['qty']));
  double get _discountAmt {
    final d = _d(_discount.text);
    if (d < 0) return 0;
    return d > _subtotal ? _subtotal : d;
  }

  double get _total => _r2(_subtotal - _discountAmt);
  int get _qtyCount => _cart.fold<int>(0, (s, i) => s + _i(i['qty']));

  void _addToCart(dynamic key, Map<String, dynamic> item) {
    final stock = _i(item['stock']);
    final idx = _cart.indexWhere((e) => e['key'] == key);
    if (idx >= 0) {
      if (_i(_cart[idx]['qty']) >= stock) {
        toast(context, 'സ്റ്റോക്ക് തീർന്നു (Only $stock available)',
            error: true);
        return;
      }
      setState(() => _cart[idx]['qty'] = _i(_cart[idx]['qty']) + 1);
    } else {
      if (stock <= 0) {
        toast(context, 'സ്റ്റോക്ക് ഇല്ല', error: true);
        return;
      }
      setState(() => _cart.add({
            'key': key,
            'itemId': item['_id'],
            'name': item['name'],
            'imei': item['imei'] ?? '',
            'price': _d(item['sellingPrice']),
            'cost': _d(item['costPrice']),
            'warranty': '${item['warranty'] ?? 'No Warranty'}',
            'qty': 1,
          }));
    }
  }

  Future<void> _pickCustomer(StateSetter? sheet) async {
    final customers = entriesOf(Db.parties)
        .where((e) => e.value['type'] != 'Supplier')
        .toList();
    final picked =
        await showModalBottomSheet<MapEntry<dynamic, Map<String, dynamic>>?>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.7,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('കസ്റ്റമറെ തിരഞ്ഞെടുക്കുക',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            Expanded(
              child: customers.isEmpty
                  ? const EmptyState(Icons.group_off_outlined,
                      'കസ്റ്റമർമാരെ ചേർത്തിട്ടില്ല (Parties ടാബിൽ ചേർക്കുക)')
                  : ListView(
                      children: [
                        for (final e in customers)
                          ListTile(
                            leading:
                                const CircleAvatar(child: Icon(Icons.person)),
                            title: Text('${e.value['name']}'),
                            subtitle: Text('${e.value['phone'] ?? ''}'),
                            trailing: _d(e.value['balance']) > 0
                                ? Pill('Due ${rs(_d(e.value['balance']))}',
                                    Colors.red)
                                : null,
                            onTap: () => Navigator.pop(ctx, e),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    setState(() {
      _partyKey = picked.key;
      _partyId = picked.value['_id'];
      _name.text = '${picked.value['name']}';
      _phone.text = '${picked.value['phone'] ?? ''}';
    });
    sheet?.call(() {});
  }

  Future<void> _pickSaleDate(
      BuildContext ctx, void Function(VoidCallback) upd) async {
    final auth = AuthController.instance;
    final isOwner = auth.isOwner;

    // Staff permission check: N-day limit (setting 'backdate_days_limit', default 1)
    final maxDays = int.tryParse(Db.setting('backdate_days_limit', '1')) ?? 1;
    if (!isOwner && maxDays <= 0) {
      toast(ctx,
          'മുൻകാല സെയിൽസ് ചേർക്കാൻ ജീവനക്കാർക്ക് അനുവാദമില്ല (Staff backdating is disabled)',
          error: true);
      return;
    }

    final now = DateTime.now();
    final firstDate = isOwner
        ? DateTime(2020, 1, 1)
        : DateTime(now.year, now.month, now.day).subtract(Duration(days: maxDays));

    final pickedDate = await showDatePicker(
      context: ctx,
      initialDate: _saleDate.isAfter(now) ? now : _saleDate,
      firstDate: firstDate,
      lastDate: now,
      helpText: 'വിൽപ്പന തീയതി തിരഞ്ഞെടുക്കുക (Select Sale Date)',
    );
    if (pickedDate == null) return;

    // Verify staff limit again
    if (!isOwner) {
      final daysDiff = DateTime(now.year, now.month, now.day)
          .difference(DateTime(pickedDate.year, pickedDate.month, pickedDate.day))
          .inDays;
      if (daysDiff > maxDays) {
        toast(ctx,
            'ജീവനക്കാർക്ക് പരമാവധി $maxDays ദിവസത്തെ മുൻകാല സെയിൽസ് മാത്രമേ ചേർക്കാനാകൂ',
            error: true);
        return;
      }
    }

    // Check Day Closing / Daily Register status for that date
    final dateDocId = DailyRegisterService.toDateString(pickedDate);
    final reg = Db.settings.get('daily_register_$dateDocId');
    if (reg is Map && reg['isClosed'] == true) {
      if (!isOwner) {
        toast(ctx,
            '${dayFormat.format(pickedDate)} ലെ ഡേ ക്ലോസിംഗ് പൂർത്തിയായതാണ്. ഉടമയുടെ അനുമതി ആവശ്യമാണ് (Day closing finalized)',
            error: true);
        return;
      } else {
        final proceed = await confirm(
          ctx,
          '${dayFormat.format(pickedDate)} ലെ ഡേ ക്ലോസിംഗ് ഇതിനകം പൂർത്തിയായതാണ്.\nഈ തീയതിയിലേക്ക് വിൽപ്പന ചേർക്കണോ? (Day already closed. Proceed as Owner?)',
          yes: 'Proceed (തുടരുക)',
        );
        if (!proceed) return;
      }
    }

    // Pick Time
    if (!ctx.mounted) return;
    final initialTime = TimeOfDay.fromDateTime(_saleDate);
    final pickedTime = await showTimePicker(
      context: ctx,
      initialTime: initialTime,
      helpText: 'വിൽപ്പന സമയം തിരഞ്ഞെടുക്കുക (Select Sale Time)',
    );

    var combined = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime?.hour ?? _saleDate.hour,
      pickedTime?.minute ?? _saleDate.minute,
    );

    // Block future time
    if (combined.isAfter(DateTime.now())) {
      combined = DateTime.now();
    }

    upd(() => _saleDate = combined);
  }

  Future<void> _editPrice(int i, VoidCallback refresh) async {
    final ctrl = TextEditingController(text: _numText(_cart[i]['price']));
    await formDialog(
      context,
      title: '${_cart[i]['name']}',
      body: (set) =>
          tf(ctrl, 'വിൽപന വില (Unit Price)', number: true, prefix: '₹ '),
      onSave: () async {
        final v = double.tryParse(ctrl.text.trim());
        if (v == null || v < 0) return 'ശരിയായ വില നൽകുക';
        _cart[i]['price'] = v;
        return null;
      },
    );
    ctrl.dispose();
    refresh();
  }

  Future<Map<String, dynamic>?> _checkout() async {
    if (_busy) return null;
    if (_cart.isEmpty) {
      toast(context, 'കാർട്ട് ശൂന്യമാണ്', error: true);
      return null;
    }
    final total = _total;
    final cash = _r2(_d(_cashCtrl.text));
    final upi = _r2(_d(_upiCtrl.text));
    if (cash < 0 || upi < 0) {
      toast(context, 'തുക നെഗറ്റീവ് ആകരുത്', error: true);
      return null;
    }
    final due = _r2(total - cash - upi);
    if (due < 0) {
      toast(context, 'ലഭിച്ച തുക ബില്ലിനേക്കാൾ കൂടുതലാണ്', error: true);
      return null;
    }
    if (due > 0 && _partyKey == null && !_crmCtrl.willHaveCustomer) {
      toast(context,
          'ബാക്കി തുകയുണ്ട് — Cash/UPI നൽകുക, അല്ലെങ്കിൽ കസ്റ്റമറെ തിരഞ്ഞെടുക്കുക (Credit)',
          error: true);
      return null;
    }
    for (final line in _cart) {
      final cur = Db.items.get(line['key']);
      if (cur == null || _i(_m(cur)['stock']) < _i(line['qty'])) {
        toast(context, '${line['name']} — സ്റ്റോക്ക് ലഭ്യമല്ല', error: true);
        return null;
      }
    }

    // Customer CRM: find or create the customer for this phone (optional).
    CrmCustomer? crmCustomer;
    try {
      crmCustomer = await _crmCtrl.resolveForBill();
    } on FormatException catch (e) {
      if (mounted) toast(context, e.message, error: true);
      return null;
    } on DuplicatePhoneException catch (e) {
      if (mounted) toast(context, e.message, error: true);
      return null;
    }
    if (crmCustomer != null && _partyId == null) {
      _partyKey = crmCustomer.key;
      _partyId = crmCustomer.id;
    }

    _busy = true;
    try {
      final invoice = await Db.nextInvoice();
      final nowUtc = DateTime.now().toUtc();
      final saleDateUtc = _saleDate.toUtc();
      final isBackdated = !_isToday(_saleDate);

      for (final line in _cart) {
        final it = _m(Db.items.get(line['key']));
        it['stock'] = math.max(0, _i(it['stock']) - _i(line['qty']));
        await Db.items.put(line['key'], it);
        await Db.stockMove(
            line['key'], '${it['name']}', -_i(line['qty']), 'Sale $invoice',
            date: saleDateUtc.toIso8601String());
      }

      // Auto-deduct paper sheets if Photostat / Printing services are in cart
      final sheetsToDeduct =
          ConsumablesService.calculateTotalSheetsForCart(_cart);
      if (sheetsToDeduct > 0) {
        await ConsumablesService.deductPaperSheets(sheetsToDeduct,
            reason: 'Sale $invoice');
      }
      final bill = <String, dynamic>{
        'invoice': invoice,
        'saleDate': saleDateUtc.toIso8601String(),
        'createdAt': nowUtc.toIso8601String(),
        'isBackdated': isBackdated,
        'customerName':
            _name.text.trim().isEmpty ? 'Walk-in Customer' : _name.text.trim(),
        'customerPhone': _phone.text.trim(),
        // CRM: customerId (uuid) + normalised phone + name snapshot
        ...CustomerCrm.saleFields(crmCustomer, name: _name.text.trim()),
        '_id': CustomerCrm.newId(),
        'partyKey': _partyKey,
        'partyId': _partyId,
        'items': _cart.map((e) => Map<String, dynamic>.from(e)).toList(),
        'subtotal': _r2(_subtotal),
        'discount': _r2(_discountAmt),
        'total': total,
        'cash': cash,
        'upi': upi,
        'due': due,
        'profit': _r2(total - _cost),
        'gstRate': double.tryParse(Db.setting('gst_rate', '0')) ?? 0.0,
        'status': 'SOLD',
        ...ActivityLog.stamp(),
      };
      final saleKey = await Db.sales.add(bill);
      await CustomerCrm.maybeInstance?.indexSaleNow(saleKey, bill);
      await Db.logAction(
          action: isBackdated ? 'Backdated Sale Created' : 'Sale Created',
          entity: 'Invoice',
          entityId: invoice,
          reason: isBackdated
              ? 'Backdated to ${dayFormat.format(_saleDate)} (Real Time: ${dtFormat.format(nowUtc.toLocal())})'
              : '',
          newValue: bill);
      if (cash > 0) {
        await Db.moveMoney('Cash', cash, 'Sale $invoice',
            date: saleDateUtc.toIso8601String());
      }
      if (upi > 0) {
        await Db.moveMoney('UPI', upi, 'Sale $invoice',
            date: saleDateUtc.toIso8601String());
      }
      if (due > 0) await Db.adjustParty(_partyKey, due);

      if (mounted) {
        setState(() {
          _cart.clear();
          _partyKey = null;
          _partyId = null;
          _saleDate = DateTime.now();
          for (final c in [_name, _phone, _discount, _cashCtrl, _upiCtrl]) {
            c.clear();
          }
        });
      }
      return bill;
    } finally {
      _busy = false;
    }
  }

  Future<void> _finish({BuildContext? sheetCtx}) async {
    final bill = await _checkout();
    if (bill == null) return;
    if (sheetCtx != null && sheetCtx.mounted) Navigator.pop(sheetCtx);
    if (mounted) _showBillOptions(bill);
  }

  void _showBillOptions(Map<String, dynamic> bill) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.check_circle_rounded,
            color: Colors.green.shade600, size: 44),
        title: const Text('ബില്ലിംഗ് പൂർത്തിയായി!'),
        content: Text(
            'ഇൻവോയ്സ്: ${bill['invoice']}\nതുക: ${rs(_d(bill['total']))}'
            '${_d(bill['due']) > 0 ? '\nബാക്കി (Due): ${rs(_d(bill['due']))}' : ''}'),
        actionsAlignment: MainAxisAlignment.center,
        actionsOverflowButtonSpacing: 4,
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.print),
            label: const Text('A4 പ്രിന്റ്'),
            onPressed: () {
              Navigator.pop(ctx);
              printInvoice(context, bill, a4: true);
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.receipt),
            label: const Text('തെർമൽ റോൾ'),
            onPressed: () {
              Navigator.pop(ctx);
              printInvoice(context, bill, a4: false);
            },
          ),
          if ('${bill['customerPhone']}'.trim().isNotEmpty)
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.green),
              icon: const Icon(Icons.send),
              label: const Text('WhatsApp'),
              onPressed: () {
                Navigator.pop(ctx);
                sendInvoiceWhatsApp(context, bill);
              },
            ),
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('അടയ്ക്കുക')),
        ],
      ),
    );
  }

  Widget _cartPanel({StateSetter? sheet, BuildContext? sheetCtx}) {
    void upd(VoidCallback f) {
      setState(f);
      sheet?.call(() {});
    }

    final total = _total;
    final cash = _d(_cashCtrl.text);
    final upi = _d(_upiCtrl.text);
    final due = _r2(total - cash - upi);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(
                child: Text('ബിൽ (Cart)',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            if (_cart.isNotEmpty)
              TextButton(
                  onPressed: () => upd(() => _cart.clear()),
                  child: const Text('Clear')),
          ],
        ),
        const SizedBox(height: 4),

        // Sale Date Selector with Backdated Chip
        Container(
          margin: const EdgeInsets.only(top: 2, bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _isToday(_saleDate)
                ? Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4)
                : Colors.amber.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _isToday(_saleDate)
                  ? Colors.grey.withValues(alpha: 0.3)
                  : Colors.amber.shade700.withValues(alpha: 0.6),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.calendar_month_rounded,
                size: 20,
                color: _isToday(_saleDate)
                    ? Theme.of(context).colorScheme.primary
                    : Colors.amber.shade800,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sale Date (വിൽപ്പന തീയതി)',
                      style: TextStyle(
                        fontSize: 11,
                        color: _muted(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      dtFormat.format(_saleDate),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              if (!_isToday(_saleDate)) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade700,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Backdated (മുൻകാലം)',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
              ],
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.edit_calendar_rounded, size: 20),
                tooltip: 'തീയതി മാറ്റുക (Change Date)',
                onPressed: () => _pickSaleDate(sheetCtx ?? context, upd),
              ),
              if (!_isToday(_saleDate))
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  tooltip: 'Reset to Today (ഇന്നത്തേക്ക് മാറ്റുക)',
                  onPressed: () => upd(() => _saleDate = DateTime.now()),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          onPressed: () => _pickCustomer(sheet),
          icon: Icon(
              _partyKey == null ? Icons.person_add_alt_1 : Icons.verified_user,
              size: 18),
          label: Text(_partyKey == null
              ? 'കസ്റ്റമറെ തിരഞ്ഞെടുക്കുക (Credit-ന്)'
              : 'Linked: ${_name.text}'),
        ),
        const SizedBox(height: 10),
        PosCustomerPanel(
          controller: _crmCtrl,
          onChanged: () => upd(() {}),
          onFullHistory: (c) => openCustomerHistory(context, c.id),
        ),
        const Divider(),
        if (_cart.isEmpty)
          const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: EmptyState(
                  Icons.shopping_cart_outlined, 'ഇനങ്ങൾ തിരഞ്ഞെടുക്കുക'))
        else
          for (var i = 0; i < _cart.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              onTap: () => _editPrice(i, () => upd(() {})),
              title: Text('${_cart[i]['name']}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                  '${rs(_d(_cart[i]['price']))} × ${_cart[i]['qty']} = ${rs(_d(_cart[i]['price']) * _i(_cart[i]['qty']))}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => upd(() {
                      if (_i(_cart[i]['qty']) > 1) {
                        _cart[i]['qty'] = _i(_cart[i]['qty']) - 1;
                      } else {
                        _cart.removeAt(i);
                      }
                    }),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () {
                      final cur = Db.items.get(_cart[i]['key']);
                      if (cur != null) {
                        upd(() => _addToCart(_cart[i]['key'], _m(cur)));
                      }
                    },
                  ),
                ],
              ),
            ),
        const Divider(),
        tf(_discount, 'കിഴിവ് (Discount ₹)',
            number: true, onChanged: (_) => upd(() {})),
        _row('ഉപതുക (Subtotal)', rs(_subtotal)),
        if (_discountAmt > 0) _row('കിഴിവ്', '- ${rs(_discountAmt)}'),
        _row('ആകെ തുക', rs(total), big: true, color: Colors.green.shade500),
        const SizedBox(height: 12),
        const Text('പേയ്മെന്റ് (Payment)',
            style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: const Icon(Icons.payments, size: 16),
              label: const Text('Full Cash'),
              onPressed: () => upd(() {
                _cashCtrl.text = _numText(total);
                _upiCtrl.clear();
              }),
            ),
            ActionChip(
              avatar: const Icon(Icons.qr_code_2, size: 16),
              label: const Text('Full UPI'),
              onPressed: () => upd(() {
                _upiCtrl.text = _numText(total);
                _cashCtrl.clear();
              }),
            ),
            ActionChip(
              avatar: const Icon(Icons.schedule, size: 16),
              label: const Text('Credit'),
              onPressed: () => upd(() {
                _cashCtrl.clear();
                _upiCtrl.clear();
              }),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
                child: tf(_cashCtrl, 'Cash ₹',
                    number: true, onChanged: (_) => upd(() {}))),
            const SizedBox(width: 10),
            Expanded(
                child: tf(_upiCtrl, 'UPI / Card ₹',
                    number: true, onChanged: (_) => upd(() {}))),
          ],
        ),
        _row(due < 0 ? 'കൂടുതൽ (Excess)' : 'ബാക്കി (Due / Credit)',
            rs(due.abs()),
            color: due == 0 ? null : Colors.red.shade400),
        const SizedBox(height: 14),
        SizedBox(
          height: 48,
          child: FilledButton.icon(
            icon: const Icon(Icons.check_rounded),
            onPressed: _cart.isEmpty ? null : () => _finish(sheetCtx: sheetCtx),
            label: const Text('ബിൽ പൂർത്തിയാക്കുക',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
      ],
    );
  }

  Widget _row(String k, String v, {bool big = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k,
                style: TextStyle(
                    fontSize: big ? 16 : 14,
                    fontWeight: big ? FontWeight.w800 : FontWeight.normal)),
            Text(v,
                style: TextStyle(
                    fontSize: big ? 20 : 14,
                    fontWeight: FontWeight.w800,
                    color: color)),
          ],
        ),
      );

  void _openCartSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.88,
            child: _cartPanel(sheet: set, sheetCtx: ctx),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AutoLockService.instance.setPosSaleInProgress(_cart.isNotEmpty);
    // Feature flag: new POS layout (lib/pos/new_pos/), same state + checkout.
    // The POS theme sits ABOVE the shell, so every page / panel / dialog
    // opened from it (View All, history, held bills ...) is light too.
    if (newPosEnabled()) {
      return Theme(
          data: posTheme(Theme.of(context)),
          child: _NewPosShell(host: this));
    }
    final wide = MediaQuery.of(context).size.width >= 900;
    final primary = Theme.of(context).colorScheme.primary;

    final catalog = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _search,
            onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            decoration: InputDecoration(
              hintText: 'പേര് / IMEI തിരയുക',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _q.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() {
                        _search.clear();
                        _q = '';
                      }),
                    ),
            ),
          ),
        ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: Db.items.listenable(),
            builder: (ctx, box, _) {
              final list = entriesOf(Db.items).where((e) {
                if (_q.isEmpty) return true;
                return '${e.value['name']}'.toLowerCase().contains(_q) ||
                    '${e.value['imei'] ?? ''}'.toLowerCase().contains(_q);
              }).toList();
              if (list.isEmpty) {
                return const EmptyState(
                    Icons.inventory_2_outlined, 'ഉൽപ്പന്നങ്ങൾ ലഭ്യമല്ല.');
              }
              return GridView.builder(
                padding: EdgeInsets.fromLTRB(16, 8, 16, wide ? 16 : 90),
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: wide ? 280 : 700,
                  mainAxisExtent: 96,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: list.length,
                itemBuilder: (ctx, i) {
                  final e = list[i];
                  final stock = _i(e.value['stock']);
                  final inCart = _cart.indexWhere((c) => c['key'] == e.key);
                  final low = stock <= _i(e.value['minStock'] ?? 3);
                  return AppCard(
                    onTap: stock > 0 ? () => _addToCart(e.key, e.value) : null,
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: stock > 0
                              ? kPrimary.withAlpha(40)
                              : Colors.grey.withAlpha(50),
                          child: Icon(Icons.smartphone_rounded,
                              color: stock > 0 ? primary : Colors.grey),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${e.value['name']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              if ('${e.value['imei'] ?? ''}'.isNotEmpty)
                                Text('IMEI ${e.value['imei']}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 11.5, color: _muted(ctx))),
                              Text(rs(_d(e.value['sellingPrice'])),
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: primary)),
                            ],
                          ),
                        ),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Pill(stock > 0 ? 'Stock $stock' : 'Out',
                                low ? Colors.red : Colors.green),
                            if (inCart >= 0) ...[
                              const SizedBox(height: 4),
                              Pill('In cart ${_cart[inCart]['qty']}', primary),
                            ],
                          ],
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );

    final auth = context.watch<AuthController>();

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: TekAppBar(
          title: const Text('സെയിൽ & ബില്ലിംഗ് (Sale POS)'),
          actions: [
            if (canSwitchPosLayout())
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await setNewPosEnabled(true);
                    if (mounted) setState(() {});
                  },
                  icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                  label: const Text('Use new POS (പുതിയ POS)'),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0F766E),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  DailySalesLedgerView.showEodClosingModal(
                    context,
                    shopId: auth.shopId,
                    currentStaffId: auth.uid,
                    currentStaffName: auth.name,
                  );
                },
                icon: const Icon(Icons.nights_stay_rounded, size: 16),
                label: const Text('End of Day / Register Close',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(
                icon: Icon(Icons.point_of_sale_rounded, size: 20),
                text: 'New Sale / Billing',
              ),
              Tab(
                icon: Icon(Icons.receipt_long_rounded, size: 20),
                text: 'Daily Sales Ledger / Orders',
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            wide
                ? Row(
                    children: [
                      Expanded(child: catalog),
                      Container(
                        width: 390,
                        decoration: BoxDecoration(
                            color: _surface(context),
                            border: Border(
                                left: BorderSide(color: _line(context)))),
                        child: _cartPanel(),
                      ),
                    ],
                  )
                : catalog,
            DailySalesLedgerView(
              shopId: auth.shopId,
              currentStaffId: auth.uid,
              currentStaffName: auth.name,
            ),
          ],
        ),
        bottomNavigationBar: wide || _cart.isEmpty
            ? null
            : SafeArea(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  decoration: BoxDecoration(
                      color: _surface(context),
                      border: Border(top: BorderSide(color: _line(context)))),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('$_qtyCount ഇനങ്ങൾ',
                                style: TextStyle(
                                    color: _muted(context), fontSize: 12.5)),
                            Text(rs(_total),
                                style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: primary)),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: _openCartSheet,
                        icon: const Icon(Icons.shopping_cart_checkout_rounded),
                        label: const Text('കാർട്ട് / ബിൽ'),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 3. ITEMS & STOCK
// -----------------------------------------------------------------------------
/// Setting: print barcode labels when an item is saved (on by default).
const kItemAutoBarcodePrint = 'item_auto_barcode_print';

/// Labels to print after saving an item: the whole stock for a new item,
/// only the added pieces when stock is increased. None for consumables
/// (sheets etc.) or when the option is off.
int barcodeLabelsToPrint({
  required bool isNew,
  required int oldStock,
  required int newStock,
  required bool enabled,
  bool isMultiUnit = false,
}) {
  if (!enabled || isMultiUnit) return 0;
  final n = isNew ? newStock : newStock - oldStock;
  return n > 0 ? n : 0;
}

Future<void> showItemForm(BuildContext context,
        [dynamic key, Map<String, dynamic>? item]) =>
    _showItemForm(context, key, item, false);

/// New item that is a spare part (from the Spares screen).
Future<void> showSpareItemForm(BuildContext context) =>
    _showItemForm(context, null, null, true);

Future<void> _showItemForm(BuildContext context, dynamic key,
    Map<String, dynamic>? item, bool defaultSpare) async {
  var isSpare = item == null ? defaultSpare : isSpareItem(item);
  final name = TextEditingController(text: '${item?['name'] ?? ''}');
  final barcode = TextEditingController(
      text: BarcodeLabelService.itemBarcodeOf(item ?? const {}));
  var autoPrint = Db.setting(kItemAutoBarcodePrint, 'true') != 'false';
  dynamic savedKey;
  var labelsToPrint = 0;
  double savedPrice = 0;
  final category = TextEditingController(text: '${item?['category'] ?? ''}');
  final imei = TextEditingController(text: '${item?['imei'] ?? ''}');
  final cost = TextEditingController(text: _numText(item?['costPrice']));
  final sell = TextEditingController(text: _numText(item?['sellingPrice']));
  final stock =
      TextEditingController(text: item == null ? '' : '${_i(item['stock'])}');
  final minStock = TextEditingController(
      text: '${item == null ? 3 : _i(item['minStock'] ?? 3)}');
  String warranty = '${item?['warranty'] ?? 'No Warranty'}';
  const warrantyOptions = ['No Warranty', '3 Months', '6 Months', '1 Year'];
  bool followUpEnabled = item?['followUpEnabled'] ??
      (warranty != 'No Warranty' ||
          category.text.toLowerCase().contains('charger') ||
          category.text.toLowerCase().contains('cable') ||
          category.text.toLowerCase().contains('earphone') ||
          category.text.toLowerCase().contains('power') ||
          category.text.toLowerCase().contains('phone') ||
          category.text.toLowerCase().contains('mobile'));

  bool isMultiUnit = item?['isMultiUnit'] == true ||
      name.text.toLowerCase().contains('paper') ||
      name.text.toLowerCase().contains('a4');
  final purchaseUnit =
      TextEditingController(text: '${item?['purchaseUnit'] ?? 'Bundle'}');
  final baseUnit =
      TextEditingController(text: '${item?['baseUnit'] ?? 'Sheet'}');
  final convFactor =
      TextEditingController(text: '${item?['conversionFactor'] ?? 500}');

  // Wait for Save: the label printing below needs the saved item.
  await formDialog(
    context,
    title: item == null ? 'പുതിയ സാധനം ചേർക്കുക' : 'ഇനം മാറ്റുക',
    body: (set) => Column(
      children: [
        tf(name, 'ഇനത്തിന്റെ പേര് *'),
        tf(barcode, 'ബാർകോഡ് (ഒഴിച്ചിട്ടാൽ തനിയെ ഉണ്ടാക്കും)'),
        tf(category, 'വിഭാഗം (Mobile / Accessory / Spare...)'),
        SwitchListTile(
          key: const ValueKey('item-is-spare'),
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.build_circle_outlined),
          title: const Text('സ്പെയർ പാർട്ട് (Spare part)'),
          subtitle: const Text('ഓഫ് ആണെങ്കിൽ ആക്സസറി (Accessory)'),
          value: isSpare,
          onChanged: (v) => set(() => isSpare = v),
        ),
        tf(imei, 'IMEI / Serial (optional)'),
        DropdownButtonFormField<String>(
          initialValue:
              warrantyOptions.contains(warranty) ? warranty : 'No Warranty',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Warranty Duration'),
          items: [
            for (final w in warrantyOptions)
              DropdownMenuItem(value: w, child: Text(w))
          ],
          onChanged: (v) {
            set(() {
              warranty = v ?? 'No Warranty';
              if (warranty != 'No Warranty') followUpEnabled = true;
            });
          },
        ),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Multi-Unit Consumable (ബണ്ടിൾ / ഷീറ്റ്)'),
          subtitle: const Text(
              'ഉദാ: 1 ബണ്ടിൾ = 500 ഷീറ്റുകൾ (A4 Paper / Raw Material)'),
          value: isMultiUnit,
          onChanged: (v) => set(() {
            isMultiUnit = v;
            if (isMultiUnit && category.text.isEmpty) {
              category.text = 'Consumable / Raw Material';
            }
          }),
        ),
        if (isMultiUnit) ...[
          Row(children: [
            Expanded(child: tf(purchaseUnit, 'Purchase Unit (Bundle)')),
            const SizedBox(width: 8),
            Expanded(child: tf(baseUnit, 'Base Unit (Sheet)')),
            const SizedBox(width: 8),
            Expanded(
                child: tf(convFactor, 'Ratio (Sheets/Bundle)', number: true)),
          ]),
          const SizedBox(height: 6),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Follow-up enabled (ക്ഷേമാന്വേഷണ SMS)'),
          subtitle: const Text('വാങ്ങി ദിവസങ്ങൾക്കകം കംപ്ലയിന്റ് അന്വേഷണം'),
          value: followUpEnabled,
          onChanged: (v) => set(() => followUpEnabled = v),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
              child: tf(cost,
                  isMultiUnit ? 'യൂണിറ്റ് കോസ്റ്റ് (₹/Sheet)' : 'വാങ്ങിയ വില',
                  number: true)),
          const SizedBox(width: 10),
          Expanded(child: tf(sell, 'വിൽക്കുന്ന വില', number: true)),
        ]),
        Row(children: [
          Expanded(
              child: tf(
                  stock, isMultiUnit ? 'എണ്ണം (Base Sheets)' : 'എണ്ണം (Stock)',
                  number: true)),
          const SizedBox(width: 10),
          Expanded(
              child: tf(minStock,
                  isMultiUnit ? 'Low-stock alert (Sheets)' : 'Low-stock alert',
                  number: true)),
        ]),
        if (!isMultiUnit)
          SwitchListTile(
            key: const ValueKey('item-auto-barcode'),
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.qr_code_2_rounded),
            title: const Text('സേവ് ചെയ്താൽ ബാർകോഡ് പ്രിന്റ് ചെയ്യുക'),
            subtitle: Text(item == null
                ? 'എണ്ണം (Stock) അത്രയും ലേബലുകൾ തനിയെ വരും'
                : 'സ്റ്റോക്ക് കൂട്ടിയാൽ കൂടിയ എണ്ണത്തിന് മാത്രം'),
            value: autoPrint,
            onChanged: (v) {
              set(() => autoPrint = v);
              // Remembered for next time (on / off).
              Db.settings.put(kItemAutoBarcodePrint, v ? 'true' : 'false');
            },
          ),
      ],
    ),
    onSave: () async {
      if (name.text.trim().isEmpty) return 'ഇനത്തിന്റെ പേര് നൽകുക';
      final c = double.tryParse(cost.text.trim()) ?? 0.0;
      final s = double.tryParse(sell.text.trim()) ?? 0.0;
      final st = int.tryParse(stock.text.trim().split('.').first) ?? 0;
      if (c < 0 || s < 0 || st < 0) return 'തുകയും എണ്ണവും നെഗറ്റീവ് ആകരുത്';
      final im = imei.text.trim();
      if (im.isNotEmpty) {
        final dup = entriesOf(Db.items)
            .any((e) => e.key != key && '${e.value['imei'] ?? ''}' == im);
        if (dup) return 'ഈ IMEI മുമ്പേ ചേർത്തിട്ടുണ്ട്';
      }
      var bc = barcode.text.trim();
      final labels = BarcodeLabelService.instance;
      if (bc.isNotEmpty) {
        if (!BarcodeLabelService.isPrintableBarcode(bc)) {
          return 'ബാർകോഡിൽ ഇംഗ്ലീഷ് അക്ഷരങ്ങളും അക്കങ്ങളും മാത്രം (സ്പേസ് പാടില്ല)';
        }
        final owner = labels.barcodeOwner(bc, exceptKey: key);
        if (owner != null) {
          return 'ഈ ബാർകോഡ് "${_m(Db.items.get(owner))['name'] ?? ''}" എന്ന ഇനത്തിനുണ്ട്';
        }
      } else if (!isMultiUnit &&
          BarcodeLabelService.itemBarcodeOf(
                  item == null ? const {} : _m(Db.items.get(key)))
              .isEmpty) {
        // Every item gets its own barcode so it can be scanned and printed.
        bc = labels.generateUniqueBarcode();
        barcode.text = bc;
      }
      final factor = int.tryParse(convFactor.text.trim()) ?? 500;
      final oldRec = item == null ? null : _m(Db.items.get(key));
      final payload = {
        // Keep fields this form does not show (sync id, mrp, model...).
        ...?oldRec,
        'name': name.text.trim(),
        if (bc.isNotEmpty) 'barcode': bc,
        if (bc.isNotEmpty && '${oldRec?['code'] ?? ''}'.trim().isEmpty)
          'code': bc,
        if (bc.isNotEmpty && '${oldRec?['sku'] ?? ''}'.trim().isEmpty)
          'sku': bc,
        'category': category.text.trim(),
        'itemGroup': isSpare ? kItemGroupSpare : kItemGroupAccessory,
        'imei': im,
        'costPrice': c,
        'sellingPrice': s,
        'warranty': warranty,
        'followUpEnabled': followUpEnabled,
        'stock': st,
        'minStock':
            int.tryParse(minStock.text.trim()) ?? (isMultiUnit ? 200 : 3),
        'isMultiUnit': isMultiUnit,
        'itemType': isMultiUnit
            ? 'Consumable / Raw Material'
            : (item?['itemType'] ?? 'Standard'),
        if (isMultiUnit)
          'purchaseUnit': purchaseUnit.text.trim().isNotEmpty
              ? purchaseUnit.text.trim()
              : 'Bundle',
        if (isMultiUnit)
          'baseUnit':
              baseUnit.text.trim().isNotEmpty ? baseUnit.text.trim() : 'Sheet',
        if (isMultiUnit) 'conversionFactor': factor > 0 ? factor : 500,
        if (isMultiUnit) 'purchaseRate': (factor > 0 ? factor : 500) * c,
      };
      labelsToPrint = barcodeLabelsToPrint(
        isNew: item == null,
        oldStock: item == null ? 0 : _i(oldRec?['stock']),
        newStock: st,
        enabled: autoPrint,
        isMultiUnit: isMultiUnit,
      );
      savedPrice = s;
      if (item == null) {
        final newKey = await Db.items.add(payload);
        savedKey = newKey;
        await Db.logAction(
            action: 'Product Added',
            entity: 'Product',
            entityId: '$newKey',
            newValue: payload);
        await Db.stockMove(newKey, '${payload['name']}', st, 'Opening stock');
      } else {
        savedKey = key;
        final oldItem = _m(Db.items.get(key));
        await Db.items.put(key, payload);
        await Db.logAction(
            action: 'Product Updated',
            entity: 'Product',
            entityId: '$key',
            oldValue: oldItem,
            newValue: payload);
        final delta = st - _i(oldItem['stock']);
        if (delta != 0) {
          await Db.stockMove(
              key, '${payload['name']}', delta, 'Stock correction');
          await Db.logAction(
              action: 'Stock Updated',
              entity: 'Stock',
              entityId: '$key',
              oldValue: oldItem['stock'],
              newValue: st,
              reason: 'Stock correction');
        }
      }
      return null;
    },
  );
  // Saved: print the barcode labels for the pieces added.
  if (savedKey != null && labelsToPrint > 0 && context.mounted) {
    final rec = _m(Db.items.get(savedKey));
    await BarcodePrintDialog.showForSingleProduct(
      context,
      itemKey: savedKey,
      name: '${rec['name'] ?? name.text.trim()}',
      existingBarcode: barcode.text.trim().isEmpty ? null : barcode.text.trim(),
      sellingPrice: savedPrice > 0 ? savedPrice : null,
      initialQuantity: labelsToPrint,
    );
  }
}

class ItemsView extends StatefulWidget {
  final bool initialLowOnly;

  /// kItemGroupSpare / kItemGroupAccessory, or null for all items.
  final String? initialGroup;

  /// Inside another screen (Spares): no app bar of its own.
  final bool embedded;
  const ItemsView(
      {super.key,
      this.initialLowOnly = false,
      this.initialGroup,
      this.embedded = false});

  @override
  State<ItemsView> createState() => _ItemsViewState();
}

class _ItemsViewState extends State<ItemsView> {
  String _q = '';
  late bool _lowOnly = widget.initialLowOnly;
  late String? _group = widget.initialGroup;
  final Set<dynamic> _selectedKeys = {};

  bool _inGroup(Map it, String? g) =>
      g == null || (g == kItemGroupSpare) == isSpareItem(it);

  Widget _groupChip(String label, String? g, int n) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text('$label ($n)'),
          selected: _group == g,
          onSelected: (_) => setState(() {
            _group = g;
            _selectedKeys.clear();
          }),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: widget.embedded
          ? null
          : TekAppBar(
              title: const Text('ഇനങ്ങൾ & സ്റ്റോക്ക് (Items & Stock)'),
              actions: [
                if (AuthController.instance.isOwner)
                  TextButton.icon(
                    key: const ValueKey('open-stock-check'),
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const StockCheckView())),
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: const Text('സ്റ്റോക്ക് പരിശോധന'),
                  ),
              ],
            ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: widget.embedded ? 'spare-item-fab' : null,
        onPressed: () => _group == kItemGroupSpare
            ? showSpareItemForm(context)
            : showItemForm(context),
        icon: const Icon(Icons.add),
        label: const Text('ഇനം ചേർക്കുക'),
      ),
      body: ValueListenableBuilder(
        valueListenable: Db.items.listenable(),
        builder: (ctx, box, _) {
          final every = entriesOf(Db.items);
          final spareCount = every.where((e) => isSpareItem(e.value)).length;
          final all = every.where((e) => _inGroup(e.value, _group)).toList();
          double stockVal = 0;
          int units = 0;
          for (final e in all) {
            stockVal += _d(e.value['costPrice']) * _i(e.value['stock']);
            units += _i(e.value['stock']);
          }
          final list = all.where((e) {
            final it = e.value;
            if (_lowOnly && _i(it['stock']) > _i(it['minStock'] ?? 3)) {
              return false;
            }
            if (_q.isEmpty) return true;
            final hay =
                '${it['name']} ${it['imei'] ?? ''} ${it['category'] ?? ''}'
                    .toLowerCase();
            return hay.contains(_q);
          }).toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                        child: _mini('Models', '${all.length}', Colors.indigo)),
                    const SizedBox(width: 10),
                    Expanded(child: _mini('Units', '$units', Colors.teal)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _mini(
                            'Stock Value', rs(stockVal), Colors.deepPurple)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        onChanged: (v) =>
                            setState(() => _q = v.trim().toLowerCase()),
                        decoration: const InputDecoration(
                            hintText: 'പേര് / IMEI / വിഭാഗം തിരയുക',
                            prefixIcon: Icon(Icons.search)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('Low stock'),
                      selected: _lowOnly,
                      onSelected: (v) => setState(() => _lowOnly = v),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    _groupChip('എല്ലാം', null, every.length),
                    _groupChip('ആക്സസറീസ്', kItemGroupAccessory,
                        every.length - spareCount),
                    _groupChip('സ്പെയർ', kItemGroupSpare, spareCount),
                  ]),
                ),
              ),
              // Batch Actions Bar for Barcode Printing
              if (list.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: _selectedKeys.isNotEmpty
                          ? DashboardColors.neonBlue.withValues(alpha: 0.1)
                          : Colors.white.withValues(alpha: 0.03),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _selectedKeys.isNotEmpty
                            ? DashboardColors.neonBlue.withValues(alpha: 0.4)
                            : DashboardColors.glassBorder,
                      ),
                    ),
                    child: Column(children: [
                     Row(
                      children: [
                        Checkbox(
                          value: _selectedKeys.isEmpty
                              ? false
                              : (_selectedKeys.length >= list.length
                                  ? true
                                  : null),
                          tristate: true,
                          activeColor: DashboardColors.neonBlue,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged: (val) {
                            setState(() {
                              if (val == true ||
                                  (_selectedKeys.isNotEmpty &&
                                      _selectedKeys.length < list.length)) {
                                _selectedKeys.addAll(list.map((e) => e.key));
                              } else {
                                _selectedKeys.clear();
                              }
                            });
                          },
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                          _selectedKeys.isEmpty
                              ? 'Select All (${list.length})'
                              : '${_selectedKeys.length} / ${list.length} selected',
                          style: TextStyle(
                            color: _selectedKeys.isNotEmpty
                                ? Colors.white
                                : _muted(context),
                            fontWeight: _selectedKeys.isNotEmpty
                                ? FontWeight.bold
                                : FontWeight.normal,
                            fontSize: 13,
                          ),
                        )),
                        if (_selectedKeys.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            tooltip: 'Clear selection',
                            onPressed: () =>
                                setState(() => _selectedKeys.clear()),
                          ),
                      ],
                     ),
                     if (_selectedKeys.isNotEmpty)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: DashboardColors.neonGreen,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8)),
                            ),
                            icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                            label: Text(
                              'Print Barcodes (${_selectedKeys.length})',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                            onPressed: () {
                              final selectedItems = list
                                  .where((e) => _selectedKeys.contains(e.key))
                                  .map((e) => {
                                        'itemKey': e.key,
                                        'name': e.value['name'],
                                        'model': e.value['model'],
                                        'brand': e.value['brand'],
                                        'barcode': e.value['barcode'] ??
                                            e.value['code'] ??
                                            e.value['sku'],
                                        'sellingPrice':
                                            (e.value['sellingPrice'] as num?)
                                                    ?.toDouble() ??
                                                (e.value['price'] as num?)
                                                    ?.toDouble(),
                                        'mrp': (e.value['mrp'] as num?)
                                            ?.toDouble(),
                                        'stock': (e.value['stock'] as num?)
                                                ?.toInt() ??
                                            1,
                                      })
                                  .toList();
                              BarcodePrintDialog.showForMultipleProducts(
                                context,
                                selectedItems,
                                title:
                                    'Batch Barcode Print (${selectedItems.length} Products)',
                              );
                            },
                          ),
                          PopupMenuButton<bool>(
                            key: const ValueKey('items-move-group'),
                            tooltip: 'സ്പെയർ / ആക്സസറി ആക്കുക',
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 6),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(Icons.move_down_rounded, size: 18),
                                SizedBox(width: 4),
                                Text('സ്പെയറിലേക്ക് മാറ്റുക',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600)),
                              ]),
                            ),
                            onSelected: (spare) async {
                              final n = _selectedKeys.length;
                              await setItemsSpare(_selectedKeys, spare);
                              if (!context.mounted) return;
                              setState(() => _selectedKeys.clear());
                              toast(
                                  context,
                                  spare
                                      ? '$n ഇനങ്ങൾ സ്പെയർ ആക്കി'
                                      : '$n ഇനങ്ങൾ ആക്സസറി ആക്കി');
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                  value: true,
                                  child: Text('സ്പെയർ ആക്കുക (Mark as Spare)')),
                              PopupMenuItem(
                                  value: false,
                                  child: Text(
                                      'ആക്സസറി ആക്കുക (Mark as Accessory)')),
                            ],
                          ),
                          ],
                        ),
                      ),
                    ]),
                  ),
                ),
              Expanded(
                child: list.isEmpty
                    ? const EmptyState(Icons.inventory_2_outlined,
                        'സ്റ്റോക്കിൽ ഇനങ്ങൾ ലഭ്യമല്ല.')
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 90),
                        itemCount: list.length,
                        itemBuilder: (ctx, i) {
                          final e = list[i];
                          final it = e.value;
                          final stock = _i(it['stock']);
                          final low = stock <= _i(it['minStock'] ?? 3);
                          final margin =
                              _d(it['sellingPrice']) - _d(it['costPrice']);
                          return AppCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            onTap: () => showItemForm(context, e.key, it),
                            child: Row(
                              children: [
                                Checkbox(
                                  value: _selectedKeys.contains(e.key),
                                  activeColor: DashboardColors.neonBlue,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  onChanged: (val) {
                                    setState(() {
                                      if (val == true) {
                                        _selectedKeys.add(e.key);
                                      } else {
                                        _selectedKeys.remove(e.key);
                                      }
                                    });
                                  },
                                ),
                                CircleAvatar(
                                  backgroundColor: kPrimary.withAlpha(40),
                                  child: Icon(Icons.smartphone_rounded,
                                      color: primary),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(children: [
                                        Flexible(
                                          child: Text('${it['name']}',
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontWeight:
                                                      FontWeight.w700)),
                                        ),
                                        if (_group == null &&
                                            isSpareItem(it)) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets
                                                .symmetric(
                                                horizontal: 6, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: Colors.orange
                                                  .withValues(alpha: 0.15),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: const Text('SPARE',
                                                style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight:
                                                        FontWeight.w700,
                                                    color: Colors.orange)),
                                          ),
                                        ],
                                      ]),
                                      if ('${it['category'] ?? ''}'
                                              .isNotEmpty ||
                                          '${it['imei'] ?? ''}'.isNotEmpty)
                                        Text(
                                          [
                                            if ('${it['category'] ?? ''}'
                                                .isNotEmpty)
                                              '${it['category']}',
                                            if ('${it['imei'] ?? ''}'
                                                .isNotEmpty)
                                              'IMEI ${it['imei']}',
                                          ].join(' • '),
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: _muted(context)),
                                        ),
                                      if (it['isMultiUnit'] == true) ...[
                                        Text(
                                          'യൂണിറ്റ് കോസ്റ്റ്: ${rs(_d(it['costPrice']))}/${it['baseUnit'] ?? "Sheet"} (${rs(_d(it['purchaseRate'] ?? (_d(it['costPrice']) * (it['conversionFactor'] ?? 500))))}/${it['purchaseUnit'] ?? "Bundle"})',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ] else ...[
                                        Text(
                                          'വാങ്ങിയ ${rs(_d(it['costPrice']))} → വിൽപന ${rs(_d(it['sellingPrice']))}  (ലാഭം ${rs(margin)})',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Pill(
                                      it['isMultiUnit'] == true
                                          ? ConsumablesService
                                              .formatStockDisplay(
                                              baseStock: stock,
                                              conversionFactor:
                                                  (it['conversionFactor']
                                                              as num?)
                                                          ?.toInt() ??
                                                      500,
                                              baseUnit:
                                                  '${it['baseUnit'] ?? "Sheet"}',
                                              purchaseUnit:
                                                  '${it['purchaseUnit'] ?? "Bundle"}',
                                            )
                                          : 'Stock $stock',
                                      low ? Colors.red : Colors.green,
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        InkWell(
                                          onTap: () {
                                            BarcodePrintDialog
                                                .showForSingleProduct(
                                              context,
                                              itemKey: e.key,
                                              name: '${it['name'] ?? ''}',
                                              existingBarcode:
                                                  BarcodeLabelService
                                                      .itemBarcodeOf(it),
                                              sellingPrice:
                                                  (it['sellingPrice'] as num?)
                                                          ?.toDouble() ??
                                                      (it['price'] as num?)
                                                          ?.toDouble(),
                                              initialQuantity: 1,
                                            );
                                          },
                                          child: const Padding(
                                            padding: EdgeInsets.only(
                                                top: 6, right: 6),
                                            child: Icon(Icons.qr_code_2_rounded,
                                                size: 20,
                                                color:
                                                    DashboardColors.neonBlue),
                                          ),
                                        ),
                                        InkWell(
                                          onTap: () async {
                                            if (await guardedDelete(context,
                                                '"${it['name']}" ഡിലീറ്റ് ചെയ്യണോ?')) {
                                              await Db.logAction(
                                                  action: 'Product Deleted',
                                                  entity: 'Product',
                                                  entityId: '${e.key}',
                                                  oldValue: it);
                                              await Db.items.delete(e.key);
                                            }
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                                top: 6, left: 6),
                                            child: Icon(Icons.delete_outline,
                                                size: 20,
                                                color: _muted(context)),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _mini(String t, String v, Color c) => AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t, style: TextStyle(fontSize: 12, color: _muted(context))),
            const SizedBox(height: 2),
            FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(v,
                    style: TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800, color: c))),
          ],
        ),
      );
}

// -----------------------------------------------------------------------------
// 4. PARTIES
// -----------------------------------------------------------------------------
Future<void> showPartyForm(BuildContext context,
    [dynamic key, Map<String, dynamic>? party]) {
  final name = TextEditingController(text: '${party?['name'] ?? ''}');
  final phone = TextEditingController(text: '${party?['phone'] ?? ''}');
  final balance = TextEditingController(
      text: party == null ? '' : _numText(_d(party['balance']).abs()));
  String type = '${party?['type'] ?? 'Customer'}';
  bool remindersDisabled = party?['remindersDisabled'] == true;
  String promisedDate = '${party?['promisedDate'] ?? ''}';
  final customInterval = TextEditingController(
      text: party?['customIntervalDays'] != null
          ? '${party!['customIntervalDays']}'
          : '');
  // Customer CRM fields (Phase 5): consent, opt-out, birthday
  var spareVendor = party != null && isSpareVendor(party);
  bool waOptIn = party?['whatsappOptIn'] != false;
  bool doNotMessage = party?['doNotMessage'] == true;
  String birthday = '${party?['birthday'] ?? ''}';
  var photos = jobPhotos({'photos': party?['photos']});
  var creditPhotos = jobPhotos({'photos': party?['creditPhotos']});

  return formDialog(
    context,
    title: party == null ? 'പാർട്ടി ചേർക്കുക' : 'പാർട്ടി മാറ്റുക',
    body: (set) => Column(
      children: [
        DropdownButtonFormField<String>(
          initialValue: type,
          items: const [
            DropdownMenuItem(
                value: 'Customer', child: Text('Customer (കസ്റ്റമർ)')),
            DropdownMenuItem(
                value: 'Supplier', child: Text('Supplier (സപ്ലയർ)')),
          ],
          onChanged: (v) => set(() => type = v!),
          decoration: const InputDecoration(labelText: 'ഇനം'),
        ),
        const SizedBox(height: 10),
        tf(name, 'പേര് / സ്ഥാപനം *'),
        tf(phone, 'ഫോൺ നമ്പർ', phone: true),
        tf(
            balance,
            type == 'Supplier'
                ? 'ഇപ്പോഴത്തെ കൊടുക്കാനുള്ള തുക ₹'
                : 'ഇപ്പോഴത്തെ കിട്ടാനുള്ള തുക ₹',
            number: true),
        if (type == 'Supplier')
          SwitchListTile(
            key: const ValueKey('party-spare-vendor'),
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.build_circle_outlined),
            title: const Text('സ്പെയർ ഷോപ്പ് (Spare parts vendor)'),
            subtitle: const Text('ഇവരിൽ നിന്ന് വാങ്ങുന്ന പുതിയ ഇനങ്ങൾ സ്പെയർ ആകും'),
            value: spareVendor,
            onChanged: (v) => set(() => spareVendor = v),
          ),
        if (type == 'Customer') ...[
          const SizedBox(height: 8),
          JobPhotosField(
            key: const ValueKey('party-photo'),
            photos: photos,
            onChanged: (v) => set(() => photos = v),
            title: 'കസ്റ്റമറുടെ ഫോട്ടോ',
            subtitle: '',
            max: 1,
          ),
          if (creditPhotos.isNotEmpty) ...[
            const SizedBox(height: 8),
            JobPhotosField(
              photos: creditPhotos,
              onChanged: (v) => set(() => creditPhotos = v),
              title: 'കടത്തിന്റെ ഫോട്ടോകൾ (Credit photos)',
              subtitle: '',
              max: 0,
            ),
          ],
          const Divider(),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto Reminders വേണ്ട (Disable)'),
            value: remindersDisabled,
            onChanged: (v) => set(() => remindersDisabled = v),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('തുക തരാമെന്ന് പറഞ്ഞ തീയതി (Promised Date)'),
            subtitle: Text(promisedDate.isNotEmpty
                ? promisedDate
                : 'തിരഞ്ഞെടുത്തിട്ടില്ല'),
            trailing: const Icon(Icons.event),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: promisedDate.isNotEmpty
                    ? (DateTime.tryParse(promisedDate) ?? DateTime.now())
                    : DateTime.now().add(const Duration(days: 7)),
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (d != null) {
                set(() => promisedDate = DateFormat('yyyy-MM-dd').format(d));
              }
            },
          ),
          tf(customInterval, 'Custom Interval (ദിവസങ്ങൾ - optional)',
              number: true),
          const Divider(),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('WhatsApp ഓഫറുകൾ അയക്കാം (WhatsApp opt-in)'),
            value: waOptIn && !doNotMessage,
            onChanged: doNotMessage ? null : (v) => set(() => waOptIn = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('മെസ്സേജ് അയക്കരുത് (Do not message / STOP)'),
            value: doNotMessage,
            onChanged: (v) => set(() => doNotMessage = v),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('ജന്മദിനം (Birthday — optional)'),
            subtitle: Text(birthday.isEmpty ? 'തിരഞ്ഞെടുത്തിട്ടില്ല' : birthday),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (birthday.isNotEmpty)
                IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () => set(() => birthday = '')),
              const Icon(Icons.cake_outlined),
            ]),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: DateTime.tryParse(birthday) ?? DateTime(1995),
                firstDate: DateTime(1920),
                lastDate: DateTime.now(),
              );
              if (d != null) {
                set(() => birthday = DateFormat('yyyy-MM-dd').format(d));
              }
            },
          ),
        ],
      ],
    ),
    onSave: () async {
      if (name.text.trim().isEmpty) return 'പേര് നൽകുക';
      final amt = double.tryParse(balance.text.trim()) ?? 0.0;
      // The form shows the balance without its sign: an unchanged amount
      // keeps the saved balance (an advance stays an advance).
      final oldBal = _d(party?['balance']);
      final unchanged = party != null &&
          '${party['type']}' == type &&
          _r2(amt.abs()) == _r2(oldBal.abs());
      final payload = {
        // Keep fields this form does not show (sync id, GST, address...).
        ...?party,
        'name': name.text.trim(),
        'phone': phone.text.trim(),
        'type': type,
        'balance': unchanged
            ? oldBal
            : (type == 'Supplier' ? -amt.abs() : amt),
        'vendorGroup': type == 'Supplier' && spareVendor ? kItemGroupSpare : null,
        'remindersDisabled': remindersDisabled,
        'promisedDate': promisedDate,
        'customIntervalDays': int.tryParse(customInterval.text.trim()),
        'reminderCount': party?['reminderCount'] ?? 0,
        'lastReminderAt': party?['lastReminderAt'],
        if (type == 'Customer') ...{
          'photos': photos,
          'creditPhotos': creditPhotos,
          'whatsappOptIn': waOptIn && !doNotMessage,
          'doNotMessage': doNotMessage,
          'birthday': birthday.isEmpty ? null : birthday,
        },
      };
      // Customer CRM: normalised unique phone, uuid, CRM fields kept on edit.
      final crm = CustomerCrm.maybeInstance;
      if (crm != null) {
        try {
          payload.addAll(crm.prepareCustomerParty(payload, existing: party));
        } on FormatException catch (e) {
          return e.message;
        } on DuplicatePhoneException catch (e) {
          if (context.mounted &&
              await confirm(context,
                  '${e.message}\n\nനിലവിലുള്ള കസ്റ്റമറെ തുറക്കണോ? (Open the existing customer?)',
                  yes: 'തുറക്കുക (Open)') &&
              context.mounted) {
            final ex = Db.parties.get(e.existing.key);
            showPartyForm(context, e.existing.key,
                ex == null ? null : Map<String, dynamic>.from(ex as Map));
          }
          return e.message;
        }
      }
      if (party == null) {
        final k = await Db.parties.add(payload);
        await Db.logAction(
            action: 'Party Added',
            entity: 'Party',
            entityId: '$k',
            newValue: payload);
      } else {
        await Db.parties.put(key, payload);
        await Db.logAction(
            action: 'Party Updated',
            entity: 'Party',
            entityId: '$key',
            oldValue: party,
            newValue: payload);
      }
      return null;
    },
  );
}

void showPartyPayment(
    BuildContext context, dynamic key, Map<String, dynamic> party) {
  final isSupplier = party['type'] == 'Supplier';
  final bal = _d(party['balance']);
  // Supplier balance is negative when we owe; a positive supplier balance is
  // our advance with them, not something to pay.
  final outstanding = isSupplier ? (bal < 0 ? -bal : 0.0) : bal.abs();
  final amt = TextEditingController(text: _numText(outstanding));
  String mode = 'Cash';

  formDialog(
    context,
    title:
        isSupplier ? 'സപ്ലയർക്ക് പണം നൽകുക' : 'കസ്റ്റമറിൽ നിന്ന് പണം വാങ്ങുക',
    body: (set) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${party['name']} — ബാക്കി: ${rs(outstanding)}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        tf(amt, 'തുക ₹', number: true),
        ModeSelector(value: mode, onChanged: (v) => set(() => mode = v)),
      ],
    ),
    onSave: () async {
      final a = _r2(double.tryParse(amt.text.trim()) ?? 0);
      if (a <= 0) return 'ശരിയായ തുക നൽകുക';
      if (a > outstanding + 0.009) {
        return 'ബാക്കി തുകയേക്കാൾ കൂടുതൽ നൽകാൻ പറ്റില്ല';
      }
      if (isSupplier) {
        // On-account supplier payment: recorded as a vendor payment so it
        // shows in the vendor ledger (it adjusts the party balance and moves
        // the money exactly once).
        await PurchaseBillService.instance.recordAdvancePayment(
          vendorKey: key,
          vendorName: '${party['name']}',
          amount: a,
          paymentMethod: mode,
          transactionReference: 'Paid to ${party['name']}',
          notes: 'On-account payment (Parties)',
          staffId: AuthController.instance.uid,
          staffName: AuthController.instance.name.isNotEmpty
              ? AuthController.instance.name
              : 'Owner',
        );
      } else {
        await Db.adjustParty(key, -a);
        await Db.moveMoney(mode, a, 'Received from ${party['name']}',
            category: 'customer_due');
      }
      await Db.logAction(
          action: isSupplier ? 'Supplier Payment' : 'Customer Payment',
          entity: 'Party',
          entityId: '$key',
          newValue: {'amount': a, 'mode': mode});
      return null;
    },
  );
}

/// Parties list order: biggest amount first (customer due, or what we owe a
/// supplier), advances last; equal amounts A to Z.
int partyDueOrder(Map a, Map b) {
  double owed(Map p) =>
      p['type'] == 'Supplier' ? -_d(p['balance']) : _d(p['balance']);
  final c = owed(b).compareTo(owed(a));
  return c != 0
      ? c
      : '${a['name'] ?? ''}'.toUpperCase().compareTo('${b['name'] ?? ''}'.toUpperCase());
}

class PartiesView extends StatefulWidget {
  final String? initialType;
  final bool filterDueOnly;

  const PartiesView({
    super.key,
    this.initialType,
    this.filterDueOnly = false,
  });

  @override
  State<PartiesView> createState() => _PartiesViewState();
}

class _PartiesViewState extends State<PartiesView>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late bool _filterDueOnly;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _filterDueOnly = widget.filterDueOnly;
    int initialIdx = 0;
    if (widget.initialType?.toLowerCase() == 'supplier') {
      initialIdx = 1;
    } else if (widget.initialType?.toLowerCase() == 'all') {
      initialIdx = 2;
    } else {
      initialIdx = 0; // Customers first
    }
    _tabController =
        TabController(length: 3, vsync: this, initialIndex: initialIdx);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TekAppBar(
        title: const Text('പാർട്ടികൾ (Parties Ledger)'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Customers (കിട്ടാനുള്ളവ)'),
            Tab(text: 'Suppliers (കൊടുക്കാനുള്ളവ)'),
            Tab(text: 'All (എല്ലാം)'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showPartyForm(context),
        icon: const Icon(Icons.person_add),
        label: const Text('പാർട്ടി ചേർക്കുക'),
      ),
      body: ValueListenableBuilder(
        valueListenable: Db.parties.listenable(),
        builder: (ctx, box, _) {
          double totalReceivable = 0;
          double totalPayable = 0;
          for (final e in entriesOf(Db.parties)) {
            final p = e.value;
            final isSupplier = p['type'] == 'Supplier';
            final bal = _d(p['balance']);
            if (!isSupplier) {
              if (bal > 0.005) totalReceivable += bal;
            } else {
              if (bal < -0.005) {
                totalPayable += (-bal);
              } else if (bal > 0.005) {
                totalPayable += bal;
              }
            }
          }

          // CRM search: name, full phone or last digits; Malayalam-safe
          final all = entriesOf(Db.parties)
              .where((e) => _q.isEmpty || partyMatchScore(e.value, _q) > 0)
              .toList();
          if (_q.isNotEmpty) {
            all.sort((a, b) => partyMatchScore(b.value, _q)
                .compareTo(partyMatchScore(a.value, _q)));
          } else {
            all.sort((a, b) => partyDueOrder(a.value, b.value));
          }

          final customers = all.where((e) {
            final isCust = e.value['type'] != 'Supplier';
            if (!isCust) return false;
            if (_filterDueOnly) {
              return _d(e.value['balance']) > 0.005;
            }
            return true;
          }).toList();

          final suppliers = all.where((e) {
            final isSupp = e.value['type'] == 'Supplier';
            if (!isSupp) return false;
            if (_filterDueOnly) {
              return _d(e.value['balance']).abs() > 0.005;
            }
            return true;
          }).toList();

          final allFiltered = all.where((e) {
            if (_filterDueOnly) {
              return _d(e.value['balance']).abs() > 0.005;
            }
            return true;
          }).toList();

          return Column(
            children: [
              // KPI Financial Summary Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: const Color(0xFF10B981)
                                  .withValues(alpha: 0.35)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Receivable (കിട്ടാനുള്ളത്)',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF10B981),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              rs(totalReceivable),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF43F5E).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: const Color(0xFFF43F5E)
                                  .withValues(alpha: 0.35)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Payable (കൊടുക്കാനുള്ളത്)',
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFFF43F5E),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              rs(totalPayable),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Search & Due Filter Row
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        onChanged: (v) =>
                            setState(() => _q = v.trim().toLowerCase()),
                        decoration: const InputDecoration(
                          hintText:
                              'പേര് / ഫോൺ / അവസാന 4 അക്കം (Name / phone / last 4 digits)',
                          prefixIcon: Icon(Icons.search, size: 20),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilterChip(
                      label: Text(
                        _filterDueOnly
                            ? 'കുടിശ്ശിക മാത്രം (Due Only)'
                            : 'All Balances',
                        style: TextStyle(
                          fontSize: 12,
                          color: _filterDueOnly
                              ? const Color(0xFF6366F1)
                              : Colors.white70,
                          fontWeight: _filterDueOnly
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                      selected: _filterDueOnly,
                      onSelected: (val) =>
                          setState(() => _filterDueOnly = val),
                      selectedColor:
                          const Color(0xFF6366F1).withValues(alpha: 0.25),
                      checkmarkColor: const Color(0xFF6366F1),
                      side: BorderSide(
                        color: _filterDueOnly
                            ? const Color(0xFF6366F1)
                            : Colors.white24,
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _list(customers),
                    _list(suppliers),
                    _list(allFiltered),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _list(List<MapEntry<dynamic, Map<String, dynamic>>> list) {
    if (list.isEmpty) {
      return const EmptyState(
          Icons.groups_outlined, 'പാർട്ടികൾ ചേർത്തിട്ടില്ല.');
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      itemCount: list.length,
      itemBuilder: (ctx, i) {
        final e = list[i];
        final p = e.value;
        final isSupplier = p['type'] == 'Supplier';
        final bal = _d(p['balance']);
        return AppCard(
          margin: const EdgeInsets.only(bottom: 8),
          onTap: () => isSupplier || !openCustomerHistoryForParty(context, p)
              ? showPartyForm(context, e.key, p)
              : null,
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor:
                    (isSupplier ? Colors.orange : Colors.blue).withAlpha(40),
                child: Icon(isSupplier ? Icons.local_shipping : Icons.person,
                    color: isSupplier
                        ? Colors.orange.shade600
                        : Colors.blue.shade400),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${p['name']}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                        '${isSupplier ? 'Supplier' : 'Customer'} • ${p['phone'] ?? ''}',
                        style: TextStyle(fontSize: 12, color: _muted(context))),
                    if (!isSupplier && lastPurchaseLabelForParty(p) != null)
                      Text(lastPurchaseLabelForParty(p)!,
                          style:
                              TextStyle(fontSize: 11, color: _muted(context))),
                  ],
                ),
              ),
              if (bal.abs() < 0.005)
                const Pill('Settled', Colors.grey)
              else
                Pill(bal > 0 ? 'To receive ${rs(bal)}' : 'To pay ${rs(-bal)}',
                    bal > 0 ? Colors.green : Colors.red),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'pay') {
                    showPartyPayment(context, e.key, p);
                  } else if (v == 'history') {
                    if (!openCustomerHistoryForParty(context, p)) {
                      toast(context,
                          'ഹിസ്റ്ററി ലഭ്യമല്ല — CRM Tools-ൽ migration നടത്തുക (History not available yet)',
                          error: true);
                    }
                  } else if (v == 'edit') {
                    showPartyForm(context, e.key, p);
                  } else if (v == 'remind') {
                    sendDueReminder(context, p);
                  } else if (v == 'delete') {
                    final warn = bal.abs() > 0.005
                        ? '\n(ബാക്കി തുക ${rs(bal.abs())} ഉണ്ട്!)'
                        : '';
                    if (await guardedDelete(
                        context, '"${p['name']}" ഡിലീറ്റ് ചെയ്യണോ?$warn')) {
                      await Db.logAction(
                          action: 'Party Deleted',
                          entity: 'Party',
                          entityId: '${e.key}',
                          oldValue: p);
                      await Db.parties.delete(e.key);
                    }
                  }
                },
                itemBuilder: (_) => [
                  if (bal.abs() > 0.005)
                    PopupMenuItem(
                        value: 'pay',
                        child: Text(isSupplier
                            ? 'പണം നൽകുക (Pay)'
                            : 'പണം വാങ്ങുക (Receive)')),
                  if (!isSupplier && bal > 0.005)
                    const PopupMenuItem(
                        value: 'remind', child: Text('WhatsApp reminder')),
                  if (!isSupplier)
                    const PopupMenuItem(
                        value: 'history',
                        child: Text('ഹിസ്റ്ററി (Purchase history)')),
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

// -----------------------------------------------------------------------------
// 5. PURCHASE & EXPENSES
// -----------------------------------------------------------------------------
const List<String> expenseCategories = [
  'Shop Owner Salary',
  'Shop Rent',
  'Staff Salary',
  'Electricity',
  'Other',
];

class PurchaseExpenseView extends StatelessWidget {
  const PurchaseExpenseView({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: TekAppBar(
          title: Text('പർച്ചേസ് & ചെലവുകൾ'),
          bottom: TabBar(tabs: [
            Tab(text: 'Purchases (വാങ്ങൽ)'),
            Tab(text: 'Expenses (ചെലവ്)')
          ]),
        ),
        body: TabBarView(children: [_PurchaseTab(), _ExpenseTab()]),
      ),
    );
  }
}

class _PurchaseTab extends StatelessWidget {
  const _PurchaseTab();

  void _addPurchase(BuildContext context) {
    final items = entriesOf(Db.items);
    final suppliers = entriesOf(Db.parties)
        .where((e) => e.value['type'] == 'Supplier')
        .toList();
    if (items.isEmpty) {
      toast(context, 'ആദ്യം Items ടാബിൽ ഇനം ചേർക്കുക', error: true);
      return;
    }
    dynamic itemKey = items.first.key;
    dynamic supplierKey;
    final qty = TextEditingController(text: '1');
    final cost =
        TextEditingController(text: _numText(items.first.value['costPrice']));
    final sell = TextEditingController();
    String mode = 'Cash';

    formDialog(
      context,
      title: 'സ്റ്റോക്ക് വാങ്ങൽ (Purchase)',
      body: (set) => Column(
        children: [
          DropdownButtonFormField<dynamic>(
            initialValue: supplierKey,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'സപ്ലയർ (optional)'),
            items: [
              const DropdownMenuItem<dynamic>(
                  value: null, child: Text('— None —')),
              for (final s in suppliers)
                DropdownMenuItem<dynamic>(
                    value: s.key, child: Text('${s.value['name']}')),
            ],
            onChanged: (v) => set(() => supplierKey = v),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<dynamic>(
            initialValue: itemKey,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'ഇനം'),
            items: [
              for (final it in items)
                DropdownMenuItem<dynamic>(
                    value: it.key,
                    child: Text('${it.value['name']}',
                        overflow: TextOverflow.ellipsis))
            ],
            onChanged: (v) => set(() {
              itemKey = v;
              cost.text = _numText(Db.items.get(v) == null
                  ? 0
                  : _m(Db.items.get(v))['costPrice']);
            }),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: tf(qty, 'എണ്ണം', number: true)),
            const SizedBox(width: 10),
            Expanded(child: tf(cost, 'യൂണിറ്റ് വില ₹', number: true)),
          ]),
          tf(sell, 'പുതിയ വിൽപന വില (optional)', number: true),
          Align(
            alignment: Alignment.centerLeft,
            child: ModeSelector(
                value: mode,
                options: const ['Cash', 'UPI', 'Credit'],
                onChanged: (v) => set(() => mode = v)),
          ),
        ],
      ),
      onSave: () async {
        final q = int.tryParse(qty.text.trim()) ?? 0;
        final c = double.tryParse(cost.text.trim()) ?? 0;
        if (q <= 0) return 'എണ്ണം നൽകുക';
        if (c <= 0) return 'യൂണിറ്റ് വില നൽകുക';
        if (mode == 'Credit' && supplierKey == null) {
          return 'Credit-ന് സപ്ലയറെ തിരഞ്ഞെടുക്കുക';
        }
        final raw = Db.items.get(itemKey);
        if (raw == null) return 'ഇനം കണ്ടെത്തിയില്ല';
        final it = _m(raw);
        final oldStock = _i(it['stock']);
        final total = _r2(q * c);
        it['stock'] = oldStock + q;
        it['costPrice'] = c;
        final ns = double.tryParse(sell.text.trim());
        if (ns != null && ns > 0) it['sellingPrice'] = ns;
        await Db.items.put(itemKey, it);
        await Db.stockMove(itemKey, '${it['name']}', q, 'Purchase');
        await Db.logAction(
            action: 'Stock Increased',
            entity: 'Stock',
            entityId: '$itemKey',
            oldValue: oldStock,
            newValue: it['stock'],
            reason: 'Purchase $q units');

        final sup = supplierKey == null ? null : Db.parties.get(supplierKey);
        final purchaseKey = await Db.purchases.add({
          'createdAt': DateTime.now().toIso8601String(),
          'supplierKey': supplierKey,
          'supplierName': sup == null ? '-' : _m(sup)['name'],
          'itemKey': itemKey,
          'itemName': it['name'],
          'qty': q,
          'unitCost': c,
          'total': total,
          'mode': mode,
        });
        await Db.logAction(
            action: 'Purchase Created',
            entity: 'Purchase',
            entityId: '$purchaseKey',
            newValue: {
              'item': it['name'],
              'qty': q,
              'total': total,
              'mode': mode
            });
        if (mode == 'Credit') {
          await Db.adjustParty(supplierKey, -total);
        } else {
          await Db.moveMoney(mode, -total, 'Purchase ${it['name']}',
              category: 'vendor');
        }
        return null;
      },
    );
  }

  Future<void> _delete(
      BuildContext context, dynamic key, Map<String, dynamic> p) async {
    // A line of a purchase bill: deleting it here undid money and stock for
    // a bill that still exists. Delete the whole bill in Purchase Bills.
    if ('${p['purchaseBillNumber'] ?? ''}'.isNotEmpty) {
      toast(
          context,
          'ഇത് പർച്ചേസ് ബിൽ ${p['purchaseBillNumber']} ന്റെ ഭാഗമാണ്. '
          'Purchase Bills-ൽ നിന്ന് ആ ബിൽ ഡിലീറ്റ് ചെയ്യുക.',
          error: true);
      return;
    }
    if (!await guardedDelete(context,
        'ഈ പർച്ചേസ് ഡിലീറ്റ് ചെയ്താൽ സ്റ്റോക്കും പണവും തിരിച്ചാക്കും.')) {
      return;
    }
    final raw = Db.items.get(p['itemKey']);
    if (raw != null) {
      final it = _m(raw);
      if (_i(it['stock']) < _i(p['qty'])) {
        if (context.mounted) {
          toast(context, 'സ്റ്റോക്ക് മതിയാവില്ല — ഇതിനകം വിറ്റിട്ടുണ്ട്',
              error: true);
        }
        return;
      }
      it['stock'] = _i(it['stock']) - _i(p['qty']);
      await Db.items.put(p['itemKey'], it);
      await Db.stockMove(
          p['itemKey'], '${it['name']}', -_i(p['qty']), 'Purchase removed');
    }
    if (p['mode'] == 'Credit') {
      await Db.adjustParty(p['supplierKey'], _d(p['total']));
    } else {
      await Db.moveMoney('${p['mode']}', _d(p['total']), 'Purchase removed',
          category: 'vendor');
    }
    await Db.logAction(
        action: 'Purchase Deleted',
        entity: 'Purchase',
        entityId: '$key',
        oldValue: p);
    await Db.purchases.delete(key);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addPurchase(context),
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('പർച്ചേസ് ചേർക്കുക'),
      ),
      body: ValueListenableBuilder(
        valueListenable: Db.purchases.listenable(),
        builder: (ctx, box, _) {
          final list = entriesOf(Db.purchases).reversed.toList();
          if (list.isEmpty) {
            return const EmptyState(
                Icons.shopping_bag_outlined, 'പർച്ചേസുകൾ ഇല്ല.');
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 90),
            itemCount: list.length,
            itemBuilder: (ctx, i) {
              final p = list[i].value;
              return AppCard(
                margin: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    CircleAvatar(
                        backgroundColor: Colors.indigo.withAlpha(40),
                        child: Icon(Icons.local_shipping,
                            color: Colors.indigo.shade300)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${p['itemName']} × ${p['qty']}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          Text(
                              '${p['supplierName']} • ${dtFormat.format(_dt(p['createdAt']))}',
                              style: TextStyle(
                                  fontSize: 12, color: _muted(context))),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(rs(_d(p['total'])),
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                        Pill('${p['mode']}',
                            p['mode'] == 'Credit' ? Colors.red : Colors.green),
                      ],
                    ),
                    IconButton(
                        icon:
                            Icon(Icons.delete_outline, color: _muted(context)),
                        onPressed: () => _delete(context, list[i].key, p)),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ExpenseTab extends StatefulWidget {
  const _ExpenseTab();

  @override
  State<_ExpenseTab> createState() => _ExpenseTabState();
}

class _ExpenseTabState extends State<_ExpenseTab> {
  String _catFilter = 'All';
  String _dateFilter = 'All'; // 'All', 'Today', 'This Week', 'This Month'

  void _addExpense(BuildContext context) {
    final title = TextEditingController();
    final amt = TextEditingController();
    String category = expenseCategories.first;
    String mode = 'Cash';
    DateTime selectedDate = DateTime.now();

    formDialog(
      context,
      title: 'ചെലവ് രേഖപ്പെടുത്തുക (Add Expense)',
      body: (set) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'വിഭാഗം (Category) *'),
            items: [
              for (final c in expenseCategories)
                DropdownMenuItem(value: c, child: Text(c))
            ],
            onChanged: (v) => set(() => category = v!),
          ),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('തീയതി (Date)'),
            subtitle: Text(dayFormat.format(selectedDate)),
            trailing: const Icon(Icons.calendar_today_rounded),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: selectedDate,
                firstDate: DateTime(2020),
                lastDate: DateTime.now(),
              );
              if (d != null) set(() => selectedDate = d);
            },
          ),
          const SizedBox(height: 6),
          tf(title, 'കുറിപ്പ് / വിവരണം (Note)'),
          tf(amt, 'തുക ₹ (Amount) *', number: true),
          const SizedBox(height: 6),
          const Text('പേയ്മെന്റ് രീതി (Payment Mode):',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          ModeSelector(
            value: mode,
            options: const ['Cash', 'Bank', 'UPI'],
            onChanged: (v) => set(() => mode = v),
          ),
        ],
      ),
      onSave: () async {
        final a = _r2(double.tryParse(amt.text.trim()) ?? 0);
        if (a <= 0) return 'ശരിയായ തുക നൽകുക';
        final t = title.text.trim().isEmpty ? category : title.text.trim();
        final auth = context.read<AuthController>();
        final sId = auth.shopId.isNotEmpty
            ? auth.shopId
            : Db.setting('shop_id', 'tekfix');
        final String pMode;
        if (mode.toUpperCase() == 'BANK') {
          pMode = ExpensePaymentMode.bank;
        } else if (mode.toUpperCase() == 'UPI') {
          pMode = ExpensePaymentMode.upi;
        } else if (mode.toUpperCase() == 'CARD') {
          pMode = ExpensePaymentMode.card;
        } else {
          pMode = ExpensePaymentMode.cash;
        }

        await ExpenseService.instance.createExpense(
          shopId: sId,
          title: t,
          category: category,
          amount: a,
          paymentMode: pMode,
          expenseDate: selectedDate,
          recordedByUid: auth.uid,
          recordedByName: auth.name.isNotEmpty ? auth.name : 'Staff',
        );
        return null;
      },
    );
  }

  bool _matchesDateFilter(DateTime dt) {
    final now = DateTime.now();
    if (_dateFilter == 'Today') {
      return dt.year == now.year && dt.month == now.month && dt.day == now.day;
    } else if (_dateFilter == 'This Week') {
      final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
      return dt.isAfter(startOfWeek.subtract(const Duration(days: 1)));
    } else if (_dateFilter == 'This Month') {
      return dt.year == now.year && dt.month == now.month;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addExpense(context),
        icon: const Icon(Icons.add),
        label: const Text('ചെലവ് ചേർക്കുക'),
      ),
      body: ValueListenableBuilder(
        valueListenable: Db.expenses.listenable(),
        builder: (ctx, box, _) {
          final all = entriesOf(Db.expenses).reversed.toList();
          // Deduplicate items strictly by canonical document ID
          final Map<String, bool> seenIds = {};
          final dedupedEntries = <dynamic>[];
          for (final entry in all) {
            final val = tekM(entry.value);
            final canonicalId = (val['id']?.toString().isNotEmpty == true)
                ? val['id'].toString()
                : ((val['_id']?.toString().isNotEmpty == true)
                    ? val['_id'].toString()
                    : '${entry.key}');
            if (!seenIds.containsKey(canonicalId)) {
              seenIds[canonicalId] = true;
              dedupedEntries.add(entry);
            }
          }

          final filtered = dedupedEntries.where((entry) {
            final val = tekM(entry.value);
            final isVoided =
                val['isVoided'] == true || val['status'] == 'VOIDED';
            if (isVoided) return false;
            final cat = '${val['category'] ?? 'Other'}';
            if (_catFilter != 'All' && cat != _catFilter) return false;
            final dt = _dt(val['expenseDate'] ?? val['createdAt']);
            return _matchesDateFilter(dt);
          }).toList();

          double totalFiltered =
              filtered.fold(0.0, (a, b) => a + _d(b.value['amount']));

          return Column(
            children: [
              // Filters Bar
              Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Text('Date: ',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12)),
                        DropdownButton<String>(
                          value: _dateFilter,
                          isDense: true,
                          items: const [
                            DropdownMenuItem(
                                value: 'All', child: Text('All Time')),
                            DropdownMenuItem(
                                value: 'Today', child: Text('Today')),
                            DropdownMenuItem(
                                value: 'This Week', child: Text('This Week')),
                            DropdownMenuItem(
                                value: 'This Month', child: Text('This Month')),
                          ],
                          onChanged: (v) => setState(() => _dateFilter = v!),
                        ),
                        const Spacer(),
                        Text('ആകെ: ${rs(totalFiltered)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.redAccent)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: const Text('All Categories'),
                            selected: _catFilter == 'All',
                            onSelected: (_) =>
                                setState(() => _catFilter = 'All'),
                          ),
                          for (final c in expenseCategories) ...[
                            const SizedBox(width: 6),
                            ChoiceChip(
                              label: Text(c),
                              selected: _catFilter == c,
                              onSelected: (_) => setState(() => _catFilter = c),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 12),
              Expanded(
                child: filtered.isEmpty
                    ? const EmptyState(
                        Icons.money_off_outlined, 'ചെലവുകൾ കണ്ടെത്തിയില്ല.')
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                        itemCount: filtered.length,
                        itemBuilder: (ctx, i) {
                          final e = filtered[i].value;
                          final cat = '${e['category'] ?? 'Other'}';
                          final mode = '${e['mode'] ?? 'Cash'}';

                          Color catColor = Colors.blueGrey;
                          if (cat == 'Shop Owner Salary')
                            catColor = Colors.purple;
                          if (cat == 'Shop Rent') catColor = Colors.deepOrange;
                          if (cat == 'Staff Salary') catColor = Colors.teal;
                          if (cat == 'Electricity')
                            catColor = Colors.amber.shade800;

                          return AppCard(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: Colors.red.withAlpha(35),
                                  child: Icon(Icons.money_off_rounded,
                                      color: Colors.red.shade400),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('${e['title']}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700)),
                                      const SizedBox(height: 3),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 2,
                                        children: [
                                          Chip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            label: Text(cat,
                                                style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.bold,
                                                    color: catColor)),
                                            backgroundColor:
                                                catColor.withAlpha(25),
                                            padding: EdgeInsets.zero,
                                          ),
                                          Chip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            label: Text(mode,
                                                style: const TextStyle(
                                                    fontSize: 10,
                                                    fontWeight:
                                                        FontWeight.w600)),
                                            padding: EdgeInsets.zero,
                                          ),
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(top: 4),
                                            child: Text(
                                              dayFormat
                                                  .format(_dt(e['createdAt'])),
                                              style: TextStyle(
                                                  fontSize: 11,
                                                  color: _muted(context)),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Text(rs(_d(e['amount'])),
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: Colors.red.shade400,
                                        fontSize: 15)),
                                IconButton(
                                  icon: Icon(Icons.delete_outline,
                                      color: _muted(context)),
                                  onPressed: () async {
                                    if (!await guardedDelete(context,
                                        'ചെലവ് ഡിലീറ്റ് ചെയ്യണോ? (തുക തിരികെ ചേർക്കും)')) {
                                      return;
                                    }
                                    final itemKey = filtered[i].key;
                                    final expId =
                                        (e['id']?.toString().isNotEmpty == true)
                                            ? e['id'].toString()
                                            : ((e['_id']?.toString().isNotEmpty ==
                                                    true)
                                                ? e['_id'].toString()
                                                : '$itemKey');
                                    final auth =
                                        context.read<AuthController>();
                                    final sId = auth.shopId.isNotEmpty
                                        ? auth.shopId
                                        : Db.setting('shop_id', 'tekfix');

                                    try {
                                      await ExpenseService.instance.voidExpense(
                                        shopId: sId,
                                        expenseId: expId,
                                        voidedByUid: auth.uid,
                                        voidedByName: auth.name.isNotEmpty
                                            ? auth.name
                                            : 'Staff',
                                        reason: 'Voided from Expense tab',
                                      );
                                    } on ExpenseAlreadyVoidedException {
                                      if (context.mounted) {
                                        toast(context,
                                            'ഈ ചെലവ് നേരത്തേ റദ്ദാക്കിയതാണ് (Already voided)',
                                            error: true);
                                      }
                                    } catch (err) {
                                      debugPrint(
                                          '[ExpenseTab] Void error fallback: $err');
                                      if (e['mode'] != null) {
                                        await Db.moveMoney(
                                            '${e['mode']}',
                                            _d(e['amount']),
                                            'Expense refunded: ${e['title']}');
                                      }
                                      await Db.logAction(
                                          action: 'Expense Deleted',
                                          entity: 'Expense',
                                          entityId: '$itemKey',
                                          oldValue: e);
                                      await Db.expenses.delete(itemKey);
                                    }
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 6. STAFF, ATTENDANCE & SALARY
// -----------------------------------------------------------------------------
class StaffView extends StatelessWidget {
  const StaffView({super.key});

  void _staffForm(BuildContext context,
      [dynamic key, Map<String, dynamic>? staff]) {
    final now = DateTime.now();
    final currentMonthDays = SalaryCalculator.getDaysInMonth(now);
    final initialDailyRate =
        staff != null ? SalaryCalculator.getDailyRate(staff, now) : 350.0;
    final initialMonthly = staff != null
        ? ((staff['monthlySalary'] as num?)?.toDouble() ??
            (initialDailyRate * currentMonthDays))
        : (initialDailyRate * currentMonthDays);

    final name = TextEditingController(text: '${staff?['name'] ?? ''}');
    final role = TextEditingController(text: '${staff?['role'] ?? ''}');
    final phone = TextEditingController(text: '${staff?['phone'] ?? ''}');
    final dailyRateCtrl =
        TextEditingController(text: _numText(initialDailyRate));
    final salary = TextEditingController(text: _numText(initialMonthly));
    final loc = TextEditingController(
        text: '${staff?['lastLocation'] ?? 'Store Desk'}');
    final pin = TextEditingController(text: '${staff?['pin'] ?? ''}');
    final shiftHrs = TextEditingController(
        text: _numText(staff == null ? kDefaultShiftHours : shiftHoursOf(staff)));
    final hourlyCtrl = TextEditingController(
        text: (staff?['hourlyRate'] as num?) != null && (staff!['hourlyRate'] as num) > 0
            ? _numText(staff['hourlyRate'] as num)
            : '');
    String hourlyHint() {
      final dr = double.tryParse(dailyRateCtrl.text.trim()) ?? 0;
      final sh = double.tryParse(shiftHrs.text.trim()) ?? kDefaultShiftHours;
      return sh > 0 && dr > 0 ? ' (ഒഴിച്ചിട്ടാൽ ${rs(dr / sh)})' : '';
    }

    formDialog(
      context,
      title: staff == null ? 'പുതിയ ജീവനക്കാരനെ ചേർക്കുക' : 'വിവരങ്ങൾ മാറ്റുക',
      body: (set) => Column(
        children: [
          tf(name, 'ജീവനക്കാരന്റെ പേര് *'),
          tf(role, 'തസ്തിക (Designation)'),
          tf(phone, 'ഫോൺ നമ്പർ *', phone: true),
          tf(dailyRateCtrl, 'പ്രതിദിന വേതനം (Daily Rate ₹) *', number: true,
              onChanged: (v) {
            final dr = double.tryParse(v.trim()) ?? 0.0;
            if (dr > 0) {
              set(() {
                salary.text = _numText((dr * currentMonthDays).round());
              });
            }
          }),
          tf(salary,
              'കണക്കാക്കിയ മാസ ശമ്പളം ($currentMonthDays Days × Daily Rate) ₹',
              number: true, onChanged: (v) {
            final salVal = double.tryParse(v.trim()) ?? 0.0;
            if (salVal > 0) {
              set(() {
                dailyRateCtrl.text =
                    _numText((salVal / currentMonthDays).round());
              });
            }
          }),
          tf(shiftHrs, 'ഒരു ദിവസം ജോലി സമയം (മണിക്കൂർ)', number: true,
              onChanged: (_) => set(() {})),
          tf(hourlyCtrl, 'മണിക്കൂർ കൂലി ₹${hourlyHint()}', number: true),
          tf(pin, '4-Digit Login PIN *', number: true),
          tf(loc, 'ഡ്യൂട്ടി ലൊക്കേഷൻ / റൂട്ട്'),
        ],
      ),
      onSave: () async {
        final pText = pin.text.trim();
        final sal = double.tryParse(salary.text.trim());
        if (sal == null || sal < 0) return 'ശരിയായ ശമ്പളം നൽകുക';
        final dRate = double.tryParse(dailyRateCtrl.text.trim()) ??
            (sal / currentMonthDays);
        final err = validateStaffForm(
          name: name.text,
          phone: phone.text,
          pin: pText,
          dailyRate: dRate,
          otherStaff: [
            for (final e in entriesOf(Db.staff))
              if (e.key != key) e.value
          ],
        );
        if (err != null) return err;
        final sh = double.tryParse(shiftHrs.text.trim());
        if (sh == null || sh <= 0 || sh > 24) {
          return 'ജോലി സമയം 1 മുതൽ 24 മണിക്കൂർ വരെ നൽകുക';
        }
        final hrRate = hourlyCtrl.text.trim().isEmpty
            ? 0.0
            : double.tryParse(hourlyCtrl.text.trim());
        if (hrRate == null || hrRate < 0) return 'ശരിയായ മണിക്കൂർ കൂലി നൽകുക';
        // Keeps attendance, payments, bonus / deductions and any other saved
        // field; a new daily rate applies from this month only.
        final payload = applyStaffEdit(
          staff == null ? null : Map<String, dynamic>.from(Db.staff.get(key) as Map? ?? staff),
          name: name.text.trim(),
          role: role.text.trim(),
          phone: phone.text.trim(),
          dailyRate: dRate,
          monthlySalary: sal,
          pin: pText,
          location: loc.text.trim(),
          shiftHours: sh,
          hourlyRate: hrRate,
        );
        dynamic staffKey = key;
        if (staff == null) {
          final k = await Db.staff.add(payload);
          staffKey = k;
          await Db.logAction(
              action: 'Staff Added',
              entity: 'Staff',
              entityId: '$k',
              newValue: {'name': payload['name']});
        } else {
          await Db.staff.put(key, payload);
          await Db.logAction(
              action: 'Staff Updated',
              entity: 'Staff',
              entityId: '$key',
              newValue: {
                'name': payload['name'],
                'salary': sal,
                'dailyRate': dRate
              });
        }

        // Sync to Firestore under shops/{shopId}/staff/{id} so staff can log in using PIN
        final shopId = Db.setting('shop_id');
        if (shopId.isNotEmpty) {
          try {
            final staffDocId =
                phone.text.trim().isNotEmpty ? phone.text.trim() : '$staffKey';
            await cloudWrite(FirebaseFirestore.instance
                .collection('shops')
                .doc(shopId)
                .collection('staff')
                .doc(staffDocId)
                .set({
              'name': payload['name'],
              'role': payload['role'],
              'phone': payload['phone'],
              'pin': pText,
              'dailyRate': dRate,
              'daily_rate': dRate,
              'monthlySalary': sal,
              'active': true,
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true)));
          } catch (_) {}
        }
        return null;
      },
    );
  }

  /// Marks today 'Present' for every staff member not yet marked today.
  Future<void> _markAllPresentToday(BuildContext context) async {
    final today = _keyDay.format(DateTime.now());
    final pending = [
      for (final e in entriesOf(Db.staff))
        if ((e.value['attendance'] as Map?)?[today] == null) e
    ];
    if (pending.isEmpty) {
      toast(context, 'എല്ലാവരുടെയും ഇന്നത്തെ ഹാജർ രേഖപ്പെടുത്തി കഴിഞ്ഞു');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ഇന്ന് എല്ലാവരും ഹാജർ?'),
        content: Text(
            '${pending.map((e) => e.value['name']).join(', ')}\n\nഇന്ന് ഹാജർ രേഖപ്പെടുത്താത്ത ${pending.length} പേരെ Present ആക്കും. പിന്നീട് ഓരോരുത്തരുടെയും മാറ്റാം.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('വേണ്ട')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ശരി')),
        ],
      ),
    );
    if (ok != true) return;
    for (final e in pending) {
      final st = Map<String, dynamic>.from(e.value);
      final att = Map<String, dynamic>.from((st['attendance'] as Map?) ?? {});
      att[today] = 'Present';
      st['attendance'] = att;
      st['lastUpdated'] = DateTime.now().toIso8601String();
      await Db.staff.put(e.key, st);
    }
    await Db.logAction(
        action: 'Attendance Marked (All Present)',
        entity: 'Staff',
        entityId: today,
        newValue: {'count': pending.length});
    if (context.mounted) toast(context, '${pending.length} പേർ ഹാജർ (marked Present)');
  }

  void _paySalary(
      BuildContext context, dynamic key, Map<String, dynamic> staff) {
    final amt = TextEditingController();
    final note = TextEditingController();
    String mode = 'Cash';
    String type = 'salary';

    formDialog(
      context,
      title: 'ശമ്പളം / അഡ്വാൻസ്: ${staff['name']}',
      body: (set) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'salary', label: Text('ശമ്പളം (Salary)')),
              ButtonSegment(value: 'advance', label: Text('അഡ്വാൻസ് (Advance)')),
            ],
            selected: {type},
            onSelectionChanged: (v) => set(() => type = v.first),
          ),
          const SizedBox(height: 12),
          tf(amt, 'നൽകുന്ന തുക ₹', number: true),
          tf(note, 'കുറിപ്പ് (Salary / Advance)'),
          ModeSelector(value: mode, onChanged: (v) => set(() => mode = v)),
        ],
      ),
      onSave: () async {
        final a = _r2(double.tryParse(amt.text.trim()) ?? 0);
        if (a <= 0) return 'ശരിയായ തുക നൽകുക';
        final pays = ((staff['payments'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final expenseKey = await Db.expenses.add({
          'category': 'Staff Salary',
          'title': '${type == 'advance' ? 'Advance' : 'Salary'} to ${staff['name']}',
          'amount': a,
          'mode': mode,
          'createdAt': DateTime.now().toIso8601String(),
        });
        pays.add({
          'id': 'PAY_${DateTime.now().microsecondsSinceEpoch}',
          'date': DateTime.now().toIso8601String(),
          'month': _keyMonth.format(DateTime.now()),
          'amount': a,
          'mode': mode,
          'type': type,
          'note': note.text.trim(),
          'expenseKey': expenseKey,
        });
        staff['payments'] = pays;
        await Db.staff.put(key, staff);
        await Db.moveMoney(mode, -a, 'Salary: ${staff['name']}');
        await Db.logAction(
            action: 'Salary Paid',
            entity: 'Staff',
            entityId: '$key',
            newValue: {'amount': a, 'mode': mode});
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TekAppBar(
        title: const Text('സ്റ്റാഫ് & അറ്റൻഡൻസ് (Staff)'),
        actions: [
          TextButton.icon(
            key: const ValueKey('staff-salary-report'),
            icon: const Icon(Icons.summarize_rounded, size: 18),
            label: const Text('ശമ്പള റിപ്പോർട്ട്'),
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const StaffSalaryReportScreen())),
          ),
          TextButton.icon(
            key: const ValueKey('staff-mark-all-present'),
            icon: const Icon(Icons.done_all_rounded, size: 18),
            label: const Text('ഇന്ന് എല്ലാവരും ഹാജർ'),
            onPressed: () => _markAllPresentToday(context),
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'live_att_fab',
            backgroundColor: Colors.teal,
            foregroundColor: Colors.white,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    OwnerAttendanceDashboard(shopId: Db.setting('shop_id')),
              ),
            ),
            icon: const Icon(Icons.co_present_rounded),
            label: const Text('Live Attendance'),
          ),
          const SizedBox(height: 10),
          FloatingActionButton.extended(
            heroTag: 'add_staff_fab',
            onPressed: () => _staffForm(context),
            icon: const Icon(Icons.person_add),
            label: const Text('ജീവനക്കാരൻ'),
          ),
        ],
      ),
      // Modern staff board: today in one tap, forgotten days list,
      // month money, pay / calendar / edit / delete.
      body: StaffBoard(
        onPay: (k, s) => _paySalary(context, k, s),
        onEdit: (k, s) => _staffForm(context, k, s),
        onDelete: (k, s) async {
          final net = payrollFor(s, _keyMonth.format(DateTime.now())).net;
          final money = net.abs() < 0.01
              ? ''
              : net > 0
                  ? '\n\n⚠️ ഇനിയും ${rs(net)} ശമ്പളം നൽകാനുണ്ട്.'
                  : '\n\n⚠️ ${rs(-net)} അഡ്വാൻസ് തിരികെ കിട്ടാനുണ്ട്.';
          if (await guardedDelete(
              context,
              '"${s['name']}" ഡിലീറ്റ് ചെയ്യണോ?$money\n\n'
              'ഹാജർ, ശമ്പളം എല്ലാം ഈ ലിസ്റ്റിൽ നിന്ന് പോകും (Audit log-ൽ ബാക്കിയുണ്ടാകും). '
              'Staff app-ൽ ഈ PIN കൊണ്ട് ഇനി login ചെയ്യാൻ പറ്റില്ല.')) {
            await Db.logAction(
                action: 'Staff Deleted',
                entity: 'Staff',
                entityId: '$k',
                oldValue: s);
            await Db.staff.delete(k);
            // Stop staff-app login with this PIN.
            final shopId = Db.setting('shop_id');
            final docId = '${s['phone'] ?? ''}'.trim().isNotEmpty
                ? '${s['phone']}'.trim()
                : '$k';
            if (shopId.isNotEmpty) {
              try {
                await cloudWrite(FirebaseFirestore.instance
                    .collection('shops')
                    .doc(shopId)
                    .collection('staff')
                    .doc(docId)
                    .set({
                  'active': false,
                  'updatedAt': FieldValue.serverTimestamp(),
                }, SetOptions(merge: true)));
              } catch (_) {}
            }
          }
        },
      ),
    );
  }

}

// -----------------------------------------------------------------------------
// 7. CASH & BANK
// -----------------------------------------------------------------------------
class CashBankView extends StatelessWidget {
  const CashBankView({super.key});

  Future<void> _record(BuildContext context, {required bool incoming}) async {
    final amount = TextEditingController();
    final note = TextEditingController();
    String mode = 'Cash';
    await formDialog(
      context,
      title: incoming ? 'പണം ലഭിച്ചു (Money In)' : 'പണം നൽകി (Money Out)',
      body: (set) => Column(
        children: [
          tf(amount, 'തുക ₹', number: true),
          tf(note, 'വിവരണം'),
          ModeSelector(value: mode, onChanged: (v) => set(() => mode = v)),
        ],
      ),
      onSave: () async {
        final value = _r2(double.tryParse(amount.text.trim()) ?? 0);
        if (value <= 0) return 'ശരിയായ തുക നൽകുക';
        await Db.moveMoney(
            mode,
            incoming ? value : -value,
            note.text.trim().isEmpty
                ? (incoming ? 'Money received' : 'Money paid')
                : note.text.trim(),
            category: 'manual');
        return null;
      },
    );
    amount.dispose();
    note.dispose();
  }

  /// Bank → Cash in Hand (withdrawal) or Cash in Hand → Bank (deposit).
  Future<void> _transfer(BuildContext context) async {
    final amount = TextEditingController();
    final note = TextEditingController();
    var toCash = true;
    await formDialog(
      context,
      title: 'ബാങ്ക് ↔ ക്യാഷ് മാറ്റുക (Transfer)',
      saveLabel: 'മാറ്റുക',
      body: (set) {
        final from = toCash ? Db.bankBalance : Db.cash;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                    value: true,
                    icon: Icon(Icons.south_west_rounded),
                    label: Text('ബാങ്ക് → ക്യാഷ്')),
                ButtonSegment(
                    value: false,
                    icon: Icon(Icons.north_east_rounded),
                    label: Text('ക്യാഷ് → ബാങ്ക്')),
              ],
              selected: {toCash},
              onSelectionChanged: (v) => set(() => toCash = v.first),
            ),
            const SizedBox(height: 12),
            Text(
                toCash
                    ? 'ബാങ്കിൽ ഇപ്പോൾ: ${rs(Db.bankBalance)}  •  ക്യാഷ് ഇൻ ഹാൻഡ്: ${rs(Db.cash)}'
                    : 'ക്യാഷ് ഇൻ ഹാൻഡ്: ${rs(Db.cash)}  •  ബാങ്കിൽ ഇപ്പോൾ: ${rs(Db.bankBalance)}',
                style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 10),
            tf(amount, 'തുക ₹', number: true),
            if (from > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () =>
                      set(() => amount.text = _r2(from).toStringAsFixed(2)),
                  child: Text('മുഴുവനും മാറ്റുക (${rs(from)})'),
                ),
              ),
            tf(note, 'കുറിപ്പ് (optional)'),
          ],
        );
      },
      onSave: () async {
        final value = _r2(double.tryParse(amount.text.trim()) ?? 0);
        if (value <= 0) return 'ശരിയായ തുക നൽകുക';
        final from = toCash ? Db.bankBalance : Db.cash;
        if (value > _r2(from)) {
          return toCash
              ? 'ബാങ്കിൽ ${rs(from)} മാത്രമേ ഉള്ളൂ'
              : 'ക്യാഷ് ഇൻ ഹാൻഡിൽ ${rs(from)} മാത്രമേ ഉള്ളൂ';
        }
        await Db.transferMoney(
            toCash: toCash, amount: value, note: note.text.trim());
        return null;
      },
    );
    amount.dispose();
    note.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TekAppBar(title: Text('ക്യാഷ് & ബാങ്ക് (Cash & Bank)')),
      body: ValueListenableBuilder(
        valueListenable: Db.bank.listenable(),
        builder: (context, box, _) {
          final log = ((Db.bank.get('txn_log') as List?) ?? [])
              .reversed
              .map((e) => _m(e))
              .toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(children: [
                Expanded(
                    child: StatCard('Cash In Hand', rs(Db.cash), Icons.payments,
                        Colors.amber.shade800)),
                const SizedBox(width: 10),
                Expanded(
                    child: StatCard('Bank Balance', rs(Db.bankBalance),
                        Icons.account_balance, Colors.blue)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                    child: FilledButton.icon(
                        onPressed: () => _record(context, incoming: true),
                        icon: const Icon(Icons.add),
                        label: const Text('പണം വരവ്'))),
                const SizedBox(width: 10),
                Expanded(
                    child: OutlinedButton.icon(
                        onPressed: () => _record(context, incoming: false),
                        icon: const Icon(Icons.remove),
                        label: const Text('പണം ചെലവ്'))),
              ]),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _transfer(context),
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('ബാങ്ക് ↔ ക്യാഷ് ഇൻ ഹാൻഡ് മാറ്റുക'),
              ),
              const SectionTitle('ഇടപാടുകളുടെ ചരിത്രം (Transactions)'),
              if (log.isEmpty)
                const AppCard(
                    child: EmptyState(
                        Icons.receipt_long_outlined, 'ഇടപാടുകൾ ലഭ്യമല്ല.'))
              else
                for (final t in log)
                  AppCard(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor:
                            (_d(t['amount']) >= 0 ? Colors.green : Colors.red)
                                .withAlpha(40),
                        child: Icon(
                            _d(t['amount']) >= 0
                                ? Icons.south_west
                                : Icons.north_east,
                            color: _d(t['amount']) >= 0
                                ? Colors.green
                                : Colors.red),
                      ),
                      title: Text('${t['note'] ?? 'Transaction'}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                          '${t['account'] ?? ''} • ${dtFormat.format(_dt(t['date']))}'),
                      trailing: Text(
                        '${_d(t['amount']) >= 0 ? '+' : '-'}${rs(_d(t['amount']).abs())}',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: _d(t['amount']) >= 0
                                ? Colors.green.shade500
                                : Colors.red.shade400),
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// SERVICES / REPAIR MANAGEMENT
// -----------------------------------------------------------------------------
const List<String> serviceStatuses = [
  'Received',
  'Diagnosing',
  'Waiting for Parts',
  'In Progress',
  'Ready',
  'Delivered',
  'Cancelled',
];

class ServicesView extends StatefulWidget {
  /// 'All', 'Today', 'Active', 'Unpaid', അല്ലെങ്കിൽ serviceStatuses-ലെ ഏതെങ്കിലും മൂല്യം
  final String initialFilter;
  const ServicesView({super.key, this.initialFilter = 'All'});

  @override
  State<ServicesView> createState() => _ServicesViewState();
}

Future<void> showServiceJobForm(BuildContext context,
        [dynamic key, Map<String, dynamic>? old]) =>
    _ServicesViewState.showJobForm(context, key, old);

class _ServicesViewState extends State<ServicesView> {
  late String _filter = widget.initialFilter;
  String _q = '';

  bool _matchesFilter(Map<String, dynamic> j) {
    final status = '${j['status']}';
    switch (_filter) {
      case 'All':
        return true;
      case 'Today': // ഡാഷ്ബോർഡിലെ "New Today"
        return _isToday(_dt(j['createdAt']));
      case 'Active': // ഡാഷ്ബോർഡിലെ "In Progress"
        return const ['Received', 'Diagnosing', 'In Progress'].contains(status);
      case 'Unpaid': // ഡാഷ്ബോർഡിലെ "Pending Payments"
        return j['billCreated'] != true && status != 'Cancelled';
      default:
        return status == _filter;
    }
  }

  Future<void> _jobForm(BuildContext context,
          [dynamic key, Map<String, dynamic>? old]) =>
      showJobForm(context, key, old);

  static Future<void> showJobForm(BuildContext context,
      [dynamic key, Map<String, dynamic>? old]) async {
    final name = TextEditingController(text: '${old?['customerName'] ?? ''}');
    final phone = TextEditingController(text: '${old?['phone'] ?? ''}');
    final product =
        TextEditingController(text: '${old?['productType'] ?? 'Mobile'}');
    // Old jobs only have the combined 'brandModel'.
    final brand = TextEditingController(text: '${old?['brand'] ?? ''}');
    final model = TextEditingController(
        text: '${old?['model'] ?? old?['brandModel'] ?? ''}');
    final serial = TextEditingController(text: '${old?['serial'] ?? ''}');
    final complaint = TextEditingController(text: '${old?['complaint'] ?? ''}');
    final condition = TextEditingController(text: '${old?['condition'] ?? ''}');
    final accessories =
        TextEditingController(text: '${old?['accessories'] ?? ''}');
    final technician =
        TextEditingController(text: '${old?['technician'] ?? ''}');
    final estimate =
        TextEditingController(text: _numText(old?['estimatedCost'] ?? 0));
    final advance = TextEditingController(text: _numText(old?['advance'] ?? 0));
    final delivery =
        TextEditingController(text: '${old?['expectedDelivery'] ?? ''}');
    final warrantyDays =
        TextEditingController(text: '${old?['warrantyDays'] ?? 0}');
    final notes = TextEditingController(text: '${old?['notes'] ?? ''}');
    final lock = TextEditingController(text: '${old?['lockCode'] ?? ''}');
    var photos = jobPhotos(old);
    var cond = jobConditionOf(old);
    final altPhone = TextEditingController(text: '${old?['altPhone'] ?? ''}');
    var consent = old?['dataLossConsent'] == true;
    var deadRisk = old?['deadRiskConsent'] == true;
    String status = '${old?['status'] ?? 'Received'}';
    String advanceMode = 'Cash';
    final billed = old?['billCreated'] == true;
    // Intake options (new jobs): customer message + device sticker.
    var notify = jobNotifyDefault();
    var printLabel = jobPrintLabelDefault();
    var printSheet = jobPrintSheetDefault();
    Map<String, dynamic>? saved;
    // Known customer: typing the phone number fills in the name.
    String? crmCustomerId = old?['customerId'] as String?;
    String? autoName;
    void onPhone() {
      final c = CustomerCrm.maybeInstance?.lookupByPhone(phone.text);
      crmCustomerId = c?.id ?? (old?['customerId'] as String?);
      // Fill the name (or replace one we filled for another number).
      final n = customerNameForPhone(phone.text);
      if (n != null &&
          (name.text.trim().isEmpty || name.text == autoName)) {
        name.text = autoName = n;
      }
    }


    phone.addListener(onPhone);
    await formDialog(
      context,
      title: old == null ? 'പുതിയ Service Job Card' : 'Service Job തിരുത്തുക',
      body: (set) =>
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Job ID: ${old?['jobId'] ?? '(auto)'}',
            style: TextStyle(
                fontWeight: FontWeight.w800,
                color: Theme.of(context).colorScheme.primary)),
        const SizedBox(height: 10),
        tf(phone, 'Phone Number * (ഫോൺ നമ്പർ)', phone: true),
        tf(name, 'Customer Name *'),
        tf(altPhone, 'Alternative Number (optional)', phone: true),
        Row(children: [
          Expanded(child: tf(product, 'Product Type')),
          const SizedBox(width: 8),
          Expanded(
              child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SuggestField(
                controller: brand,
                options: (q) => brandSuggestions(q, jobs: _jobMaps()),
                decoration: const InputDecoration(
                    labelText: 'Brand (ഉദാ: Samsung)')),
          )),
        ]),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SuggestField(
              controller: model,
              options: (q) =>
                  modelSuggestions(brand.text, q, jobs: _jobMaps()),
              decoration: const InputDecoration(
                  labelText: 'Model (ഉദാ: Galaxy A20)')),
        ),
        tf(serial, 'IMEI / Serial Number'),
        tf(lock,
            'Phone Lock / Password / Pattern (സ്റ്റിക്കറിലും മെസ്സേജിലും വരില്ല)'),
        tf(complaint, 'Customer Complaint *', lines: 2),
        JobConditionPicker(value: cond, onChanged: (v) => set(() => cond = v)),
        tf(condition, 'Existing Damage Remarks', lines: 2),
        JobPhotosField(
            photos: photos, onChanged: (v) => set(() => photos = v)),
        DataLossConsentTile(
            value: consent, onChanged: (v) => set(() => consent = v)),
        DataLossConsentTile(
            text: kDeadRiskConsentText,
            value: deadRisk,
            onChanged: (v) => set(() => deadRisk = v)),
        tf(accessories, 'Accessories Received (cover, charger, SIM tray...)'),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SuggestField(
              controller: technician,
              options: (q) => technicianSuggestions(q,
                  jobs: _jobMaps(), staff: Db.staff.values.whereType<Map>()),
              decoration:
                  const InputDecoration(labelText: 'Technician Name')),
        ),
        Row(children: [
          Expanded(child: tf(estimate, 'Estimated Cost ₹', number: true)),
          const SizedBox(width: 8),
          Expanded(
              child: tf(advance, billed ? 'Advance (locked)' : 'Advance ₹',
                  number: true))
        ]),
        const Align(
            alignment: Alignment.centerLeft,
            child: Text('Advance payment method')),
        ModeSelector(
            value: advanceMode, onChanged: (v) => set(() => advanceMode = v)),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: tf(delivery, 'Expected Delivery (YYYY-MM-DD)')),
          IconButton(
            tooltip: 'തീയതി തിരഞ്ഞെടുക്കുക (Pick date)',
            icon: const Icon(Icons.calendar_month_rounded),
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                initialDate: DateTime.tryParse(delivery.text.trim()) ??
                    now.add(const Duration(days: 1)),
                firstDate: now.subtract(const Duration(days: 365)),
                lastDate: now.add(const Duration(days: 365)),
              );
              if (d != null) {
                set(() => delivery.text = DateFormat('yyyy-MM-dd').format(d));
              }
            },
          ),
        ]),
        Row(children: [
          Expanded(
              child: tf(warrantyDays, 'Service Warranty Days', number: true)),
          const SizedBox(width: 8),
          Expanded(
              child: DropdownButtonFormField<String>(
            initialValue:
                serviceStatuses.contains(status) ? status : 'Received',
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Status'),
            items: [
              for (final x in serviceStatuses)
                DropdownMenuItem(
                    value: x, child: Text(x, overflow: TextOverflow.ellipsis))
            ],
            onChanged: (v) => set(() => status = v ?? 'Received'),
          ))
        ]),
        const SizedBox(height: 10),
        tf(notes, 'Internal Notes', lines: 2),
        if (old == null)
          JobIntakeOptions(
            notify: notify,
            printLabel: printLabel,
            onNotify: (v) => set(() => notify = v),
            onPrintLabel: (v) => set(() => printLabel = v),
            printSheet: printSheet,
            onPrintSheet: (v) => set(() => printSheet = v),
          ),
      ]),
      onSave: () async {
        if (name.text.trim().isEmpty || complaint.text.trim().isEmpty) {
          return 'Customer Name, Complaint എന്നിവ നൽകുക';
        }
        if (old == null && phone.text.trim().isEmpty) {
          return 'ഫോൺ നമ്പർ നൽകുക (Phone number is required)';
        }
        final phoneErr = phoneError(phone.text);
        if (phoneErr != null) return phoneErr;
        if (delivery.text.trim().isNotEmpty &&
            DateTime.tryParse(delivery.text.trim()) == null) {
          return 'Expected Delivery തീയതി YYYY-MM-DD ആയി നൽകുക';
        }
        final est = _r2(double.tryParse(estimate.text) ?? 0);
        var adv = _r2(double.tryParse(advance.text) ?? 0);
        if (est < 0 || adv < 0 || adv > est) {
          return 'Advance തുക Estimate-നേക്കാൾ കൂടുതലാകരുത്';
        }
        final oldAdv = _d(old?['advance']);
        if (billed) adv = oldAdv; // advance already applied on the invoice
        final jobId =
            old?['jobId'] != null ? '${old!['jobId']}' : await Db.nextJobId();
        final prior =
            old == null ? <String, dynamic>{} : Map<String, dynamic>.from(old);
        final payload = <String, dynamic>{
          ...prior,
          'jobId': jobId,
          'customerName': name.text.trim(),
          'phone': normalizePhone(phone.text) ?? phone.text.trim(),
          if (crmCustomerId != null) 'customerId': crmCustomerId,
          'lockCode': lock.text.trim(),
          'productType': product.text.trim(),
          'brand': brand.text.trim(),
          'model': model.text.trim(),
          'brandModel': joinBrandModel(brand.text, model.text),
          'serial': serial.text.trim(),
          'complaint': complaint.text.trim(),
          'condition': condition.text.trim(),
          'photos': photos,
          ...cond,
          'altPhone': altPhone.text.trim().isEmpty
              ? ''
              : (normalizePhone(altPhone.text) ?? altPhone.text.trim()),
          'dataLossConsent': consent,
          'deadRiskConsent': deadRisk,
          'accessories': accessories.text.trim(),
          'technician': technician.text.trim(),
          'estimatedCost': est,
          'advance': adv,
          'expectedDelivery': delivery.text.trim(),
          'warrantyDays': int.tryParse(warrantyDays.text) ?? 0,
          'status': status,
          'notes': notes.text.trim(),
          'createdAt': old?['createdAt'] ?? DateTime.now().toIso8601String(),
          'updatedAt': DateTime.now().toIso8601String(),
          'finalAmount': billed ? old!['finalAmount'] : est,
          'billCreated': old?['billCreated'] ?? false,
          'parts': old?['parts'] ?? <dynamic>[],
          'statusHistory': old?['statusHistory'] ?? <dynamic>[],
        };
        final history = (payload['statusHistory'] as List).toList();
        if (old == null || '${old['status']}' != status) {
          history.add({
            'date': DateTime.now().toIso8601String(),
            'status': status,
            'user': Db.setting('active_user', 'Admin')
          });
          payload['statusHistory'] = history;
        }
        if (old == null) {
          await Db.services.add(payload);
          if (adv > 0) {
            await Db.moveMoney(advanceMode, adv, 'Service advance $jobId',
                category: 'service_advance');
          }
          await Db.logAction(
              action: 'Service Created',
              entity: 'Service Job',
              entityId: jobId,
              newValue: payload);
        } else {
          await Db.services.put(key, payload);
          final delta = _r2(adv - oldAdv);
          if (delta != 0) {
            await Db.moveMoney(
                advanceMode, delta, 'Service advance adjusted $jobId',
                category: 'service_advance');
          }
          await Db.logAction(
              action: 'Service Updated',
              entity: 'Service Job',
              entityId: jobId,
              oldValue: old,
              newValue: payload);
          if ('${old['status']}' != status) {
            await Db.logAction(
                action: 'Service Status Changed',
                entity: 'Service Job',
                entityId: jobId,
                oldValue: old['status'],
                newValue: status);
          }
        }
        saved = payload;
        return null;
      },
    );
    phone.removeListener(onPhone);
    final job = saved;
    if (job != null && context.mounted) {
      if (old == null) {
        await saveJobIntakeDefaults(notify, printLabel,
            printSheet: printSheet);
        if (context.mounted) {
          await runJobIntakeActions(context, job,
              notify: notify, printLabel: printLabel, printSheet: printSheet);
        }
      } else if (status == 'Ready' && '${old['status']}' != 'Ready') {
        await offerReadyMessage(context, job);
      }
    }
    for (final c in [
      lock,
      name,
      phone,
      product,
      model,
      serial,
      complaint,
      condition,
      accessories,
      technician,
      estimate,
      advance,
      delivery,
      warrantyDays,
      notes
    ]) {
      c.dispose();
    }
  }

  Future<void> _changeStatus(BuildContext context, dynamic key,
      Map<String, dynamic> job, String status) async {
    final oldStatus = '${job['status'] ?? 'Received'}';
    if (oldStatus == status) return;
    final next = Map<String, dynamic>.from(job);
    next['status'] = status;
    next['updatedAt'] = DateTime.now().toIso8601String();
    final history = ((job['statusHistory'] as List?) ?? []).toList();
    history.add({
      'date': DateTime.now().toIso8601String(),
      'status': status,
      'user': Db.setting('active_user', 'Admin')
    });
    next['statusHistory'] = history;
    await Db.services.put(key, next);
    await Db.logAction(
        action: 'Service Status Changed',
        entity: 'Service Job',
        entityId: '${job['jobId']}',
        oldValue: oldStatus,
        newValue: status);
    if (status == 'Ready' && context.mounted) {
      await offerReadyMessage(context, next);
    }
  }

  /// Barcode scanner (types the Job ID + Enter) or typed Job ID: open it.
  void _openScannedJob(BuildContext context, String raw) {
    final code = raw.trim().toLowerCase();
    if (code.isEmpty) return;
    for (final e in entriesOf(Db.services)) {
      if ('${e.value['jobId']}'.toLowerCase() == code) {
        _jobForm(context, e.key, e.value);
        return;
      }
    }
  }

  Future<void> _billNow(
      BuildContext context, dynamic key, Map<String, dynamic> job) async {
    final auth = Provider.of<AuthController>(context, listen: false);
    final sid = auth.shopId.trim().isNotEmpty
        ? auth.shopId.trim()
        : Db.setting('shop_id', 'tekfix').trim();
    final uid = auth.uid.trim().isNotEmpty
        ? auth.uid.trim()
        : Db.setting('active_user_id', Db.setting('active_user', 'Staff'));
    final name = auth.name.trim().isNotEmpty
        ? auth.name.trim()
        : Db.setting('active_user', 'Staff');

    await ServiceBillDialog.show(
      context,
      jobKey: key,
      job: job,
      shopId: sid,
      staffId: uid,
      staffName: name,
    );
  }

  Future<void> _undoBill(
      BuildContext context, dynamic key, Map<String, dynamic> job) async {
    if (!await guardedDelete(
        context,
        '${job['jobId']} • ബിൽ #${job['invoice']} തിരിച്ചെടുക്കണോ?\n'
        'ബിൽ റിട്ടേൺ ആകും (സ്റ്റോക്കും പണവും തിരിച്ചാക്കും), ജോബ് വീണ്ടും Ready ആകും.',
        yes: 'തിരിച്ചെടുക്കുക')) {
      return;
    }
    try {
      await Db.undoServiceBill(key);
      if (context.mounted) {
        toast(context, '${job['jobId']}: ബിൽ റിട്ടേൺ ചെയ്തു, ജോബ് Ready ആക്കി');
      }
    } catch (e) {
      if (context.mounted) toast(context, '$e'.replaceFirst('Bad state: ', ''), error: true);
    }
  }

  Future<void> _notify(
      BuildContext context, Map<String, dynamic> job, String message) async {
    // Ready -> "come and collect"; otherwise the job details (received).
    final text = '${job['status']}' == 'Ready'
        ? jobReadyMessage(job)
        : jobReceivedMessage(job);
    await _openWhatsApp(context, '${job['phone'] ?? ''}', text);
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: const TekAppBar(title: Text('Services / Repairs (സർവീസ്)')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _jobForm(context),
        icon: const Icon(Icons.add),
        label: const Text('New Job Card'),
      ),
      body: ListenableBuilder(
        listenable: Db.services.listenable(),
        builder: (context, _) {
          final all = entriesOf(Db.services).reversed.toList();
          final jobs = all.where((e) {
            final j = e.value;
            if (!_matchesFilter(j)) return false;
            if (_q.isEmpty) return true;
            return '${j['jobId']} ${j['customerName']} ${j['phone']} ${j['brandModel']} ${j['serial']}'
                .toLowerCase()
                .contains(_q);
          }).toList();
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
                onSubmitted: (v) => _openScannedJob(context, v),
                decoration: const InputDecoration(
                    hintText:
                        'Job ID / പേര് / ഫോൺ / മോഡൽ തിരയുക (സ്റ്റിക്കർ സ്കാൻ ചെയ്യാം)',
                    prefixIcon: Icon(Icons.qr_code_scanner_rounded)),
              ),
            ),
            SizedBox(
              height: 46,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final f in [
                    'All',
                    'Today',
                    'Active',
                    'Unpaid',
                    ...serviceStatuses
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 6),
                      child: ChoiceChip(
                          label: Text(f),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f)),
                    ),
                ],
              ),
            ),
            Expanded(
              child: jobs.isEmpty
                  ? const EmptyState(
                      Icons.build_circle_outlined, 'Service Job Cards ഇല്ല.')
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
                      itemCount: jobs.length,
                      itemBuilder: (context, index) {
                        final e = jobs[index];
                        final j = e.value;
                        final status = '${j['status'] ?? 'Received'}';
                        final color = status == 'Ready' || status == 'Delivered'
                            ? Colors.green
                            : status == 'Cancelled'
                                ? Colors.red
                                : status == 'Waiting for Parts'
                                    ? Colors.orange
                                    : primary;
                        return AppCard(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  Icon(Icons.build_circle, color: primary),
                                  const SizedBox(width: 8),
                                  Expanded(
                                      child: Text(
                                          '${j['jobId']} • ${j['customerName']}',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w800))),
                                  Pill(status, color),
                                ]),
                                const SizedBox(height: 8),
                                Text(
                                    '${j['productType']} • ${j['brandModel']}'),
                                Text(
                                    'Phone: ${j['phone']} • Serial: ${j['serial']}'),
                                Text('Complaint: ${j['complaint']}'),
                                Text(
                                    'Technician: ${j['technician']} • Estimate: ${rs(_d(j['estimatedCost']))} • Advance: ${rs(_d(j['advance']))}'),
                                if ('${j['expectedDelivery'] ?? ''}'.isNotEmpty)
                                  Text('Expected: ${j['expectedDelivery']}'),
                                if (j['invoice'] != null)
                                  Text(
                                      'Invoice: ${j['invoice']} • Warranty till ${j['warrantyEnd'] == null ? '-' : dayFormat.format(_dt(j['warrantyEnd']))}'),
                                const SizedBox(height: 8),
                                Wrap(spacing: 4, runSpacing: 4, children: [
                                  OutlinedButton.icon(
                                      onPressed: () =>
                                          _jobForm(context, e.key, j),
                                      icon: const Icon(Icons.edit, size: 16),
                                      label: const Text('Edit')),
                                  PopupMenuButton<String>(
                                    tooltip: 'Change status',
                                    onSelected: (v) =>
                                        _changeStatus(context, e.key, j, v),
                                    itemBuilder: (_) => [
                                      for (final x in serviceStatuses)
                                        PopupMenuItem(value: x, child: Text(x))
                                    ],
                                    child: const Chip(
                                        avatar: Icon(Icons.sync, size: 16),
                                        label: Text('Status')),
                                  ),
                                  if (j['billCreated'] != true)
                                    OutlinedButton.icon(
                                        key: ValueKey(
                                            'pc-job-items-${j['jobId']}'),
                                        onPressed: () => showJobItemsSheet(
                                              context,
                                              shopId: Db.setting(
                                                  'shop_id', ''),
                                              jobId: '${j['jobId']}',
                                              hiveKey: e.key,
                                              job: j,
                                              staffName: Db.setting(
                                                  'active_user', 'Owner'),
                                            ),
                                        icon: const Icon(
                                            Icons.add_shopping_cart_rounded,
                                            size: 16),
                                        label: Text(jobItemsOf(j).isEmpty
                                            ? 'ഐറ്റം ചേർക്കുക'
                                            : 'ഐറ്റങ്ങൾ ${jobItemsOf(j).length} • ${rs(jobItemsTotal(jobItemsOf(j)))}')),
                                  if (j['billCreated'] != true)
                                    FilledButton.icon(
                                        onPressed: () =>
                                            _billNow(context, e.key, j),
                                        icon: const Icon(
                                            Icons.shopping_cart_rounded,
                                            size: 16),
                                        label: const Text('Sale to Customer')),
                                  if (j['billCreated'] == true)
                                    OutlinedButton.icon(
                                        onPressed: () async {
                                          final allSales = entriesOf(Db.sales);
                                          final match = allSales
                                              .where((s) =>
                                                  '${s.value['invoice']}' ==
                                                      '${j['invoice']}' ||
                                                  '${s.value['serviceJobId']}' ==
                                                      '${j['jobId']}')
                                              .toList();
                                          if (match.isNotEmpty) {
                                            await printInvoice(
                                                context, match.first.value,
                                                a4: true);
                                          } else {
                                            toast(context,
                                                'Invoice #${j['invoice']}');
                                          }
                                        },
                                        icon: const Icon(Icons.receipt_long,
                                            size: 16),
                                        label: Text(
                                            'View Invoice${j['invoice'] != null ? " (#${j['invoice']})" : ""}')),
                                  if (j['billCreated'] == true)
                                    OutlinedButton.icon(
                                        key: ValueKey('undo-bill-${j['jobId']}'),
                                        style: OutlinedButton.styleFrom(
                                            foregroundColor: Colors.orange),
                                        onPressed: () => _undoBill(context, e.key, j),
                                        icon: const Icon(Icons.undo_rounded, size: 16),
                                        label: const Text('ബിൽ തിരിച്ചെടുക്കുക')),
                                  OutlinedButton.icon(
                                      onPressed: () =>
                                          _notify(context, j, 'Service update'),
                                      icon: const Icon(Icons.message, size: 16),
                                      label: const Text('WhatsApp')),
                                  OutlinedButton.icon(
                                      onPressed: () async {
                                        final err = await printJobLabel(j);
                                        if (context.mounted) {
                                          toast(
                                              context,
                                              err ??
                                                  'സ്റ്റിക്കർ പ്രിന്റ് ചെയ്തു (Label printed)',
                                              error: err != null);
                                        }
                                      },
                                      icon: const Icon(Icons.qr_code_2_rounded,
                                          size: 16),
                                      label: const Text('Label')),
                                  OutlinedButton.icon(
                                      onPressed: () async {
                                        final err = await printJobSheet(j);
                                        if (err != null && context.mounted) {
                                          toast(context, err, error: true);
                                        }
                                      },
                                      icon: const Icon(Icons.description_outlined,
                                          size: 16),
                                      label: const Text('Job Sheet (A4)')),
                                  if (status == 'Ready' &&
                                      j['billCreated'] == true)
                                    OutlinedButton.icon(
                                        onPressed: () => _changeStatus(
                                            context, e.key, j, 'Delivered'),
                                        icon: const Icon(Icons.check_circle,
                                            size: 16),
                                        label: const Text('Delivered')),
                                ]),
                              ]),
                        );
                      },
                    ),
            ),
          ]);
        },
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// AUDIT / CHANGE HISTORY
// -----------------------------------------------------------------------------
class AuditLogView extends StatefulWidget {
  const AuditLogView({super.key});
  @override
  State<AuditLogView> createState() => _AuditLogViewState();
}

class _AuditLogViewState extends State<AuditLogView> {
  final _search = TextEditingController();
  String _action = 'All';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: TekAppBar(
        title: const Text('Audit / Change History'),
        actions: [
          IconButton(
            tooltip: 'Copy CSV',
            icon: const Icon(Icons.file_download_outlined),
            onPressed: () {
              final rows = entriesOf(Db.audit).map((e) => e.value).toList();
              String esc(dynamic v) =>
                  '"${'${v ?? ''}'.replaceAll('"', '""')}"';
              final csv = <String>[
                'Date,User,Action,Entity,ID,Old Value,New Value,Reason'
              ];
              for (final r in rows) {
                csv.add([
                  r['date'],
                  r['user'],
                  r['action'],
                  r['entity'],
                  r['entityId'],
                  r['oldValue'],
                  r['newValue'],
                  r['reason']
                ].map(esc).join(','));
              }
              Clipboard.setData(ClipboardData(text: csv.join('\n')));
              toast(context, 'Audit CSV clipboard-ലേക്ക് കോപ്പി ചെയ്തു');
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Db.audit.listenable(),
        builder: (context, _) {
          final all = entriesOf(Db.audit).reversed.map((e) => e.value).toList();
          final actions =
              <String>{'All', ...all.map((r) => '${r['action']}')}.toList();
          final q = _search.text.toLowerCase();
          final rows = all.where((r) {
            final matches = [
              'user',
              'action',
              'entity',
              'entityId',
              'reason',
              'oldValue',
              'newValue'
            ].any((k) => '${r[k] ?? ''}'.toLowerCase().contains(q));
            return (q.isEmpty || matches) &&
                (_action == 'All' || '${r['action']}' == _action);
          }).toList();
          return Column(children: [
            Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  TextField(
                      controller: _search,
                      decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          labelText: 'Search user, action, product, reason'),
                      onChanged: (_) => setState(() {})),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: actions.contains(_action) ? _action : 'All',
                    decoration:
                        const InputDecoration(labelText: 'Action filter'),
                    items: [
                      for (final a in actions)
                        DropdownMenuItem(value: a, child: Text(a))
                    ],
                    onChanged: (v) => setState(() => _action = v ?? 'All'),
                  ),
                ])),
            Expanded(
                child: rows.isEmpty
                    ? const EmptyState(Icons.history, 'Audit records ഇല്ല.')
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        itemCount: rows.length > 300 ? 300 : rows.length,
                        itemBuilder: (context, i) {
                          final r = rows[i];
                          return AppCard(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                leading: Icon(Icons.history, color: primary),
                                title: Text('${r['action']} • ${r['entity']}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                subtitle: Text(
                                    '${r['user']} • ${dtFormat.format(_dt(r['date']))} • ${r['entityId']}'),
                                children: [
                                  Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text('Reason: ${r['reason']}')),
                                  Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text('Old: ${r['oldValue']}')),
                                  Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text('New: ${r['newValue']}')),
                                ],
                              ));
                        },
                      )),
          ]);
        },
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// BACKUP & SYNC
// -----------------------------------------------------------------------------
class BackupSyncView extends StatefulWidget {
  const BackupSyncView({super.key});
  @override
  State<BackupSyncView> createState() => _BackupSyncViewState();
}

class _BackupSyncViewState extends State<BackupSyncView> {
  bool _busy = false;

  Future<void> _backup() async {
    final json = Db.exportAll();
    await Clipboard.setData(ClipboardData(text: json));
    await Db.logAction(
        action: 'Backup Exported',
        entity: 'Backup',
        reason: '${json.length} chars copied');
    if (mounted) {
      toast(context,
          'ബാക്കപ്പ് clipboard-ലേക്ക് കോപ്പി ചെയ്തു — ഒരു ടെക്സ്റ്റ് ഫയലിൽ സൂക്ഷിക്കുക');
    }
  }

  Future<void> _restore() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (!mounted) return;
      toast(context,
          'Clipboard ശൂന്യമാണ് — ബാക്കപ്പ് കോപ്പി ചെയ്ത ശേഷം ശ്രമിക്കുക',
          error: true);
      return;
    }
    if (!mounted) return;
    if (!await guardedDelete(context,
        'നിലവിലുള്ള എല്ലാ ഡാറ്റയും clipboard-ലെ ബാക്കപ്പ് കൊണ്ട് മാറ്റപ്പെടും. തുടരണോ?',
        yes: 'Restore')) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final n = await Db.importAll(text);
      await Db.logAction(
          action: 'Backup Restored', entity: 'Backup', reason: '$n records');
      if (mounted) toast(context, '$n റെക്കോർഡുകൾ Restore ചെയ്തു');
    } on FormatException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (e) {
      if (mounted) toast(context, 'Restore പരാജയപ്പെട്ടു: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const TekAppBar(title: Text('Backup & Sync')),
        body: ListenableBuilder(
          listenable: Db.syncQueue.listenable(),
          builder: (context, _) {
            final eng = context.watch<SyncEngine>();
            final pending = eng.pending;
            return ListView(padding: const EdgeInsets.all(16), children: [
              AppCard(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Icon(Icons.cloud_off,
                        size: 34, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 8),
                    const Text('Offline-first + Cloud sync',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    const Text(
                        'POS, stock, service jobs, audit history എന്നിവ ഈ ഉപകരണത്തിൽ സൂക്ഷിക്കുന്നു. സ്ഥിരമായി ബാക്കപ്പ് എടുക്കുക.'),
                  ])),
              const SectionTitle('ബാക്കപ്പ് (Backup)'),
              AppCard(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    const Text(
                        'എല്ലാ ഡാറ്റയും JSON ആയി clipboard-ലേക്ക് കോപ്പി ചെയ്യും. ഇത് Notes / WhatsApp / ഇമെയിൽ-ൽ പേസ്റ്റ് ചെയ്ത് സൂക്ഷിക്കുക.'),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                          child: FilledButton.icon(
                              onPressed: _busy ? null : _backup,
                              icon: const Icon(Icons.copy_all_rounded),
                              label: const Text('Backup എടുക്കുക'))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: OutlinedButton.icon(
                              onPressed: _busy ? null : _restore,
                              icon: const Icon(Icons.restore_rounded),
                              label: const Text('Restore'))),
                    ]),
                  ])),
              const SectionTitle('Cloud Sync Queue'),
              AppCard(
                  child: Row(children: [
                Icon(pending == 0 ? Icons.check_circle : Icons.sync,
                    color: pending == 0 ? Colors.green : Colors.orange),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(pending == 0
                        ? 'എല്ലാം ക്ലൗഡിൽ സിങ്ക് ആണ് (All synced)'
                        : '$pending ഇനങ്ങൾ upload-ന് കാത്തിരിക്കുന്നു (offline-ൽ സുരക്ഷിതം)')),
                TextButton(
                    onPressed: eng.syncNow, child: const Text('Sync now')),
                // Opens the panel with errors and the "download from cloud" choice.
                const SyncStatusIcon(),
                const CloudCheckButton(),
              ])),
              if (eng.needsSeedDecision || eng.lastError != null)
                AppCard(
                    child: Text(
                        eng.needsSeedDecision
                            ? 'Cloud-ൽ നിന്ന് data വരാൻ ഒരു തീരുമാനം വേണം: മുകളിലെ cloud icon അമർത്തി "Discard local data & download from cloud" എടുക്കുക.'
                            : 'Sync error: ${eng.lastError}',
                        style: TextStyle(
                            color: Colors.red.shade400,
                            fontWeight: FontWeight.w700))),
            ]);
          },
        ),
      );
}

// -----------------------------------------------------------------------------
// REPORTS
// -----------------------------------------------------------------------------
class ReportsView extends StatefulWidget {
  final String initialPreset; // 'Today' | '7 Days' | 'Month' | 'All'
  final int initialTab; // 0 സംഗ്രഹം, 1 സെയിൽസ്, 2 ചെലവ്, 3 സ്റ്റോക്ക്
  const ReportsView(
      {super.key, this.initialPreset = 'Month', this.initialTab = 0});

  @override
  State<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<ReportsView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  String _preset = 'Month';
  DateTimeRange? _custom;
  String _saleQ = '';

  @override
  void initState() {
    super.initState();
    _preset = widget.initialPreset;
    _tabs =
        TabController(length: 4, vsync: this, initialIndex: widget.initialTab);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  DateTimeRange? get _range {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_preset) {
      case 'Today':
        return DateTimeRange(
            start: today, end: today.add(const Duration(days: 1)));
      case '7 Days':
        return DateTimeRange(
            start: today.subtract(const Duration(days: 6)),
            end: today.add(const Duration(days: 1)));
      case 'Month':
        return DateTimeRange(
            start: DateTime(now.year, now.month, 1),
            end: DateTime(now.year, now.month + 1, 1));
      case 'Custom':
        if (_custom == null) return null;
        final e = _custom!.end;
        return DateTimeRange(
            start: _custom!.start,
            end: DateTime(e.year, e.month, e.day).add(const Duration(days: 1)));
      default:
        return null;
    }
  }

  bool _in(dynamic created, [dynamic saleDate]) {
    final r = _range;
    if (r == null) return true;
    final d = _dt(saleDate ?? created);
    return !d.isBefore(r.start) && d.isBefore(r.end);
  }

  Future<void> _pickPreset(String p) async {
    if (p == 'Custom') {
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: DateTime.now().add(const Duration(days: 1)),
        initialDateRange: _custom,
      );
      if (r == null) return;
      setState(() {
        _custom = r;
        _preset = 'Custom';
      });
    } else {
      setState(() => _preset = p);
    }
  }

  String get _rangeLabel {
    final r = _range;
    if (r == null) return 'All time';
    final end = r.end.subtract(const Duration(days: 1));
    return '${dayFormat.format(r.start)} – ${dayFormat.format(end)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TekAppBar(
        title: const Text('റിപ്പോർട്ടുകൾ (Reports)'),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.dashboard_outlined), text: 'സംഗ്രഹം'),
            Tab(
                icon: Icon(Icons.receipt_long_outlined),
                text: 'സെയിൽസ് & റിട്ടേൺ'),
            Tab(icon: Icon(Icons.money_off_outlined), text: 'ചെലവുകൾ'),
            Tab(icon: Icon(Icons.inventory_2_outlined), text: 'സ്റ്റോക്ക്'),
          ],
        ),
      ),
      body: Column(
        children: [
          SizedBox(
            height: 50,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final p in ['Today', '7 Days', 'Month', 'All', 'Custom'])
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    child: ChoiceChip(
                        label: Text(p),
                        selected: _preset == p,
                        onSelected: (_) => _pickPreset(p)),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(_rangeLabel,
                style: TextStyle(color: _muted(context), fontSize: 12.5)),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge(<Listenable>[
                Db.sales.listenable(),
                Db.purchases.listenable(),
                Db.expenses.listenable(),
                Db.items.listenable(),
                Db.stockMoves.listenable(),
              ]),
              builder: (context, _) => TabBarView(
                controller: _tabs,
                children: [
                  _summary(),
                  _salesTab(),
                  _expensesTab(),
                  _stockTab()
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- Summary ----
  Widget _summary() {
    final sales = entriesOf(Db.sales)
        .where((e) => _in(e.value['createdAt'], e.value['saleDate']))
        .toList();
    final sold =
        sales.where((e) => !_isReturned(e.value)).map((e) => e.value).toList();
    final returned =
        sales.where((e) => _isReturned(e.value)).map((e) => e.value).toList();

    double revenue = 0, profit = 0, cash = 0, upi = 0, credit = 0, discount = 0;
    final topQty = <String, int>{};
    final topAmt = <String, double>{};
    for (final s in sold) {
      revenue += _d(s['total']);
      profit += _d(s['profit']);
      cash += _billCash(s);
      upi += _d(s['upi']);
      credit += _d(s['due']);
      discount += _d(s['discount']);
      for (final l in (s['items'] as List?) ?? const []) {
        final line = _m(l);
        final n = '${line['name']}';
        topQty[n] = (topQty[n] ?? 0) + _i(line['qty']);
        topAmt[n] = (topAmt[n] ?? 0) +
            _d(line['price'] ?? line['unitPrice']) * _i(line['qty']);
      }
    }
    final returnAmt = returned.fold<double>(0, (a, s) => a + _d(s['total']));
    final purchases = entriesOf(Db.purchases)
        .where((e) => _in(e.value['createdAt']))
        .fold<double>(0, (a, e) => a + _d(e.value['total']));
    // Same exclusions as computeProfitReport: voided rows and owner drawings
    // are not business expenses.
    final expenses = entriesOf(Db.expenses)
        .where((e) =>
            _in(e.value['createdAt']) &&
            e.value['isVoided'] != true &&
            e.value['status'] != 'VOIDED' &&
            e.value['isOwnerWithdrawal'] != true)
        .fold<double>(0, (a, e) => a + _d(e.value['amount']));
    final net = profit - expenses;
    final top = topAmt.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (AuthController.instance.isOwner)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FilledButton.icon(
              key: const ValueKey('open-profit-loss'),
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ProfitLossView())),
              icon: const Icon(Icons.insights_rounded),
              label: const Text(
                  'Profit & Loss, best items, low stock (ലാഭ-നഷ്ട കണക്ക്)'),
            ),
          ),
        statGrid([
          StatCard(
              'Sales (വിൽപന)', rs(revenue), Icons.point_of_sale, Colors.green),
          StatCard('Gross Profit', rs(profit), Icons.trending_up, Colors.teal),
          StatCard('Expenses', rs(expenses), Icons.money_off, Colors.redAccent),
          StatCard('Net Profit', rs(net), Icons.account_balance_wallet,
              net >= 0 ? Colors.indigo : Colors.red),
          StatCard('Purchases', rs(purchases), Icons.local_shipping,
              Colors.deepPurple),
          StatCard('Bills', '${sold.length}', Icons.receipt_long, Colors.blue),
          StatCard('Returns (${returned.length})', rs(returnAmt),
              Icons.assignment_return, Colors.orange),
          StatCard('Discounts', rs(discount), Icons.percent, Colors.brown),
        ]),
        const SectionTitle('പേയ്മെന്റ് വിവരം (Payment Split)'),
        AppCard(
          child: Column(children: [
            _line2('Cash', rs(cash)),
            _line2('UPI / Card', rs(upi)),
            _line2('Credit (ബാക്കി)', rs(credit)),
          ]),
        ),
        const SectionTitle('Top Selling (ഏറ്റവും കൂടുതൽ വിറ്റത്)'),
        if (top.isEmpty)
          const AppCard(child: Text('ഈ കാലയളവിൽ വിൽപന ഇല്ല.'))
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (var i = 0; i < top.length && i < 8; i++) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: CircleAvatar(
                      radius: 14,
                      child: Text('${i + 1}',
                          style: const TextStyle(fontSize: 12))),
                  title: Text(top[i].key,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${topQty[top[i].key]} units'),
                  trailing: Text(rs(top[i].value),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
            ]),
          ),
      ],
    );
  }

  Widget _line2(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child:
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k),
          Text(v, style: const TextStyle(fontWeight: FontWeight.w800)),
        ]),
      );

  // ---- Sales & returns ----
  Future<void> _return(dynamic key, Map<String, dynamic> s) async {
    if (s['serviceBill'] == true) {
      toast(context,
          'Service ബിൽ റിട്ടേൺ ചെയ്യാൻ പറ്റില്ല — Service job നേരിട്ട് കൈകാര്യം ചെയ്യുക',
          error: true);
      return;
    }
    if (!await guardedDelete(context,
        '${s['invoice']} റിട്ടേൺ ചെയ്യണോ? സ്റ്റോക്കും പണവും തിരിച്ചാക്കും.',
        yes: 'റിട്ടേൺ')) {
      return;
    }
    await Db.returnSale(key);
    if (mounted) toast(context, '${s['invoice']} റിട്ടേൺ ചെയ്തു');
  }

  Future<void> _deleteSale(dynamic key, Map<String, dynamic> s) async {
    if (s['serviceBill'] == true) {
      toast(context, 'Service ബിൽ ഡിലീറ്റ് ചെയ്യാൻ പറ്റില്ല', error: true);
      return;
    }
    if (!await guardedDelete(context,
        '${s['invoice']} പൂർണ്ണമായി ഡിലീറ്റ് ചെയ്യണോ? (സ്റ്റോക്കും പണവും തിരിച്ചാക്കും)')) {
      return;
    }
    await Db.cancelSale(key);
    if (mounted) toast(context, '${s['invoice']} ഡിലീറ്റ് ചെയ്തു');
  }

  Widget _salesTab() {
    final all = entriesOf(Db.sales)
        .where((e) => _in(e.value['createdAt'], e.value['saleDate']))
        .where((e) {
      if (_saleQ.isEmpty) return true;
      return '${e.value['invoice']} ${e.value['customerName']} ${e.value['customerPhone']}'
          .toLowerCase()
          .contains(_saleQ);
    }).toList();

    all.sort((a, b) {
      final dtA = _dt(a.value['saleDate'] ?? a.value['date'] ?? a.value['createdAt']);
      final dtB = _dt(b.value['saleDate'] ?? b.value['date'] ?? b.value['createdAt']);
      final cmp = dtB.compareTo(dtA);
      if (cmp != 0) return cmp;
      return '${b.value['invoice'] ?? ''}'.compareTo('${a.value['invoice'] ?? ''}');
    });
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: TextField(
            onChanged: (v) => setState(() => _saleQ = v.trim().toLowerCase()),
            decoration: const InputDecoration(
                hintText: 'Invoice / കസ്റ്റമർ / ഫോൺ തിരയുക',
                prefixIcon: Icon(Icons.search)),
          ),
        ),
        Expanded(
          child: all.isEmpty
              ? const EmptyState(
                  Icons.receipt_long_outlined, 'ഈ കാലയളവിൽ ബില്ലുകൾ ഇല്ല.')
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  itemCount: all.length,
                  itemBuilder: (context, i) {
                    final e = all[i];
                    final s = e.value;
                    final ret = _isReturned(s);
                    return AppCard(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Row(children: [
                        CircleAvatar(
                          backgroundColor:
                              (ret ? Colors.red : Colors.green).withAlpha(40),
                          child: Icon(
                              ret
                                  ? Icons.assignment_return
                                  : Icons.receipt_rounded,
                              color: ret ? Colors.red : Colors.green.shade500),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${s['invoice']} • ${s['customerName']}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                Text(
                                    '${dtFormat.format(_dt(s['saleDate'] ?? s['createdAt']))}'
                                    '${s['isBackdated'] == true ? ' • Backdated' : ''}',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: s['isBackdated'] == true
                                            ? Colors.amber.shade700
                                            : _muted(context),
                                        fontWeight: s['isBackdated'] == true
                                            ? FontWeight.w600
                                            : FontWeight.normal)),
                                if (_d(s['due']) > 0)
                                  Text('Due ${rs(_d(s['due']))}',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.red.shade400)),
                              ]),
                        ),
                        Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(rs(_d(s['total'])),
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      decoration: ret
                                          ? TextDecoration.lineThrough
                                          : null)),
                              if (ret) const Pill('Returned', Colors.red),
                            ]),
                        PopupMenuButton<String>(
                          onSelected: (v) {
                            switch (v) {
                              case 'a4':
                                printInvoice(context, s, a4: true);
                              case 'roll':
                                printInvoice(context, s, a4: false);
                              case 'wa':
                                sendInvoiceWhatsApp(context, s);
                              case 'return':
                                _return(e.key, s);
                              case 'delete':
                                _deleteSale(e.key, s);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                                value: 'a4', child: Text('Print A4')),
                            const PopupMenuItem(
                                value: 'roll', child: Text('Print Thermal')),
                            if ('${s['customerPhone'] ?? ''}'.trim().isNotEmpty)
                              const PopupMenuItem(
                                  value: 'wa', child: Text('WhatsApp')),
                            if (!ret)
                              const PopupMenuItem(
                                  value: 'return',
                                  child: Text('Return (റിട്ടേൺ)')),
                            const PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete (ഡിലീറ്റ്)')),
                          ],
                        ),
                      ]),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ---- Expenses ----
  Widget _expensesTab() {
    final rows = entriesOf(Db.expenses)
        .reversed
        .where((e) => _in(e.value['createdAt']))
        .toList();
    if (rows.isEmpty) {
      return const EmptyState(
          Icons.money_off_outlined, 'ഈ കാലയളവിൽ ചെലവുകൾ ഇല്ല.');
    }
    final byCat = <String, double>{
      'Shop Owner Salary': 0.0,
      'Shop Rent': 0.0,
      'Staff Salary': 0.0,
      'Electricity': 0.0,
      'Other': 0.0,
    };
    double total = 0;
    for (final r in rows) {
      final a = _d(r.value['amount']);
      total += a;
      final raw = '${r.value['category'] ?? ''}';
      final c = expenseCategories.contains(raw) ? raw : 'Other';
      byCat[c] = (byCat[c] ?? 0) + a;
    }
    final cats = byCat.entries.toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        StatCard('ആകെ ചെലവ്', rs(total), Icons.money_off, Colors.redAccent),
        const SectionTitle('വിഭാഗം തിരിച്ച് (By Category)'),
        AppCard(
          child: Column(children: [
            for (final c in cats)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(c.key),
                            Text(
                                '${rs(c.value)}  (${(c.value / total * 100).toStringAsFixed(0)}%)',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                          ]),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                            value: c.value / total,
                            minHeight: 7,
                            backgroundColor: _line(context),
                            color: Colors.redAccent),
                      ),
                    ]),
              ),
          ]),
        ),
        const SectionTitle('എല്ലാ ചെലവുകളും'),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              ListTile(
                dense: true,
                title: Text('${rows[i].value['title']}'),
                subtitle: Text(
                    '${rows[i].value['category']} • ${dtFormat.format(_dt(rows[i].value['createdAt']))}'),
                trailing: Text(rs(_d(rows[i].value['amount'])),
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Colors.red.shade400)),
              ),
            ],
          ]),
        ),
      ],
    );
  }

  // ---- Stock ----
  Widget _stockTab() {
    final items = entriesOf(Db.items).map((e) => e.value).toList()
      ..sort((a, b) => _i(a['stock']).compareTo(_i(b['stock'])));
    double costVal = 0, sellVal = 0;
    int units = 0, low = 0, out = 0;
    for (final it in items) {
      final st = _i(it['stock']);
      units += st;
      costVal += _d(it['costPrice']) * st;
      sellVal += _d(it['sellingPrice']) * st;
      if (st <= 0) {
        out++;
      } else if (st <= _i(it['minStock'] ?? 3)) {
        low++;
      }
    }
    final moves = entriesOf(Db.stockMoves)
        .reversed
        .where((e) => _in(e.value['date']))
        .take(40)
        .toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        statGrid([
          StatCard('Units', '$units', Icons.inventory_2, Colors.teal),
          StatCard('Cost Value', rs(costVal), Icons.inventory, Colors.indigo),
          StatCard('Retail Value', rs(sellVal), Icons.sell, Colors.green),
          StatCard('Low / Out', '$low / $out', Icons.warning_amber,
              Colors.deepOrange),
        ]),
        const SectionTitle('സ്റ്റോക്ക് നില (Lowest first)'),
        if (items.isEmpty)
          const AppCard(child: Text('ഇനങ്ങൾ ഇല്ല.'))
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  dense: true,
                  title: Text('${items[i]['name']}'),
                  subtitle: Text(
                      'Value ${rs(_d(items[i]['costPrice']) * _i(items[i]['stock']))}'),
                  trailing: Pill(
                      _i(items[i]['stock']) <= 0
                          ? 'Out'
                          : '${_i(items[i]['stock'])}',
                      _i(items[i]['stock']) <= _i(items[i]['minStock'] ?? 3)
                          ? Colors.red
                          : Colors.green),
                ),
              ],
            ]),
          ),
        const SectionTitle('സ്റ്റോക്ക് ചലനങ്ങൾ (Recent Movements)'),
        if (moves.isEmpty)
          const AppCard(child: Text('ചലനങ്ങൾ ഇല്ല.'))
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (var i = 0; i < moves.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  dense: true,
                  title: Text('${moves[i].value['itemName']}'),
                  subtitle: Text(
                      '${moves[i].value['reason']} • ${dtFormat.format(_dt(moves[i].value['date']))}'),
                  trailing: Text(
                      '${_i(moves[i].value['delta']) > 0 ? '+' : ''}${_i(moves[i].value['delta'])}',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: _i(moves[i].value['delta']) >= 0
                              ? Colors.green.shade500
                              : Colors.red.shade400)),
                ),
              ],
            ]),
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// SETTINGS
// -----------------------------------------------------------------------------
class SettingsView extends StatefulWidget {
  const SettingsView({super.key});

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  late final Map<String, TextEditingController> _c;
  final _oldPw = TextEditingController();
  final _newPw = TextEditingController();
  bool _blockOutsideCheckIn = false;
  bool _locLoading = false;

  static const _fields = [
    'shop_name',
    'shop_address',
    'shop_phone',
    'shop_email',
    'gstin',
    'gst_rate',
    'invoice_prefix',
    'invoice_footer',
    'active_user',
    'shop_latitude',
    'shop_longitude',
    'shop_allowed_radius',
  ];

  @override
  void initState() {
    super.initState();
    _c = {
      for (final k in _fields)
        k: TextEditingController(
          text: Db.setting(
            k,
            k == 'shop_allowed_radius'
                ? '100'
                : (k == 'shop_latitude' || k == 'shop_longitude' ? '0.0' : ''),
          ),
        )
    };
    _blockOutsideCheckIn =
        Db.setting('block_outside_checkin', 'false') == 'true';
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    _oldPw.dispose();
    _newPw.dispose();
    super.dispose();
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _locLoading = true);
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          toast(context, 'ഫോണിലെ GPS ഓഫ് ആണ്. ഓൺ ചെയ്യുക.', error: true);
        }
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if (mounted) {
            toast(context, 'ലൊക്കേഷൻ പെർമിഷൻ ലഭിച്ചില്ല.', error: true);
          }
          return;
        }
      }
      if (permission == LocationPermission.deniedForever) {
        if (mounted) {
          toast(context, 'ലൊക്കേഷൻ പെർമിഷൻ ഫോൺ സെറ്റിംഗ്സിൽ നൽകുക.',
              error: true);
        }
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings:
            const LocationSettings(accuracy: LocationAccuracy.high),
      );
      _c['shop_latitude']!.text = pos.latitude.toStringAsFixed(6);
      _c['shop_longitude']!.text = pos.longitude.toStringAsFixed(6);
      if (mounted) {
        toast(context,
            'ലൊക്കേഷൻ എടുത്തു (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})');
      }
    } catch (e) {
      if (mounted) toast(context, 'Error: $e', error: true);
    } finally {
      if (mounted) setState(() => _locLoading = false);
    }
  }

  Future<void> _save() async {
    final gst = double.tryParse(_c['gst_rate']!.text.trim());
    if (gst == null || gst < 0 || gst > 100) {
      toast(context, 'GST % 0 മുതൽ 100 വരെ ആയിരിക്കണം', error: true);
      return;
    }
    if (_c['shop_name']!.text.trim().isEmpty) {
      toast(context, 'സ്ഥാപനത്തിന്റെ പേര് നൽകുക', error: true);
      return;
    }
    for (final k in _fields) {
      var v = _c[k]!.text.trim();
      if (k == 'invoice_prefix' && v.isEmpty) v = 'INV';
      if (k == 'active_user' && v.isEmpty) v = 'Admin';
      await Db.settings.put(k, v);
    }
    await Db.settings
        .put('block_outside_checkin', _blockOutsideCheckIn.toString());
    await Db.logAction(action: 'Settings Updated', entity: 'Settings');
    if (mounted) toast(context, 'സെറ്റിംഗ്സ് സേവ് ചെയ്തു!');
  }

  Future<void> _changePassword() async {
    if (!AdminPass.verify(_oldPw.text)) {
      toast(context, 'നിലവിലെ പാസ്‌വേഡ് തെറ്റാണ്', error: true);
      return;
    }
    if (_newPw.text.length < 4) {
      toast(context, 'പുതിയ പാസ്‌വേഡ് കുറഞ്ഞത് 4 അക്ഷരം വേണം', error: true);
      return;
    }
    await AdminPass.set(_newPw.text);
    await Db.logAction(action: 'Password Changed', entity: 'Settings');
    _oldPw.clear();
    _newPw.clear();
    if (mounted) toast(context, 'പാസ്‌വേഡ് മാറ്റി');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TekAppBar(title: Text('സെറ്റിംഗ്സ് & പ്രിന്റ് (Settings)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionTitle('ബിസിനസ് വിവരങ്ങൾ'),
          AppCard(
            child: Column(
              children: [
                tf(_c['shop_name']!, 'സ്ഥാപനത്തിന്റെ പേര്'),
                tf(_c['shop_address']!, 'വിലാസം', lines: 2),
                tf(_c['shop_phone']!, 'ഫോൺ നമ്പർ', phone: true),
                tf(_c['shop_email']!, 'ഇമെയിൽ'),
              ],
            ),
          ),
          const SectionTitle('ലോഗോ & സിഗ്നേച്ചർ (Logo & Signature)'),
          ShopBrandingCard(shopId: Db.setting('shop_id')),
          const SectionTitle('ഇൻവോയ്സ് & GST'),
          AppCard(
            child: Column(
              children: [
                tf(_c['gstin']!, 'GSTIN (ഇല്ലെങ്കിൽ ഒഴിച്ചിടുക)'),
                tf(_c['gst_rate']!, 'GST % (വിലയിൽ ഉൾപ്പെട്ടത്)', number: true),
                tf(_c['invoice_prefix']!, 'ഇൻവോയ്സ് പ്രിഫിക്സ് (INV)'),
                tf(_c['invoice_footer']!, 'ഇൻവോയ്സ് ഫൂട്ടർ', lines: 2),
              ],
            ),
          ),
          const SectionTitle('ഷോപ്പ് ലൊക്കേഷൻ & ഹാജർ (Location & Geofence)'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: tf(_c['shop_latitude']!, 'Latitude', number: true),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child:
                          tf(_c['shop_longitude']!, 'Longitude', number: true),
                    ),
                  ],
                ),
                tf(_c['shop_allowed_radius']!,
                    'അനുവദിച്ച ദൂരം മീറ്ററിൽ (Radius in meters, e.g. 100)',
                    number: true),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _locLoading ? null : _useCurrentLocation,
                    icon: _locLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location_rounded),
                    label: const Text(
                        'എന്റെ ഇപ്പോഴത്തെ ലൊക്കേഷൻ എടുക്കുക (Use Current Location)'),
                  ),
                ),
                const Divider(height: 24),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                      'ഷോപ്പിന് പുറത്താണെങ്കിൽ ഹാജർ ബ്ലോക്ക് ചെയ്യുക'),
                  subtitle: Text(
                    _blockOutsideCheckIn
                        ? 'ബ്ലോക്ക് ചെയ്യും (Block outside-shop check-in)'
                        : 'മാർക്ക് ചെയ്യുക മാത്രം ചെയ്യും (Flagged as Outside shop)',
                    style: TextStyle(
                      fontSize: 12,
                      color: _blockOutsideCheckIn
                          ? Colors.red
                          : Colors.grey.shade600,
                    ),
                  ),
                  value: _blockOutsideCheckIn,
                  onChanged: (v) => setState(() => _blockOutsideCheckIn = v),
                ),
              ],
            ),
          ),
          const SectionTitle('ഉപയോക്താവ്'),
          AppCard(
              child: tf(
                  _c['active_user']!, 'Active user (Audit log-ൽ കാണിക്കും)')),
          const SizedBox(height: 14),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save_rounded),
                label: const Text('സേവ് ചെയ്യുക')),
          ),
          const SectionTitle('അഡ്മിൻ പാസ്‌വേഡ് മാറ്റുക'),
          AppCard(
            child: Column(
              children: [
                tf(_oldPw, 'നിലവിലെ പാസ്‌വേഡ്', obscure: true),
                tf(_newPw, 'പുതിയ പാസ്‌വേഡ്', obscure: true),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                      onPressed: _changePassword,
                      icon: const Icon(Icons.lock_reset),
                      label: const Text('മാറ്റുക')),
                ),
              ],
            ),
          ),
          const SectionTitle('ഓട്ടോ-ലോക്ക് ക്രമീകരണങ്ങൾ (Auto-Lock Settings)'),
          AppCard(
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                      'നിശ്ചിത സമയം ഉപയോഗിക്കാതിരുന്നാൽ ലോക്ക് ചെയ്യുക (Auto-Lock when idle)'),
                  subtitle: Text(
                    AutoLockService.instance.isEnabled
                        ? 'സജീവമാണ് (Active: ${AutoLockService.instance.timeoutMinutes} min)'
                        : 'ഓഫ് ചെയ്തിരിക്കുന്നു (Disabled)',
                    style: TextStyle(
                      fontSize: 12,
                      color: AutoLockService.instance.isEnabled
                          ? Colors.green
                          : Colors.grey,
                    ),
                  ),
                  value: AutoLockService.instance.isEnabled,
                  onChanged: (v) async {
                    if (v && !AutoLockService.instance.hasPin) {
                      final saved = await AutoLockService.showSetPinDialog(context);
                      if (!saved) return;
                    }
                    await AutoLockService.instance.setEnabled(v);
                    if (mounted) setState(() {});
                  },
                ),
                if (AutoLockService.instance.hasPin)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () async {
                        await AutoLockService.showSetPinDialog(context);
                        if (mounted) setState(() {});
                      },
                      icon: const Icon(Icons.pin_outlined, size: 18),
                      label: const Text('Change lock PIN (PIN മാറ്റുക)'),
                    ),
                  ),
                if (AutoLockService.instance.isEnabled) ...[
                  const Divider(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('ലോക്ക് ചെയ്യാനുള്ള സമയം (Idle Timeout)'),
                    trailing: DropdownButton<int>(
                      value: AutoLockService.instance.timeoutMinutes,
                      items: const [
                        DropdownMenuItem(
                            value: 5, child: Text('5 മിനിറ്റ് (5 min)')),
                        DropdownMenuItem(
                            value: 10, child: Text('10 മിനിറ്റ് (10 min)')),
                        DropdownMenuItem(
                            value: 15, child: Text('15 മിനിറ്റ് (15 min)')),
                        DropdownMenuItem(
                            value: 30, child: Text('30 മിനിറ്റ് (30 min)')),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => AutoLockService.instance
                              .setTimeoutMinutes(val));
                        }
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SectionTitle('ഡെവലപ്പർ ടൂളുകൾ (Developer Tools)'),
          AppCard(
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.cleaning_services_rounded,
                    color: Colors.orange, size: 20),
              ),
              title: const Text('Expense Deduplication & Cleanup',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              subtitle: const Text(
                  'Scan & safely delete duplicate expense rows with backup (Owner Only)',
                  style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
              onTap: () async {
                final auth = context.read<AuthController>();
                if (!auth.isOwner) {
                  final pwCtrl = TextEditingController();
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: TekColors.bgCard,
                      title: const Row(
                        children: [
                          Icon(Icons.lock_outline_rounded,
                              color: Colors.amber, size: 20),
                          SizedBox(width: 8),
                          Text('Owner PIN Required',
                              style: TextStyle(fontSize: 16)),
                        ],
                      ),
                      content: TextField(
                        controller: pwCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(
                            labelText: 'Owner / Admin Password'),
                      ),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel')),
                        FilledButton(
                          onPressed: () {
                            if (AdminPass.verify(pwCtrl.text.trim())) {
                              Navigator.pop(ctx, true);
                            } else {
                              toast(ctx, 'Incorrect Password', error: true);
                            }
                          },
                          child: const Text('Verify'),
                        ),
                      ],
                    ),
                  );
                  if (ok != true) return;
                }
                if (context.mounted) {
                  final sId = auth.shopId.isNotEmpty
                      ? auth.shopId
                      : Db.setting('shop_id', 'tekfix');
                  ExpenseCleanupDialog.show(context, shopId: sId);
                }
              },
            ),
          ),
          AppCard(
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.edit_calendar_rounded,
                    color: Colors.amber, size: 20),
              ),
              title: const Text(
                  'Move Sales to Another Date (സെയിൽ തീയതി മാറ്റുക)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              subtitle: const Text(
                  'Shift mistakenly entered sales from today to yesterday (Owner Only)',
                  style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
              onTap: () {
                ShiftSalesDateDialog.show(context, onComplete: () {
                  if (mounted) setState(() {});
                });
              },
            ),
          ),
          const SizedBox(height: 12),
          const SectionTitle('അക്കൗണ്ട് & സെഷൻ (Account & Session)'),
          AppCard(
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withAlpha(30),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.logout_rounded,
                    color: Color(0xFFEF4444), size: 20),
              ),
              title: const Text('ലോഗൗട്ട് ചെയ്യുക (Sign Out)',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Color(0xFFEF4444))),
              subtitle: const Text(
                  'സെഷൻ അവസാനിപ്പിച്ച് ലോഗിൻ സ്‌ക്രീനിലേക്ക് മടങ്ങുക',
                  style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.arrow_forward_ios_rounded,
                  size: 14, color: Color(0xFFEF4444)),
              onTap: () => _showOwnerSignOutDialog(context),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// PRINT & WHATSAPP ENGINE  (PDF is always printed on white paper)
// -----------------------------------------------------------------------------
String _pdfMoney(num v) => 'Rs. ${_plain.format(v)}';

String _lineName(Map line) {
  final imei = '${line['imei'] ?? ''}';
  return imei.isEmpty ? '${line['name']}' : '${line['name']} (IMEI: $imei)';
}

/// Shop header for A4 documents (invoice, job sheet) from Settings.
ShopInfo shopInfoFromSettings() {
  final shopName = Db.setting('shop_name', 'TEKFIX');
  final shopAddress = Db.setting('shop_address');
  final shopPhone = Db.setting('shop_phone');
  final shopEmail = Db.setting('shop_email');
  final gstin = Db.setting('gstin');
  return ShopInfo(
    name: shopName.isNotEmpty ? shopName : 'TEKFIX DIGITAL',
    tagline: 'SALES · SERVICE · ACCESSORIES',
    address: shopAddress.isNotEmpty ? shopAddress : 'Trumbuzhi, Kerala 676509',
    phone: shopPhone.isNotEmpty ? shopPhone : '+91 70340 93101',
    email: shopEmail.isNotEmpty ? shopEmail : 'info@tekfixdigital.com',
    whatsapp: (shopPhone.isNotEmpty ? shopPhone : '917034093101')
        .replaceAll(RegExp(r'\D'), ''),
    gstin: gstin.isNotEmpty ? gstin : null,
    logoPng: brandImageBytes(BrandImage.logo),
    signaturePng: brandImageBytes(BrandImage.signature),
  );
}

Future<void> printInvoice(BuildContext context, Map invoice,
    {required bool a4}) async {
  try {
    final shopName = Db.setting('shop_name', 'TEKFIX');
    final shopAddress = Db.setting('shop_address');
    final shopPhone = Db.setting('shop_phone');
    final shopEmail = Db.setting('shop_email');
    final gstin = Db.setting('gstin');
    final footer = Db.setting('invoice_footer', 'Thank you for your business!');

    if (a4) {
      try {
        final invData = InvoiceData.fromMap(invoice);
        await printA4Invoice(invData, shop: shopInfoFromSettings());
        return;
      } catch (e) {
        debugPrint('[printInvoice] Premium A4 generator notice: $e');
      }
    }

    final items = ((invoice['items'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final total = _d(invoice['total']);
    final subtotal =
        invoice.containsKey('subtotal') ? _d(invoice['subtotal']) : total;
    final discount = _d(invoice['discount']);
    final gstRate = _d(invoice['gstRate']);
    final taxable = gstRate > 0 ? total / (1 + gstRate / 100) : total;
    final gstAmt = total - taxable;
    final cash = _billCash(invoice);
    final upi = _d(invoice['upi']);
    final due = _d(invoice['due']);
    final advance = _d(invoice['serviceAdvanceApplied']);
    final date = _dt(invoice['createdAt']);
    final returned = _isReturned(invoice);

    // Malayalam names need a Unicode font; fall back to the built-in one if offline.
    pw.ThemeData? theme;
    try {
      final base = await PdfGoogleFonts.notoSansMalayalamRegular();
      final bold = await PdfGoogleFonts.notoSansMalayalamBold();
      theme = pw.ThemeData.withFont(base: base, bold: bold);
    } catch (_) {
      theme = null;
    }

    final fs = a4 ? 10.5 : 9.0;

    pw.Widget kv(String k, String v, {bool bold = false, double? size}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(k,
                  style: pw.TextStyle(
                      fontSize: size ?? fs,
                      fontWeight:
                          bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
              pw.Text(v,
                  style: pw.TextStyle(
                      fontSize: size ?? fs,
                      fontWeight:
                          bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
            ],
          ),
        );

    pw.Widget cell(String t,
            {bool bold = false, pw.TextAlign align = pw.TextAlign.left}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.all(4),
          child: pw.Text(t,
              textAlign: align,
              style: pw.TextStyle(
                  fontSize: fs,
                  fontWeight:
                      bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        );

    String lineTitle(Map l) {
      final w = '${l['warranty'] ?? ''}';
      final base = _lineName(l);
      if (w.isEmpty) return base;
      if (w == 'No Warranty') return '$base\nNO WARRANTY';
      DateTime? end;
      if (w.contains('1 Year')) {
        end = DateTime(date.year + 1, date.month, date.day);
      } else if (w.contains('6 Months')) {
        end = DateTime(date.year, date.month + 6, date.day);
      } else if (w.contains('3 Months')) {
        end = DateTime(date.year, date.month + 3, date.day);
      }
      final endStr =
          end != null ? ' (Valid until ${dayFormat.format(end)})' : '';
      return '$base\nWarranty: $w$endStr';
    }

    final brandLogo = brandImageBytes(BrandImage.logo);
    final header = <pw.Widget>[
      if (brandLogo != null)
        pw.Center(
            child: pw.Image(pw.MemoryImage(brandLogo),
                height: a4 ? 50 : 36, fit: pw.BoxFit.contain)),
      pw.Center(
          child: pw.Text(shopName,
              style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold, fontSize: a4 ? 20 : 14))),
      if (shopAddress.isNotEmpty)
        pw.Center(
            child: pw.Text(shopAddress,
                style: pw.TextStyle(fontSize: fs - 1),
                textAlign: pw.TextAlign.center)),
      pw.Center(
          child: pw.Text(
              'Ph: $shopPhone${shopEmail.isEmpty ? '' : '  |  $shopEmail'}',
              style: pw.TextStyle(fontSize: fs - 1),
              textAlign: pw.TextAlign.center)),
      if (gstin.isNotEmpty)
        pw.Center(
            child: pw.Text('GSTIN: $gstin',
                style: pw.TextStyle(fontSize: fs - 1))),
      pw.SizedBox(height: 4),
      pw.Center(
          child: pw.Text(gstRate > 0 ? 'TAX INVOICE' : 'INVOICE',
              style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold, fontSize: fs + 1))),
      if (returned)
        pw.Center(
            child: pw.Text('** RETURNED **',
                style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold, fontSize: fs + 2))),
      pw.Divider(),
      kv('Invoice: ${invoice['invoice']}', dayFormat.format(date)),
      pw.Text('Customer: ${invoice['customerName']}',
          style: pw.TextStyle(fontSize: fs)),
      if ('${invoice['customerPhone'] ?? ''}'.isNotEmpty)
        pw.Text('Phone: ${invoice['customerPhone']}',
            style: pw.TextStyle(fontSize: fs)),
      pw.SizedBox(height: 4),
    ];

    final lines = <pw.Widget>[
      if (a4)
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          columnWidths: {
            0: const pw.FlexColumnWidth(5),
            1: const pw.FixedColumnWidth(36),
            2: const pw.FlexColumnWidth(1.6),
            3: const pw.FlexColumnWidth(1.8),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.grey200),
              children: [
                cell('Item', bold: true),
                cell('Qty', bold: true, align: pw.TextAlign.right),
                cell('Rate', bold: true, align: pw.TextAlign.right),
                cell('Amount', bold: true, align: pw.TextAlign.right),
              ],
            ),
            for (final l in items)
              pw.TableRow(children: [
                cell(lineTitle(l)),
                cell('${_i(l['qty'])}', align: pw.TextAlign.right),
                cell(_plain.format(_d(l['price'])), align: pw.TextAlign.right),
                cell(_plain.format(_d(l['price']) * _i(l['qty'])),
                    align: pw.TextAlign.right),
              ]),
          ],
        )
      else ...[
        pw.Divider(),
        for (final l in items) ...[
          pw.Text(lineTitle(l),
              style:
                  pw.TextStyle(fontSize: fs, fontWeight: pw.FontWeight.bold)),
          kv('${_i(l['qty'])} x ${_plain.format(_d(l['price']))}',
              _plain.format(_d(l['price']) * _i(l['qty']))),
        ],
        pw.Divider(),
      ],
    ];

    final totals = <pw.Widget>[
      pw.SizedBox(height: 6),
      if (discount > 0) kv('Subtotal', _pdfMoney(subtotal)),
      if (discount > 0) kv('Discount', '- ${_pdfMoney(discount)}'),
      if (gstRate > 0) kv('Taxable value', _pdfMoney(taxable)),
      if (gstRate > 0)
        kv('GST @ ${gstRate.toStringAsFixed(gstRate == gstRate.roundToDouble() ? 0 : 1)}% (incl.)',
            _pdfMoney(gstAmt)),
      pw.Divider(),
      kv('TOTAL', _pdfMoney(total), bold: true, size: fs + 2),
      pw.SizedBox(height: 2),
      if (advance > 0) kv('Advance received', _pdfMoney(advance)),
      if (cash > 0) kv('Paid (Cash)', _pdfMoney(cash)),
      if (upi > 0) kv('Paid (UPI/Card)', _pdfMoney(upi)),
      if (due > 0) kv('BALANCE DUE', _pdfMoney(due), bold: true),
      pw.Divider(),
      if ('${invoice['note'] ?? ''}'.trim().isNotEmpty) ...[
        pw.Text('NOTE: ${'${invoice['note']}'.trim()}',
            style: pw.TextStyle(fontSize: fs - 1)),
        pw.SizedBox(height: 4),
      ],
      pw.Center(
          child: pw.Text(footer,
              style: pw.TextStyle(fontSize: fs - 1),
              textAlign: pw.TextAlign.center)),
    ];

    final doc = pw.Document(theme: theme);
    if (a4) {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(28),
          build: (pw.Context ctx) => [...header, ...lines, ...totals],
        ),
      );
    } else {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.roll80,
          margin: const pw.EdgeInsets.all(8),
          build: (pw.Context ctx) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [...header, ...lines, ...totals],
          ),
        ),
      );
    }

    await Printing.layoutPdf(
        name: '${invoice['invoice']}',
        onLayout: (PdfPageFormat format) async => doc.save());
  } catch (e) {
    if (context.mounted) {
      toast(context, 'പ്രിന്റ് പരാജയപ്പെട്ടു: $e', error: true);
    }
  }
}

/// Past service jobs (brand/model suggestions learn from them).
Iterable<Map> _jobMaps() => Db.services.values.whereType<Map>();

String _waNumber(String phone) {
  final clean = phone.replaceAll(RegExp(r'\D'), '');
  return clean.length == 10 ? '91$clean' : clean;
}

Future<void> _openWhatsApp(
    BuildContext context, String phone, String message) async {
  final number = _waNumber(phone);
  if (number.isEmpty) {
    toast(context, 'ഫോൺ നമ്പർ ഇല്ല', error: true);
    return;
  }
  try {
    // WhatsApp Business on Android, the WhatsApp app on PC.
    final ok = await ReminderService.instance.sendWhatsApp(number, message);
    if (!ok && context.mounted) {
      toast(context, 'WhatsApp തുറക്കാൻ പറ്റിയില്ല', error: true);
    }
  } catch (_) {
    if (context.mounted) {
      toast(context, 'WhatsApp തുറക്കാൻ പറ്റിയില്ല', error: true);
    }
  }
}

/// Branded TEKFIX DIGITAL invoice message (lib/pos/whatsapp_invoice_message.dart).
/// Reads the stored invoice only; totals and payments are never recalculated.
Future<void> sendInvoiceWhatsApp(BuildContext context, Map invoice) async {
  var phone = '${invoice['customerPhone'] ?? ''}';
  // Bills sent later from history may have no phone saved on the bill:
  // use the linked customer's phone, else ask for it.
  if (waPhoneNumber(phone).isEmpty) {
    final pk = Db.billPartyKey(_m(invoice));
    phone = pk == null ? '' : '${_m(Db.parties.get(pk))['phone'] ?? ''}';
  }
  if (waPhoneNumber(phone).isEmpty) {
    final ctrl = TextEditingController();
    phone = await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(
                '${invoice['customerName'] ?? 'Customer'} — ഫോൺ നമ്പർ'),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.phone,
              decoration:
                  const InputDecoration(hintText: '10 അക്ക മൊബൈൽ നമ്പർ'),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(c, ctrl.text.trim()),
                  child: const Text('Send')),
            ],
          ),
        ) ??
        '';
    if (!context.mounted || phone.isEmpty) return;
  }
  // Text, then the A4 invoice PDF in the same chat.
  Uint8List? pdf;
  try {
    pdf = await buildInvoicePdf(InvoiceData.fromMap(invoice),
        shop: shopInfoFromSettings());
  } catch (_) {}
  // The PDF has the bill details, so its text is only the links.
  // After-Sales Follow-ups -> Settings -> Google review URL
  final reviewUrl = Db.setting('google_review_url');
  final msg = pdf == null
      ? buildWhatsAppInvoiceMessage(invoice, reviewUrl: reviewUrl)
      : buildWhatsAppPdfCaption(reviewUrl: reviewUrl);
  final r = await sendWhatsAppTextThenPdf(
      phone, msg, pdf, 'Invoice_${invoice['invoice'] ?? 'bill'}.pdf');
  if (!context.mounted) return;
  if (!r.ok) {
    toast(context, 'ശരിയായ ഫോൺ നമ്പർ അല്ല / WhatsApp തുറക്കാൻ പറ്റിയില്ല',
        error: true);
  } else if (r.paste) {
    toast(context,
        'WhatsApp: മെസ്സേജ് Send ചെയ്ത ശേഷം Ctrl+V അമർത്തി Bill PDF-ഉം Send ചെയ്യുക');
  }
}

Future<void> sendDueReminder(BuildContext context, Map party) async {
  final phone = '${party['phone'] ?? ''}';
  if (_waNumber(phone).isEmpty) {
    toast(context, 'ഫോൺ നമ്പർ ഇല്ല', error: true);
    return;
  }
  final msg = ReminderService.instance.buildReminderMessage(
      customerName: '${party['name'] ?? ''}', balance: _d(party['balance']));
  if (!await ReminderService.instance.sendWhatsApp(phone, msg) &&
      context.mounted) {
    toast(context, 'WhatsApp Business തുറക്കാൻ പറ്റിയില്ല', error: true);
  }
}
