import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../../main.dart' show Db, rs;
import '../../utils/tek_helpers.dart';
import 'dashboard_tokens.dart';

/// Open repair jobs by stage, and what is still to be collected on them.
class TekServiceSummary extends StatelessWidget {
  final Function(String filter)? onSelectFilter;

  const TekServiceSummary({super.key, this.onSelectFilter});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: Db.services.listenable(),
      builder: (context, Box box, _) {
        final jobs = entriesOf(box).map((e) => e.value).toList();

        final now = DateTime.now();
        int newTodayCount = 0;
        int inProgressCount = 0;
        int readyCount = 0;
        double pendingPaymentsTotal = 0;

        for (final j in jobs) {
          final dt = tekDt(j['createdAt'] ?? j['receivedAt']).toLocal();
          if (dt.year == now.year &&
              dt.month == now.month &&
              dt.day == now.day) {
            newTodayCount++;
          }

          final status = '${j['status'] ?? ''}';
          if (status == 'In Progress' ||
              status == 'Diagnosing' ||
              status == 'Received' ||
              status == 'Waiting for Parts') {
            inProgressCount++;
          } else if (status == 'Ready') {
            readyCount++;
          }

          if (j['billCreated'] != true && status != 'Cancelled') {
            final finalAmt = tekD(j['finalAmount']);
            final adv = tekD(j['advance']);
            final bal = (finalAmt - adv).clamp(0, double.infinity).toDouble();
            pendingPaymentsTotal += bal;
          }
        }

        final rows = [
          ('ഇന്ന് കിട്ടിയത്', '$newTodayCount', 'Today'),
          ('പണി നടക്കുന്നു', '$inProgressCount', 'Active'),
          ('കൊടുക്കാൻ റെഡി', '$readyCount', 'Ready'),
          ('കിട്ടാനുള്ള പണം', rs(pendingPaymentsTotal), 'Unpaid'),
        ];

        return Container(
          decoration: DashboardColors.panel(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Text(
                  'സർവീസ്',
                  style: DashboardTypography.malayalam(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: DashboardColors.textLight,
                  ),
                ),
              ),
              for (final (label, value, filter) in rows) ...[
                const Divider(height: 1),
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: () => onSelectFilter?.call(filter),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 13),
                      child: Row(children: [
                        Expanded(
                          child: Text(label,
                              style: DashboardTypography.malayalam(
                                  fontSize: 13.5)),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          value,
                          style: DashboardTypography.poppins(
                              fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                      ]),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
