// Camera scan matching, job details from a job card, shop logo & signature.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/pos/invoice_pdf.dart';
import 'package:tekfix_erp_pos/pos/pos_models.dart';
import 'package:tekfix_erp_pos/repairs/repair_models.dart';
import 'package:tekfix_erp_pos/repairs/staff_repairs_screen.dart';
import 'package:tekfix_erp_pos/scan/camera_scanner.dart';
import 'package:tekfix_erp_pos/settings/shop_branding.dart';

Future<Uint8List> pngOf(int w, int h) async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      ui.Paint()..color = const ui.Color(0xFF2244AA));
  final img = await rec.endRecording().toImage(w, h);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_scan_brand_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('scan finds the item by barcode / SKU and the job by its card', () {
    const items = [
      PosItem(id: 'a', name: 'Charger', sku: 'CHG25', barcode: '8901234567890',
          sellingPrice: 799, minPrice: 650),
      PosItem(id: 'b', name: 'Glass', sku: 'GL-1', sellingPrice: 150, minPrice: 120),
    ];
    expect(findItemByCode(items, ' 8901234567890 ')?.id, 'a');
    expect(findItemByCode(items, 'gl-1')?.id, 'b');
    expect(findItemByCode(items, '000'), isNull);
    final jobs = [
      RepairJob.fromMap('k1', {'jobId': 'SRV-20261201-A001', 'customerName': 'Anu'}),
    ];
    expect(findJobByCode(jobs, 'srv-20261201-a001')?.customerName, 'Anu');
    expect(findJobByCode(jobs, 'SRV-X'), isNull);
    // The PC (tests run on Windows) has no camera scanning.
    expect(cameraScanAvailable, isFalse);
  });

  testWidgets('logo & signature: shrunk, saved, printed on the A4 bill',
      (t) async {
    await t.runAsync(() async {
      final big = await pngOf(1800, 600);
      expect(await saveBrandImage(BrandImage.logo, big), isNull);
      final logo = brandImageBytes(BrandImage.logo)!;
      final c = await ui.instantiateImageCodec(logo);
      final f = await c.getNextFrame();
      expect(f.image.width, 600); // shrunk for bills
      expect(await saveBrandImage(BrandImage.signature, await pngOf(300, 100)),
          isNull);
      expect(brandImageBytes(BrandImage.signature), isNotNull);
      // Not an image -> clear message, nothing saved.
      expect(await saveBrandImage(BrandImage.logo, Uint8List.fromList([1, 2, 3])),
          contains('ചിത്രമല്ല'));

      final pdf = await buildInvoicePdf(
        InvoiceData.fromMap({
          'invoice': 'INV-1',
          'createdAt': DateTime(2026, 12, 1).toIso8601String(),
          'customerName': 'Anu',
          'items': [
            {'name': 'Charger', 'qty': 1, 'price': 799.0}
          ],
          'total': 799.0,
          'cash': 799.0,
        }),
        shop: ShopInfo(
          logoPng: brandImageBytes(BrandImage.logo),
          signaturePng: brandImageBytes(BrandImage.signature),
        ),
      );
      expect(pdf.length, greaterThan(1000));

      await removeBrandImage(BrandImage.signature);
      expect(brandImageBytes(BrandImage.signature), isNull);
    });
  });

  testWidgets('logo with big empty margins is trimmed to the logo itself',
      (t) async {
    await t.runAsync(() async {
      // 1000x1000 white page with a 200x80 logo in the middle.
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      c.drawRect(const ui.Rect.fromLTWH(0, 0, 1000, 1000),
          ui.Paint()..color = const ui.Color(0xFFFFFFFF));
      c.drawRect(const ui.Rect.fromLTWH(400, 460, 200, 80),
          ui.Paint()..color = const ui.Color(0xFF112233));
      final img = await rec.endRecording().toImage(1000, 1000);
      final png = (await img.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      final out = await shrinkToPng(png, 600);
      final f = await (await ui.instantiateImageCodec(out)).getNextFrame();
      expect(f.image.width, inInclusiveRange(200, 240));
      expect(f.image.height, inInclusiveRange(80, 120));
    });
  });

  test('a product barcode is not printed as S/N; an IMEI is', () {
    final d = InvoiceData.fromMap({
      'invoice': 'INV-2',
      'createdAt': DateTime(2026, 12, 1).toIso8601String(),
      'items': [
        {'name': 'PHOTO STAT', 'qty': 1, 'price': 5.0, 'barcode': '1'},
        {'name': 'Phone', 'qty': 1, 'price': 9999.0, 'imei': '356789012345678'},
      ],
      'total': 10004.0,
    });
    expect(d.lines[0].serialNo, isNull);
    expect(d.lines[1].serialNo, '356789012345678');
  });

  testWidgets('tapping a job card opens its details at phone size', (t) async {
    await t.runAsync(() async {
      await Db.services.clear();
      await Db.services.add({
        'jobId': 'SRV-20261201-A001',
        'customerName': 'Anu',
        'phone': '9846012345',
        'productType': 'Mobile',
        'brandModel': 'Redmi Note 12',
        'complaint': 'Display',
        'estimatedCost': 2500.0,
        'advance': 500.0,
        'status': 'In Progress',
        'createdAt': DateTime.now().toIso8601String(),
      });
    });
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(
      home: StaffRepairsScreen(shopId: '', staffId: 'u1', staffName: 'S'),
    ));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('Anu').first);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('job-quick-SRV-20261201-A001')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('job-quick-sale')), findsOneWidget);
    expect(find.byKey(const ValueKey('job-quick-items')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pump(const Duration(seconds: 2));
  });
}
