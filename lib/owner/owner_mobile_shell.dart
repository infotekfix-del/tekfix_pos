// ============================================================================
// TEKFIX ERP - OWNER PHONE APP
// When the owner signs in on an Android phone: a phone-first layout with
//  * bottom bar: Home, Sales, Service, Credit, ☰ Menu
//  * ☰ side menu: every option (phone work + all PC screens, grouped, with
//    search), sign out
//  * Home: today's figures, things waiting for approval, quick work tiles.
// The owner can bill (no attendance check-in) and do everything staff can.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../attendance/attendance_models.dart';
import '../attendance/attendance_service.dart';
import '../attendance/owner_attendance_approvals_view.dart';
import '../auth/auth_controller.dart';
import '../expenses/add_expense_dialog.dart';
import '../main.dart' show AppModule, Db, NavCategory, ReportsView, StaffView;
import '../notifications/notification_service.dart';
import '../notifications/tek_notification_panel.dart';
import '../orders/owner_orders_view.dart';
import '../orders/staff_orders_screen.dart';
import '../pos/staff_pos_screen.dart';
import '../recharge/owner_recharge_requests.dart';
import '../recharge/quick_recharge_dialog.dart';
import '../recharge/staff_recharge_requests.dart';
import '../ui/stable_stream_builder.dart';
import '../repairs/staff_job_sheet_screen.dart';
import '../repairs/staff_repairs_screen.dart';
import '../staff/staff_credit_screen.dart';
import '../staff/staff_price_lookup.dart';
import '../staff/staff_ui.dart';
import '../sync/sync_engine.dart';
import '../theme/tek_tokens.dart';
import '../update/forced_update_gate.dart';
import 'owner_today.dart';

/// Malayalam names shown under the PC screen names in the menu.
const kOwnerMenuMl = <String, String>{
  'Sale / POS': 'PC ബില്ലിംഗ്',
  'Daily Sales & EOD': 'ദിവസ വിൽപ്പന & ക്ലോസിംഗ്',
  'Quick Recharge': 'റീചാർജ് കണക്കുകൾ',
  'Items / Stock': 'ഐറ്റങ്ങൾ / സ്റ്റോക്ക്',
  'Services / Repairs': 'സർവീസ് / റിപ്പയർ (PC)',
  'Customer Returns': 'റിട്ടേൺ',
  'Purchase Bills': 'പർച്ചേസ് ബില്ലുകൾ',
  'Vendor Return': 'വെണ്ടർ റിട്ടേൺ',
  'Spares': 'സ്പെയർ പാർട്ട്സ് / വെണ്ടേഴ്സ്',
  'Expenses': 'ചെലവുകൾ',
  'Daily Rent Ledger': 'ദിവസ വാടക',
  'Owner Salary & Drawings': 'ഉടമയുടെ ശമ്പളം / എടുത്തത്',
  'Purchase & Expense': 'പർച്ചേസ് & ചെലവ്',
  'Parties': 'കസ്റ്റമർ / സപ്ലയർ',
  'Cash & Bank': 'ക്യാഷ് & ബാങ്ക്',
  'Reports': 'റിപ്പോർട്ടുകൾ',
  'Profit & Loss': 'ലാഭ നഷ്ടം',
  'Staff & Attendance': 'സ്റ്റാഫ് & ഹാജർ, ശമ്പളം',
  'Attendance Approvals': 'ഹാജർ അനുമതി',
  'Attendance Dashboard': 'ഹാജർ ഡാഷ്ബോർഡ്',
  'Staff Live Tracking': 'സ്റ്റാഫ് ലൈവ്',
  'Staff Logins': 'സ്റ്റാഫ് ലോഗിനുകൾ',
  'Staff Orders': 'ഓർഡറുകൾ',
  'Payment Reminders': 'ബാക്കി ഓർമ്മപ്പെടുത്തൽ',
  'After-Sales Follow-ups': 'ഫോളോ-അപ്പ്',
  'Customer Offers (WhatsApp)': 'ഓഫറുകൾ (WhatsApp)',
  'Customer CRM Tools': 'CRM ടൂളുകൾ',
  'App Updates & Releases': 'ആപ്പ് അപ്ഡേറ്റ്',
  'Backup & Sync': 'ബാക്കപ്പ് & സിങ്ക്',
  'Audit / Change History': 'മാറ്റങ്ങളുടെ ചരിത്രം',
  'Settings & Print': 'സെറ്റിംഗ്സ് & പ്രിന്റ്',
};

