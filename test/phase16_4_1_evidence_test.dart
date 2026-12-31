import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/auth/auth_controller.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/security/staging_identity_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('tekfix_phase16_4_1_evidence_');
    Hive.init(tempDir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  tearDownAll(() async {
    try {
      await Hive.close().timeout(const Duration(seconds: 2), onTimeout: () => null);
    } catch (_) {}
    if (tempDir.existsSync()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  setUp(() async {
    for (final b in allBoxes) {
      if (Hive.isBoxOpen(b)) await Hive.box(b).clear();
    }
    final auth = AuthController.instance;
    await auth.signIn(
      StagingIdentityService.defaultShopId,
      'staging-owner@tekfix.internal',
      AuthController.defaultStagingPassword,
    );
  });

  group('Phase 16.4.1 Evidence Verification Suite', () {
    // ------------------------------------------------------------------------
    // 1. Isolated Staging Backup & Restore Test
    // ------------------------------------------------------------------------
    test('1. Isolated Staging Backup & Restore Test verifies Cash, Bank, Receivables', () async {
      print('\n--- BACKUP & RESTORE VERIFICATION START ---');

      // Seed 1: Cash and Bank
      await Db.bank.put('cash_in_hand', 18450.50);
      await Db.bank.put('bank_balance', 92300.75);
      await Db.bank.put('txn_log', [
        {
          'date': '2026-11-11T12:00:00.000',
          'account': 'Cash',
          'amount': 500.0,
          'note': 'Test Cash Opening (Txn: TXN_INIT_CASH)',
        },
        {
          'date': '2026-11-11T12:05:00.000',
          'account': 'Bank',
          'amount': 1000.0,
          'note': 'Test Bank Opening (Txn: TXN_INIT_BANK)',
        }
      ]);

      // Seed 2: Customer Receivables
      final custKey = await Db.parties.add({
        'name': 'Fathima Electronics',
        'phone': '9847123456',
        'balance': 1420.00,
        'type': 'customer',
      });

      print('[PRE-BACKUP STATE]');
      print('  Cash in Hand: ₹${Db.cash}');
      print('  Bank Balance: ₹${Db.bankBalance}');
      print('  Customer Receivable: ${Db.parties.get(custKey)['name']} -> ₹${Db.parties.get(custKey)['balance']}');

      // Execute Export
      final backupJson = Db.exportAll();
      expect(backupJson.isNotEmpty, isTrue);
      print('  Generated Backup Size: ${backupJson.length} bytes');

      // Wipe all boxes to simulate a blank machine or destroyed storage
      for (final b in allBoxes) {
        if (Hive.isBoxOpen(b) && b != boxSyncQueue) await Hive.box(b).clear();
      }

      print('\n[POST-WIPE BLANK STATE]');
      print('  Cash in Hand: ₹${Db.cash}');
      print('  Bank Balance: ₹${Db.bankBalance}');
      print('  Customer Records: ${Db.parties.length}');

      expect(Db.cash, equals(0.0));
      expect(Db.bankBalance, equals(0.0));
      expect(Db.parties.isEmpty, isTrue);

      // Execute Restore
      final recordCount = await Db.importAll(backupJson);
      print('\n[POST-RESTORE VERIFICATION]');
      print('  Restored Records Count: $recordCount');
      print('  Restored Cash: ₹${Db.cash}');
      print('  Restored Bank Balance: ₹${Db.bankBalance}');
      print('  Restored Customer: ${Db.parties.get(custKey)['name']} -> ₹${Db.parties.get(custKey)['balance']}');

      // Assertions
      expect(Db.cash, equals(18450.50));
      expect(Db.bankBalance, equals(92300.75));
      expect(Db.parties.get(custKey)['name'], equals('Fathima Electronics'));
      expect(Db.parties.get(custKey)['balance'], equals(1420.00));
      print('--- BACKUP & RESTORE VERIFICATION COMPLETE: ALL RESTORED WITH 100% FIDELITY ---\n');
    });

  });
}
