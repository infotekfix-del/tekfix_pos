import 'package:tekfix_erp_pos/theme/tek_tokens.dart';
import 'package:flutter/material.dart';
import 'dashboard_tokens.dart';

/// Top navigation bar for TekFix ERP.
/// Contains rounded search field (Ctrl + K), notification bell with red count badge,
/// and user avatar with "Tekfix" and dropdown.
class TekTopBar extends StatelessWidget {
  final VoidCallback? onSearchTap;
  final VoidCallback? onNotificationsTap;
  final VoidCallback? onProfileTap;
  final VoidCallback? onSignOut;
  final VoidCallback? onMenuTap;
  final int unreadNotificationsCount;
  final String userName;
  final String shopName;
  final bool showMenuButton;

  const TekTopBar({
    super.key,
    this.onSearchTap,
    this.onNotificationsTap,
    this.onProfileTap,
    this.onSignOut,
    this.onMenuTap,
    this.unreadNotificationsCount = 0,
    this.userName = 'Tekfix',
    this.shopName = 'Irumbuzhi, Kerala',
    this.showMenuButton = false,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isCompact = screenWidth < 500;
    final isUltraCompact = screenWidth < 400;

    return Container(
      height: 68,
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 20),
      decoration: const BoxDecoration(
        color: DashboardColors.bg,
        border: Border(
          bottom: BorderSide(
            color: DashboardColors.border,
            width: 1.0,
          ),
        ),
      ),
      child: Row(
        children: [
          // Mobile Menu Button (if visible)
          if (showMenuButton) ...[
            IconButton(
              tooltip: 'Open Menu',
              icon:
                  const Icon(Icons.menu_rounded, color: TekColors.textPrimary, size: 24),
              onPressed: onMenuTap,
            ),
            const SizedBox(width: 8),
          ],

          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: onSearchTap,
                    child: Container(
                      height: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                        color: DashboardColors.surfaceAlt,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: DashboardColors.border,
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.search_rounded,
                            size: 19,
                            color: Color(0xFF6B6157),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'തിരയുക: ഐറ്റം, കസ്റ്റമർ, ബിൽ',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DashboardTypography.inter(
                                fontSize: 13,
                                color: const Color(0xFF6B6157),
                              ),
                            ),
                          ),
                          if (!isCompact)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: DashboardColors.border,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Ctrl + K',
                                style: DashboardTypography.inter(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: DashboardColors.textMuted,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(width: 16),

          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: onNotificationsTap,
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: DashboardColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: DashboardColors.border,
                    width: 1.0,
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(
                      Icons.notifications_none_rounded,
                      color: TekColors.textPrimary,
                      size: 21,
                    ),
                    if (unreadNotificationsCount > 0)
                      Positioned(
                        top: 7,
                        right: 7,
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: const BoxDecoration(
                            color: DashboardColors.negative,
                            shape: BoxShape.circle,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 9,
                            minHeight: 9,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(width: 16),

          PopupMenuButton<String>(
            tooltip: 'Profile Options',
            color: DashboardColors.surfaceAlt,
            elevation: 0,
            offset: const Offset(0, 52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
              side: const BorderSide(color: DashboardColors.border),
            ),
            onSelected: (val) {
              if (val == 'signout') {
                onSignOut?.call();
              } else {
                onProfileTap?.call();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                enabled: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      userName,
                      style: DashboardTypography.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: TekColors.textPrimary,
                      ),
                    ),
                    Text(
                      shopName,
                      style: DashboardTypography.inter(
                        fontSize: 11,
                        color: DashboardColors.accent,
                      ),
                    ),
                    const Divider(color: DashboardColors.border),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'profile',
                child: Row(
                  children: [
                    const Icon(Icons.person_outline_rounded,
                        size: 18, color: TekColors.textSecondary),
                    const SizedBox(width: 10),
                    Text('Shop details',
                        style: DashboardTypography.inter(fontSize: 13)),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'signout',
                child: Row(
                  children: [
                    const Icon(Icons.logout_rounded,
                        size: 18, color: DashboardColors.negative),
                    const SizedBox(width: 10),
                    Text('Sign Out',
                        style: DashboardTypography.inter(
                            fontSize: 13, color: DashboardColors.negative)),
                  ],
                ),
              ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: DashboardColors.surfaceAlt,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: DashboardColors.border,
                  width: 1.0,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.person_outline,
                      size: 20, color: DashboardColors.textMuted),
                  if (!isUltraCompact) ...[
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 90),
                      child: Text(
                        userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DashboardTypography.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: TekColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: Color(0xFF6B6157),
                      size: 18,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
