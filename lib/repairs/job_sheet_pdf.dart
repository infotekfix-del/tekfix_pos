// A4 service job sheet / customer receipt, printed when a device is received.
// Red and white like the A4 invoice, with the shop logo and the authorised
// seal from Settings -> Branding. Everything is filled from the app: only
// rows that have a value are printed, no blank fields to write by hand
// (except signatures, the pattern and the delivery note). The bottom strip
// is a tear-off claim slip for the customer; the lock code is printed only on
// the upper part, which the shop keeps. English only: the PDF engine cannot
// shape Malayalam.
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../main.dart' show Db, shopInfoFromSettings;
import '../pos/invoice_pdf.dart' show ShopInfo;
import 'job_intake.dart' show jobMoney;
import 'job_photos.dart' show jobPhotos, jobPhotoBytes;

const kJobSheetShopName = 'TEKFIX DIGITAL';
const kJobSheetShopType = 'MOBILE PHONE SERVICE & ACCESSORIES';
const kJobSheetAddress =
    'Main Road, Near Post Office, Irumbuzhi, Malappuram, Kerala – 676509';
const kJobSheetPhone = '70340 93101';

const _ink = PdfColor.fromInt(0xFF111111);
const _red = PdfColor.fromInt(0xFFE31E24);
const _redTint = PdfColor.fromInt(0xFFFDF1F1);
const _muted = PdfColor.fromInt(0xFF6B6B6B);
const _rule = PdfColor.fromInt(0xFFE3E3E3);

final _date = DateFormat('dd MMM yyyy');
final _dateTime = DateFormat('dd MMM yyyy, hh:mm a');
final _money = NumberFormat('#,##,##0.00', 'en_IN');

String _s(dynamic v) => '${v ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
String _rs(int paise) => '₹ ${_money.format(paise / 100)}';

Future<pw.Font> _font(String n) async {
  try {
    return pw.Font.ttf(await rootBundle.load('assets/fonts/$n.ttf'));
  } catch (_) {
    return pw.Font.helvetica();
  }
}

Future<pw.MemoryImage?> _asset(String path) async {
  try {
    return pw.MemoryImage((await rootBundle.load(path)).buffer.asUint8List());
  } catch (_) {
    return null;
  }
}