const kOwnerSectionMl = <String, String>{
  'Core POS & Operations': 'വിൽപ്പന & പ്രവർത്തനം',
  'Finance & Accounts': 'പണം & കണക്ക്',
  'Staff Management': 'സ്റ്റാഫ്',
  'Customer Management': 'കസ്റ്റമർ',
  'Settings & System': 'സെറ്റിംഗ്സ്',
};

/// One line in the ☰ menu.
class OwnerMenuEntry {
  final String key;
  final String title; // Malayalam
  final String subtitle; // English
  final IconData icon;
  final VoidCallback onTap;
  const OwnerMenuEntry(this.key, this.title, this.subtitle, this.icon, this.onTap);

  bool matches(String q) {
    final s = q.trim().toLowerCase();
    return s.isEmpty ||
        title.toLowerCase().contains(s) ||
        subtitle.toLowerCase().contains(s);
  }
}

class OwnerMobileShell extends StatefulWidget {
  final List<NavCategory> categories;
  const OwnerMobileShell({super.key, required this.categories});

  @override
  State<OwnerMobileShell> createState() => _OwnerMobileShellState();
}

class _OwnerMobileShellState extends State<OwnerMobileShell> {
  final _scaffold = GlobalKey<ScaffoldState>();
  static const _tabHome = 0, _tabSales = 1, _tabService = 2, _tabCredit = 3;
  int _tab = _tabHome;
  final Set<int> _visited = {_tabHome};

  AuthController get _auth => context.read<AuthController>();
  String get _shopId => _auth.shopId;
  String get _uid => _auth.uid;
  String get _name => _auth.name.isEmpty ? 'Owner' : _auth.name;

  @override
  void initState() {
    super.initState();
    // Owner phones also get the "new update" notification.
    enableUpdateNotifications();
  }

  void _go(int tab) => setState(() {
        _tab = tab;
        _visited.add(tab);
      });

  void openMenu() => _scaffold.currentState?.openDrawer();

