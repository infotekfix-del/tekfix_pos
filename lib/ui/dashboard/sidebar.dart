import 'package:flutter/material.dart';
import '../../auth/auth_controller.dart';
import 'dashboard_tokens.dart';

// The sidebar stays dark beside the light pages.
const _bg = Color(0xFF1E1A17);
const _hover = Color(0xFF2B2622);
const _line = Color(0xFF38322C);
const _selected = Color(0xFF4A2814);
const _accent = Color(0xFFF7A468);
const _text = Color(0xFFD6CEC5);
const _muted = Color(0xFFA0968B);

/// Left sidebar (v2): grouped sections (Sales, Inventory & Service, Finance,
/// People, System), subtle active state with an accent bar, badge counts.
class TekSidebar extends StatelessWidget {
  final String activeItem;
  final ValueChanged<String>? onItemSelected;
  final int pendingAttendanceCount;
  final int pendingOrdersCount;
  final int overdueRemindersCount;

  const TekSidebar({
    super.key,
    this.activeItem = 'Dashboard',
    this.onItemSelected,
    this.pendingAttendanceCount = 0,
    this.pendingOrdersCount = 0,
    this.overdueRemindersCount = 0,
  });

  bool _isActive(String label) {
    if (label == 'Settings & Print') {
      return activeItem == 'Settings & Print' ||
          activeItem == 'System Settings';
    }
    return activeItem == label;
  }

  Widget _item(String label, IconData icon,
      {int badgeCount = 0, Color badgeColor = const Color(0xFFE8D05A)}) {
    return _buildNavItem(
      label: label,
      icon: icon,
      isActive: _isActive(label),
      badgeCount: badgeCount,
      badgeColor: badgeColor,
      onTap: () => onItemSelected?.call(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = AuthController.instance.isOwner;
    return Container(
      width: 248,
      decoration: const BoxDecoration(
        color: _bg,
        border: Border(
          right: BorderSide(color: _line, width: 1),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            child: Row(
              children: [
                Image.asset('assets/app_icon.png', width: 36, height: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'TekFix ERP',
                        style: DashboardTypography.inter(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // 2. Navigation, grouped by what the shop does
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              children: [
                _item('Dashboard', Icons.dashboard_rounded),

                _buildSectionHeader('Sales'),
                _item('Sale / POS', Icons.point_of_sale_rounded),
                _item('Daily Sales & EOD', Icons.receipt_long_rounded),
                _item('Customer Returns', Icons.assignment_return_rounded),

                _buildSectionHeader('Stock and service'),
                _item('Items / Stock', Icons.inventory_2_rounded),
                _item('Spares', Icons.build_circle_rounded),
                _item('Purchase Bills', Icons.description_rounded),
                if (isOwner) _item('Vendor Return', Icons.swap_horiz_rounded),
                _item('Services / Repairs', Icons.build_circle_rounded),
                _item('After-Sales Follow-ups', Icons.mark_chat_read_rounded),

                _buildSectionHeader('Money'),
                _item(
                  'Payment Reminders',
                  Icons.notification_important_rounded,
                  badgeCount: overdueRemindersCount,
                  badgeColor: const Color(0xFFEE8078),
                ),
                _item('Expenses', Icons.payments_rounded),
                _item('Daily Rent Ledger', Icons.calendar_today_rounded),
                _item('Owner Salary & Drawings', Icons.account_circle_rounded),
                if (isOwner) _item('Profit & Loss', Icons.insights_rounded),

                _buildSectionHeader('People'),
                _item('Customer Management', Icons.groups_rounded),
                // Offers to customers by WhatsApp (owner only; opens the CRM
                // offers screen registered as 'Customer Offers (WhatsApp)').
                if (isOwner)
                  _item('Customer Offers (WhatsApp)', Icons.campaign_rounded),
                _item(
                  'Staff Management',
                  Icons.badge_rounded,
                  badgeCount: pendingAttendanceCount,
                ),
                // Staff screens that were only in the old menu (owner only).
                if (isOwner) ...[
                  _item('Attendance Approvals', Icons.fact_check_rounded,
                      badgeCount: pendingAttendanceCount),
                  _item('Staff Live Tracking', Icons.monitor_heart_rounded),
                  _item('Staff Logins', Icons.manage_accounts_rounded),
                  _item('Staff Orders', Icons.shopping_basket_rounded),
                ],

                _buildSectionHeader('System'),
                _item('Settings & Print', Icons.settings_rounded),
                _item('Backup & Sync', Icons.cloud_sync_rounded),
                _item('Audit / Change History', Icons.history_rounded),
                _item('App Updates & Releases', Icons.system_update_rounded),
                // Trusted Devices menu removed (owner decision 2026-11-18): device gate is off server-side.
              ],
            ),
          ),

          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: _line, width: 1),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Tekfix Digital',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DashboardTypography.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: _muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 18, 12, 6),
      child: Text(
        title,
        style: DashboardTypography.inter(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: _muted,
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required String label,
    required IconData icon,
    required bool isActive,
    required VoidCallback onTap,
    int badgeCount = 0,
    Color badgeColor = const Color(0xFFE8D05A),
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          hoverColor: _hover,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: isActive ? _selected : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 3,
                  height: isActive ? 18 : 0,
                  margin: const EdgeInsets.only(right: 9),
                  decoration: BoxDecoration(
                    color: _accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Icon(
                  icon,
                  size: 18,
                  color: isActive
                      ? _accent
                      : _muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DashboardTypography.inter(
                      fontSize: 13.5,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                      color: isActive
                          ? Colors.white
                          : _text,
                    ),
                  ),
                ),
                if (badgeCount > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      badgeCount > 99 ? '99+' : badgeCount.toString(),
                      style: DashboardTypography.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: badgeColor,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
