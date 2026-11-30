// ============================================================================
// TEKFIX ERP - STAFF SALARY REPORT (all staff, one month)
// Days worked, earned, bonus / deduction, last month's balance, paid and
// what is still to pay (or advance) for every staff member, with totals.
// Copy as text for WhatsApp. Read-only: nothing is changed here.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';

import '../main.dart' show Db, rs, toast;
import '../ui/sync_status_icon.dart' show TekAppBar;
import 'staff_detail_screen.dart';
import 'staff_payroll.dart';

class StaffSalaryReportScreen extends StatefulWidget {
  const StaffSalaryReportScreen({super.key});

  @override
  State<StaffSalaryReportScreen> createState() => _StaffSalaryReportScreenState();
}

class _StaffSalaryReportScreenState extends State<StaffSalaryReportScreen> {
  String _month = payrollMonthKey(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final current = payrollMonthKey(DateTime.now());
    return ValueListenableBuilder(
      valueListenable: Db.staff.listenable(),
      builder: (context, _, __) {
        final staff = <dynamic, Map<String, dynamic>>{
          for (final k in Db.staff.keys)
            if (Db.staff.get(k) is Map) k: Map<String, dynamic>.from(Db.staff.get(k) as Map),
        };
        final rows = salaryReport(staff, _month);
        var earned = 0.0, paid = 0.0, toPay = 0.0, advance = 0.0;
        for (final x in rows) {
          earned += x.p.earned + x.p.adjustments;
          paid += x.p.paid;
          if (x.p.net >= 0) {
            toPay += x.p.net;
          } else {
            advance += -x.p.net;
          }
        }
        return Scaffold(
          appBar: TekAppBar(
            title: const Text('ശമ്പള റിപ്പോർട്ട് (Salary Report)'),
            actions: [
              IconButton(
                key: const ValueKey('salary-report-copy'),
                tooltip: 'Copy report (WhatsApp)',
                icon: const Icon(Icons.copy_rounded),
                onPressed: rows.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(
                            ClipboardData(text: salaryReportText(rows, _month)));
                        if (context.mounted) {
                          toast(context, 'റിപ്പോർട്ട് കോപ്പി ചെയ്തു (Report copied)');
                        }
                      },
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    key: const ValueKey('salary-report-prev'),
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: () => setState(() => _month = shiftMonth(_month, -1)),
                  ),
                  Text(DateFormat('MMMM yyyy').format(monthStart(_month)),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  IconButton(
                    key: const ValueKey('salary-report-next'),
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: _month.compareTo(current) >= 0
                        ? null
                        : () => setState(() => _month = shiftMonth(_month, 1)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _total('ആകെ നേടിയത്', earned, Colors.teal),
                  _total('ആകെ നൽകിയത്', paid, Colors.blueGrey),
                  _total('ഇനി നൽകാനുള്ളത്', toPay, Colors.orange),
                  if (advance > 0) _total('അഡ്വാൻസ് (കിട്ടാനുള്ളത്)', advance, Colors.blue),
                ],
              ),
              const SizedBox(height: 14),
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('ജീവനക്കാരില്ല (No staff)')),
                ),
              for (final x in rows) _row(x),
            ],
          ),
        );
      },
    );
  }

  Widget _total(String label, double v, Color c) => Container(
        width: 170,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.withValues(alpha: 0.5)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 4),
          Text(rs(v), style: TextStyle(color: c, fontSize: 18, fontWeight: FontWeight.w900)),
        ]),
      );

  Widget _row(SalaryReportRow x) {
    final p = x.p;
    final due = p.net;
    return Card(
      child: InkWell(
        key: ValueKey('salary-report-row-${x.staffKey}'),
        onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => StaffDetailScreen(staffKey: x.staffKey))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text(x.name,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                ),
                Text(rs(due.abs()),
                    style: TextStyle(
                        color: due >= 0 ? Colors.orange : Colors.blue,
                        fontWeight: FontWeight.w900,
                        fontSize: 16)),
              ]),
              Align(
                alignment: Alignment.centerRight,
                child: Text(due >= 0 ? 'ഇനി നൽകാനുള്ളത്' : 'അഡ്വാൻസ്',
                    style: const TextStyle(fontSize: 11)),
              ),
              const SizedBox(height: 4),
              Text(
                'ദിവസം ${p.daysWorked}  (ഹാജർ ${p.present} • പകുതി ${p.halfDays}'
                '${p.hourDays > 0 ? ' • ⏱ ${hoursLabel(p.hours)}' : ''} • ലീവ് ${p.absent})'
                '  •  ${rs(p.dailyRate)}/ദിവസം',
                style: const TextStyle(fontSize: 12.5),
              ),
              Text(
                'നേടിയത് ${rs(p.earned)}'
                '${p.adjustments == 0 ? '' : '  •  ${p.adjustments > 0 ? 'ബോണസ്' : 'കുറവ്'} ${rs(p.adjustments.abs())}'}'
                '${p.carriedIn == 0 ? '' : '  •  കഴിഞ്ഞ മാസം ${p.carriedIn > 0 ? 'ബാക്കി' : 'അഡ്വാൻസ്'} ${rs(p.carriedIn.abs())}'}'
                '  •  നൽകിയത് ${rs(p.paid)}',
                style: const TextStyle(fontSize: 12.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