  void _push(String title, Widget page, {bool bar = true}) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => bar
          ? Scaffold(
              backgroundColor: TekColors.bgMain,
              appBar: AppBar(
                backgroundColor: TekColors.bgMain,
                foregroundColor: TekColors.textPrimary,
                title: Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              body: page,
            )
          : page,
    ));
  }

  void newJobSheet() => StaffJobSheetScreen.open(context, _name)
      .then((job) => job != null && mounted ? _go(_tabService) : null);
  void recharge() => QuickRechargeDialog.show(context);
  void addExpense() => AddExpenseDialog.show(context);
  void priceCheck() =>
      _push('', StaffPriceLookupScreen(shopId: _shopId, asPage: true), bar: false);
  void orders() => _push('ഓർഡറുകൾ', OwnerOrdersView(shopId: _shopId));
  void placeOrder() => _push('ഓർഡർ ചെയ്യുക',
      StaffOrdersScreen(shopId: _shopId, staffId: _uid, staffName: _name));
  void staff() => _push('സ്റ്റാഫ്', const StaffView());
  void reports() => _push('റിപ്പോർട്ടുകൾ', const ReportsView());
  void attendanceApprovals() =>
      _push('ഹാജർ അനുമതി', OwnerAttendanceApprovalsView(shopId: _shopId));
  void staffRecharges() => showDialog(
      context: context,
      builder: (_) => StaffRechargeRequestsDialog(shopId: _shopId));

  /// Everything in the ☰ menu: phone work first, then every PC screen.
  List<(String, List<OwnerMenuEntry>)> menuSections() {
    void close(VoidCallback f) {
      Navigator.of(context).pop(); // drawer
      f();
    }

    final phone = <OwnerMenuEntry>[
      OwnerMenuEntry('m-sale', 'പുതിയ ബിൽ', 'New sale',
          Icons.point_of_sale_rounded, () => close(() => _go(_tabSales))),
      OwnerMenuEntry('m-job', 'ജോബ് ഷീറ്റ്', 'New service job',
          Icons.add_to_home_screen_rounded, () => close(newJobSheet)),
      OwnerMenuEntry('m-recharge', 'റീചാർജ്', 'Quick recharge',
          Icons.bolt_rounded, () => close(recharge)),
      OwnerMenuEntry('m-credit', 'കടം', 'Credit',
          Icons.menu_book_rounded, () => close(() => _go(_tabCredit))),
      OwnerMenuEntry('m-expense', 'ചെലവ് ചേർക്കുക', 'Add expense',
          Icons.receipt_long_rounded, () => close(addExpense)),
      OwnerMenuEntry('m-price', 'വില നോക്കുക', 'Price check',
          Icons.sell_rounded, () => close(priceCheck)),
      OwnerMenuEntry('m-order', 'ഓർഡർ ചെയ്യുക', 'Place an order',
          Icons.shopping_bag_rounded, () => close(placeOrder)),
    ];
    final out = <(String, List<OwnerMenuEntry>)>[('ജോലികൾ (Phone)', phone)];
    for (final c in widget.categories) {
      final items = <OwnerMenuEntry>[
        for (final AppModule m in c.items)
          if (m.label != 'Home')
            OwnerMenuEntry(
              'm-${m.label}',
              kOwnerMenuMl[m.label] ?? m.label,
              m.label,
              m.icon,
              () => close(() => _push(kOwnerMenuMl[m.label] ?? m.label, m.view)),
            ),
      ];
      if (items.isNotEmpty) {
        out.add(('${kOwnerSectionMl[c.title] ?? c.title} (${c.title})', items));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    const nav = [
      (_tabHome, Icons.home_rounded, 'ഹോം'),
      (_tabSales, Icons.point_of_sale_rounded, 'സെയിൽസ്'),
      (_tabService, Icons.build_circle_rounded, 'സർവീസ്'),
      (_tabCredit, Icons.menu_book_rounded, 'കടം'),
      (-1, Icons.menu_rounded, 'മെനു'),
    ];
    return Scaffold(
      key: _scaffold,
      backgroundColor: TekColors.bgMain,
      drawer: _OwnerMenu(
        name: _name,
        shopId: _shopId,
        sections: menuSections,
        onSignOut: () async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('സൈൻ ഔട്ട് ചെയ്യണോ?'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('വേണ്ട')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('സൈൻ ഔട്ട്')),
              ],
            ),
          );
          if (ok == true && mounted) await _auth.signOut();
        },
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          _OwnerHomeScreen(shell: this),
          _visited.contains(_tabSales)
              ? StaffPosScreen(
                  shopId: _shopId,
                  staffId: _uid,
                  staffName: _name,
                  ownerMode: true,
                  onNavigateToAttendance: () => _go(_tabHome),
                )
              : const SizedBox.shrink(),
          _visited.contains(_tabService)
              ? StaffRepairsScreen(
                  shopId: _shopId, staffId: _uid, staffName: _name)
              : const SizedBox.shrink(),
          _visited.contains(_tabCredit)
              ? StaffCreditScreen(
                  shopId: _shopId,
                  staffId: _uid,
                  staffName: _name,
                  onOpenSales: () => _go(_tabSales),
                  onOpenReminders: () => _push(
                      'ബാക്കി ഓർമ്മപ്പെടുത്തൽ',
                      widget.categories
                          .expand((c) => c.items)
                          .firstWhere((m) => m.label == 'Payment Reminders')
                          .view),
                )
              : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Container(
            height: 64,
            decoration: BoxDecoration(
              color: TekColors.bgSecondary.withValues(alpha: 0.98),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: TekColors.border, width: 1.2),
            ),
            child: Row(children: [
              for (final (idx, icon, label) in nav)
                Expanded(
                  child: GestureDetector(
                    key: ValueKey('owner-nav-$idx'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      idx < 0 ? openMenu() : _go(idx);
                    },
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 6),
                        decoration: BoxDecoration(
                          gradient:
                              _tab == idx ? TekColors.primaryGradient : null,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(icon,
                              size: 22,
                              color: _tab == idx
                                  ? Colors.white
                                  : TekColors.textSecondary),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(label,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.2,
                                  fontWeight: _tab == idx
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                                  color: _tab == idx
                                      ? Colors.white
                                      : TekColors.textSecondary,
                                  fontFamilyFallback:
                                      TekTypography.malayalamFallback,
                                )),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------- menu
class _OwnerMenu extends StatefulWidget {
  final String name;
  final String shopId;
  final List<(String, List<OwnerMenuEntry>)> Function() sections;
  final VoidCallback onSignOut;
  const _OwnerMenu({
    required this.name,
    required this.shopId,
    required this.sections,
    required this.onSignOut,
  });

  @override
  State<_OwnerMenu> createState() => _OwnerMenuState();
}

class _OwnerMenuState extends State<_OwnerMenu> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncEngine>();
    final (syncText, syncColor) = switch (sync.state) {
      SyncState.synced => ('സിങ്ക് ആയി ✓', TekColors.success),
      SyncState.syncing => ('സിങ്ക് ചെയ്യുന്നു...', TekColors.info),
      SyncState.offline => ('ഓഫ്‌ലൈൻ', TekColors.warning),
      SyncState.error => ('സിങ്ക് പിശക്', TekColors.error),
    };
    final sections = [
      for (final (title, items) in widget.sections())
        (title, items.where((e) => e.matches(_q)).toList())
    ].where((s) => s.$2.isNotEmpty).toList();

    return Drawer(
      key: const ValueKey('owner-menu'),
      backgroundColor: TekColors.bgMain,
      width: MediaQuery.sizeOf(context).width * 0.86,
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
            child: Row(children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: TekColors.primary,
                child: Text(
                    widget.name.isEmpty ? 'O' : widget.name[0].toUpperCase(),
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: TekColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800)),
                    Text(
                        'ഉടമ • ${widget.shopId.toUpperCase()} • $syncText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: syncColor, fontSize: 12)),
                  ],
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: TextField(
              key: const ValueKey('owner-menu-search'),
              style: staffText,
              onChanged: (v) => setState(() => _q = v),
              decoration: staffInput('മെനുവിൽ തിരയുക (Search)',
                  icon: Icons.search_rounded),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                for (final (title, items) in sections) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
                    child: Text(title,
                        style: const TextStyle(
                            color: TekColors.textMuted,
                            fontSize: 12,
                            fontWeight: FontWeight.w700)),
                  ),
                  for (final e in items)
                    ListTile(
                      key: ValueKey(e.key),
                      dense: true,
                      leading: Icon(e.icon, color: TekColors.primaryLight),
                      title: Text(e.title,
                          style: const TextStyle(
                              color: TekColors.textPrimary,
                              fontWeight: FontWeight.w600)),
                      subtitle: Text(e.subtitle,
                          style: const TextStyle(
                              color: TekColors.textMuted, fontSize: 11.5)),
                      onTap: e.onTap,
                    ),
                ],
                if (sections.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('ഒന്നും കണ്ടില്ല',
                        style: TextStyle(color: TekColors.textMuted)),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: TekColors.border),
          ListTile(
            key: const ValueKey('owner-signout'),
            leading: const Icon(Icons.logout_rounded, color: TekColors.error),
            title: const Text('സൈൻ ഔട്ട്',
                style: TextStyle(color: TekColors.error)),
            onTap: widget.onSignOut,
          ),
        ]),
      ),
    );
  }
}

