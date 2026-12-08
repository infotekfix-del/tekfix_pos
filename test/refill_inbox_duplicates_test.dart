import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/recharge/refill_inbox_service.dart';

void main() {
  const jio = 'Dear Agent, Your Wallet has been credited with Rs. 1545 against Auto-refill Order 2658981374 '
      'from Partner ID 0660601835. Your new balance is Rs. 1954.09. Thank You, Team Jio';
  RefillInboxItem row(int id, String status, String sender, String body) => RefillInboxItem.fromRow(
      {'id': id, 'status': status, 'sender': sender, 'body': body, 'received_at': '2026-12-08T03:00:00Z'});

  test('second copy of the same refill is a duplicate, first is kept', () {
    final items = [
      row(7, 'pending', 'JZ-JIONET-S', '$jio '), // inbox copy, slightly different text
      row(5, 'pending', 'JZ-JIONET-S', jio),
      row(9, 'pending', 'VD-ViCARE', 'offer'), // not a refill
    ];
    expect(duplicateIds(items), {7});
  });

  test('a copy of an already confirmed or dismissed refill is a duplicate', () {
    expect(duplicateIds([row(1, 'confirmed', 'JZ-JIONET-S', jio), row(2, 'pending', 'JIONET', jio)]), {2});
    expect(duplicateIds([row(1, 'dismissed', 'JZ-JIONET-S', jio), row(2, 'pending', 'JIONET', jio)]), {2});
  });
}
