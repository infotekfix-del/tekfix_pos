import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/recharge/recharge_models.dart';
import 'package:tekfix_erp_pos/recharge/refill_sms_parser.dart';

void main() {
  final at = DateTime(2026, 12, 7, 10);

  test('Airtel refill: ₹1,039 = ₹1,000 payable + ₹39 commission', () {
    final r = RefillSmsParser.parse('AIRTEL-S',
        'Dear Retailer, Rs. 1039.0 has been successfully collected against purchase ID: 1394364595', at)!;
    expect(r.operator, RechargeOperator.airtel);
    expect(r.amountPaise, 103900);
    expect(r.reference, '1394364595');
    expect(r.payablePaise, 100000);
    expect(r.defaultCommissionPaise, 3900);
    expect(r.dedupeKey, 'airtel:1394364595');
  });

  test('Jio refill: ₹1,545 = ₹1,500 + ₹45, new balance read', () {
    final r = RefillSmsParser.parse(
        'JZ-JIONET-S',
        'Dear Agent, Your Wallet has been credited with Rs. 1545 against Auto-refill Order 2658981374 '
            'from Partner ID 0660601835. Your new balance is Rs. 1954.09.\n\nThank You,\nTeam Jio',
        at)!;
    expect(r.operator, RechargeOperator.jio);
    expect(r.amountPaise, 154500);
    expect(r.reference, '2658981374');
    expect(r.newBalancePaise, 195409);
    expect(r.payablePaise, 150000);
    expect(r.defaultCommissionPaise, 4500);
  });

  test('Vi refill: ₹2,080 = ₹2,000 + ₹80, new balance read', () {
    final r = RefillSmsParser.parse(
        'VD-ViCARE',
        'Transfer of product(s) eTopUP:2080 has been done by 8593020240. Your new balance of '
            'product(s) eTopUP:2352.79. Transaction ID is KRCT26120610192077',
        at)!;
    expect(r.operator, RechargeOperator.vi);
    expect(r.amountPaise, 208000);
    expect(r.reference, 'KRCT26120610192077');
    expect(r.newBalancePaise, 235279);
    expect(r.payablePaise, 200000);
  });

  test('other messages from the same senders, or other senders, are ignored', () {
    expect(RefillSmsParser.parse('JZ-JIONET-S', 'Recharge of Rs. 299 successful for 98XXXXXX01', at), isNull);
    expect(RefillSmsParser.parse('VD-ViCARE', 'Your balance of product(s) eTopUP:120.50', at), isNull);
    expect(RefillSmsParser.parse('AIRTEL-S', 'Get 2GB extra data now!', at), isNull);
    // A credit-looking text from an unknown sender is never trusted.
    expect(RefillSmsParser.parse('VM-SCAMMR', 'Wallet has been credited with Rs. 5000 Order 1', at), isNull);
    expect(RefillSmsParser.isWatchedSender('AX-AIRTEL-S'), isTrue);
    expect(RefillSmsParser.isWatchedSender('HDFCBK'), isFalse);
  });
}
