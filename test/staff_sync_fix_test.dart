// Staff phones must receive shop data (customer balances etc.): sync never
// waits for a choice on a staff phone, and the Service tab's local copies
// never strip or duplicate jobs.
import 'package:flutter_test/flutter_test.dart';
import 'package:tekfix_erp_pos/main.dart' show boxItems, boxServices, boxSales, boxParties;
import 'package:tekfix_erp_pos/repairs/repair_service.dart';
import 'package:tekfix_erp_pos/sync/sync_engine.dart';

void main() {
  test('staff phone: cloud copies are re-downloaded, phone work is uploaded',
      () {
    // Copies of shop data the staff app cached.
    expect(staffLegacyIsCloudCopy(boxItems, {'name': 'Battery'}), isTrue);
    expect(
        staffLegacyIsCloudCopy(boxServices, {'jobId': 'SRV-1'}), isTrue);
    // Made on the phone: kept and uploaded.
    expect(
        staffLegacyIsCloudCopy(
            boxServices, {'jobId': 'SRV-2', 'createdBy': 'SHAHAL'}),
        isFalse);
    expect(staffLegacyIsCloudCopy(boxSales, {'invoice': 'INV-1'}), isFalse);
    expect(staffLegacyIsCloudCopy(boxParties, {'name': 'Anu'}), isFalse);
  });

  test('Service tab copy keeps the sync id and fields the list does not show',
      () {
    final local = {
      '_id': 'uuid-1',
      'jobId': 'SRV-1',
      'status': 'Received',
      'lockCode': '1234',
      'customerId': 'c-9',
      'createdBy': 'SHAHAL',
      'parts': [],
    };
    final fromCloud = {'jobId': 'SRV-1', 'status': 'Ready', 'parts': []};
    final next = RepairService.mergeCachedJob(local, fromCloud);
    expect(next['_id'], 'uuid-1');
    expect(next['status'], 'Ready');
    expect(next['lockCode'], '1234');
    expect(next['customerId'], 'c-9');
    expect(next['createdBy'], 'SHAHAL');
  });
}
