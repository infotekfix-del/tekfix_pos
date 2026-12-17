// Brand/model suggestions and the A4 customer job sheet.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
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
    // Staff type "iphone" as the brand: Apple's models must still show.
    expect(modelSuggestions('iphone', 'xs max'), contains('iPhone XS Max'));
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

  test('A4 job sheet builds', () async {
    final img = pw.MemoryImage(
        File('android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png')
            .readAsBytesSync());
    final bytes = await buildJobSheetPdf({
      'jobId': 'JOB-0042', 'customerName': 'Rahul K', 'phone': '9876543210',
      'productType': 'Mobile', 'brand': 'Samsung', 'model': 'Galaxy A20',
      'serial': '356789012345678', 'lockCode': 'SECRET-1234',
      'complaint': 'Display broken, touch not working',
      'condition': 'Back panel scratches', 'accessories': 'Cover, SIM tray',
      'estimatedCost': 2500, 'advance': 500,
      'expectedDelivery': '2026-12-05', 'createdAt': '2026-12-03T11:30:00',
      'dataLossConsent': true, 'altPhone': '9447001122',
      'screenCondition': 'Cracked', 'bodyCondition': 'Scratched', 'power': 'ON',
      'technician': 'Shahal', 'warrantyDays': 30, 'simCard': 'No', 'memoryCard': 'Yes', 'deadRiskConsent': true,
    }, photos: [img, img, img, img]);
    expect(bytes.length, greaterThan(1000));
    final out = Platform.environment['JOB_SHEET_OUT'];
    if (out != null) File(out).writeAsBytesSync(bytes);
    // WhatsApp copy: claim slip + photos only.
    final slip = await buildJobSheetPdf({'jobId': 'JOB-0042', 'lockCode': 'SECRET-1234'},
        photos: [img, img, img], customerCopy: true);
    expect(slip.length, greaterThan(1000));
    if (out != null) File('$out.slip.pdf').writeAsBytesSync(slip);
  });
}
