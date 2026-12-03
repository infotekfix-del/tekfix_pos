// A4 service job sheet / customer receipt, printed when a device is received.
// Layout and wording follow the owner's spec (2026-12-03): blue and white,
// one page, 2 x 2 device photo slots, 90-day collection and original job
// sheet terms. Known job details are filled in; the rest are left blank to
// write by hand. English only: the PDF engine cannot shape Malayalam.
// The phone lock code is never printed.
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'job_intake.dart' show jobMoney;
import 'job_photos.dart' show jobPhotos, jobPhotoBytes;

const kJobSheetShopName = 'TEKFIX DIGITAL';
const kJobSheetShopType = 'Mobile Phone Service & Accessories';
const kJobSheetAddress =
    'Main Road, Near Post Office, Irumbuzhi, Malappuram, Kerala – 676509';
const kJobSheetPhone = '70340 93101';

const _navy = PdfColor.fromInt(0xFF0B2E59);
const _blue = PdfColor.fromInt(0xFF1E5AA8);
const _tint = PdfColor.fromInt(0xFFEEF4FB);
const _line = PdfColor.fromInt(0xFFB9C9DD);
const _ink = PdfColor.fromInt(0xFF1A1A1A);
const _muted = PdfColor.fromInt(0xFF5B6675);

final _date = DateFormat('dd MMM yyyy');
final _dateTime = DateFormat('dd MMM yyyy, hh:mm a');
final _money = NumberFormat('#,##,##0.00', 'en_IN');

const kJobComplaints = [
  'Display', 'Touch', 'Battery', 'Charging', 'Network', 'Software',
  'Camera', 'Speaker / Microphone', 'Water Damage', 'Power Issue', 'Other',
];
const kJobAccessories = [
  'SIM Card', 'Memory Card', 'Back Cover', 'Charger', 'Cable', 'Other',
];

/// Words in the typed complaint that tick each box.
const _complaintWords = {
  'Display': ['display', 'screen', 'lcd', 'glass'],
  'Touch': ['touch'],
  'Battery': ['battery'],
  'Charging': ['charging', 'charge'],
  'Network': ['network', 'signal', 'sim not', 'no service'],
  'Software': ['software', 'hang', 'restart', 'update', 'dead boot', 'logo'],
  'Camera': ['camera'],
  'Speaker / Microphone': ['speaker', 'mic', 'sound', 'audio'],
  'Water Damage': ['water', 'liquid'],
  'Power Issue': ['power', 'dead', 'not on', 'switch'],
};
const _accessoryWords = {
  'SIM Card': ['sim'],
  'Memory Card': ['memory', 'sd card'],
  'Back Cover': ['cover', 'case'],
  'Charger': ['charger', 'adapter'],
  'Cable': ['cable', 'usb'],
};

Set<String> jobSheetComplaintTicks(String complaint) {
  final c = complaint.toLowerCase();
  final out = {
    for (final e in _complaintWords.entries)
      if (e.value.any(c.contains)) e.key
  };
  if (c.trim().isNotEmpty && out.isEmpty) out.add('Other');
  return out;
}

Set<String> jobSheetAccessoryTicks(String accessories) {
  final a = accessories.toLowerCase();
  // "sim tray" is not a SIM card.
  final s = a.replaceAll('sim tray', '');
  final out = {
    for (final e in _accessoryWords.entries)
      if (e.value.any(s.contains)) e.key
  };
  if (a.trim().isNotEmpty && out.isEmpty) out.add('Other');
  return out;
}

String _s(dynamic v) => '${v ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
String _rs(int paise) => '₹ ${_money.format(paise / 100)}';

Future<pw.Font> _font(String n) async {
  try {
    return pw.Font.ttf(await rootBundle.load('assets/fonts/$n.ttf'));
  } catch (_) {
    return pw.Font.helvetica();
  }
}

