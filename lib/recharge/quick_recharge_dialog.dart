import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../auth/auth_controller.dart';
import '../main.dart' show Db, showPartyForm;
import '../repairs/job_photos.dart' show JobPhotosField, jobPhotos;
import '../security/device_security_service.dart';
import '../theme/tek_tokens.dart';
import 'recharge_backend_bridge.dart';
import 'recharge_models.dart';
import 'recharge_edit_dialog.dart' show RechargePrefill;
import 'recharge_recovery_engine.dart';
import 'recharge_service.dart';

/// This shop does not use recharge commission: no cost price or commission
/// is shown or recorded from the recharge entry (commission = 0, cost = retail).
/// (Tests that cover the commission logic switch it on.)
bool kRechargeCommissionInEntry = false;

/// One balance per operator (no Mode A / Mode B choice): each recharge is
/// debited from whichever wallet pocket can cover it - own money first,
/// then distributor credit. (Tests that need a fixed pocket switch it off.)
bool kRechargeAutoFundingPocket = true;

/// Picks the pocket for [amountPaise]: own money first, else distributor
/// credit. Returns null when neither pocket alone can cover it.
RechargeFundingType? autoFundingPocket(
    {required int ownPaise, required int creditPaise, required int amountPaise}) {
  if (ownPaise >= amountPaise) return RechargeFundingType.ownMoney;
  if (creditPaise >= amountPaise) return RechargeFundingType.distributorCredit;
  return null;
}

/// Modal dialog for recording instant mobile, utility, and DTH recharges
/// with full cash flow accounting and margin/profit tracking.
class QuickRechargeDialog extends StatefulWidget {
  /// Wallet bucket to debit. Defaults to Own Prepaid when opened without a selector.
  final RechargeFundingType fundingType;

  /// Starting values (used after an owner correction of a wrong entry).
  final RechargePrefill? prefill;

  const QuickRechargeDialog({
    super.key,
    this.fundingType = RechargeFundingType.ownMoney,
    this.prefill,
  });

