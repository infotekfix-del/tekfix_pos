// ============================================================================
// TEKFIX ERP - STAFF SALARY REPORT (all staff, one month)
// Days worked, earned, bonus / deduction, last month's balance, paid and
// what is still to pay (or advance) for every staff member, with totals.
// Copy as text for WhatsApp. Read-only: nothing is changed here.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../main.dart' show Db, rs, toast;
import '../theme/tek_tokens.dart';
import '../ui/sync_status_icon.dart' show TekAppBar;
import 'staff_board.dart' show staffDays, staffMonthText;
import 'staff_detail_screen.dart';
import 'staff_payroll.dart';

class StaffSalaryReportScreen extends StatefulWidget {
  const StaffSalaryReportScreen({super.key});

  @override
  State<StaffSalaryReportScreen> createState() =>
      _StaffSalaryReportScreenState();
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
            if (Db.staff.get(k) is Map)
              k: Map<String, dynamic>.from(Db.staff.get(k) as Map),
        };
        final rows = salaryReport(staff, _month);
        var earned = 0.0, carried = 0.0, paid = 0.0, net = 0.0;
        for (final x in rows) {
          earned += x.p.earned + x.p.adjustments;
          carried += x.p.carriedIn;
          paid += x.p.paid;
          net += x.p.net;
        }
        return Scaffold(
          appBar: TekAppBar(
            title: const Text('ശമ്പള റിപ്പോർട്ട്'),
            actions: [
              IconButton(
                key: const ValueKey('salary-report-copy'),
                tooltip: 'Copy report (WhatsApp)',
                icon: const Icon(Icons.copy_rounded),
                onPressed: rows.isEmpty
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(
                            text: salaryReportText(rows, _month)));
                        if (context.mounted) {
                          toast(context,
                              'റിപ്പോർട്ട് കോപ്പി ചെയ്തു (Report copied)');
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
                    onPressed: () =>
                        setState(() => _month = shiftMonth(_month, -1)),
                  ),
                  Text(staffMonthText(_month),
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w800)),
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
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('ജീവനക്കാരില്ല')),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    showCheckboxColumn: false,
                    columnSpacing: 28,
                    horizontalMargin: 8,
                    columns: [
                      const DataColumn(label: Text('പേര്')),
                      for (final h in const [
                        'ദിവസം',
                        'ഈ മാസം കിട്ടേണ്ടത്',
                        'കഴിഞ്ഞ മാസത്തെ ബാക്കി',
                        'കൊടുത്തത്',
                        'ഇനി കൊടുക്കാൻ'
                      ])
                        DataColumn(label: Text(h), numeric: true),
                    ],
                    rows: [
                      for (final x in rows)
                        DataRow(
                          key: ValueKey('salary-report-row-${x.staffKey}'),
                          onSelectChanged: (_) => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      StaffDetailScreen(staffKey: x.staffKey))),
                          cells: [
                            DataCell(Text(x.name)),
                            DataCell(Text(staffDays(x.p.daysWorked))),
                            DataCell(Text(rs(x.p.earned + x.p.adjustments))),
                            DataCell(Text(rs(x.p.carriedIn))),
                            DataCell(Text(rs(x.p.paid))),
                            DataCell(Text(rs(x.p.net),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700))),
                          ],
                        ),
                      if (rows.length > 1)
                        DataRow(cells: [
                          const DataCell(Text('ആകെ')),
                          const DataCell(Text('')),
                          DataCell(Text(rs(earned))),
                          DataCell(Text(rs(carried))),
                          DataCell(Text(rs(paid))),
                          DataCell(Text(rs(net),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700))),
                        ]),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              const Text(
                  'മൈനസ് ആണെങ്കിൽ കൂടുതൽ കൊടുത്തതാണ്. പേരിൽ അമർത്തിയാൽ മുഴുവൻ കണക്ക് കാണാം.',
                  style:
                      TextStyle(color: TekColors.textSecondary, fontSize: 13)),
            ],
          ),
        );
      },
    );
  }
}
