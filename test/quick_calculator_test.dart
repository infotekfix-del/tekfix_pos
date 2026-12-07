import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/ui/dashboard/quick_calculator.dart';

void main() {
  test('evalCalc handles precedence, brackets, percent, bad input', () {
    expect(evalCalc('1200+350*2'), 1900);
    expect(evalCalc('(10+5)×2÷3'), 10);
    expect(evalCalc('2000*18%'), 360);
    expect(evalCalc('-5+2.5'), -2.5);
    expect(evalCalc('1,500-500'), 1000);
    expect(evalCalc('5/0'), isNull);
    expect(evalCalc('5+'), isNull);
    expect(evalCalc('(5'), isNull);
    expect(evalCalc(''), isNull);
    expect(fmtCalc(10 / 3), '3.3333');
    expect(fmtCalc(1900), '1900');
  });

  testWidgets('calculator keys show the result', (t) async {
    await t.pumpWidget(MaterialApp(home: Builder(
      builder: (c) => TextButton(onPressed: () => showQuickCalculator(c), child: const Text('open')),
    )));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    for (final k in ['1', '2', '×', '3']) {
      await t.tap(find.widgetWithText(FilledButton, k));
      await t.pump();
    }
    expect(find.text('= 36'), findsOneWidget);
  });
}