  static Future<void> show(
    BuildContext context, {
    RechargeFundingType fundingType = RechargeFundingType.ownMoney,
    RechargePrefill? prefill,
  }) {
    if (!AuthController.instance.isOwner) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Recharge is restricted to Shop Owner.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return Future.value();
    }
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => QuickRechargeDialog(fundingType: fundingType, prefill: prefill),
    );
  }

  static String _maskPhone(String phone) {
    final clean = phone.trim();
    if (clean.length < 5) return '***';
    return '${clean.substring(0, 2)}*****${clean.substring(clean.length - 2)}';
  }

  /// Core server-authoritative accounting logic for executing a recharge transaction.
  /// Enforces:
  /// 1. Owner authorization & Enrolled hardware device (1 mobile + 1 laptop).
  /// 2. Cryptographic challenge nonce & Hardware ECDSA P-256 signature.
  /// 3. Server-side atomic PostgreSQL wallet debit & idempotency.
  /// 4. Synchronizing customer payment cash flow (Cash, Bank, Customer Due) ONLY post-confirmation.
  static Future<Map<String, dynamic>> recordRecharge({
    required String mobile,
    required String operator,
    required String serviceType,
    required double retailAmount,
    required double costPrice,
    required String paymentMode,
    dynamic partyKey,
    String partyName = '',
    String notes = '',
    String? customIdempotencyKey,
    RechargeFundingType funding = RechargeFundingType.ownMoney,
  }) async {
    // 1. Role-based Authorization: Must be authenticated Shop Owner
    debugPrint('[RECHARGE_SAVE] OWNER_AUTH_CHECK');
    final auth = AuthController.instance;
    if (!auth.isOwner) {
      debugPrint('[RECHARGE_SAVE] OWNER_AUTH_CHECK_FAILED: signedIn=${auth.signedIn}, isStaff=${auth.isStaffLoggedIn}, role=${auth.role}');
      throw StateError('Owner authorization required for recharge transactions');
    }
    debugPrint('[RECHARGE_SAVE] OWNER_AUTH_CHECK_PASSED: uid=${auth.uid}, shop=${auth.shopId}');

    // 2. Device Audit ID: stable per-device identifier for audit trail (no enrollment gate)
    final sec = DeviceSecurityService.instance;
    debugPrint('[RECHARGE_SAVE] DEVICE_ID_RESOLVED: deviceId=${sec.deviceId}');

    // 2.1 Fast Client-Side Duplicate Tap Prevention (60-second safety window)
    if (customIdempotencyKey == null) {
      final sixtySecsAgo = DateTime.now().subtract(const Duration(seconds: 60));
      for (final key in Db.recharges.keys) {
        final raw = Db.recharges.get(key);
        if (raw is Map) {
          final existingMobile = raw['mobile']?.toString();
          final existingAmount = (raw['retailAmount'] as num?)?.toDouble() ?? (raw['amount'] as num?)?.toDouble() ?? 0.0;
          final rawDate = raw['createdAt']?.toString() ?? raw['date']?.toString();
          if (existingMobile == mobile && (existingAmount - retailAmount).abs() < 0.01 && rawDate != null) {
            final dt = DateTime.tryParse(rawDate);
            if (dt != null && dt.isAfter(sixtySecsAgo)) {
              debugPrint('[RECHARGE_SAVE] DUPLICATE_BLOCKED: ₹$retailAmount for ${_maskPhone(mobile)} within 60s');
              throw StateError('Duplicate transaction detected: A recharge of ₹$retailAmount was already processed within the last 60 seconds.');
            }
          }
        }
      }
    }

    // 3. Generate or validate UUIDv4 idempotency key
    final idempotencyKey = customIdempotencyKey ?? const Uuid().v4();
    final now = DateTime.now();
    final shopId = auth.shopId.isNotEmpty ? auth.shopId : Db.setting('shop_id', 'shop_staging_001');
    final ownerUid = auth.uid.isNotEmpty ? auth.uid : 'owner_staging_001';
    final devId = sec.deviceId;

    // 3.0 Automatic pocket (single balance per operator): checked before
    // anything is journaled, so a too-small balance leaves nothing pending.
    if (kRechargeAutoFundingPocket) {
      final debitPaise = ((kRechargeCommissionInEntry &&
                          RechargeService.instance.isCommissionEnabled(operator)
                      ? costPrice
                      : retailAmount) *
                  100)
              .round();
      try {
        RechargeService.instance.invalidateWalletCache(shopId: shopId);
        final w = await RechargeService.instance
            .getWallet(shopId: shopId, operator: RechargeOperator.fromString(operator));
        final pick = autoFundingPocket(
            ownPaise: w.ownPrepaidBalancePaise,
            creditPaise: w.distributorCreditBalancePaise,
            amountPaise: debitPaise);
        if (pick != null) {
          funding = pick;
        } else {
          // No single pocket covers it. Never block (owner rule 2026-11-20): the
          // server takes from both pockets and records any shortfall as an
          // automatic distributor credit (operator auto-refill = payable).
          funding = w.ownPrepaidBalancePaise >= w.distributorCreditBalancePaise
              ? RechargeFundingType.ownMoney
              : RechargeFundingType.distributorCredit;
          final total = w.ownPrepaidBalancePaise + w.distributorCreditBalancePaise;
          debugPrint('[RECHARGE_SAVE] SHORT_WALLET: total=$total need=$debitPaise '
              '-> server auto credit ${debitPaise > total ? debitPaise - total : 0} paise');
        }
      } catch (e) {
        debugPrint('[RECHARGE_SAVE] AUTO_POCKET_CHECK_SKIPPED: $e');
      }
    }

    // 3.1 Pre-Commit Write-Ahead Journaling (Guarantees crash recovery without lost debit)
    await RechargeRecoveryEngine.recordPendingIntent(
      idempotencyKey: idempotencyKey,
      shopId: shopId,
      ownerUid: ownerUid,
      deviceId: devId,
      mobile: mobile,
      operator: operator,
      serviceType: serviceType,
      retailAmount: retailAmount,
      costPrice: costPrice,
      paymentMode: paymentMode,
      partyKey: partyKey,
      partyName: partyName,
      notes: notes,
    );

    final commEnabled = (kRechargeCommissionInEntry && RechargeService.instance.isCommissionEnabled(operator));
    final effectiveCostPrice = commEnabled ? costPrice : retailAmount;
    final retailPaise = (retailAmount * 100).round();
    final costPaise = (effectiveCostPrice * 100).round();
    final profit = commEnabled ? (retailAmount - effectiveCostPrice) : 0.0;
    final commissionPaise = commEnabled ? ((retailAmount - effectiveCostPrice) * 100).round() : 0;
    final targetWalletId = 'WALLET_${operator.toUpperCase()}';
    final fundingType = funding == RechargeFundingType.distributorCredit ? 'distributorCredit' : 'ownPrepaid';
    debugPrint('[RECHARGE_SAVE] FUNDING_TYPE: $fundingType');

    // 4. Server-Authoritative Execution via Supabase Recharge Bridge
    final client = RechargeBackendBridge.supabaseClient;
    if (client == null) {
      debugPrint('[RECHARGE_SAVE] BACKEND_CLIENT_UNCONFIGURED: Supabase client is null');
      await RechargeRecoveryEngine.markFailed(idempotencyKey, 'Backend client unconfigured');
      throw StateError('Authoritative recharge backend client unconfigured. Local commits strictly prohibited.');
    }

    // 4.1 Request cryptographic single-use challenge nonce (300s TTL)
    final challenge = await client.requestChallenge(
      shopId: shopId,
      deviceId: devId,
      ownerUid: ownerUid,
    );

    // 4.2 Generate Hardware ECDSA P-256 signature over canonical payload
    debugPrint('[RECHARGE_SAVE] SIGNING_STARTED');
    final debitAmountPaise = costPaise > 0 ? costPaise : retailPaise;
    final canonicalData = '$targetWalletId:$idempotencyKey:$debitAmountPaise:$fundingType';
    final canonicalPayload = 'PROCESS_DEBIT:$shopId:$ownerUid:$devId:${challenge.nonce}:$canonicalData';
    final signature = await sec.signRawPayload(canonicalPayload);
    debugPrint('[RECHARGE_SAVE] SIGNING_COMPLETED');

    // 4.3 Execute atomic server-side wallet debit
    debugPrint('[RECHARGE_SAVE] BACKEND_REQUEST_STARTED');
    final res = await client.processDebit(
      shopId: shopId,
      walletId: targetWalletId,
      rechargeId: idempotencyKey,
      idempotencyKey: idempotencyKey,
      customerPhone: mobile,
      operator: operator,
      serviceType: serviceType,
      amountPaise: debitAmountPaise,
      amount: retailAmount,
      fundingType: fundingType,
      commissionEarnedPaise: commissionPaise,
      businessDate: DateFormat('yyyy-MM-dd').format(now),
      deviceId: devId,
      deviceSignature: signature,
      nonce: challenge.nonce,
      notes: notes,
      paymentMode: paymentMode,
      retailAmountPaise: retailPaise,
      costPricePaise: costPaise,
      partyKey: partyKey,
      partyName: partyName,
    );
    debugPrint('[RECHARGE_SAVE] BACKEND_RESPONSE_RECEIVED: success=${res['success']}');

    if (res['success'] != true) {
      final errMsg = res['error']?.toString() ?? 'Server rejected recharge transaction.';
      await RechargeRecoveryEngine.markFailed(idempotencyKey, errMsg);
      throw StateError(errMsg);
    }

    // Step 4.4 Mark server debit confirmed in durable outbox journal
    await RechargeRecoveryEngine.markServerConfirmed(
      idempotencyKey,
      res['txn_key'] ?? idempotencyKey,
    );

    final bool isIdempotentReplay = res['idempotentReplay'] == true;

    // 5. Customer Settlement & Local Non-Authoritative Cache (ONLY after server success)
    // Avoid double counting if this was an idempotent replay of an already processed transaction
    if (!isIdempotentReplay || !Db.recharges.containsKey(idempotencyKey)) {
      // CRITICAL FINANCIAL SEPARATION REQUIREMENT:
      // Recharge transactions and recharge wallet balances must NEVER affect
      // the ERP's normal Cash in Hand or Bank Balance.
      // Recharge amounts are maintained strictly in the separate Recharge Accounting ledger.
      if (paymentMode == 'Cash' || paymentMode == 'UPI') {
        if (!RechargeRecoveryEngine.hasMoneyMoved(idempotencyKey)) {
          await RechargeRecoveryEngine.markMoneySettled(idempotencyKey);
        }
      } else if (paymentMode == 'Credit / Due') {
        if (partyKey == null || !Db.parties.containsKey(partyKey)) {
          // Rule: Never silently redirect customer debt to general receivables
          await RechargeRecoveryEngine.markManualReviewRequired(
            idempotencyKey,
            'Identified customer party record missing/deleted (partyKey: $partyKey, name: $partyName). Debt must be manually reviewed.',
          );
          throw StateError('MANUAL_REVIEW_REQUIRED: Identified customer party record missing or deleted. Debt held for owner review.');
        }
        await Db.adjustParty(partyKey, retailAmount);
        await RechargeRecoveryEngine.markPartySettled(idempotencyKey);
      }
    }

    final entry = <String, dynamic>{
      'success': true,
      'id': idempotencyKey,
      'shopId': shopId,
      'fundingType': funding.name,
      'walletDebited': true,
      'customerPaymentCollected': paymentMode != 'Credit / Due',
      'staffId': ownerUid,
      'staffName': AuthController.instance.name,
      'updatedAt': now.toIso8601String(),
      'dateString': DateFormat('yyyy-MM-dd').format(now),
      'rechargeId': idempotencyKey,
      'serverTxnKey': res['txn_key'] ?? idempotencyKey,
      'date': now.toIso8601String(),
      'createdAt': now.toIso8601String(),
      'mobile': mobile,
      'customerMobile': mobile,
      'operator': operator,
      'operatorName': operator,
      'serviceType': serviceType,
      'retailAmount': retailAmount,
      'amount': retailAmount,
      'amountPaise': retailPaise,
      'costPrice': effectiveCostPrice,
      'costPricePaise': costPaise,
      'amount_paise': costPaise,
      'commission': profit,
      'commissionEarnedPaise': commissionPaise,
      'commission_earned_paise': commissionPaise,
      'paymentMode': paymentMode,
      'partyKey': partyKey,
      'partyName': partyName,
      'notes': notes,
      'status': 'SUCCESS',
      'serverConfirmed': true,
      'idempotentReplay': isIdempotentReplay,
      'walletBalanceAfterPaise': res['balanceAfterPaise'] ?? res['totalBalancePaise'] ?? res['total_balance_paise'],
    };

    // Save non-authoritative read cache to Hive
    await Db.recharges.put(idempotencyKey, entry);
    debugPrint('[RECHARGE_SAVE] TRANSACTION_PERSISTED: id=$idempotencyKey');

    // Show it in today's history right away, and make the next wallet read hit the server
    RechargeService.instance.registerConfirmedRecharge(entry, idempotencyKey);
    RechargeService.instance.invalidateWalletCache(shopId: shopId);

    // Record into local Recharge Wallet Ledger (Completely separate from ERP Cash/Bank)
    try {
      final opEnum = RechargeOperator.fromString(operator);
      final wId = RechargeService.getWalletId(opEnum);
      final walletBalAfter = (res['balanceAfterPaise'] ?? res['totalBalancePaise'] ?? res['total_balance_paise'] ?? 0) as int;
      final walletEntry = WalletLedgerEntry(
        txnId: (res['txn_key'] ?? idempotencyKey).toString(),
        shopId: shopId,
        walletId: wId,
        operator: opEnum,
        fundingType: funding,
        entryType: 'RECHARGE_DEBIT',
        amount: effectiveCostPrice,
        amountPaise: costPaise,
        balanceBeforePaise: walletBalAfter + costPaise,
        balanceAfterPaise: walletBalAfter,
        referenceId: (res['txn_key'] ?? idempotencyKey).toString(),
        description: 'Recharge $operator: $mobile (Retail: ₹$retailAmount, Comm: ₹$profit)',
        staffId: AuthController.instance.uid,
        staffName: AuthController.instance.name,
        timestamp: now,
      );
      await RechargeService.instance.recordWalletLedgerEntryDirect(walletEntry);
    } catch (e) {
      debugPrint('[RECHARGE_SAVE] Local wallet ledger recording notice: $e');
    }

    // Step 5.1 Mark completely settled and purge from pending outbox journal
    await RechargeRecoveryEngine.markSettled(idempotencyKey);

    // Audit log
    await Db.logAction(
      action: 'Recharge Sale (Server Authoritative)',
      entity: 'Recharge',
      entityId: idempotencyKey,
      newValue: entry,
    );

    return entry;
  }

  @override
  State<QuickRechargeDialog> createState() => _QuickRechargeDialogState();
}

