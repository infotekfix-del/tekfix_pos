import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../main.dart' show Db, tekM, entriesOf, toast;
import '../sync/sync_engine.dart';
import '../theme/tek_tokens.dart';
import '../security/admin_pass.dart';

/// Owner password, or the owner PIN when one was set. No fixed fallbacks.
bool _ownerSecretOk(String entered) {
  if (entered.isEmpty) return false;
  if (AdminPass.verify(entered)) return true;
  final pin = Db.setting('owner_pin', '');
  return pin.isNotEmpty && entered == pin;
}

/// Owner dialog to safely move mistakenly entered sales from one date to another
/// (e.g. sales entered today that belong to yesterday's register).
class ShiftSalesDateDialog extends StatefulWidget {
  final DateTime? initialDate;
  final VoidCallback? onComplete;

  const ShiftSalesDateDialog({
    super.key,
    this.initialDate,
    this.onComplete,
  });

  static Future<void> show(BuildContext context,
      {DateTime? initialDate, VoidCallback? onComplete}) async {
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ShiftSalesDateDialog(
        initialDate: initialDate,
        onComplete: onComplete,
      ),
    );
  }

  @override
  State<ShiftSalesDateDialog> createState() => _ShiftSalesDateDialogState();
}

class _ShiftSalesDateDialogState extends State<ShiftSalesDateDialog> {
  late DateTime _sourceDate;
  late DateTime _targetDate;
  final Set<dynamic> _selectedKeys = {};
  bool _updateCashLog = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _sourceDate = widget.initialDate ?? DateTime.now();
    _targetDate = _sourceDate.subtract(const Duration(days: 1));
    _selectAllToday();
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  DateTime? _parseDt(dynamic v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    return DateTime.tryParse(v.toString());
  }

  List<MapEntry<dynamic, Map<String, dynamic>>> _getSalesForSource() {
    final list = <MapEntry<dynamic, Map<String, dynamic>>>[];
    for (final e in entriesOf(Db.sales)) {
      final s = tekM(e.value);
      final rawDt = s['saleDate'] ?? s['date'] ?? s['createdAt'];
      final dt = _parseDt(rawDt);
      if (dt != null && _isSameDay(dt, _sourceDate)) {
        list.add(MapEntry(e.key, s));
      }
    }
    list.sort((a, b) {
      final dtA = _parseDt(a.value['saleDate'] ?? a.value['createdAt']) ??
          DateTime(2000);
      final dtB = _parseDt(b.value['saleDate'] ?? b.value['createdAt']) ??
          DateTime(2000);
      return dtA.compareTo(dtB);
    });
    return list;
  }

  void _selectAllToday() {
    final sales = _getSalesForSource();
    _selectedKeys.clear();
    for (final s in sales) {
      _selectedKeys.add(s.key);
    }
  }

