// ============================================================================
// TEKFIX ERP - NEW SERVICE JOB SHEET (phone)
// Full-screen job sheet for staff phones. Important fields first, the rest
// under "കൂടുതൽ വിവരങ്ങൾ". Saves the same record as the PC job card
// (Db.services -> synced to the shop), then messages the customer.
// ============================================================================

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../crm/crm_app.dart' show customerNameForPhone;
import '../crm/customer_crm.dart';
import '../crm/phone_utils.dart';
import '../main.dart' show Db, toast;
import '../pos/daily_register_models.dart' show kCashCatServiceAdvance;
import '../staff/staff_ui.dart';
import '../theme/tek_tokens.dart';
import 'job_intake_actions.dart';
import 'job_photos.dart';
import 'device_models.dart';

double _r2(double v) => (v * 100).round() / 100;

const kJobDevices = ['Mobile', 'Tablet', 'Laptop', 'Smart Watch', 'Other'];
const kJobProblems = [
  'Display',
  'Battery',
  'Charging',
  'Speaker / Mic',
  'Water damage',
  'Software',
  'Camera',
  'Back panel',
  'Network',
];

/// Problems with a new job sheet, or null when it can be saved.
String? jobSheetError({
  required String phone,
  required String name,
  required String complaint,
  required double estimate,
  required double advance,
}) {
  if (phoneDigits(phone).isEmpty) return 'ഫോൺ നമ്പർ നൽകുക';
  final pe = phoneError(phone);
  if (pe != null) return pe;
  if (name.trim().isEmpty) return 'കസ്റ്റമറുടെ പേര് നൽകുക';
  if (complaint.trim().isEmpty) return 'എന്താണ് പ്രശ്നം എന്ന് എഴുതുക';
  if (estimate < 0 || advance < 0) return 'തുക ശരിയല്ല';
  if (advance > estimate && estimate > 0) {
    return 'അഡ്വാൻസ് എസ്റ്റിമേറ്റിനേക്കാൾ കൂടരുത്';
  }
  return null;
}

/// Saves a new job exactly like the PC job card. Returns the job record.
Future<Map<String, dynamic>> createServiceJob({
  required String phone,
  required String name,
  required String productType,
  required String model,
  required String complaint,
  String brand = '',
  String serial = '',
  String lockCode = '',
  String condition = '',
  String accessories = '',
  String technician = '',
  double estimate = 0,
  double advance = 0,
  String advanceMode = 'Cash',
  String expectedDelivery = '',
  int warrantyDays = 0,
  String notes = '',
  List<String> photos = const [],
  Map<String, String> conditionChecks = const {},
  String altPhone = '',
  bool dataLossConsent = false,
  bool deadRiskConsent = false,
  required String staffName,
  DateTime? now,
}) async {
  final err = jobSheetError(
      phone: phone,
      name: name,
      complaint: complaint,
      estimate: estimate,
      advance: advance);
  if (err != null) throw FormatException(err);
  final at = now ?? DateTime.now();
  final est = _r2(estimate);
  final adv = _r2(advance);
  final jobId = await Db.nextJobId();
  final crmId = CustomerCrm.maybeInstance?.lookupByPhone(phone)?.id;
  final job = <String, dynamic>{
    // Sync id up front: a job made while offline / before sync started is
    // still uploaded exactly once.
    '_id': CustomerCrm.newId(),
    'jobId': jobId,
    'customerName': name.trim(),
    'phone': normalizePhone(phone) ?? phone.trim(),
    if (crmId != null) 'customerId': crmId,
    'lockCode': lockCode.trim(),
    'productType': productType.trim(),
    'brand': brand.trim(),
    'model': model.trim(),
    'brandModel': joinBrandModel(brand, model),
    'serial': serial.trim(),
    'complaint': complaint.trim(),
    'condition': condition.trim(),
    'photos': photos,
    ...conditionChecks,
    'altPhone': altPhone.trim().isEmpty
        ? ''
        : (normalizePhone(altPhone) ?? altPhone.trim()),
    'dataLossConsent': dataLossConsent,
    'deadRiskConsent': deadRiskConsent,
    'accessories': accessories.trim(),
    'technician': technician.trim(),
    'estimatedCost': est,
    'advance': adv,
    'expectedDelivery': expectedDelivery.trim(),
    'warrantyDays': warrantyDays,
    'status': 'Received',
    'notes': notes.trim(),
    'createdAt': at.toIso8601String(),
    'updatedAt': at.toIso8601String(),
    'finalAmount': est,
    'billCreated': false,
    'parts': <dynamic>[],
    'statusHistory': [
      {'date': at.toIso8601String(), 'status': 'Received', 'user': staffName}
    ],
    'createdBy': staffName,
  };
  await Db.services.add(job);
  if (adv > 0) {
    await Db.moveMoney(advanceMode, adv, 'Service advance $jobId',
        category: kCashCatServiceAdvance);
  }
  await Db.logAction(
      action: 'Service Created',
      entity: 'Service Job',
      entityId: jobId,
      newValue: job);
  return job;
}

