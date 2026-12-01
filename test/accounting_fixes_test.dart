// Money / accounting fixes: bank <-> cash transfer, phone sales (card,
// service advance, customer link), bill cancel refunds, expense voids.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/expenses/expense_service.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/pos/daily_register_models.dart';
import 'package:tekfix_erp_pos/pos/pos_models.dart';
import 'package:tekfix_erp_pos/pos/pos_service.dart';

void main() {
  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_accounting_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
    await Db.settings.put('shop_id', 'shop_acc');
  });

  setUp(() async {
    await Db.bank.clear();
    await Db.sales.clear();
    await Db.parties.clear();
    await Db.items.clear();
  });

  test('bank -> cash transfer moves money, is not income or drawer cash',
      () async {
    await Db.bank.put('bank_balance', 5000.0);
    await Db.bank.put('cash_in_hand', 1000.0);
    await Db.transferMoney(toCash: true, amount: 3000);
    expect(Db.bankBalance, 2000.0);
    expect(Db.cash, 4000.0);
    await Db.transferMoney(toCash: false, amount: 500, note: 'deposit');
    expect(Db.bankBalance, 2500.0);
    expect(Db.cash, 3500.0);

    final log = (Db.bank.get('txn_log') as List).cast<Map>();
    expect(log, hasLength(4));
    expect(log.every((e) => e['category'] == 'transfer'), isTrue);
    // The counter drawer (Daily Register) is not changed by a transfer.
    final today = DateTime.now().toIso8601String().substring(0, 10);
    expect(OtherCashFlows.fromLog(log, today).net, 0);
    expect(() => Db.transferMoney(toCash: true, amount: 0), throwsArgumentError);
  });

  test('phone sale: card to bank, advance not owed, customer linked',
      () async {
    final itemKey = await Db.items.add(
        {'_id': 'it-1', 'name': 'Display', 'stock': 5, 'sellingPrice': 9000.0});
    const item = PosItem(
        id: 'it-1', name: 'Display', sellingPrice: 9000, minPrice: 0, stock: 5);

    // Service bill: 9000 total, 2000 advance taken earlier, 7000 by card.
    final inv = await PosService.instance.completeSale(
      shopId: 'shop_acc',
      staffId: 'S1',
      staffName: 'Staff',
      cartItems: [PosCartItem(item: item, unitPrice: 9000)],
      payment: const PosPayment(
          mode: 'Card', totalAmount: 7000, cardAmount: 7000),
      subtotal: 9000,
      discount: 0,
      total: 9000,
      customerName: 'Anjali',
      customerPhone: '9447112233',
      serviceJobId: 'JOB-1',
      serviceAdvanceApplied: 2000,
    );
    expect(inv.invoiceId, isNotEmpty);
    final sale = Map<String, dynamic>.from(Db.sales.values.single as Map);
    expect(sale['due'], 0.0); // the advance is not owed again
    expect(Db.bankBalance, 7000.0); // card money reached the bank
    expect(Db.items.get(itemKey)['stock'], 4);
  });

  test('cancelling a phone credit bill takes the due off the customer',
      () async {
    final partyKey = await Db.parties
        .add({'_id': 'cust-1', 'name': 'Ravi', 'type': 'Customer', 'balance': 600.0});
    // Phone / staff bills stored only the CRM customerId.
    final saleKey = await Db.sales.add({
      'invoice': 'TF-1',
      'customerId': 'cust-1',
      'total': 1000.0,
      'cash': 0.0,
      'upi': 0.0,
      'card': 400.0,
      'due': 600.0,
      'items': [],
    });
    await Db.bank.put('bank_balance', 400.0);
    await Db.cancelSale(saleKey);
    expect(Db.parties.get(partyKey)['balance'], 0.0);
    expect(Db.bankBalance, 0.0); // card part refunded from the bank
  });

  test('voiding a staff salary expense returns money to the account used',
      () async {
    await Db.bank.put('bank_balance', 0.0);
    await Db.bank.put('cash_in_hand', 0.0);
    await Db.expenses.put('sal-1', {
      'title': 'Salary: Arun',
      'category': 'Staff Salary',
      'amount': 800.0,
      'mode': 'UPI',
    });
    await ExpenseService.instance.voidExpense(
        shopId: 'shop_acc',
        expenseId: 'sal-1',
        voidedByUid: 'o',
        voidedByName: 'Owner');
    expect(Db.bankBalance, 800.0);
    expect(Db.cash, 0.0);
  });
}