/// Builds the one-page sheet. [photos]: device photos in order (front,
/// back, left, right); only existing ones are printed.
///
/// [customerCopy]: the WhatsApp copy for the customer, the claim slip and
/// the photos only (no lock code or shop-side part).
Future<Uint8List> buildJobSheetPdf(Map job,
    {List<pw.ImageProvider?> photos = const [],
    ShopInfo shop = const ShopInfo(),
    bool customerCopy = false}) async {
  final regular = await _font('Inter-Regular');
  final semi = await _font('Inter-SemiBold');
  final bold = await _font('Inter-Bold');
  // Logo: the one set in Settings, else the bundled one. Seal: the bundled
  // authorised seal (assets/seal.png), else the Settings signature.
  final logo = shop.logoPng != null
      ? pw.MemoryImage(shop.logoPng!)
      : await _asset('assets/logo.png');
  final seal = await _asset('assets/seal.png') ??
      (shop.signaturePng == null ? null : pw.MemoryImage(shop.signaturePng!));

  pw.TextStyle t(double size, {pw.Font? font, PdfColor color = _ink}) =>
      pw.TextStyle(font: font ?? regular, fontSize: size, color: color);

  final jobId = _s(job['jobId']);
  final created = DateTime.tryParse('${job['createdAt'] ?? ''}')?.toLocal();
  final due = DateTime.tryParse('${job['expectedDelivery'] ?? ''}');
  final m = jobMoney(job);
  final model =
      _s(job['model']).isNotEmpty ? _s(job['model']) : _s(job['brandModel']);
  final warrantyDays = int.tryParse('${job['warrantyDays'] ?? ''}') ?? 0;
  final shots = [for (final p in photos) if (p != null) p];
  final lock = _s(job['lockCode']);
  final simMem = _s(job['simCard']).isEmpty && _s(job['memoryCard']).isEmpty
      ? ''
      : 'SIM: ${_s(job['simCard']).isEmpty ? '-' : _s(job['simCard'])}   ·   '
          'Memory card: ${_s(job['memoryCard']).isEmpty ? '-' : _s(job['memoryCard'])}';
  final workDone = [
    for (final p in (job['parts'] as List?) ?? const [])
      if (p is Map && _s(p['name']).isNotEmpty) _s(p['name']),
  ].join(', ');
  final cond = [
    if (_s(job['screenCondition']).isNotEmpty)
      'Screen: ${_s(job['screenCondition'])}',
    if (_s(job['bodyCondition']).isNotEmpty)
      'Body: ${_s(job['bodyCondition'])}',
    if (_s(job['power']).isNotEmpty) 'Power: ${_s(job['power'])}',
  ].join('   ·   ');

  // ---- building blocks
  pw.Widget panel(String title, List<List<String>> rows) {
    final shown = rows.where((r) => r[1].isNotEmpty).toList();
    return pw.Container(
      decoration:
          pw.BoxDecoration(border: pw.Border.all(color: _rule, width: .8)),
      child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.fromLTRB(8, 4, 8, 4),
              decoration: const pw.BoxDecoration(
                  color: _redTint,
                  border:
                      pw.Border(left: pw.BorderSide(color: _red, width: 3))),
              child: pw.Text(title, style: t(8, font: bold, color: _red)),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(8, 4, 8, 5),
              child: pw.Table(
                columnWidths: const {
                  0: pw.FixedColumnWidth(78),
                  1: pw.FlexColumnWidth(),
                },
                children: [
                  for (final r in shown)
                    pw.TableRow(children: [
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.3),
                          child: pw.Text(r[0], style: t(8, color: _muted))),
                      pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(vertical: 1.3),
                          child: pw.Text(r[1], style: t(8.8, font: semi))),
                    ]),
                ],
              ),
            ),
          ]),
    );
  }

  pw.Widget amount(String label, String value, {bool strong = false}) =>
      pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 8),
          decoration: pw.BoxDecoration(
              color: strong ? _red : null,
              border: pw.Border.all(color: strong ? _red : _rule, width: .8)),
          child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(label,
                    style: t(7.2, color: strong ? PdfColors.white : _muted)),
                pw.SizedBox(height: 2),
                pw.Text(value,
                    style: t(10,
                        font: bold, color: strong ? PdfColors.white : _ink)),
              ]),
        ),
      );

  pw.Widget consent(bool on, String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2.5),
        child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Container(
                width: 8,
                height: 8,
                margin: const pw.EdgeInsets.only(right: 5, top: .5),
                alignment: pw.Alignment.center,
                decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: _ink, width: .7)),
                child: on ? pw.Text('X', style: t(6.5, font: bold)) : null,
              ),
              pw.Expanded(child: pw.Text(text, style: t(7.6, font: semi))),
            ]),
      );

  pw.Widget slipRows(List<List<String>> rows) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          for (final r in rows)
            if (r[1].isNotEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 1),
                child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.SizedBox(
                          width: 62,
                          child: pw.Text(r[0], style: t(8, color: _muted))),
                      pw.Expanded(
                          child: pw.Text(r[1],
                              maxLines: 2, style: t(9, font: semi))),
                    ]),
              ),
        ],
      );

  pw.Widget patternGrid() => pw.Container(
        width: 40,
        height: 40,
        padding: const pw.EdgeInsets.all(5),
        decoration:
            pw.BoxDecoration(border: pw.Border.all(color: _rule, width: .8)),
        child: pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              for (var r = 0; r < 3; r++)
                pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      for (var c = 0; c < 3; c++)
                        pw.Container(
                            width: 5,
                            height: 5,
                            decoration: const pw.BoxDecoration(
                                color: _ink, shape: pw.BoxShape.circle)),
                    ]),
            ]),
      );

  pw.Widget term(String no, String head, String body) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: pw.RichText(
            text: pw.TextSpan(children: [
          pw.TextSpan(text: '$no  $head  ', style: t(7.6, font: bold)),
          pw.TextSpan(
              text: body,
              style: t(7.1, color: const PdfColor.fromInt(0xFF333333))),
        ])),
      );

  pw.Widget signLine(String label, {pw.Widget? above}) => pw.Expanded(
        child: pw.Column(children: [
          pw.SizedBox(
              height: 38,
              child: above == null
                  ? null
                  : pw.Align(
                      alignment: pw.Alignment.bottomCenter, child: above)),
          pw.Container(height: .8, color: _muted),
          pw.SizedBox(height: 3),
          pw.Text(label,
              textAlign: pw.TextAlign.center, style: t(8, color: _muted)),
        ]),
      );

  final amounts = <pw.Widget>[
    if (m.estimate > 0) amount('ESTIMATE', _rs(m.estimate)),
    if (m.advance > 0) amount('ADVANCE PAID', _rs(m.advance)),
    if (m.estimate > 0)
      amount('BALANCE', _rs(m.balance), strong: true)
    else
      amount('ESTIMATE', 'After inspection'),
    if (warrantyDays > 0) amount('SERVICE WARRANTY', '$warrantyDays days'),
  ];

  // ---- tear-off claim slip (customer keeps this part)
  final cutLine = pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 20),
      child: pw.Row(children: [
        pw.Expanded(
            child: pw.Container(
                height: .1,
                decoration: const pw.BoxDecoration(
                    border: pw.Border(
                        top: pw.BorderSide(
                            color: _muted,
                            width: .8,
                            style: pw.BorderStyle.dashed))))),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6),
          child: pw.Text('CUT HERE  -  CUSTOMER COPY',
              style: t(6.5, font: semi, color: _muted)),
        ),
        pw.Expanded(
            child: pw.Container(
                height: .1,
                decoration: const pw.BoxDecoration(
                    border: pw.Border(
                        top: pw.BorderSide(
                            color: _muted,
                            width: .8,
                            style: pw.BorderStyle.dashed))))),
      ]),
    );
  final claimSlip = pw.Padding(
      padding: const pw.EdgeInsets.fromLTRB(36, 6, 36, 6),
      child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            // slip header: shop | barcode + Job ID
            pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        if (logo != null)
                          pw.Image(logo,
                              height: 24,
                              width: 90,
                              fit: pw.BoxFit.contain,
                              alignment: pw.Alignment.centerLeft)
                        else
                          pw.Text(kJobSheetShopName,
                              style: t(14, font: bold)),
                        pw.SizedBox(height: 3),
                        pw.Text('CUSTOMER CLAIM SLIP',
                            style: t(11, font: bold, color: _red)),
                        pw.Text('Phone / WhatsApp: $kJobSheetPhone',
                            style: t(8, color: _muted)),
                      ]),
                  pw.Column(children: [
                    pw.BarcodeWidget(
                        barcode: pw.Barcode.code128(),
                        data: jobId.isEmpty ? '-' : jobId,
                        width: 150,
                        height: 26,
                        drawText: false),
                    pw.SizedBox(height: 2),
                    pw.Text('JOB ID: $jobId',
                        style: t(12, font: bold, color: _red)),
                  ]),
                ]),
            pw.SizedBox(height: 6),
            pw.Container(
              padding: const pw.EdgeInsets.fromLTRB(8, 5, 8, 5),
              decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _rule, width: .8)),
              child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                        child: slipRows([
                      ['Customer', _s(job['customerName'])],
                      ['Mobile', _s(job['phone'])],
                      ['Device', [_s(job['brand']), model].where((x) => x.isNotEmpty).join(' ')],
                      ['IMEI', _s(job['serial'])],
                      ['Accessories', _s(job['accessories'])],
                    ])),
                    pw.SizedBox(width: 12),
                    pw.Expanded(
                        child: slipRows([
                      ['Received', created == null ? '' : _dateTime.format(created)],
                      ['Expected', due == null ? '' : _date.format(due)],
                      ['Estimate', m.estimate > 0 ? _rs(m.estimate) : 'After inspection'],
                      ['Advance', m.advance > 0 ? _rs(m.advance) : ''],
                      ['Balance', m.estimate > 0 ? _rs(m.balance) : ''],
                    ])),
                  ]),
            ),
            pw.SizedBox(height: 5),
            pw.Container(
              padding: const pw.EdgeInsets.fromLTRB(8, 5, 8, 5),
              decoration: const pw.BoxDecoration(
                  color: _redTint,
                  border: pw.Border(
                      left: pw.BorderSide(color: _red, width: 3))),
              child: pw.RichText(
                  maxLines: 3,
                  text: pw.TextSpan(children: [
                    pw.TextSpan(
                        text: 'Complaint:  ',
                        style: t(8.5, font: bold, color: _red)),
                    pw.TextSpan(
                        text: _s(job['complaint']).isEmpty
                            ? '-'
                            : _s(job['complaint']),
                        style: t(9.5, font: semi)),
                    if (cond.isNotEmpty)
                      pw.TextSpan(
                          text: '      ($cond)',
                          style: t(8, color: _muted)),
                  ])),
            ),
          ]),
    );
  final slipFooter = pw.Container(
      color: _ink,
      padding:
          const pw.EdgeInsets.symmetric(horizontal: 36, vertical: 5),
      child: pw.Text(
          'Please bring this slip to collect your device within 90 days of our "ready" message.  '
          'Thank you for choosing $kJobSheetShopName.',
          style: t(7.5, color: PdfColors.grey300)),
    );

  final doc =
      pw.Document(title: 'Job Sheet $jobId', author: kJobSheetShopName);
  if (customerCopy) {
    pw.Widget cell(int i) => pw.Expanded(
          child: i < shots.length
              ? pw.Container(
                  padding: const pw.EdgeInsets.all(3),
                  decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: _rule, width: .8)),
                  child: pw.Image(shots[i], fit: pw.BoxFit.contain))
              : pw.SizedBox(),
        );
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(children: [
              pw.Expanded(
                  flex: 28, child: pw.Container(height: 5, color: _red)),
              pw.Expanded(
                  flex: 72, child: pw.Container(height: 5, color: _ink)),
            ]),
            pw.SizedBox(height: 10),
            claimSlip,
            if (shots.isEmpty)
              pw.Spacer()
            else
              pw.Expanded(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.fromLTRB(36, 6, 36, 12),
                  child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                      children: [
                        pw.Text('DEVICE PHOTOS AT RECEIVING',
                            style: t(8, font: bold, color: _red)),
                        pw.SizedBox(height: 4),
                        for (final row in [
                          [0, 1],
                          if (shots.length > 2) [2, 3],
                        ]) ...[
                          if (row.first > 0) pw.SizedBox(height: 6),
                          pw.Expanded(
                              child: pw.Row(
                                  crossAxisAlignment:
                                      pw.CrossAxisAlignment.stretch,
                                  children: [
                                cell(row[0]),
                                pw.SizedBox(width: 6),
                                cell(row[1]),
                              ])),
                        ],
                      ]),
                ),
              ),
            slipFooter,
          ]),
    ));
    return doc.save();
  }
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: pw.EdgeInsets.zero,
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
    build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Row(children: [
            pw.Expanded(flex: 28, child: pw.Container(height: 5, color: _red)),
            pw.Expanded(flex: 72, child: pw.Container(height: 5, color: _ink)),
          ]),
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(36, 16, 36, 8),
              child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    // ---- shop
                    pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.center,
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          logo != null
                              ? pw.Image(logo,
                                  height: 34,
                                  width: 130,
                                  fit: pw.BoxFit.contain,
                                  alignment: pw.Alignment.centerLeft)
                              : pw.Column(
                                  crossAxisAlignment:
                                      pw.CrossAxisAlignment.start,
                                  children: [
                                      pw.Text(kJobSheetShopName,
                                          style: t(20, font: bold)),
                                      pw.Text(kJobSheetShopType,
                                          style: t(7, color: _red)),
                                    ]),
                          pw.Column(
                              crossAxisAlignment: pw.CrossAxisAlignment.end,
                              children: [
                                pw.Text(kJobSheetAddress,
                                    style: t(7.8, color: _muted)),
                                pw.SizedBox(height: 2),
                                pw.Text('Phone / WhatsApp: $kJobSheetPhone',
                                    style: t(8.5, font: semi)),
                              ]),
                        ]),
                    pw.SizedBox(height: 5),
                    // ---- title
                    pw.Container(
                      padding: const pw.EdgeInsets.only(bottom: 8),
                      decoration: const pw.BoxDecoration(
                          border: pw.Border(
                              bottom: pw.BorderSide(color: _ink, width: 1.2))),
                      child: pw.Row(
                          crossAxisAlignment: pw.CrossAxisAlignment.end,
                          mainAxisAlignment:
                              pw.MainAxisAlignment.spaceBetween,
                          children: [
                            pw.Column(
                                crossAxisAlignment:
                                    pw.CrossAxisAlignment.start,
                                children: [
                                  pw.Text('SERVICE JOB SHEET',
                                      style: t(17, font: bold)),
                                  pw.SizedBox(height: 3),
                                  pw.Text(
                                      [
                                        if (created != null)
                                          'Received: ${_dateTime.format(created)}',
                                        if (due != null)
                                          'Expected delivery: ${_date.format(due)}',
                                      ].join('     '),
                                      style: t(8.5, color: _muted)),
                                ]),
                            pw.Column(children: [
                              pw.BarcodeWidget(
                                  barcode: pw.Barcode.code128(),
                                  data: jobId.isEmpty ? '-' : jobId,
                                  width: 140,
                                  height: 30,
                                  drawText: false),
                              pw.SizedBox(height: 3),
                              pw.Text('JOB ID: $jobId',
                                  style: t(10, font: bold, color: _red)),
                            ]),
                          ]),
                    ),
                    pw.SizedBox(height: 10),
                    // ---- customer | device
                    pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Expanded(
                              child: panel('CUSTOMER', [
                            ['Name', _s(job['customerName'])],
                            ['Mobile', _s(job['phone'])],
                            ['Alternative', _s(job['altPhone'])],
                          ])),
                          pw.SizedBox(width: 8),
                          pw.Expanded(
                              child: panel('DEVICE', [
                            ['Brand', _s(job['brand'])],
                            ['Model', model],
                            ['IMEI', _s(job['serial'])],
                            ['Accessories', _s(job['accessories'])],
                            ['SIM / Memory', simMem],
                          ])),
                        ]),
                    pw.SizedBox(height: 5),
                    panel('PROBLEM & CONDITION', [
                      ['Complaint', _s(job['complaint'])],
                      ['Condition', cond],
                      ['Remarks', _s(job['condition'])],
                      ['Technician', _s(job['technician'])],
                    ]),
                    pw.SizedBox(height: 5),
                    pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Container(
                            width: 200,
                            height: 42,
                            padding: const pw.EdgeInsets.all(6),
                            decoration: pw.BoxDecoration(
                                border: pw.Border.all(color: _rule, width: .8)),
                            child: pw.Row(
                                crossAxisAlignment: pw.CrossAxisAlignment.start,
                                children: [
                                  pw.Expanded(
                                    child: pw.Column(
                                        crossAxisAlignment:
                                            pw.CrossAxisAlignment.start,
                                        children: [
                                          pw.Text('PASSWORD / PIN / PATTERN',
                                              style: t(7, font: bold, color: _red)),
                                          pw.SizedBox(height: 3),
                                          pw.Text(
                                              lock.isEmpty ? '-' : lock,
                                              style: t(10, font: bold)),
                                        ]),
                                  ),
                                  patternGrid(),
                                ]),
                          ),
                          pw.SizedBox(width: 8),
                          pw.Expanded(
                            child: pw.Container(
                              height: 42,
                              padding: const pw.EdgeInsets.all(6),
                              decoration: pw.BoxDecoration(
                                  border:
                                      pw.Border.all(color: _rule, width: .8)),
                              child: pw.Column(
                                  crossAxisAlignment:
                                      pw.CrossAxisAlignment.start,
                                  children: [
                                    pw.Text(
                                        'WORK DONE / PARTS REPLACED (at delivery)',
                                        style: t(7, font: bold, color: _red)),
                                    pw.SizedBox(height: 3),
                                    if (workDone.isNotEmpty)
                                      pw.Text(workDone,
                                          maxLines: 3, style: t(8.5)),
                                  ]),
                            ),
                          ),
                        ]),
                    // ---- photos (only those taken)
                    if (shots.isNotEmpty) ...[
                      pw.SizedBox(height: 5),
                      // Photos take whatever height is left, so the page
                      // never overflows (long complaint, all 4 photos...).
                      pw.Expanded(
                          child: pw.Row(
                              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                              children: [
                        for (var i = 0; i < 4; i++) ...[
                          if (i > 0) pw.SizedBox(width: 6),
                          pw.Expanded(
                            child: i < shots.length
                                ? pw.Container(
                                    padding: const pw.EdgeInsets.all(3),
                                    decoration: pw.BoxDecoration(
                                        border: pw.Border.all(
                                            color: _rule, width: .8)),
                                    child: pw.Image(shots[i],
                                        fit: pw.BoxFit.contain))
                                : pw.SizedBox(),
                          ),
                        ],
                      ])),
                    ],
                    pw.SizedBox(height: 5),
                    pw.Row(children: [
                      for (var i = 0; i < amounts.length; i++) ...[
                        if (i > 0) pw.SizedBox(width: 6),
                        amounts[i],
                      ],
                    ]),
                    pw.SizedBox(height: 5),
                    pw.Container(
                      padding: const pw.EdgeInsets.fromLTRB(8, 5, 8, 3),
                      decoration: pw.BoxDecoration(
                          color: _redTint,
                          border: pw.Border.all(color: _rule, width: .8)),
                      child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            consent(job['dataLossConsent'] == true,
                                'DATA: Data on the device may be lost during repair; the customer will keep a backup.'),
                            consent(job['deadRiskConsent'] == true,
                                'RISK AGREED: For water-damaged, dead or broken devices, the device may stop working completely during service.'),
                          ]),
                    ),
                    pw.SizedBox(height: 5),
                    // ---- terms
                    pw.Container(
                      padding: const pw.EdgeInsets.fromLTRB(9, 7, 9, 4),
                      decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: _red, width: .9)),
                      child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text('TERMS & CONDITIONS',
                                style: t(8, font: bold, color: _red)),
                            pw.SizedBox(height: 4),
                            term('1.', 'COLLECTION WITHIN 90 DAYS:',
                                'Please collect the device within 90 days of being told it is ready. After that, '
                                '$kJobSheetShopName is not responsible for its storage, safety or condition, to the '
                                'extent permitted by law. We will make reasonable efforts to contact you.'),
                            term('2.', 'CLAIM SLIP REQUIRED:',
                                'Bring the customer claim slip (below) when collecting the device. If it is lost, '
                                'valid identity and proof of ownership are needed, subject to shop approval.'),
                            term('3.', 'GENERAL:',
                                'No extra work or charge without your approval. Warranty covers only the parts / '
                                'service stated on the bill.'),
                          ]),
                    ),
                    if (shots.isEmpty) pw.Spacer() else pw.SizedBox(height: 8),
                    // ---- signatures
                    pw.Text(
                        'I confirm the details above are correct and authorise the repair.',
                        style: t(7.8, color: _muted)),
                    pw.SizedBox(height: 4),
                    pw.Row(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          signLine('Customer Signature'),
                          pw.SizedBox(width: 40),
                          signLine('Received Back – Sign & Date'),
                          pw.SizedBox(width: 40),
                          signLine('For $kJobSheetShopName',
                              above: seal == null
                                  ? null
                                  : pw.Image(seal,
                                      height: 38, fit: pw.BoxFit.contain)),
                        ]),
                  ]),
            ),
          ),
          cutLine,
          claimSlip,
          slipFooter,
        ]),
  ));
  return doc.save();
}

