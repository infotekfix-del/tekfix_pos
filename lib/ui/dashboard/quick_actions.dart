import 'package:flutter/material.dart';
import '../../compat/model_finder.dart';
import 'dashboard_tokens.dart';
import 'quick_calculator.dart';

/// Shortcut buttons on the dashboard. Actions left null are not shown.
class TekQuickActionsGrid extends StatelessWidget {
  final VoidCallback onAddItem;
  final VoidCallback onServiceRequest;
  final VoidCallback onAddCustomer;
  final VoidCallback onViewReports;
  final VoidCallback onOpenSettings;
  final VoidCallback? onAddExpense;
  final VoidCallback? onDailyRent;
  final VoidCallback? onOwnerWithdrawal;
  final VoidCallback? onVendorReturn;

  const TekQuickActionsGrid({
    super.key,
    required this.onAddItem,
    required this.onServiceRequest,
    required this.onAddCustomer,
    required this.onViewReports,
    required this.onOpenSettings,
    this.onAddExpense,
    this.onDailyRent,
    this.onOwnerWithdrawal,
    this.onVendorReturn,
  });

  @override
  Widget build(BuildContext context) {
    final actions = <(String, IconData, VoidCallback?)>[
      ('ഐറ്റം ചേർക്കുക', Icons.add_box_outlined, onAddItem),
      ('ചെലവ് ചേർക്കുക', Icons.receipt_long_outlined, onAddExpense),
      ('സർവീസ് എടുക്കുക', Icons.build_outlined, onServiceRequest),
      ('കസ്റ്റമർ ചേർക്കുക', Icons.person_add_alt_outlined, onAddCustomer),
      ('കട വാടക', Icons.storefront_outlined, onDailyRent),
      ('ഉടമ എടുത്ത പണം', Icons.payments_outlined, onOwnerWithdrawal),
      ('വെണ്ടർ റിട്ടേൺ', Icons.swap_horiz, onVendorReturn),
      (
        'മോഡൽ ഫൈൻഡർ',
        Icons.phone_android,
        () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const ModelFinderScreen()))
      ),
      (
        'കാൽക്കുലേറ്റർ',
        Icons.calculate_outlined,
        () => showQuickCalculator(context)
      ),
      ('റിപ്പോർട്ടുകൾ', Icons.bar_chart, onViewReports),
      ('സെറ്റിംഗ്സ്', Icons.settings_outlined, onOpenSettings),
    ];

    return LayoutBuilder(builder: (context, box) {
      final perRow = box.maxWidth >= 1000 ? 5 : (box.maxWidth >= 600 ? 4 : 2);
      final width = (box.maxWidth - 8 * (perRow - 1)) / perRow;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (label, icon, onTap) in actions)
          if (onTap != null)
            SizedBox(
              width: width.floorToDouble(),
              child: OutlinedButton.icon(
                onPressed: onTap,
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: Icon(icon, size: 18, color: DashboardColors.textMuted),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: DashboardTypography.malayalam(
                        fontSize: 13, color: DashboardColors.textLight),
                  ),
                ),
              ),
            ),
      ]);
    });
  }
}
