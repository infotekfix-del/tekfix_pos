import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/recharge/agent_visit_calendar.dart';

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
}
