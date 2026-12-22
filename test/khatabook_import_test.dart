import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/crm/khatabook_import.dart';

void main() {
  test('parseKhatabookTsv: name/phone/balance, skips bad lines', () {
    final rows = parseKhatabookTsv(
        'Anu k\t9847012345\t419\r\nMIDLAJ\t\t0\n\nbad line\nX\t9847000000\tabc\nAdv\t9847011111\t-13451\n');
    expect(rows, [
      ('ANU K', '9847012345', 419.0),
      ('MIDLAJ', '', 0.0),
      ('ADV', '9847011111', -13451.0),
    ]);
  });

  test('parseBalanceTsv: phone/old/new', () {
    expect(parseBalanceTsv('9847099999\t299\t-500\r\nbad\n9847012345\t0\t100\n'), [
      ('9847099999', 299.0, -500.0),
      ('9847012345', 0.0, 100.0),
    ]);
  });
}