// --------------------------------------------------------------------- home
class _OwnerHomeScreen extends StatelessWidget {
  final _OwnerMobileShellState shell;
  const _OwnerHomeScreen({required this.shell});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final name = auth.name.isEmpty ? 'Owner' : auth.name;
    return Scaffold(
      backgroundColor: TekColors.bgMain,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            Db.sales.listenable(),
            Db.expenses.listenable(),
            Db.parties.listenable(),
            Db.staff.listenable(),
            Db.bank.listenable(),
          ]),
          builder: (context, _) {
            final t = computeOwnerToday(
              sales: Db.sales.values,
              expenses: Db.expenses.values,
              parties: Db.parties.values,
              staff: Db.staff.values,
              cashInHand: Db.cash,
              bank: Db.bankBalance,
            );
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                // Header: ☰, greeting, bell
                Row(children: [
                  IconButton(
                    key: const ValueKey('owner-menu-button'),
                    onPressed: shell.openMenu,
                    icon: const Icon(Icons.menu_rounded,
                        color: TekColors.textPrimary, size: 28),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('നമസ്കാരം, $name',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: TekColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w800)),
                        Text(
                            DateFormat('EEE, dd MMM yyyy')
                                .format(DateTime.now()),
                            style: const TextStyle(
                                color: TekColors.textMuted, fontSize: 12)),
                      ],
                    ),
                  ),
                  StableStreamBuilder<int>(
                    id: '${auth.shopId}|${auth.uid}',
                    create: () => auth.shopId.isEmpty
                        ? const Stream<int>.empty()
                        : NotificationService.instance
                            .streamUnreadCount(auth.shopId, auth.uid),
                    builder: (context, snap) => IconButton(
                      onPressed: () => TekNotificationPanel.show(context,
                          shopId: auth.shopId, staffId: auth.uid),
                      icon: Badge(
                        isLabelVisible: (snap.data ?? 0) > 0,
                        label: Text('${snap.data ?? 0}'),
                        child: const Icon(Icons.notifications_rounded,
                            color: TekColors.textSecondary),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                _TodayCard(t: t, onCredit: () => shell._go(_OwnerMobileShellState._tabCredit)),
                const SizedBox(height: 14),
                _Approvals(shell: shell),
                const Padding(
                  padding: EdgeInsets.fromLTRB(2, 6, 2, 10),
                  child: Text('ജോലികൾ',
                      style: TextStyle(
                          color: TekColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w800)),
                ),
                _Tiles(shell: shell),
                const SizedBox(height: 14),
                StaffCard(
                  key: const ValueKey('owner-staff-today'),
                  onTap: shell.staff,
                  child: Row(children: [
                    const Icon(Icons.badge_rounded, color: TekColors.info),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                          'ഇന്ന് ഹാജർ: ${t.staffPresent} / ${t.staffTotal} സ്റ്റാഫ്',
                          style: staffText),
                    ),
                    const Icon(Icons.chevron_right_rounded,
                        color: TekColors.textMuted),
                  ]),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  final OwnerToday t;
  final VoidCallback onCredit;
  const _TodayCard({required this.t, required this.onCredit});

  Widget _cell(String label, String value, Color color, {VoidCallback? onTap}) =>
      Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: TekColors.textMuted, fontSize: 11.5)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value,
                      style: TextStyle(
                          color: color,
                          fontSize: 17,
                          fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final change = t.changeVsYesterday;
    return Container(
      key: const ValueKey('owner-today'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: TekColors.heroGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: TekColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('ഇന്നത്തെ വിൽപ്പന',
            style: TextStyle(color: TekColors.textSecondary, fontSize: 13)),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(staffRs(t.sales),
              key: const ValueKey('owner-today-sales'),
              style: const TextStyle(
                  color: TekColors.textPrimary,
                  fontSize: 30,
                  fontWeight: FontWeight.w900)),
          const SizedBox(width: 10),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
                '${t.bills} ബിൽ${change == null ? '' : '  •  $change ഇന്നലെയെക്കാൾ'}',
                style: TextStyle(
                    color: change == null || change.startsWith('+')
                        ? TekColors.success
                        : TekColors.error,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          _cell('Cash കിട്ടിയത്', staffRs(t.cashIn), TekColors.textPrimary),
          _cell('UPI / Card', staffRs(t.upiIn), TekColors.textPrimary),
          _cell('ഇന്ന് കടം', staffRs(t.creditGiven), TekColors.warning),
        ]),
        const Divider(height: 14, color: TekColors.border),
        Row(children: [
          _cell('കൈയിലെ ക്യാഷ്', staffRs(t.cashInHand), TekColors.success),
          _cell('ബാങ്ക്', staffRs(t.bank), TekColors.info),
          _cell('ചെലവ് ഇന്ന്', staffRs(t.expenses), TekColors.error),
        ]),
        const SizedBox(height: 6),
        InkWell(
          key: const ValueKey('owner-receivable'),
          onTap: onCredit,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: TekColors.error.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(children: [
              const Icon(Icons.menu_book_rounded,
                  color: TekColors.error, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    'ആകെ കിട്ടാനുള്ളത് (${t.customersOwing} പേർ)',
                    style: const TextStyle(color: TekColors.textSecondary)),
              ),
              Text(staffRs(t.receivable),
                  style: const TextStyle(
                      color: TekColors.error,
                      fontSize: 16,
                      fontWeight: FontWeight.w800)),
              const Icon(Icons.chevron_right_rounded,
                  color: TekColors.textMuted),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Approvals extends StatelessWidget {
  final _OwnerMobileShellState shell;
  const _Approvals({required this.shell});

  @override
  Widget build(BuildContext context) {
    final shopId = shell._shopId;
    return StableStreamBuilder<List<RechargeRequest>>(
      id: shopId,
      create: () => RechargeRequestStore.instance.watch(shopId, pendingOnly: true),
      builder: (context, rc) => StableStreamBuilder<List<AttendanceRecord>>(
        id: shopId,
        create: () => shopId.isEmpty
            ? const Stream<List<AttendanceRecord>>.empty()
            : AttendanceService.instance.streamPendingApprovals(shopId),
        builder: (context, at) {
          final recharges = rc.data ?? const <RechargeRequest>[];
          final attendance = at.data ?? const <AttendanceRecord>[];
          if (recharges.isEmpty && attendance.isEmpty) {
            return const SizedBox.shrink();
          }
          Widget row(String key, IconData icon, String text, int count,
                  VoidCallback onTap) =>
              ListTile(
                key: ValueKey(key),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: Icon(icon, color: TekColors.warning),
                title: Text(text, style: staffText),
                trailing: Badge(
                  label: Text('$count'),
                  backgroundColor: TekColors.warning,
                  textColor: Colors.black,
                ),
                onTap: onTap,
              );
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: StaffCard(
              key: const ValueKey('owner-approvals'),
              color: TekColors.warning.withValues(alpha: 0.08),
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(left: 4, bottom: 2),
                    child: Text('അനുമതി വേണ്ടവ',
                        style: TextStyle(
                            color: TekColors.warning,
                            fontWeight: FontWeight.w800)),
                  ),
                  if (recharges.isNotEmpty)
                    row(
                        'owner-approve-recharge',
                        Icons.bolt_rounded,
                        'സ്റ്റാഫ് റീചാർജ് (${staffRs(recharges.fold<double>(0, (s, r) => s + r.amount))})',
                        recharges.length,
                        shell.staffRecharges),
                  if (attendance.isNotEmpty)
                    row('owner-approve-attendance', Icons.fact_check_rounded,
                        'ഹാജർ അനുമതി', attendance.length,
                        shell.attendanceApprovals),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Tiles extends StatelessWidget {
  final _OwnerMobileShellState shell;
  const _Tiles({required this.shell});

  @override
  Widget build(BuildContext context) {
    final tiles = [
      ('owner-tile-sale', Icons.point_of_sale_rounded, 'പുതിയ ബിൽ', 'Sale',
          TekColors.primaryLight, () => shell._go(_OwnerMobileShellState._tabSales)),
      ('owner-tile-job', Icons.add_to_home_screen_rounded, 'ജോബ് ഷീറ്റ്',
          'New service', const Color(0xFFA78BFA), shell.newJobSheet),
      ('owner-tile-recharge', Icons.bolt_rounded, 'റീചാർജ്', 'Recharge',
          TekColors.info, shell.recharge),
      ('owner-tile-expense', Icons.receipt_long_rounded, 'ചെലവ്', 'Expense',
          TekColors.error, shell.addExpense),
      ('owner-tile-orders', Icons.shopping_bag_rounded, 'ഓർഡറുകൾ', 'Orders',
          TekColors.warning, shell.orders),
      ('owner-tile-price', Icons.sell_rounded, 'വില നോക്കുക', 'Price',
          TekColors.success, shell.priceCheck),
      ('owner-tile-staff', Icons.badge_rounded, 'സ്റ്റാഫ്', 'Staff & pay',
          const Color(0xFF22D3EE), shell.staff),
      ('owner-tile-reports', Icons.bar_chart_rounded, 'റിപ്പോർട്ട്', 'Reports',
          const Color(0xFFF472B6), shell.reports),
      ('owner-tile-more', Icons.menu_rounded, 'എല്ലാം', 'All options',
          TekColors.textSecondary, shell.openMenu),
    ];
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.0,
      children: [
        for (final (key, icon, ml, en, color, onTap) in tiles)
          Material(
            color: TekColors.bgCard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: TekColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey(key),
              onTap: () {
                HapticFeedback.lightImpact();
                onTap();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: color, size: 22),
                    ),
                    const SizedBox(height: 7),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(ml,
                          maxLines: 1,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: TekColors.textPrimary,
                            fontFamilyFallback: TekTypography.malayalamFallback,
                          )),
                    ),
                    Text(en,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 10.5, color: TekColors.textMuted)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