/// Builds the one-page sheet. [photos] are the device photo images in slot
/// order (front, back, left, right); missing ones print as empty boxes.
Future<Uint8List> buildJobSheetPdf(Map job,
    {List<pw.ImageProvider?> photos = const []}) async {
  final regular = await _font('Inter-Regular');
  final semi = await _font('Inter-SemiBold');
  final bold = await _font('Inter-Bold');

  pw.TextStyle t(double size, {pw.Font? font, PdfColor color = _ink}) =>
      pw.TextStyle(font: font ?? regular, fontSize: size, color: color);

  final jobId = _s(job['jobId']);
  final created = DateTime.tryParse('${job['createdAt'] ?? ''}')?.toLocal();
  final due = DateTime.tryParse('${job['expectedDelivery'] ?? ''}');
  final m = jobMoney(job);
  final brand = _s(job['brand']);
  final model =
      _s(job['model']).isNotEmpty ? _s(job['model']) : _s(job['brandModel']);
  final complaint = _s(job['complaint']);
  final accessories = _s(job['accessories']);
  final warrantyDays = int.tryParse('${job['warrantyDays'] ?? ''}') ?? 0;
  final complaintTicks = jobSheetComplaintTicks(complaint);
  final accessoryTicks = jobSheetAccessoryTicks(accessories);

  // ---- small building blocks
  pw.Widget box(bool on) => pw.Container(
        width: 7.5,
        height: 7.5,
        margin: const pw.EdgeInsets.only(right: 3),
        alignment: pw.Alignment.center,
        decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _navy, width: .7)),
        child: on
            ? pw.Text('X', style: t(6.2, font: bold, color: _navy))
            : null,
      );

  pw.Widget check(String label, bool on) => pw.Padding(
        padding: const pw.EdgeInsets.only(right: 7, bottom: 3),
        child: pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
          box(on),
          pw.Text(label, style: t(7.6)),
        ]),
      );

  /// "Label: value" with a writing line under the value.
  pw.Widget field(String label, String value, {double minW = 0}) => pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Text('$label: ', style: t(7.8, color: _muted)),
          pw.Expanded(
            child: pw.Container(
              constraints: pw.BoxConstraints(minWidth: minW),
              padding: const pw.EdgeInsets.only(bottom: 1.5, left: 2),
              decoration: const pw.BoxDecoration(
                  border: pw.Border(
                      bottom: pw.BorderSide(color: _line, width: .7))),
              child: pw.Text(value.isEmpty ? ' ' : value,
                  maxLines: 2, style: t(8.6, font: semi)),
            ),
          ),
        ],
      );

  pw.Widget cell(pw.Widget child, {double h = 15.5}) => pw.Container(
        height: h,
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        alignment: pw.Alignment.bottomLeft,
        child: child,
      );

  pw.Widget row(List<pw.Widget> cells, {double h = 15.5, List<int>? flex}) =>
      pw.Row(children: [
        for (var i = 0; i < cells.length; i++)
          pw.Expanded(
              flex: flex?[i] ?? 1, child: cell(cells[i], h: h)),
      ]);

  pw.Widget section(String no, String title, List<pw.Widget> children) =>
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 4),
        decoration:
            pw.BoxDecoration(border: pw.Border.all(color: _line, width: .7)),
        child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Container(
                color: _tint,
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                child: pw.Row(children: [
                  pw.Text('$no  ', style: t(7.5, font: bold, color: _blue)),
                  pw.Text(title, style: t(7.5, font: bold, color: _navy)),
                ]),
              ),
              ...children,
              pw.SizedBox(height: 2),
            ]),
      );

  pw.Widget photoSlot(String label, pw.ImageProvider? img) => pw.Container(
        height: 52,
        decoration:
            pw.BoxDecoration(border: pw.Border.all(color: _line, width: .7)),
        child: pw.Stack(children: [
          if (img != null)
            pw.Positioned.fill(
                child: pw.Padding(
                    padding: const pw.EdgeInsets.fromLTRB(3, 13, 3, 3),
                    child: pw.Image(img, fit: pw.BoxFit.contain))),
          pw.Positioned(
            left: 0,
            top: 0,
            child: pw.Container(
              color: _tint,
              padding:
                  const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              child: pw.Text(label, style: t(7, font: semi, color: _navy)),
            ),
          ),
        ]),
      );

  pw.Widget signature(String label) => pw.Expanded(
        child: pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6),
          child: pw.Column(children: [
            pw.SizedBox(height: 13),
            pw.Container(height: .7, color: _muted),
            pw.SizedBox(height: 2),
            pw.Text(label, style: t(7.2, color: _muted)),
          ]),
        ),
      );

  pw.Widget term(String head, String body) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: pw.RichText(
            text: pw.TextSpan(children: [
          pw.TextSpan(text: '$head  ', style: t(7.4, font: bold, color: _navy)),
          pw.TextSpan(text: body, style: t(7.2)),
        ])),
      );

  pw.ImageProvider? photo(int i) => i < photos.length ? photos[i] : null;

  final doc = pw.Document(
      title: 'Job Sheet ${jobId.isEmpty ? '' : jobId}',
      author: kJobSheetShopName);
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(28, 18, 28, 14),
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
    build: (ctx) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // ---- Header
          pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(kJobSheetShopName,
                          style: t(21, font: bold, color: _navy)),
                      pw.Text(kJobSheetShopType.toUpperCase(),
                          style: t(7.5, font: semi, color: _blue)),
                    ]),
                pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(kJobSheetAddress, style: t(7.8, color: _muted)),
                      pw.SizedBox(height: 2),
                      pw.Text('Contact: $kJobSheetPhone',
                          style: t(8.5, font: semi)),
                    ]),
              ]),
          pw.SizedBox(height: 6),
          pw.Container(
            color: _navy,
            padding: const pw.EdgeInsets.symmetric(vertical: 5),
            alignment: pw.Alignment.center,
            child: pw.Text('MOBILE SERVICE JOB SHEET  /  CUSTOMER RECEIPT',
                style: t(10, font: bold, color: PdfColors.white)),
          ),

          // ---- 01 Customer
          section('01', 'CUSTOMER INFORMATION', [
            row([
              field('Customer Name', _s(job['customerName'])),
              field('Mobile Number', _s(job['phone'])),
            ], flex: [3, 2]),
            row([
              field('Alternative Contact Number', _s(job['altPhone'])),
              field('Job Sheet No.', jobId),
            ], flex: [3, 2]),
            row([
              field('Date & Time',
                  created == null ? '' : _dateTime.format(created)),
              field('Expected Delivery', due == null ? '' : _date.format(due)),
            ], flex: [3, 2]),
          ]),

          // ---- 02 Device
          section('02', 'DEVICE INFORMATION', [
            row([
              field('Brand', brand),
              field('Model', model),
              field('IMEI No. (optional)', _s(job['serial'])),
            ], flex: [2, 2, 3]),
          ]),

          // ---- 03 Complaint
          section('03', 'CUSTOMER COMPLAINT', [
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(6, 5, 6, 0),
              child: pw.Wrap(children: [
                for (final c in kJobComplaints)
                  check(c, complaintTicks.contains(c)),
              ]),
            ),
            row([field('Complaint details', complaint)], h: 19),
          ]),

          // ---- 04 Physical condition
          section('04', 'PHYSICAL CONDITION', [
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(6, 5, 6, 0),
              child: pw.Row(children: [
                pw.Expanded(
                    child: pw.Row(children: [
                  pw.Text('Screen:  ', style: t(7.8, color: _muted)),
                  check('Good', false),
                  check('Cracked', false),
                  check('Scratched', false),
                ])),
                pw.Expanded(
                    child: pw.Row(children: [
                  pw.Text('Body:  ', style: t(7.8, color: _muted)),
                  check('Good', false),
                  check('Dented', false),
                  check('Scratched', false),
                ])),
                pw.Row(children: [
                  pw.Text('Power:  ', style: t(7.8, color: _muted)),
                  check('ON', false),
                  check('OFF', false),
                ]),
              ]),
            ),
            row([field('Existing Damage Remarks', _s(job['condition']))],
                h: 18),
          ]),

          // ---- 05 Photos (2 x 2)
          section('05', 'DEVICE PHOTOS', [
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(6, 5, 6, 2),
              child: pw.Column(children: [
                pw.Row(children: [
                  pw.Expanded(child: photoSlot('Photo 1 – Front View', photo(0))),
                  pw.SizedBox(width: 6),
                  pw.Expanded(child: photoSlot('Photo 2 – Back View', photo(1))),
                ]),
                pw.SizedBox(height: 6),
                pw.Row(children: [
                  pw.Expanded(
                      child: photoSlot('Photo 3 – Left Side View', photo(2))),
                  pw.SizedBox(width: 6),
                  pw.Expanded(
                      child: photoSlot('Photo 4 – Right Side View', photo(3))),
                ]),
              ]),
            ),
          ]),

          // ---- 06 Accessories
          section('06', 'ACCESSORIES RECEIVED', [
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(6, 5, 6, 0),
              child: pw.Row(children: [
                for (final a in kJobAccessories)
                  check(a, accessoryTicks.contains(a)),
                pw.Expanded(
                    child: field('Details',
                        accessoryTicks.contains('Other') ? accessories : '')),
              ]),
            ),
          ]),

          // ---- 07 Diagnosis & repair
          section('07', 'DIAGNOSIS & REPAIR DETAILS', [
            row([
              field('Technician Name', _s(job['technician'])),
              field('Warranty Period',
                  warrantyDays > 0 ? '$warrantyDays days' : ''),
            ]),
            row([field('Fault Diagnosed', '')]),
            row([field('Repair Work Performed', '')]),
            row([field('Parts Replaced', '')]),
            row([
              field('Estimated Amount', m.estimate > 0 ? _rs(m.estimate) : ''),
              field('Advance Payment', m.advance > 0 ? _rs(m.advance) : ''),
              field('Balance Amount',
                  m.estimate > 0 && m.advance > 0 ? _rs(m.balance) : ''),
              field('Final Amount', ''),
            ]),
          ]),

          // ---- 08 Authorization
          section('08', 'CUSTOMER AUTHORIZATION', [
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(6, 4, 6, 1),
              child: pw.Text(
                  'I confirm that the device details and the complaint stated above are correct, and I authorize '
                  '$kJobSheetShopName to carry out the agreed repair. Any additional repair or charge requires my '
                  'approval. I have been advised to back up my important data before service.',
                  style: t(7.4)),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(6, 2, 6, 0),
              child: pw.Row(children: [
                check('Data backup advised',
                    job['dataLossConsent'] == true),
                check('Repair estimate agreed', false),
              ]),
            ),
          ]),

          // ---- Terms
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 5),
            padding: const pw.EdgeInsets.fromLTRB(7, 5, 7, 2),
            decoration: pw.BoxDecoration(
                border: pw.Border.all(color: _navy, width: 1)),
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('IMPORTANT TERMS & CONDITIONS',
                      style: t(8, font: bold, color: _navy)),
                  pw.SizedBox(height: 3),
                  term('A. DEVICE COLLECTION – 90 DAYS:',
                      'The customer must collect the repaired or unrepaired device within 90 days (3 months) from the '
                      'date of notification that the device is ready for collection. $kJobSheetShopName will not accept '
                      'responsibility for storage, safety, condition or deterioration of devices left beyond this period, '
                      'to the extent permitted by applicable law. The shop will make reasonable efforts to notify the customer.'),
                  term('B. ORIGINAL JOB SHEET IS REQUIRED:',
                      'The original job sheet / service receipt must be presented when collecting the mobile phone. The '
                      'device will not normally be handed over without the original job sheet. If the job sheet is lost, '
                      'the customer must provide valid identity and ownership verification, subject to shop approval.'),
                  term('C. ADDITIONAL CONDITIONS:',
                      '(1) Customers are responsible for backing up their personal data.  (2) Pre-existing physical or '
                      'liquid damage must be recorded.  (3) No additional repair work without customer approval.  '
                      '(4) Repair warranty applies only to the specific parts or services mentioned on the receipt.  '
                      '(5) Applicable warranty exclusions will be communicated clearly.'),
                ]),
          ),

          // ---- Signatures
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 5),
            decoration:
                pw.BoxDecoration(border: pw.Border.all(color: _line, width: .7)),
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: pw.Column(children: [
              pw.Row(children: [
                signature('Customer Signature'),
                signature('Received By'),
                signature('Technician Signature'),
              ]),
              pw.Container(
                margin: const pw.EdgeInsets.fromLTRB(6, 4, 6, 0),
                padding: const pw.EdgeInsets.only(top: 3),
                decoration: const pw.BoxDecoration(
                    border:
                        pw.Border(top: pw.BorderSide(color: _line, width: .7))),
                child: pw.Row(children: [
                  pw.Text('DEVICE DELIVERY CONFIRMATION  ',
                      style: t(7.4, font: bold, color: _navy)),
                  pw.Text('I have received my device back in good order.',
                      style: t(7.2)),
                ]),
              ),
              pw.Row(children: [
                signature('Customer Signature at Collection'),
                signature('Delivery Date & Time'),
                signature('Delivered By'),
              ]),
            ]),
          ),
        ]),
  ));
  return doc.save();
}

/// Downloads the job's photos (best effort) and opens the print dialog.
/// Returns null or an error text.
Future<String?> printJobSheet(Map job) async {
  try {
    final images = <pw.ImageProvider?>[];
    for (final url in jobPhotos(job).take(4)) {
      final b = await jobPhotoBytes(url); // null: deleted after 3 months
      images.add(b == null ? null : pw.MemoryImage(b));
    }
    final bytes = await buildJobSheetPdf(job, photos: images);
    await Printing.layoutPdf(
        name: 'Job Sheet ${job['jobId']}',
        format: PdfPageFormat.a4,
        onLayout: (_) async => bytes);
    return null;
  } catch (e) {
    return 'ജോബ് ഷീറ്റ് പ്രിന്റ് ആയില്ല: $e';
  }
}
