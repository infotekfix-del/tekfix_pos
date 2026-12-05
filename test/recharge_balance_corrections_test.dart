// Owner corrections: wrong morning / closing balance, wrong distributor
// payment (in-memory accounting backend; the server mirrors these rules).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/recharge/recharge_accounting_backend.dart';
import 'package:tekfix_erp_pos/recharge/recharge_accounting_service.dart';
import 'package:tekfix_erp_pos/recharge/recharge_models.dart';
import 'package:tekfix_erp_pos/recharge/recharge_period_accounting.dart';

const owner = AccountingActor(uid: 'owner1', name: 'Owner', isOwner: true);
const staff = AccountingActor(uid: 'staff1', name: 'Staff', isOwner: false);
const shop = 'shop_test';
const jio = RechargeOperator.jio;
int rs(num r) => (r * 100).round();

void main() {
  setUpAll(() async {
    Hive.init((await Directory.systemTemp.createTemp('tekfix_corr_')).path);
  });
  tearDown(() => RechargeAccountingService.instance.resetForTesting());

  final closeAt = DateTime.utc(2026, 12, 4, 16, 30);
  LocalAccountingBackend backend() {
    var t = DateTime.utc(2026, 12, 5, 3, 30);
    final b = LocalAccountingBackend(clock: () => t = t.add(const Duration(minutes: 1)))
      ..seedClosing(VerifiedClosing(operator: jio, actualPaise: rs(500), at: closeAt, periodId: 'p0'))
      ..seedDistributor('d1', 'Jio Agent', defaultOperator: jio);
    RechargeAccountingService.instance
      ..useBackendForTesting(b)
      ..isOnline = () async => true;
    return b;
  }

  final svc = RechargeAccountingService.instance;

  test('wrong morning balance is corrected; unexplained follows the new value', () async {
    backend();
    await svc.verifyMorning(shopId: shop, actor: owner, operator: jio, morningActualPaise: rs(15000), periodId: periodIdFor(jio, closeAt));
    var m = (await svc.periodState(shop))[jio]!.morning!;
    expect(m.check.unexplainedPaise, rs(14500));

    await svc.correctMorning(
        shopId: shop, actor: owner, operator: jio, newPaise: rs(1500), reason: 'typed extra zero');
    m = (await svc.periodState(shop))[jio]!.morning!;
    expect(m.morningActualPaise, rs(1500));
    expect(m.check.unexplainedPaise, rs(1000));
  });

  test('staff cannot correct; a reason is required; no morning -> refused', () async {
    backend();
    await expectLater(
        svc.correctMorning(shopId: shop, actor: staff, operator: jio, newPaise: rs(1), reason: 'x'),
        throwsA(isA<AccountingException>()));
    await expectLater(
        svc.correctMorning(shopId: shop, actor: owner, operator: jio, newPaise: rs(1), reason: 'x'),
        throwsA(isA<AccountingException>().having((e) => e.code, 'code', 'NO_MORNING')));
  });

  test('last closing can be corrected only before the next morning', () async {
    backend();
    await svc.correctClosing(shopId: shop, actor: owner, operator: jio, newPaise: rs(700), reason: 'typo');
    expect((await svc.periodState(shop))[jio]!.previousClosing!.actualPaise, rs(700));

    await svc.verifyMorning(shopId: shop, actor: owner, operator: jio, morningActualPaise: rs(700), periodId: periodIdFor(jio, closeAt));
    await expectLater(
        svc.correctClosing(shopId: shop, actor: owner, operator: jio, newPaise: rs(800), reason: 'again'),
        throwsA(isA<AccountingException>().having((e) => e.code, 'code', 'LOCKED_PERIOD')));
  });

  test('a wrong distributor payment is deleted once and no longer counts as paid', () async {
    final b = backend();
    await b.seedSettlementCredit();
    await svc.distributorPayment(
        shopId: shop, actor: owner, distributorId: 'd1', operator: jio, amountPaise: rs(5000),
        paymentMode: 'Cash', paymentDate: DateTime.utc(2026, 12, 5, 3, 30));
    expect((await svc.settlement(shop)).account('d1', jio)!.paidPaise, rs(5000));

    final rows = await svc.distributorEntries(shop, 'd1', jio);
    expect(rows.single.canVoid, isTrue);
    await svc.voidDistributorPayment(
        shopId: shop, actor: owner, entryId: rows.single.entryId, reason: 'entered twice');

    expect((await svc.settlement(shop)).account('d1', jio)?.paidPaise ?? 0, 0);
    expect(b.cashBankVouchers, isEmpty);
    final after = await svc.distributorEntries(shop, 'd1', jio);
    expect(after.single.voided, isTrue);
    expect(after.single.canVoid, isFalse);
  });
}

extension on LocalAccountingBackend {
  Future<void> seedSettlementCredit() async => seedSettlement(SettlementEntry(
      distributorId: 'd1', distributorName: 'Jio Agent', operator: jio,
      kind: SettlementEntryKind.creditLoad, amountPaise: rs(10000), at: DateTime.utc(2026, 12, 5, 3)));
}
