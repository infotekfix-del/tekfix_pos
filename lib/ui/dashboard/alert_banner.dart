import 'package:flutter/material.dart';
import 'dashboard_tokens.dart';

/// Shown to the owner while staff attendance is waiting for approval.
class TekAlertBanner extends StatelessWidget {
  final int pendingCount;
  final VoidCallback onReview;

  const TekAlertBanner({
    super.key,
    required this.pendingCount,
    required this.onReview,
  });

  @override
  Widget build(BuildContext context) {
    if (pendingCount <= 0) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: DashboardColors.panel(borderColor: DashboardColors.caution),
      child: Row(children: [
        Expanded(
          child: Text(
            '$pendingCount ഹാജർ അംഗീകരിക്കാനുണ്ട്',
            style: DashboardTypography.malayalam(
                fontSize: 14, color: DashboardColors.textLight),
          ),
        ),
        TextButton(onPressed: onReview, child: const Text('നോക്കുക')),
      ]),
    );
  }
}
