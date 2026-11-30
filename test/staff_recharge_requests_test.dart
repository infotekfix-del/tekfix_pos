// Staff recharge entries from the phone; the owner confirms them on the PC.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:tekfix_erp_pos/main.dart';
import 'package:tekfix_erp_pos/recharge/staff_recharge_requests.dart';
import 'package:tekfix_erp_pos/recharge/staff_recharge_screen.dart';

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 15; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  final store = RechargeRequestStore.instance;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final dir = await Directory.systemTemp.createTemp('tekfix_rc_req_');
    Hive.init(dir.path);
    for (final b in allBoxes) {
      if (!Hive.isBoxOpen(b)) await Hive.openBox(b);
    }
  });

  test('entry rules', () {
    String? e(String m, String op, double a, String pay, [String c = '']) =>
        rechargeRequestError(
            mobile: m, operator: op, amount: a, paymentMode: pay, customerName: c);
    expect(e('12345', 'Jio', 199, 'Cash'), contains('10 അക്ക'));
    expect(e('9846012345', 'Jio', 0, 'Cash'), contains('തുക'));
    expect(e('9846012345', 'Jio', 199, 'Credit / Due'), contains('പേര്'));
    expect(e('9846012345', 'Jio', 199, 'Credit / Due', 'Anu'), isNull);
    expect(e('3012345678', 'Other / DTH', 300, 'UPI'), isNull); // DTH id
    expect(e('9846012345', 'Airtel', 299, 'UPI'), isNull);
  });

  test('staff entry waits; owner confirm saves once with the same id',
      () async {
    await Db.settings.delete('staff_recharge_requests_local');
    final r = await store.submit(
      shopId: '',
      mobile: '+91 98460 12345',
      operator: 'Jio',
      serviceType: 'Prepaid',
      amount: 299,
      paymentMode: 'Cash',
      staffId: 'u1',
      staffName: 'SHAHAL',
    );
    expect(r.mobile, '9846012345');
    expect(r.status, RechargeRequestStatus.pending);
    final pending = await store.watch('', pendingOnly: true).first;
    expect(pending.single.id, r.id);

    final calls = <Map<String, dynamic>>[];
    Future<Map<String, dynamic>> fake({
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
    }) async {
      calls.add({
        'mobile': mobile,
        'amount': retailAmount,
        'mode': paymentMode,
        'key': customIdempotencyKey,
        'notes': notes,
      });
      return {'id': customIdempotencyKey};
    }

    final done = await store.confirm('', r, record: fake);
    expect(done.status, RechargeRequestStatus.confirmed);
    expect(calls.single['key'], r.id); // idempotent: same id every time
    expect(calls.single['amount'], 299);
    expect(calls.single['notes'], contains('SHAHAL'));
    // A confirmed entry is never saved again.
    await store.confirm('', done, record: fake);
    expect(calls.length, 1);
    expect(await store.watch('', pendingOnly: true).first, isEmpty);

    final mine = await store.watch('', staffId: 'u1').first;
    expect(mine.single.status, RechargeRequestStatus.confirmed);
  });

  test('reject debits nothing; credit needs a customer', () async {
    await Db.settings.delete('staff_recharge_requests_local');
    final r = await store.submit(
      shopId: '',
      mobile: '9846012345',
      operator: 'Vi',
      serviceType: 'Prepaid',
      amount: 199,
      paymentMode: 'Credit / Due',
      customerName: 'Anu',
      staffId: 'u1',
      staffName: 'S',
    );
    // Customer list (CRM) not open in this test -> refused, nothing saved.
    await expectLater(
        store.confirm('', r,
            record: ({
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
            }) async =>
                fail('must not save')),
        throwsStateError);
    final rejected = await store.reject('', r, reason: 'wrong number');
    expect(rejected.status, RechargeRequestStatus.rejected);
    expect(await store.watch('', pendingOnly: true).first, isEmpty);
  });

  testWidgets('phone: record a recharge, it shows as waiting', (t) async {
    await t.runAsync(() => Db.settings.delete('staff_recharge_requests_local'));
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(
      home: StaffRechargeScreen(shopId: '', staffId: 'u1', staffName: 'SHAHAL'),
    ));
    await t.pump();
    expect(t.takeException(), isNull);

    await t.scrollUntilVisible(find.byKey(const ValueKey('rc-save')), 300,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.byKey(const ValueKey('rc-save')));
    await t.pump();
    expect(find.byKey(const ValueKey('rc-error')), findsOneWidget);

    await t.scrollUntilVisible(find.byKey(const ValueKey('rc-mobile')), -300,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const ValueKey('rc-mobile')), '9846012345');
    await t.tap(find.byKey(const ValueKey('rc-op-Airtel')));
    await t.pump();
    await t.ensureVisible(find.byKey(const ValueKey('rc-amt-349')));
    await t.tap(find.byKey(const ValueKey('rc-amt-349')));
    await t.pump();
    await t.ensureVisible(find.byKey(const ValueKey('rc-pay-UPI')));
    await t.tap(find.byKey(const ValueKey('rc-pay-UPI')));
    await t.pump();
    await t.ensureVisible(find.byKey(const ValueKey('rc-save')));
    await t.tap(find.byKey(const ValueKey('rc-save')));
    await settle(t);
    expect(t.takeException(), isNull);

    final list = (Db.settings.get('staff_recharge_requests_local') as List);
    expect(list.length, 1);
    expect((list.single as Map)['operator'], 'Airtel');
    expect((list.single as Map)['amount'], 349);
    expect((list.single as Map)['paymentMode'], 'UPI');
    await t.scrollUntilVisible(find.text('കാത്തിരിക്കുന്നു'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('കാത്തിരിക്കുന്നു'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
  });
}
