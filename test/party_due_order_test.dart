import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/main.dart' show partyDueOrder;

void main() {
  test('parties: biggest due first, advance last, ties A to Z', () {
    final list = [
      {'name': 'b', 'type': 'Customer', 'balance': 100},
      {'name': 'Adv', 'type': 'Customer', 'balance': -500},
      {'name': 'Big', 'type': 'Customer', 'balance': 2520},
      {'name': 'a', 'type': 'Customer', 'balance': 100},
      {'name': 'Zero', 'type': 'Customer', 'balance': 0},
      {'name': 'Vendor', 'type': 'Supplier', 'balance': -3000},
    ]..sort(partyDueOrder);
    expect(list.map((p) => p['name']), ['Vendor', 'Big', 'a', 'b', 'Zero', 'Adv']);
  });
}