  Future<void> _pickTargetDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDate,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now(),
      helpText: 'ലക്ഷ്യ തീയതി തിരഞ്ഞെടുക്കുക',
    );
    if (picked != null) {
      setState(() => _targetDate = picked);
    }
  }

  Future<void> _executeShift(
      List<MapEntry<dynamic, Map<String, dynamic>>> salesToShift) async {
    final pwCtrl = TextEditingController();
    String? err;
    final verified = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: TekColors.bgCard,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
          title: const Row(
            children: [
              Icon(Icons.lock_rounded, color: const Color(0xFF7D6200), size: 20),
              SizedBox(width: 8),
              Text('ഉടമസ്ഥന്റെ അനുമതി',
                  style: TextStyle(fontSize: 15, color: TekColors.textPrimary)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${salesToShift.length} സെയിലുകൾ ${DateFormat('dd MMM yyyy').format(_targetDate)}-ലേക്ക് മാറ്റാൻ PIN / Password നൽകുക:',
                style: const TextStyle(fontSize: 12.5, color: TekColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pwCtrl,
                obscureText: true,
                autofocus: true,
                style: const TextStyle(color: TekColors.textPrimary),
                decoration: InputDecoration(
                  labelText: 'PIN / Password',
                  labelStyle: const TextStyle(color: TekColors.textSecondary),
                  errorText: err,
                  filled: true,
                  fillColor: const Color(0x0A000000),
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) {
                  if (_ownerSecretOk(pwCtrl.text.trim())) {
                    Navigator.pop(ctx, true);
                  } else {
                    setD(() => err = 'പാസ്‌വേഡ് തെറ്റാണ്');
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('റദ്ദാക്കുക'),
            ),
            FilledButton(
              onPressed: () {
                if (_ownerSecretOk(pwCtrl.text.trim())) {
                  Navigator.pop(ctx, true);
                } else {
                  setD(() => err = 'പാസ്‌വേഡ് തെറ്റാണ്');
                }
              },
              child: const Text('സ്ഥിരീകരിക്കുക'),
            ),
          ],
        ),
      ),
    );

    if (verified != true) return;

    setState(() => _busy = true);

    try {
      final shiftedInvoices = <String>{};

      for (final entry in salesToShift) {
        final key = entry.key;
        final sale = Map<String, dynamic>.from(entry.value);
        final inv =
            sale['invoice']?.toString() ?? sale['invoiceId']?.toString() ?? '$key';
        shiftedInvoices.add(inv);

        // Adjust date while retaining time of sale
        final currentDt = _parseDt(sale['saleDate'] ?? sale['createdAt']) ??
            DateTime.now();
        final newDt = DateTime(
          _targetDate.year,
          _targetDate.month,
          _targetDate.day,
          currentDt.hour,
          currentDt.minute,
          currentDt.second,
        );

        sale['saleDate'] = newDt.toUtc().toIso8601String();
        sale['isBackdated'] = true;
        sale['_shiftedFrom'] = currentDt.toIso8601String();
        sale['_shiftedAt'] = DateTime.now().toIso8601String();

        await Db.sales.put(key, sale);

        await Db.logAction(
          action: 'Sale Date Shifted',
          entity: 'Invoice',
          entityId: inv,
          reason:
              'Shifted from ${currentDt.toIso8601String()} to ${newDt.toIso8601String()}',
          newValue: sale,
        );
      }

      // 2. Also update bank txn_log if enabled
      if (_updateCashLog && Db.bank.isOpen) {
        final rawLog = Db.bank.get('txn_log');
        if (rawLog is List) {
          final updatedLog = <Map<String, dynamic>>[];
          var changed = false;
          for (final item in rawLog) {
            if (item is Map) {
              final m = Map<String, dynamic>.from(item);
              final desc = m['note']?.toString() ??
                  m['desc']?.toString() ??
                  m['reason']?.toString() ??
                  '';
              final matchesInv = shiftedInvoices.any((inv) => desc.contains(inv));
              if (matchesInv) {
                final currentDt = _parseDt(m['date']) ?? DateTime.now();
                final newDt = DateTime(
                  _targetDate.year,
                  _targetDate.month,
                  _targetDate.day,
                  currentDt.hour,
                  currentDt.minute,
                  currentDt.second,
                );
                m['date'] = newDt.toIso8601String();
                m['_shiftedAt'] = DateTime.now().toIso8601String();
                changed = true;
              }
              updatedLog.add(m);
            }
          }
          if (changed) {
            await Db.bank.put('txn_log', updatedLog);
          }
        }
      }

      // 3. Clear cached daily register for source & target dates to ensure fresh calculation
      final sourceDoc1 = DateFormat('yyyy-MM-dd').format(_sourceDate);
      final sourceDoc2 = DateFormat('yyyy_MM_dd').format(_sourceDate);
      final targetDoc1 = DateFormat('yyyy-MM-dd').format(_targetDate);
      final targetDoc2 = DateFormat('yyyy_MM_dd').format(_targetDate);

      await Db.settings.delete('daily_register_$sourceDoc1');
      await Db.settings.delete('daily_register_$sourceDoc2');
      await Db.settings.delete('daily_register_$targetDoc1');
      await Db.settings.delete('daily_register_$targetDoc2');

      await SyncEngine.instance.syncNow();

      if (mounted) {
        Navigator.pop(context);
        toast(context,
            '${salesToShift.length} സെയിലുകൾ ${DateFormat('dd MMM').format(_targetDate)}-ലേക്ക് മാറ്റി');
        widget.onComplete?.call();
      }
    } catch (e) {
      if (mounted) {
        toast(context, 'Error shifting sales: $e', error: true);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sales = _getSalesForSource();
    final selectedSales =
        sales.where((s) => _selectedKeys.contains(s.key)).toList();

    double totalCash = 0;
    double totalUpi = 0;
    double grandTotal = 0;

    for (final s in selectedSales) {
      final v = s.value;
      totalCash += (v['cash'] as num?)?.toDouble() ?? 0.0;
      totalUpi += (v['upi'] as num?)?.toDouble() ?? 0.0;
      grandTotal += (v['total'] as num?)?.toDouble() ?? 0.0;
    }

    final dateFmt = DateFormat('dd MMM yyyy');

    return AlertDialog(
      backgroundColor: TekColors.bgCard,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF7D6200).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Icon(Icons.edit_calendar_rounded,
                color: const Color(0xFF7D6200), size: 22),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'സെയിൽ തീയതി മാറ്റുക',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: TekColors.textPrimary),
                ),
                Text(
                  'ഇന്ന് അടിച്ച സെയിൽ ഇന്നലത്തേക്ക് മാറ്റാം',
                  style: TextStyle(fontSize: 11.5, color: TekColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0x1A2B62C4),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0x4D2B62C4)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('ഇപ്പോൾ നിൽക്കുന്നത്:',
                            style: TextStyle(
                                fontSize: 11, color: TekColors.textSecondary)),
                        Text(dateFmt.format(_sourceDate),
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: TekColors.textPrimary)),
                      ],
                    ),
                  ),
                  const Icon(Icons.arrow_forward_rounded,
                      color: const Color(0xFF7D6200), size: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text('മാറ്റേണ്ടത്:',
                            style: TextStyle(
                                fontSize: 11, color: TekColors.textSecondary)),
                        InkWell(
                          onTap: _pickTargetDate,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                dateFmt.format(_targetDate),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFF7D6200),
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(Icons.edit,
                                  size: 14, color: const Color(0xFF7D6200)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'സെയിലുകൾ (${selectedSales.length}/${sales.length} തിരഞ്ഞെടുത്തു):',
                  style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      color: TekColors.textPrimary),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (_selectedKeys.length == sales.length) {
                        _selectedKeys.clear();
                      } else {
                        _selectAllToday();
                      }
                    });
                  },
                  child: Text(
                    _selectedKeys.length == sales.length
                        ? 'Deselect All'
                        : 'Select All',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),

            if (sales.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                alignment: Alignment.center,
                child: Text(
                  '${dateFmt.format(_sourceDate)}-ൽ സെയിലുകളൊന്നും കാണുന്നില്ല.',
                  style: const TextStyle(color: TekColors.textSecondary),
                ),
              )
            else
              Container(
                constraints: const BoxConstraints(maxHeight: 220),
                decoration: BoxDecoration(
                  color: const Color(0x14000000),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: const Color(0x1A000000)),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: sales.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 1, color: Color(0x14000000)),
                  itemBuilder: (ctx, i) {
                    final item = sales[i];
                    final s = item.value;
                    final key = item.key;
                    final isChecked = _selectedKeys.contains(key);
                    final inv = s['invoice']?.toString() ?? '$key';
                    final customer =
                        s['customerName']?.toString() ?? 'Walk-in';
                    final cashAmt =
                        (s['cash'] as num?)?.toDouble() ?? 0.0;
                    final upiAmt =
                        (s['upi'] as num?)?.toDouble() ?? 0.0;
                    final total =
                        (s['total'] as num?)?.toDouble() ?? 0.0;
                    final rawTime =
                        _parseDt(s['saleDate'] ?? s['createdAt']);
                    final timeStr = rawTime != null
                        ? DateFormat('hh:mm a').format(rawTime)
                        : '';

                    return CheckboxListTile(
                      dense: true,
                      value: isChecked,
                      activeColor: const Color(0xFF7D6200),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 0),
                      onChanged: (val) {
                        setState(() {
                          if (val == true) {
                            _selectedKeys.add(key);
                          } else {
                            _selectedKeys.remove(key);
                          }
                        });
                      },
                      title: Row(
                        children: [
                          Text(
                            inv,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: TekColors.textPrimary,
                                fontSize: 13),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            timeStr,
                            style: const TextStyle(
                                color: TekColors.textMuted, fontSize: 11),
                          ),
                          const Spacer(),
                          Text(
                            '₹${total.toStringAsFixed(2)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFF2A7A45),
                                fontSize: 13),
                          ),
                        ],
                      ),
                      subtitle: Row(
                        children: [
                          Expanded(
                            child: Text(
                              customer,
                              style: const TextStyle(
                                  color: TekColors.textSecondary, fontSize: 11.5),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (cashAmt > 0)
                            Text('Cash: ₹${cashAmt.toStringAsFixed(0)} ',
                                style: const TextStyle(
                                    color: const Color(0xFF7D6200), fontSize: 11)),
                          if (upiAmt > 0)
                            Text('UPI: ₹${upiAmt.toStringAsFixed(0)}',
                                style: const TextStyle(
                                    color: const Color(0xFFA8430C), fontSize: 11)),
                        ],
                      ),
                    );
                  },
                ),
              ),

            const SizedBox(height: 10),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0x1A000000),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('മൊത്തം മാറ്റുന്നത്:',
                      style: TextStyle(fontSize: 12, color: TekColors.textSecondary)),
                  Text(
                    totalUpi > 0
                        ? '₹${grandTotal.toStringAsFixed(2)} (Cash: ₹${totalCash.toStringAsFixed(0)}, UPI: ₹${totalUpi.toStringAsFixed(0)})'
                        : '₹${grandTotal.toStringAsFixed(2)} (Cash: ₹${totalCash.toStringAsFixed(0)})',
                    style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: TekColors.textPrimary),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 8),
            CheckboxListTile(
              dense: true,
              value: _updateCashLog,
              contentPadding: EdgeInsets.zero,
              activeColor: const Color(0xFF7D6200),
              onChanged: (v) => setState(() => _updateCashLog = v ?? true),
              title: const Text(
                'ക്യാഷ് ലെഡ്ജറിലെ തീയതിയും ഇന്നലത്തേക്ക് മാറ്റുക',
                style: TextStyle(fontSize: 12, color: TekColors.textSecondary),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('റദ്ദാക്കുക'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(foregroundColor: Colors.white, backgroundColor: const Color(0xFF756512)),
          onPressed: (_busy || selectedSales.isEmpty)
              ? null
              : () => _executeShift(selectedSales),
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : const Icon(Icons.check_circle_rounded, size: 18),
          label: Text(
            _busy
                ? 'മാറ്റിക്കൊണ്ടിരിക്കുന്നു...'
                : 'ഇന്നലത്തേക്ക് മാറ്റുക (${selectedSales.length} സെയിലുകൾ)',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
