import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/repairs/device_models.dart';
import 'package:tekfix_erp_pos/repairs/staff_repairs_screen.dart';

void main() {
  test('technician suggestions: staff + past jobs, no Admin, no dupes', () {
    final r = technicianSuggestions('',
        staff: [
          {'name': 'Sahal'}
        ],
        jobs: [
          {'technician': 'Sahal', 'createdBy': 'Admin'},
          {'technician': '', 'createdBy': 'Ajmal'},
        ]);
    expect(r.toSet(), {'Sahal', 'Ajmal'});
    expect(technicianSuggestions('aj', jobs: [
      {'createdBy': 'Ajmal'}
    ]), ['Ajmal']);
  });

  test('My Jobs matches technician to staff name', () {
    expect(isMyJob(' sahal ', 'Sahal'), isTrue);
    expect(isMyJob('Ajmal', 'Sahal'), isFalse);
    expect(isMyJob('', ''), isFalse);
  });
}