class StaffJobSheetScreen extends StatefulWidget {
  final String staffName;
  const StaffJobSheetScreen({super.key, required this.staffName});

  /// Opens the job sheet; returns the saved job or null.
  static Future<Map<String, dynamic>?> open(
          BuildContext context, String staffName) =>
      Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
          builder: (_) => StaffJobSheetScreen(staffName: staffName)));

  @override
  State<StaffJobSheetScreen> createState() => _StaffJobSheetScreenState();
}

class _StaffJobSheetScreenState extends State<StaffJobSheetScreen> {
  final _phone = TextEditingController();
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _complaint = TextEditingController();
  final _lock = TextEditingController();
  final _estimate = TextEditingController();
  final _advance = TextEditingController();
  final _serial = TextEditingController();
  final _condition = TextEditingController();
  final _accessories = TextEditingController();
  // The staff member making the card is the default technician.
  late final _technician = TextEditingController(
      text: widget.staffName.toLowerCase() == 'admin' ? '' : widget.staffName);
  final _warranty = TextEditingController(text: '0');
  final _notes = TextEditingController();
  String _device = 'Mobile';
  String _advanceMode = 'Cash';
  DateTime? _delivery = DateTime.now().add(const Duration(days: 1));
  JobNotify _notify = jobNotifyDefault();
  // Phones rarely have the sticker printer: off unless chosen before.
  bool _printLabel = Db.settings.get('job_print_label') == null
      ? false
      : jobPrintLabelDefault();
  // Phones usually have no A4 printer: off unless chosen before.
  bool _printSheet = Db.settings.get('job_print_sheet') == null
      ? false
      : jobPrintSheetDefault();
  List<String> _photos = [];
  Map<String, String> _cond = jobConditionOf(null);
  final _altPhone = TextEditingController();
  bool _consent = false;
  bool _deadRisk = false;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _phone.addListener(_onPhone);
  }

  String? _autoName;

  void _onPhone() {
    // Fill the name (or replace one we filled for another number).
    final n = customerNameForPhone(_phone.text);
    if (n != null &&
        (_name.text.trim().isEmpty || _name.text == _autoName)) {
      setState(() => _name.text = _autoName = n);
    }
  }

  @override
  void dispose() {
    _phone.removeListener(_onPhone);
    for (final c in [
      _phone,
      _name,
      _brand,
      _altPhone,
      _model,
      _complaint,
      _lock,
      _estimate,
      _advance,
      _serial,
      _condition,
      _accessories,
      _technician,
      _warranty,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double _num(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  void _addProblem(String p) {
    final cur = _complaint.text.trim();
    if (cur.toLowerCase().contains(p.toLowerCase())) return;
    setState(() => _complaint.text = cur.isEmpty ? p : '$cur, $p');
  }

  Future<void> _save() async {
    final e = jobSheetError(
        phone: _phone.text,
        name: _name.text,
        complaint: _complaint.text,
        estimate: _num(_estimate),
        advance: _num(_advance));
    if (e != null) {
      setState(() => _error = e);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final job = await createServiceJob(
        phone: _phone.text,
        name: _name.text,
        productType: _device,
        brand: _brand.text,
        model: _model.text,
        complaint: _complaint.text,
        serial: _serial.text,
        lockCode: _lock.text,
        condition: _condition.text,
        accessories: _accessories.text,
        technician: _technician.text,
        estimate: _num(_estimate),
        advance: _num(_advance),
        advanceMode: _advanceMode,
        expectedDelivery: _delivery == null
            ? ''
            : DateFormat('yyyy-MM-dd').format(_delivery!),
        warrantyDays: int.tryParse(_warranty.text.trim()) ?? 0,
        notes: _notes.text,
        photos: _photos,
        conditionChecks: _cond,
        altPhone: _altPhone.text,
        dataLossConsent: _consent,
        deadRiskConsent: _deadRisk,
        staffName: widget.staffName,
      );
      await saveJobIntakeDefaults(_notify, _printLabel,
          printSheet: _printSheet);
      if (!mounted) return;
      await runJobIntakeActions(context, job,
          notify: _notify, printLabel: _printLabel, printSheet: _printSheet);
      if (!mounted) return;
      toast(context, 'ജോബ് ഷീറ്റ് ${job['jobId']} സേവ് ചെയ്തു');
      Navigator.pop(context, job);
    } catch (e) {
      setState(() {
        _saving = false;
        _error = '$e'.replaceFirst('FormatException: ', '');
      });
    }
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 16, 2, 8),
        child: Text(t,
            style: const TextStyle(
                color: TekColors.textSecondary,
                fontWeight: FontWeight.w700,
                fontSize: 13)),
      );

  Widget _deliveryChip(String label, int? days) {
    final now = DateTime.now();
    final target =
        days == null ? null : DateTime(now.year, now.month, now.day + days);
    final selected = target != null &&
        _delivery != null &&
        DateUtils.isSameDay(_delivery, target);
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _delivery = target),
    );
  }

  @override
  Widget build(BuildContext context) {
    final otherDate = _delivery != null &&
        ![0, 1, 2].any((d) => DateUtils.isSameDay(
            _delivery, DateTime.now().add(Duration(days: d))));
    return Scaffold(
      backgroundColor: TekColors.bgMain,
      appBar: AppBar(
        backgroundColor: TekColors.bgMain,
        foregroundColor: TekColors.textPrimary,
        title: const Text('പുതിയ ജോബ് ഷീറ്റ്',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!,
                    key: const ValueKey('job-error'),
                    style: const TextStyle(color: TekColors.error)),
              ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('job-save'),
                style: FilledButton.styleFrom(
                  backgroundColor: TekColors.primary,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.save_rounded),
                label: const Text('ജോബ് ഷീറ്റ് സേവ് ചെയ്യുക',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ]),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          _section('കസ്റ്റമർ'),
          TextField(
            key: const ValueKey('job-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            style: staffText,
            decoration: staffInput('ഫോൺ നമ്പർ *', icon: Icons.phone_rounded),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('job-name'),
            controller: _name,
            textCapitalization: TextCapitalization.words,
            style: staffText,
            decoration: staffInput('പേര് *', icon: Icons.person_rounded),
          ),
          _section('ഉപകരണം'),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final d in kJobDevices)
              ChoiceChip(
                label: Text(d),
                selected: _device == d,
                onSelected: (_) => setState(() => _device = d),
              ),
          ]),
          const SizedBox(height: 10),
          SuggestField(
            key: const ValueKey('job-brand'),
            controller: _brand,
            style: staffText,
            options: (q) => brandSuggestions(q,
                jobs: Db.services.values.whereType<Map>()),
            decoration: staffInput('ബ്രാൻഡ്',
                icon: Icons.branding_watermark_outlined, hint: 'ഉദാ: Samsung'),
          ),
          const SizedBox(height: 10),
          SuggestField(
            key: const ValueKey('job-model'),
            controller: _model,
            style: staffText,
            options: (q) => modelSuggestions(_brand.text, q,
                jobs: Db.services.values.whereType<Map>()),
            decoration: staffInput('മോഡൽ',
                icon: Icons.smartphone_rounded, hint: 'ഉദാ: Galaxy A20'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _lock,
            style: staffText,
            decoration: staffInput('ലോക്ക് / പാസ്‌വേഡ് / പാറ്റേൺ',
                icon: Icons.lock_rounded,
                hint: 'സ്റ്റിക്കറിലും മെസ്സേജിലും വരില്ല'),
          ),
          _section('പ്രശ്നം *'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in kJobProblems)
              ActionChip(
                key: ValueKey('job-problem-$p'),
                label: Text(p),
                onPressed: () => _addProblem(p),
              ),
          ]),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('job-complaint'),
            controller: _complaint,
            maxLines: 2,
            style: staffText,
            decoration: staffInput('കസ്റ്റമർ പറഞ്ഞ പ്രശ്നം',
                icon: Icons.report_problem_rounded),
          ),
          _section('തുക'),
          Row(children: [
            Expanded(
              child: TextField(
                key: const ValueKey('job-estimate'),
                controller: _estimate,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: staffText,
                decoration: staffInput('എസ്റ്റിമേറ്റ്', prefix: '₹ '),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: const ValueKey('job-advance'),
                controller: _advance,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: staffText,
                onChanged: (_) => setState(() {}),
                decoration: staffInput('അഡ്വാൻസ്', prefix: '₹ '),
              ),
            ),
          ]),
          if (_num(_advance) > 0) ...[
            const SizedBox(height: 8),
            StaffModeChips(
                value: _advanceMode,
                onChanged: (v) => setState(() => _advanceMode = v)),
          ],
          _section('എപ്പോൾ തരും?'),
          Wrap(spacing: 8, runSpacing: 6, children: [
            _deliveryChip('ഇന്ന്', 0),
            _deliveryChip('നാളെ', 1),
            _deliveryChip('2 ദിവസം', 2),
            ChoiceChip(
              label: Text(otherDate
                  ? DateFormat('dd MMM').format(_delivery!)
                  : 'തീയതി...'),
              selected: otherDate,
              onSelected: (_) async {
                final now = DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  initialDate: _delivery ?? now,
                  firstDate: DateTime(now.year, now.month, now.day),
                  lastDate: now.add(const Duration(days: 365)),
                );
                if (d != null) setState(() => _delivery = d);
              },
            ),
          ]),
          const SizedBox(height: 8),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const ValueKey('job-more'),
              tilePadding: EdgeInsets.zero,
              collapsedIconColor: TekColors.textSecondary,
              iconColor: TekColors.textSecondary,
              title: const Text('കൂടുതൽ വിവരങ്ങൾ (IMEI, കേടുപാട്, ആക്സസറീസ്...)',
                  style: TextStyle(
                      color: TekColors.textSecondary, fontSize: 13.5)),
              childrenPadding: const EdgeInsets.only(bottom: 8),
              children: [
                TextField(
                  controller: _altPhone,
                  keyboardType: TextInputType.phone,
                  style: staffText,
                  decoration: staffInput('മറ്റൊരു ഫോൺ നമ്പർ (optional)',
                      icon: Icons.phone_forwarded_rounded),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _serial,
                  style: staffText,
                  decoration: staffInput('IMEI / Serial',
                      icon: Icons.qr_code_rounded),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _condition,
                  maxLines: 2,
                  style: staffText,
                  decoration: staffInput('ഇപ്പോഴുള്ള കേടുപാട് / അവസ്ഥ',
                      icon: Icons.healing_rounded),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _accessories,
                  style: staffText,
                  decoration: staffInput('വാങ്ങിയ ആക്സസറീസ്',
                      icon: Icons.cable_rounded,
                      hint: 'Cover, Charger, SIM tray...'),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: SuggestField(
                      controller: _technician,
                      style: staffText,
                      options: (q) => technicianSuggestions(q,
                          jobs: Db.services.values.whereType<Map>(),
                          staff: Db.staff.values.whereType<Map>()),
                      decoration: staffInput('ടെക്നീഷ്യൻ'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _warranty,
                      keyboardType: TextInputType.number,
                      style: staffText,
                      decoration: staffInput('വാറന്റി ദിവസം'),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                TextField(
                  controller: _notes,
                  maxLines: 2,
                  style: staffText,
                  decoration: staffInput('ഉള്ളിലെ കുറിപ്പ് (Internal notes)'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          JobConditionPicker(
              value: _cond, onChanged: (v) => setState(() => _cond = v)),
          const SizedBox(height: 6),
          JobPhotosField(
              photos: _photos,
              onChanged: (v) => setState(() => _photos = v)),
          DataLossConsentTile(
              value: _consent, onChanged: (v) => setState(() => _consent = v)),
          DataLossConsentTile(
              text: kDeadRiskConsentText,
              value: _deadRisk,
              onChanged: (v) => setState(() => _deadRisk = v)),
          const SizedBox(height: 12),
          JobIntakeOptions(
            notify: _notify,
            printLabel: _printLabel,
            onNotify: (v) => setState(() => _notify = v),
            onPrintLabel: (v) => setState(() => _printLabel = v),
            printSheet: _printSheet,
            onPrintSheet: (v) => setState(() => _printSheet = v),
          ),
        ],
      ),
    );
  }
}
