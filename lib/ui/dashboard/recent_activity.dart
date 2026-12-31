import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../main.dart' show Db, rs;
import '../../utils/tek_helpers.dart';
import 'dashboard_tokens.dart';

/// Latest bills, stock changes and edits.
class TekRecentActivity extends StatelessWidget {
  final VoidCallback? onViewAll;

  const TekRecentActivity({
    super.key,
    this.onViewAll,
  });

  @override
  Widget build(BuildContext context) {
    final items = <_ActivityItemModel>[];

    for (var i = Db.sales.length - 1; i >= 0 && items.length < 8; i--) {
      final s = tekM(Db.sales.getAt(i));
      final isRet = isSaleReturned(s);
      final inv = s['invoice'] ?? 'INV';
      // Sales store the customer as 'partyName' (older bills: 'customerName').
      final rawCust = '${s['partyName'] ?? s['customerName'] ?? ''}'.trim();
      final cust = rawCust.isEmpty ? 'Walk-in' : rawCust;
      // createdAt is a UTC ISO string — show it in local time.
      final dt = tekDt(s['createdAt']).toLocal();
      final total = tekD(s['total']);
      final due = tekD(s['due']);

      items.add(
        _ActivityItemModel(
          title: '$inv, $cust',
          subtitle: DateFormat('dd MMM yyyy, hh:mm a').format(dt),
          statusLabel: isRet
              ? 'Returned'
              : (due > 0.005 ? 'Credit ${rs(due)}' : 'Paid ${rs(total)}'),
          statusColor: isRet
              ? DashboardColors.negative
              : (due > 0.005
                  ? DashboardColors.caution
                  : DashboardColors.positive),
          date: dt,
        ),
      );
    }

    for (var i = Db.stockMoves.length - 1; i >= 0 && items.length < 12; i--) {
      final sm = tekM(Db.stockMoves.getAt(i));
      final name = sm['itemName'] ?? 'Item';
      final delta = tekI(sm['delta']);
      final dt = tekDt(sm['date']).toLocal();

      items.add(
        _ActivityItemModel(
          title: '$name, Stock ${delta >= 0 ? 'In' : 'Out'}',
          subtitle: DateFormat('dd MMM yyyy, hh:mm a').format(dt),
          statusLabel: delta >= 0 ? '+$delta' : '$delta',
          statusColor: DashboardColors.textLight,
          date: dt,
        ),
      );
    }

    for (var i = Db.audit.length - 1; i >= 0 && items.length < 15; i--) {
      final a = tekM(Db.audit.getAt(i));
      final action = a['action'] ?? 'Action';
      final entity = a['entity'] ?? 'System';
      final dt = tekDt(a['date'] ?? a['timestamp']).toLocal();
      final user = a['user'] ?? 'Owner';
      final status = _auditStatus('$action');

      items.add(
        _ActivityItemModel(
          title: '$action, $entity',
          subtitle: '$user, ${DateFormat('dd MMM yyyy, hh:mm a').format(dt)}',
          statusLabel: status.$1,
          statusColor: status.$2,
          date: dt,
        ),
      );
    }

    items.sort((a, b) => b.date.compareTo(a.date));

    // Drop exact duplicates logged within 2 minutes of each other
    // (e.g. a purchase bill confirmed twice by a double tap).
    final displayItems = <_ActivityItemModel>[];
    for (final it in items) {
      final dup = displayItems.any((d) =>
          d.title == it.title &&
          d.statusLabel == it.statusLabel &&
          d.date.difference(it.date).inSeconds.abs() < 120);
      if (!dup) displayItems.add(it);
      if (displayItems.length >= 6) break;
    }

    return Container(
      decoration: DashboardColors.panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
            child: Row(children: [
              Expanded(
                child: Text(
                  'അവസാനം ചെയ്തത്',
                  style: DashboardTypography.malayalam(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: DashboardColors.textLight,
                  ),
                ),
              ),
              TextButton(
                  onPressed: onViewAll, child: const Text('എല്ലാം കാണുക')),
            ]),
          ),
          if (displayItems.isEmpty) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('ഇതുവരെ ഒന്നുമില്ല',
                  style: DashboardTypography.malayalam(fontSize: 13)),
            ),
          ],
          for (final item in displayItems) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DashboardTypography.inter(fontSize: 13),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DashboardTypography.inter(
                            fontSize: 12, color: DashboardColors.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  item.statusLabel,
                  style: DashboardTypography.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: item.statusColor,
                  ),
                ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActivityItemModel {
  final String title;
  final String subtitle;
  final String statusLabel;
  final Color statusColor;
  final DateTime date;

  _ActivityItemModel({
    required this.title,
    required this.subtitle,
    required this.statusLabel,
    required this.statusColor,
    required this.date,
  });
}

/// Maps an audit action name to a short status label + colour.
(String, Color) _auditStatus(String action) {
  final a = action.toLowerCase();
  if (a.contains('delete') || a.contains('cancel')) {
    return ('Cancelled', DashboardColors.negative);
  }
  if (a.contains('return') || a.contains('refund')) {
    return ('Returned', DashboardColors.negative);
  }
  if (a.contains('confirm') ||
      a.contains('created') ||
      a.contains('paid') ||
      a.contains('received') ||
      a.contains('money in')) {
    return ('Done', DashboardColors.positive);
  }
  if (a.contains('pending') || a.contains('draft')) {
    return ('Pending', DashboardColors.caution);
  }
  return ('Updated', DashboardColors.accent);
}