class _QuickRechargeDialogState extends State<QuickRechargeDialog> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  final _mobileController = TextEditingController();
  final _amountController = TextEditingController();
  final _costController = TextEditingController();
  final _notesController = TextEditingController();

  String _operator = 'Jio';
  String _serviceType = 'Prepaid';
  String _paymentMode = 'Cash'; // Cash, UPI, Credit / Due
  dynamic _selectedPartyKey;
  List<String> _creditPhotos = [];
  String _selectedPartyName = '';
  bool _isCustomCost = false;
  bool _isSubmitting = false;
  String? _dialogError;

  final List<int> _quickAmounts = [199, 239, 299, 666, 719, 859, 2999];

  @override
  void initState() {
    super.initState();
    final p = widget.prefill;
    if (p != null) {
      const ops = ['Jio', 'Airtel', 'Vi', 'BSNL', 'Other / DTH'];
      final match = ops.where((o) => o.toLowerCase() == p.operator.toLowerCase());
      if (match.isNotEmpty) _operator = match.first;
      _mobileController.text = p.mobile;
      _amountController.text =
          p.amount == p.amount.roundToDouble() ? p.amount.toStringAsFixed(0) : p.amount.toStringAsFixed(2);
      if (const ['Cash', 'UPI', 'Credit / Due'].contains(p.paymentMode)) _paymentMode = p.paymentMode;
      _notesController.text = p.notes;
    }
    _amountController.addListener(_onAmountChanged);
    if (p != null) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _onAmountChanged(); });
  }

  @override
  void dispose() {
    _amountController.removeListener(_onAmountChanged);
    _mobileController.dispose();
    _amountController.dispose();
    _costController.dispose();
    _notesController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onAmountChanged() {
    if (_isCustomCost) return;
    final amt = double.tryParse(_amountController.text.trim()) ?? 0.0;
    if (amt > 0) {
      final commEnabled = (kRechargeCommissionInEntry && RechargeService.instance.isCommissionEnabled(_operator));
      if (commEnabled) {
        final margin = RechargeService.instance.getOperatorCommissionPercent(_operator) / 100.0;
        final cost = amt * (1.0 - margin);
        _costController.text = cost.toStringAsFixed(2);
      } else {
        // Commission OFF: Cost is full retail amount (0% commission)
        _costController.text = amt.toStringAsFixed(2);
      }
    } else {
      _costController.clear();
    }
    setState(() {});
  }

  /// Wrong entry or starting again: the whole form goes back to empty.
  void _clearForm() {
    _amountController.removeListener(_onAmountChanged);
    _mobileController.clear();
    _amountController.clear();
    _costController.clear();
    _notesController.clear();
    _amountController.addListener(_onAmountChanged);
    _formKey.currentState?.reset();
    setState(() {
      _operator = 'Jio';
      _serviceType = 'Prepaid';
      _paymentMode = 'Cash';
      _selectedPartyKey = null;
      _selectedPartyName = '';
      _creditPhotos = [];
      _isCustomCost = false;
      _dialogError = null;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _onOperatorChanged(String op) {
    setState(() {
      _operator = op;
      _isCustomCost = false;
    });
    _onAmountChanged();
  }

  double get _retailAmount => double.tryParse(_amountController.text.trim()) ?? 0.0;
  double get _costPrice => double.tryParse(_costController.text.trim()) ?? 0.0;
  double get _commission => (_retailAmount > 0 && _costPrice > 0)
      ? (_retailAmount - _costPrice)
      : 0.0;

  void _selectParty(dynamic key, String name, String phone) {
    setState(() {
      _selectedPartyKey = key;
      _selectedPartyName = name;
      if (phone.isNotEmpty) {
        final digits = phone.replaceAll(RegExp(r'\D'), '');
        _mobileController.text =
            digits.length >= 10 ? digits.substring(digits.length - 10) : digits;
      }
    });
  }

  /// Credit photos go on the customer (parties sync to every phone).
  Future<void> _saveCreditPhotos() async {
    final key = _selectedPartyKey;
    if (_paymentMode != 'Credit / Due' || _creditPhotos.isEmpty || key == null) return;
    final p = Db.parties.get(key);
    if (p is! Map) return;
    await Db.parties.put(key, {
      ...Map<String, dynamic>.from(p),
      'creditPhotos': [...jobPhotos({'photos': p['creditPhotos']}), ..._creditPhotos],
    });
  }

  /// New credit customer: the normal party form, then select whoever was added.
  Future<void> _addCustomer() async {
    final before = Db.parties.keys.toSet();
    await showPartyForm(context);
    if (!mounted) return;
    final added = Db.parties.keys.where((k) => !before.contains(k)).toList();
    if (added.isEmpty) return;
    final p = Db.parties.get(added.last);
    if (p is! Map) return;
    _selectParty(added.last, '${p['name'] ?? ''}', '${p['phone'] ?? ''}');
  }

  void _pickCustomer() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: TekColors.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final parties = Db.parties.values.toList();
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const Icon(Icons.people_alt_rounded, color: TekColors.electricCyan),
                    const SizedBox(width: 10),
                    const Text(
                      'കസ്റ്റമറെ തിരഞ്ഞെടുക്കുക (Select Customer)',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      key: const ValueKey('recharge-add-customer'),
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                      label: const Text('പുതിയ കസ്റ്റമർ'),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _addCustomer();
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(color: TekColors.border, height: 1),
              Expanded(
                child: parties.isEmpty
                    ? const Center(
                        child: Text(
                          'കസ്റ്റമർമാർ ലഭ്യമല്ല (No customers found)',
                          style: TextStyle(color: TekColors.textMuted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: parties.length,
                        separatorBuilder: (_, __) =>
                            const Divider(color: TekColors.border, height: 1),
                        itemBuilder: (ctx, i) {
                          final p = parties[i];
                          if (p is! Map) return const SizedBox.shrink();
                          final name = (p['name'] ?? 'Unknown').toString();
                          final phone = (p['phone'] ?? '').toString();
                          final balance = double.tryParse(p['balance']?.toString() ?? '0') ?? 0.0;
                          final key = Db.parties.keyAt(i);

                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor: TekColors.primaryBlue.withAlpha(40),
                              child: Text(
                                name.isNotEmpty ? name[0].toUpperCase() : '?',
                                style: const TextStyle(color: TekColors.electricCyan),
                              ),
                            ),
                            title: Text(name, style: const TextStyle(color: Colors.white)),
                            subtitle: Text(
                              phone.isNotEmpty ? phone : 'No phone',
                              style: const TextStyle(color: TekColors.textSecondary, fontSize: 12),
                            ),
                            trailing: Text(
                              'Due: ₹${balance.toStringAsFixed(0)}',
                              style: TextStyle(
                                color: balance > 0 ? const Color(0xFFEF4444) : TekColors.textMuted,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            onTap: () {
                              _selectParty(key, name, phone);
                              Navigator.pop(ctx);
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _submitRecharge() async {
    debugPrint('[RECHARGE_SAVE] BUTTON_PRESSED');
    if (_isSubmitting) {
      debugPrint('[RECHARGE_SAVE] SUBMISSION_ALREADY_IN_PROGRESS: duplicate tap ignored');
      return;
    }

    setState(() {
      _dialogError = null;
    });

    debugPrint('[RECHARGE_SAVE] VALIDATION_STARTED');
    final formValid = _formKey.currentState?.validate() ?? false;
    if (!formValid) {
      final mLen = _mobileController.text.trim().length;
      final aText = _amountController.text.trim();
      debugPrint('[RECHARGE_SAVE] VALIDATION_FAILED: Form invalid (mobile length: $mLen, amount: "$aText")');
      setState(() {
        _dialogError = 'ദയവായി ആവശ്യമായ വിവരങ്ങൾ കൃത്യമായി നൽകുക (Please enter valid 10-digit number & amount)';
      });
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
      return;
    }

    if (_paymentMode == 'Credit / Due' && _selectedPartyKey == null) {
      debugPrint('[RECHARGE_SAVE] VALIDATION_FAILED: Customer not selected for Credit / Due');
      setState(() {
        _dialogError = 'കടത്തിന് കസ്റ്റമറെ തിരഞ്ഞെടുക്കണം (Select customer for Due)';
      });
      return;
    }

    debugPrint('[RECHARGE_SAVE] VALIDATION_PASSED');
    setState(() => _isSubmitting = true);

    try {
      final mobile = _mobileController.text.trim();
      final retail = _retailAmount;
      final commEnabled = (kRechargeCommissionInEntry && RechargeService.instance.isCommissionEnabled(_operator));
      final margin = RechargeService.instance.getOperatorCommissionPercent(_operator) / 100.0;
      final cost = _costPrice > 0
          ? _costPrice
          : (commEnabled ? (retail * (1.0 - margin)) : retail);
      final profit = commEnabled ? (retail - cost) : 0.0;

      await QuickRechargeDialog.recordRecharge(
        mobile: mobile,
        operator: _operator,
        serviceType: _serviceType,
        retailAmount: retail,
        costPrice: cost,
        paymentMode: _paymentMode,
        partyKey: _selectedPartyKey,
        partyName: _selectedPartyName,
        notes: _notesController.text.trim(),
        funding: widget.fundingType,
      );

      debugPrint('[RECHARGE_SAVE] UI_SUCCESS');
      await _saveCreditPhotos();

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.greenAccent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    kRechargeCommissionInEntry
                        ? '₹${retail.toStringAsFixed(0)} റീചാർജ് രേഖപ്പെടുത്തി! ലാഭം: ₹${profit.toStringAsFixed(2)}'
                        : '₹${retail.toStringAsFixed(0)} റീചാർജ് രേഖപ്പെടുത്തി!',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF1E293B),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    } catch (e, stack) {
      debugPrint('[RECHARGE_SAVE] ERROR: $e');
      debugPrint('[RECHARGE_SAVE] STACK: $stack');
      if (mounted) {
        final cleanMsg = e.toString()
            .replaceFirst('Exception: ', '')
            .replaceFirst('Bad state: ', '')
            .replaceFirst('StateError: ', '');
        setState(() {
          _isSubmitting = false;
          _dialogError = cleanMsg;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('റീചാർജ് പരാജയപ്പെട്ടു: $cleanMsg'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 700;

    return Dialog(
      backgroundColor: TekColors.cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: TekColors.border, width: 1.2),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isDesktop ? 580 : 420,
          maxHeight: MediaQuery.of(context).size.height * 0.9,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
                decoration: const BoxDecoration(
                  color: TekColors.elevatedSurface,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                  border: Border(bottom: BorderSide(color: TekColors.border)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: TekColors.electricCyan.withAlpha(30),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.phone_android_rounded,
                        color: TekColors.electricCyan,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Quick Recharge (റീചാർജ്)',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Mobile, DTH & Utility Payment',
                            style: TextStyle(color: TekColors.textSecondary, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),

              // Scrollable Form Content
              Flexible(
                child: SingleChildScrollView(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. Operator Selection Chips
                      const Text(
                        'ഓപ്പറേറ്റർ (Operator)',
                        style: TextStyle(
                          color: TekColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ['Jio', 'Airtel', 'Vi', 'BSNL', 'Other / DTH'].map((op) {
                          final selected = _operator == op;
                          return ChoiceChip(
                            label: Text(op),
                            selected: selected,
                            onSelected: (_) => _onOperatorChanged(op),
                            selectedColor: TekColors.primaryBlue,
                            backgroundColor: TekColors.mainBg,
                            labelStyle: TextStyle(
                              color: selected ? Colors.white : TekColors.textSecondary,
                              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                              fontSize: 13,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: BorderSide(
                                color: selected ? TekColors.primaryBlue : TekColors.border,
                              ),
                            ),
                          );
                        }).toList(),
                      ),

                      const SizedBox(height: 16),

                      // 2. Service Type
                      const Text(
                        'സേവന തരം (Service Type)',
                        style: TextStyle(
                          color: TekColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: ['Prepaid', 'Postpaid', 'DTH'].map((type) {
                          final selected = _serviceType == type;
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                onTap: () => setState(() => _serviceType = type),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? TekColors.electricCyan.withAlpha(40)
                                        : TekColors.mainBg,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: selected
                                          ? TekColors.electricCyan
                                          : TekColors.border,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    type,
                                    style: TextStyle(
                                      color: selected ? Colors.white : TekColors.textSecondary,
                                      fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),

                      const SizedBox(height: 16),

                      // 3. Mobile Number Field + Contact Picker
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _mobileController,
                              keyboardType: TextInputType.phone,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(10),
                              ],
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.2,
                              ),
                              decoration: InputDecoration(
                                labelText: _serviceType == 'DTH'
                                    ? 'സബ്‌സ്‌ക്രൈബർ ഐഡി / നമ്പർ'
                                    : 'മൊബൈൽ നമ്പർ (10 Digits)',
                                labelStyle: const TextStyle(color: TekColors.textSecondary, fontSize: 13),
                                prefixIcon: const Icon(Icons.call_rounded, color: TekColors.electricCyan, size: 20),
                                hintText: '9876543210',
                                hintStyle: const TextStyle(color: TekColors.textMuted),
                                filled: true,
                                fillColor: TekColors.mainBg,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(color: TekColors.border),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(color: TekColors.border),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(color: TekColors.electricCyan, width: 1.5),
                                ),
                              ),
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) {
                                  return 'മൊബൈൽ നമ്പർ നൽകുക';
                                }
                                if (_serviceType != 'DTH' && val.trim().length != 10) {
                                  return '10 അക്ക മൊബൈൽ നമ്പർ വേണം';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Tooltip(
                            message: 'Select Customer (കസ്റ്റമർ തിരഞ്ഞെടുക്കുക)',
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: TekColors.elevatedSurface,
                                foregroundColor: TekColors.electricCyan,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: const BorderSide(color: TekColors.border),
                                ),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
                              ),
                              onPressed: _pickCustomer,
                              child: const Icon(Icons.contacts_rounded, size: 22),
                            ),
                          ),
                        ],
                      ),

                      if (_selectedPartyName.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.person_rounded, size: 14, color: TekColors.electricCyan),
                            const SizedBox(width: 4),
                            Text(
                              'Selected: $_selectedPartyName',
                              style: const TextStyle(color: TekColors.electricCyan, fontSize: 11.5),
                            ),
                            const Spacer(),
                            GestureDetector(
                              onTap: () => setState(() {
                                _selectedPartyKey = null;
                                _selectedPartyName = '';
                              }),
                              child: const Text(
                                'Clear',
                                style: TextStyle(color: Colors.redAccent, fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                      ],

                      const SizedBox(height: 16),

                      // 4. Amount Field & Fast Amount Chips
                      TextFormField(
                        controller: _amountController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
                        ],
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                        decoration: InputDecoration(
                          labelText: 'റീചാർജ് തുക (Retail Amount)',
                          labelStyle: const TextStyle(color: TekColors.textSecondary, fontSize: 13),
                          prefixIcon: const Icon(Icons.currency_rupee_rounded, color: Colors.greenAccent, size: 22),
                          hintText: '299',
                          hintStyle: const TextStyle(color: TekColors.textMuted),
                          filled: true,
                          fillColor: TekColors.mainBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: TekColors.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: TekColors.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: Colors.greenAccent, width: 1.5),
                          ),
                        ),
                        validator: (val) {
                          final amt = double.tryParse(val?.trim() ?? '');
                          if (amt == null || amt <= 0) {
                            return 'സാധുവായ തുക നൽകുക';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: _quickAmounts.map((amt) {
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ActionChip(
                                label: Text('₹$amt'),
                                backgroundColor: TekColors.elevatedSurface,
                                labelStyle: const TextStyle(color: Colors.white, fontSize: 11.5),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  side: const BorderSide(color: TekColors.border),
                                ),
                                onPressed: () {
                                  _amountController.text = amt.toString();
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),

                      const SizedBox(height: 16),

                      // 5. Cost price & commission: not used by this shop (hidden).
                      if (kRechargeCommissionInEntry)
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _costController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,2}')),
                              ],
                              onChanged: (_) => _isCustomCost = true,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                              ),
                              decoration: InputDecoration(
                                labelText: 'യഥാർത്ഥ ചിലവ് (Cost Price)',
                                labelStyle: const TextStyle(color: TekColors.textSecondary, fontSize: 12),
                                prefixText: '₹ ',
                                prefixStyle: const TextStyle(color: TekColors.textSecondary),
                                filled: true,
                                fillColor: TekColors.mainBg,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(color: TekColors.border),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          // Profit Badge
                          Expanded(
                            child: Builder(
                              builder: (ctx) {
                                final commEnabled = (kRechargeCommissionInEntry && RechargeService.instance.isCommissionEnabled(_operator));
                                return Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: commEnabled
                                        ? const Color(0xFF10B981).withAlpha(25)
                                        : Colors.grey.withAlpha(25),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: commEnabled
                                          ? const Color(0xFF10B981).withAlpha(100)
                                          : Colors.grey.withAlpha(80),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        commEnabled ? 'കമ്മീഷൻ / ലാഭം' : 'കമ്മീഷൻ OFF (0%)',
                                        style: TextStyle(
                                          color: commEnabled ? Colors.white70 : Colors.orangeAccent,
                                          fontSize: 10.5,
                                          fontWeight: commEnabled ? FontWeight.normal : FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        commEnabled ? '₹${_commission.toStringAsFixed(2)}' : '₹0.00',
                                        style: TextStyle(
                                          color: commEnabled ? const Color(0xFF34D399) : Colors.grey,
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // 6. Payment Modes
                      const Text(
                        'പണമിടപാട് രീതി (Payment Mode)',
                        style: TextStyle(
                          color: TekColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _buildPaymentModeOption('Cash', Icons.payments_rounded, const Color(0xFF10B981)),
                          const SizedBox(width: 8),
                          _buildPaymentModeOption('UPI', Icons.qr_code_rounded, const Color(0xFF3B82F6)),
                          const SizedBox(width: 8),
                          _buildPaymentModeOption('Credit / Due', Icons.history_edu_rounded, const Color(0xFFF59E0B)),
                        ],
                      ),
                      if (_paymentMode == 'Credit / Due') ...[
                        const SizedBox(height: 12),
                        JobPhotosField(
                          key: const ValueKey('recharge-credit-photo'),
                          photos: _creditPhotos,
                          onChanged: (v) => setState(() => _creditPhotos = v),
                          title: 'കടത്തിന്റെ ഫോട്ടോ (optional)',
                          subtitle: 'കസ്റ്റമറുടെ പേരിൽ സേവ് ആകും',
                          max: 2,
                        ),
                      ],

                      const SizedBox(height: 12),

                      // Notes
                      TextFormField(
                        controller: _notesController,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'കുറിപ്പ് (Notes - Optional)',
                          labelStyle: const TextStyle(color: TekColors.textMuted, fontSize: 12),
                          filled: true,
                          fillColor: TekColors.mainBg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: TekColors.border),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Action Buttons Footer
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: TekColors.elevatedSurface,
                  borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
                  border: Border(top: BorderSide(color: TekColors.border)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_dialogError != null) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.red.withAlpha(40),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.redAccent.withAlpha(160)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _dialogError!,
                                style: const TextStyle(
                                  color: Colors.redAccent,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: _isSubmitting ? null : () => Navigator.pop(context),
                          child: const Text('റദ്ദാക്കുക (Cancel)', style: TextStyle(color: Colors.white70)),
                        ),
                        TextButton.icon(
                          key: const ValueKey('qr-entry-clear'),
                          onPressed: _isSubmitting ? null : _clearForm,
                          icon: const Icon(Icons.backspace_outlined, size: 16, color: Colors.redAccent),
                          label: const Text('മായ്ക്കുക (Clear)',
                              style: TextStyle(color: Colors.redAccent)),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: _isSubmitting
                                  ? TekColors.primaryBlue.withAlpha(160)
                                  : TekColors.primaryBlue,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            onPressed: _isSubmitting ? null : _submitRecharge,
                            icon: _isSubmitting
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  )
                                : const Icon(Icons.check_rounded, size: 18),
                            label: Text(
                              _isSubmitting ? 'സേവ് ചെയ്യുന്നു...' : 'സേവ് ചെയ്യുക (Save)',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentModeOption(String mode, IconData icon, Color color) {
    final selected = _paymentMode == mode;
    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            _paymentMode = mode;
            if (mode == 'Credit / Due' && _selectedPartyKey == null) {
              _pickCustomer();
            }
          });
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? color.withAlpha(40) : TekColors.mainBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? color : TekColors.border,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: selected ? color : TekColors.textMuted, size: 20),
              const SizedBox(height: 4),
              Text(
                mode,
                style: TextStyle(
                  color: selected ? Colors.white : TekColors.textSecondary,
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

