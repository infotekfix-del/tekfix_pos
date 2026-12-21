import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/recharge/agent_visit_calendar.dart';
import 'package:tekfix_erp_pos/recharge/recharge_models.dart' show RechargeOperator;

void main() {
  test('agentVisitStats: last visit, average gap and expected next', () {
    expect(agentVisitStats([]).last, isNull);

    final one = agentVisitStats([DateTime(2026, 12, 13, 15)]);
    expect(one.last, DateTime(2026, 12, 13));
    expect(one.next, isNull);

    // 1st, 8th, 15th (same day twice counts once) -> every 7 days -> 22nd
    final s = agentVisitStats([
      DateTime(2026, 12, 8, 10),
      DateTime(2026, 12, 1, 9),
      DateTime(2026, 12, 15, 11),
      DateTime(2026, 12, 15, 18),
    ]);
    expect(s.last, DateTime(2026, 12, 15));
    expect(s.avgGapDays, 7);
    expect(s.next, DateTime(2026, 12, 22));
  });

  test('agentBalanceAfter walks back from today\'s dues', () {
    const vi = RechargeOperator.vi;
    final v = [
      AgentVisit(DateTime(2026, 12, 1, 10), vi, 'A', 0, '', null, '', 150000), // gave 1500 credit
      AgentVisit(DateTime(2026, 12, 1, 11), vi, 'A', 100000, '', null, 'Cash'), // we paid 1000
      AgentVisit(DateTime(2026, 12, 5, 11), RechargeOperator.airtel, 'B', 20000, ''),
      AgentVisit(DateTime(2026, 12, 8, 11), vi, 'A', 50000, '', null, 'UPI'), // paid 500
    ];
    // Owe 0 now -> 500 after the 1 Dec payment, 1500 after the credit.
    expect(agentBalanceAfter(v, vi, v[3].at, 0), 0);
    expect(agentBalanceAfter(v, vi, v[1].at, 0), 50000);
    expect(agentBalanceAfter(v, vi, v[0].at, 0), 150000);    // Credit loads feed the balance but are not agent visits.
    expect(v.where((x) => x.isVisit).length, 3);
    expect(v[0].isVisit, isFalse);
  });
}