/// The full saved job (all fields) for [jobId], or null.
Map? jobRecordById(String jobId) {
  for (final v in Db.services.values) {
    if (v is Map && '${v['jobId']}' == jobId) return v;
  }
  return null;
}

/// The A4 job sheet with the job's photos, as PDF bytes (see
/// [buildJobSheetPdf] for [customerCopy]).
Future<Uint8List> jobSheetPdfBytes(Map job, {bool customerCopy = false}) async {
  final images = <pw.ImageProvider?>[];
  for (final id in jobPhotos(job).take(4)) {
    final b = await jobPhotoBytes(id); // null: deleted after 3 months
    images.add(b == null ? null : pw.MemoryImage(b));
  }
  return buildJobSheetPdf(job,
      photos: images, shop: shopInfoFromSettings(), customerCopy: customerCopy);
}

/// Loads the job's photos and the shop logo / seal, then opens the print
/// dialog. Returns null or an error text.
Future<String?> printJobSheet(Map job) async {
  try {
    final bytes = await jobSheetPdfBytes(job);
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      // Phones: Android's print dialog only finds Wi-Fi printers that have a
      // print-service plugin, so share the PDF instead; the share sheet lists
      // the printer's own app (HP Smart, Epson iPrint, Mopria...), WhatsApp,
      // Drive, etc.
      await Printing.sharePdf(
          bytes: bytes, filename: 'JobSheet_${_s(job['jobId'])}.pdf');
      return null;
    }
    await Printing.layoutPdf(
        name: 'Job Sheet ${job['jobId']}',
        format: PdfPageFormat.a4,
        onLayout: (_) async => bytes);
    return null;
  } catch (e) {
    return 'ജോബ് ഷീറ്റ് പ്രിന്റ് ആയില്ല: $e';
  }
}
