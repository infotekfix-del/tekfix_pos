// Job sheet: device photos and data-loss consent are saved and shown.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/repairs/job_intake.dart';
import 'package:tekfix_erp_pos/repairs/job_photos.dart';
import 'package:tekfix_erp_pos/repairs/staff_job_sheet_screen.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_job_photos_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('photos and consent saved; consent line in received message', () async {
    final job = await createServiceJob(
      phone: '9876543210', name: 'Anu', productType: 'Mobile',
      model: 'Redmi 12', complaint: 'Display', staffName: 'S',
      photos: ['https://x/1.jpg'], dataLossConsent: true,
    );
    final saved = Db.services.values.last as Map;
    expect(jobPhotos(saved), ['https://x/1.jpg']);
    expect(saved['dataLossConsent'], true);
    expect(jobReceivedMessage(job, emoji: false), contains('ഡാറ്റ നഷ്ടപ്പെടാം'));
    expect(jobReceivedMessage({...job, 'dataLossConsent': false}, emoji: false),
        isNot(contains('ഡാറ്റ നഷ്ടപ്പെടാം')));
    final msg = jobReceivedMessage({
      ...job,
      'screenCondition': 'Cracked', 'power': 'ON', 'simCard': 'No',
      'memoryCard': 'Yes', 'deadRiskConsent': true, 'lockCode': '4321',
    }, emoji: false);
    expect(msg, contains('Screen Cracked, Power ON'));
    expect(msg, contains('*SIM കാർഡ്:* No'));
    expect(msg, contains('Claim Slip'));
    expect(msg, contains('ഡെഡ് ആകാൻ'));
    expect(msg, isNot(contains('4321'))); // lock code never on WhatsApp
  });

  test('photos older than 3 months are deleted once a day', () async {
    await Db.services.clear();
    final now = DateTime(2026, 12, 3, 10);
    await Db.services.put('old', {
      'jobId': 'J1', 'createdAt': DateTime(2026, 9, 1).toIso8601String(),
      'photos': ['https://x/a.jpg', 'https://x/b.jpg'],
    });
    await Db.services.put('new', {
      'jobId': 'J2', 'createdAt': DateTime(2026, 11, 20).toIso8601String(),
      'photos': ['https://x/c.jpg'],
    });
    final deleted = <String>[];
    Future<void> del(String u) async {
      if (u.endsWith('b.jpg')) throw Exception('offline');
      deleted.add(u);
    }

    expect(await purgeOldJobPhotos(now: now, deleter: del), 1);
    expect(deleted, ['https://x/a.jpg']);
    expect(jobPhotos(Db.services.get('old')), ['https://x/b.jpg']); // retry later
    expect(jobPhotos(Db.services.get('new')), ['https://x/c.jpg']);
    // Same day: does nothing.
    expect(await purgeOldJobPhotos(now: now, deleter: del), 0);
    // Next day: the failed one goes.
    expect(
        await purgeOldJobPhotos(
            now: now.add(const Duration(days: 1)), deleter: (_) async {}),
        1);
    expect(jobPhotos(Db.services.get('old')), isEmpty);
  });

  testWidgets('photo field and consent tile render', (t) async {
    var consent = false;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (c, set) => Column(children: [
            JobPhotosField(photos: const [], onChanged: (_) {}),
            DataLossConsentTile(
                value: consent, onChanged: (v) => set(() => consent = v)),
          ]),
        ),
      ),
    ));
    expect(find.byIcon(Icons.add_a_photo_rounded), findsOneWidget);
    await t.tap(find.byType(Checkbox));
    await t.pump();
    expect(consent, true);
  });
}
