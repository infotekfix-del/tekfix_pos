// Brand/model suggestions and the A4 customer job sheet.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/repairs/device_models.dart';
import 'package:tekfix_erp_pos/repairs/job_sheet_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('brand then model suggestions', () {
    expect(brandSuggestions('sam'), contains('Samsung'));
    final m = modelSuggestions('Samsung', 'a2');
    expect(m.first, 'Galaxy A20');
    expect(m, containsAll(['Galaxy A21s', 'Galaxy A22']));
    expect(m.any((x) => x.startsWith('iPhone')), isFalse);
    // Learns from earlier jobs.
    final jobs = [
      {'brand': 'Samsung', 'model': 'Galaxy A2 Core'},
      {'brand': 'Itel', 'model': 'A70'},
    ];
    expect(modelSuggestions('samsung', 'core', jobs: jobs), ['Galaxy A2 Core']);
    expect(brandSuggestions('ite', jobs: jobs), ['Itel']);
    expect(joinBrandModel('Samsung', 'Galaxy A20'), 'Samsung Galaxy A20');
    expect(joinBrandModel('Redmi', 'Redmi Note 12'), 'Redmi Note 12');
    expect(joinBrandModel('', 'Old Phone'), 'Old Phone');
  });

  test('complaint and accessory boxes tick from the typed text', () {
    expect(jobSheetComplaintTicks('Display broken, touch not working'),
        {'Display', 'Touch'});
    expect(jobSheetComplaintTicks('Back panel'), {'Other'});
    expect(jobSheetAccessoryTicks('Cover, SIM tray'), {'Back Cover'});
    expect(jobSheetAccessoryTicks('SIM card, charger'), {'SIM Card', 'Charger'});
    expect(jobSheetAccessoryTicks(''), isEmpty);
  });

  test('A4 job sheet builds, without the lock code', () async {
    final bytes = await buildJobSheetPdf({
      'jobId': 'JOB-0042', 'customerName': 'Rahul K', 'phone': '9876543210',
      'productType': 'Mobile', 'brand': 'Samsung', 'model': 'Galaxy A20',
      'serial': '356789012345678', 'lockCode': 'SECRET-1234',
      'complaint': 'Display broken, touch not working',
      'condition': 'Back panel scratches', 'accessories': 'Cover, SIM tray',
      'estimatedCost': 2500, 'advance': 500,
      'expectedDelivery': '2026-12-05', 'createdAt': '2026-12-03T11:30:00',
      'dataLossConsent': true,
    });
    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes).contains('SECRET-1234'), isFalse);
    final out = Platform.environment['JOB_SHEET_OUT'];
    if (out != null) File(out).writeAsBytesSync(bytes);
  });
}
