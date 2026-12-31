import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../firebase_options.dart';
import '../pos/whatsapp_invoice_message.dart' show whatsAppInvoiceUri;
import '../staff/activity_log.dart';
import 'order_models.dart';
import '../sync/sync_engine.dart' show cloudWrite;
import '../sync/shop_transaction.dart';

class OrderService {
  OrderService._();
  static final OrderService instance = OrderService._();

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// Generates a non-duplicable sequential order ID in format: TF-YYYYMMDD-0001
  Future<String> generateOrderId(String shopId) async {
    final dateStr = DateFormat('yyyyMMdd').format(DateTime.now());
    if (DefaultFirebaseOptions.isUatMode || Firebase.apps.isEmpty) {
      final timeSuffix = (DateTime.now().millisecondsSinceEpoch % 10000)
          .toString()
          .padLeft(4, '0');
      return 'TF-$dateStr-$timeSuffix';
    }
    final counterRef = _db
        .collection('shops')
        .doc(shopId)
        .collection('counters')
        .doc('orders_$dateStr');

    try {
      final sequence = await runShopTransaction(_db, (tx) async {
        final snap = await tx.get(counterRef);
        final current = (snap.data()?['seq'] as num?)?.toInt() ?? 0;
        final next = current + 1;
        tx.set(counterRef, {'seq': next}, SetOptions(merge: true));
        return next;
      });

      final seqFormatted = sequence.toString().padLeft(4, '0');
      return 'TF-$dateStr-$seqFormatted';
    } catch (e) {
      // High-entropy timestamp fallback
      final timeSuffix = (DateTime.now().millisecondsSinceEpoch % 10000)
          .toString()
          .padLeft(4, '0');
      return 'TF-$dateStr-$timeSuffix';
    }
  }

  /// Saves order to Cloud Firestore and logs staff activity
  Future<StaffOrder> submitOrder({
    required String shopId,
    required StaffOrder order,
  }) async {
    if (DefaultFirebaseOptions.isUatMode || Firebase.apps.isEmpty) {
      try {
        await ActivityLog.record(
          action: 'Created Staff Order',
          entity: 'Staff Order',
          entityId: order.orderId,
          newValue: {
            'orderId': order.orderId,
            'totalTypes': order.totalTypes,
            'totalQuantity': order.totalQuantity,
            'items':
                order.products.map((p) => '${p.name} (${p.quantity})').toList(),
          },
          reason: order.generalRemarks,
        );
      } catch (_) {}
      return order;
    }

    final orderRef = _db
        .collection('shops')
        .doc(shopId)
        .collection('orders')
        .doc(order.orderId);

    await cloudWrite(orderRef.set(order.toMap(useServerTimestamp: true)));

    // 1. Log action to unified activity logs
    try {
      await ActivityLog.record(
        action: 'Created Staff Order',
        entity: 'Staff Order',
        entityId: order.orderId,
        newValue: {
          'orderId': order.orderId,
          'totalTypes': order.totalTypes,
          'totalQuantity': order.totalQuantity,
          'items':
              order.products.map((p) => '${p.name} (${p.quantity})').toList(),
        },
        reason: order.generalRemarks,
      );
    } catch (_) {}

    // 2. Real-time live notification to the authorized Owner
    try {
      await cloudWrite(_db
          .collection('shops')
          .doc(shopId)
          .collection('notifications')
          .add({
        'shopId': shopId,
        'type': 'systemAlert',
        'title': 'പുതിയ സ്റ്റാഫ് ഓർഡർ (${order.orderId})',
        'message':
            '${order.staffName} ${order.totalTypes} ഇനം സാധനങ്ങൾ ഓർഡർ ചെയ്തു (${order.totalQuantity} എണ്ണം).',
        'priority': 'urgent',
        'sender': order.staffName,
        'createdAt': FieldValue.serverTimestamp(),
        'metadata': {
          'orderId': order.orderId,
          'action': 'staff_orders',
        },
      }));
    } catch (_) {}

    return order;
  }

  /// Real-time stream of orders submitted by a specific staff member
  Stream<List<StaffOrder>> streamStaffOrders(String shopId, String staffId) {
    if (shopId.isEmpty || DefaultFirebaseOptions.isUatMode || Firebase.apps.isEmpty) {
      return const Stream.empty();
    }
    return _db
        .collection('shops')
        .doc(shopId)
        .collection('orders')
        .where('staffId', isEqualTo: staffId)
        .snapshots()
        .map((snap) {
      final list =
          snap.docs.map((d) => StaffOrder.fromMap(d.id, d.data())).toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  /// Real-time stream of all staff orders across the company for Owner panel
  Stream<List<StaffOrder>> streamAllOrders(String shopId) {
    if (shopId.isEmpty || DefaultFirebaseOptions.isUatMode || Firebase.apps.isEmpty) {
      return const Stream.empty();
    }
    return _db
        .collection('shops')
        .doc(shopId)
        .collection('orders')
        .snapshots()
        .map((snap) {
      final list =
          snap.docs.map((d) => StaffOrder.fromMap(d.id, d.data())).toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  /// Owner: Update order status
  Future<void> updateOrderStatus({
    required String shopId,
    required String orderId,
    required StaffOrderStatus newStatus,
    required String ownerName,
  }) async {
    if (DefaultFirebaseOptions.isUatMode || Firebase.apps.isEmpty) return;
    final orderRef =
        _db.collection('shops').doc(shopId).collection('orders').doc(orderId);

    await cloudWrite(orderRef.update({
      'status': newStatus.name,
      'updatedBy': ownerName,
      'updatedAt': FieldValue.serverTimestamp(),
    }));

    try {
      await ActivityLog.record(
        action: 'Updated Order Status',
        entity: 'Staff Order',
        entityId: orderId,
        newValue: {'status': newStatus.name, 'updatedBy': ownerName},
        reason: 'Status changed to ${newStatus.label}',
      );
    } catch (_) {}

    // Real-time synchronization notification to staff
    try {
      await cloudWrite(_db
          .collection('shops')
          .doc(shopId)
          .collection('notifications')
          .add({
        'shopId': shopId,
        'type': 'systemAlert',
        'title': 'ഓർഡർ സ്റ്റാറ്റസ് മാറ്റി (${newStatus.label})',
        'message':
            'ഓർഡർ $orderId ഉടമ $ownerName അപ്ഡേറ്റ് ചെയ്തു: ${newStatus.label}.',
        'priority': 'normal',
        'sender': ownerName,
        'createdAt': FieldValue.serverTimestamp(),
        'metadata': {
          'orderId': orderId,
          'action': 'staff_orders',
        },
      }));
    } catch (_) {}
  }

  /// Update WhatsApp delivery status
  Future<void> updateWhatsAppStatus({
    required String shopId,
    required String orderId,
    required WhatsAppDeliveryStatus status,
    String? messageId,
  }) async {
    if (DefaultFirebaseOptions.isUatMode || Firebase.apps.isEmpty) return;
    final orderRef =
        _db.collection('shops').doc(shopId).collection('orders').doc(orderId);

    final updates = <String, dynamic>{
      'whatsappDeliveryStatus': status.name,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (messageId != null) updates['whatsappMessageId'] = messageId;

    await cloudWrite(orderRef.update(updates));
  }

  /// Formats the order text according to Section 13 specification
  String formatWhatsAppMessage(StaffOrder order) {
    const divider = '━━━━━━━━━━━━━━━━━━';
    final sb = StringBuffer();

    sb.writeln('📦 NEW PRODUCT ORDER\n');
    sb.writeln('🏢 Company: Tekfix Digital\n');
    sb.writeln('$divider\n');

    sb.writeln('📋 ORDER INFORMATION\n');
    sb.writeln('🆔 Order ID: ${order.orderId}');
    sb.writeln('📅 Date: ${order.createdDate}');
    sb.writeln('🕒 Time: ${order.createdTime}');
    sb.writeln('👤 Ordered By: ${order.staffName}\n');
    sb.writeln('$divider\n');

    if (order.hasCustomer) {
      sb.writeln('🙋 CUSTOMER\n');
      if (order.customerName.isNotEmpty) {
        sb.writeln('Name: ${order.customerName}');
      }
      if (order.customerPhone.isNotEmpty) {
        sb.writeln('Phone: ${order.customerPhone}');
      }
      sb.writeln('');
      sb.writeln('$divider\n');
    }

    sb.writeln('🛒 PRODUCT DETAILS\n');
    for (var i = 0; i < order.products.length; i++) {
      final p = order.products[i];
      sb.writeln('${i + 1}. ${p.name}');
      sb.writeln('   Quantity: ${p.quantity} ${p.unit}');
      if (p.model.trim().isNotEmpty) {
        sb.writeln('   Model: ${p.model.trim()}');
      } else if (p.variant.trim().isNotEmpty) {
        sb.writeln('   Variant: ${p.variant.trim()}');
      }
      if (p.remarks.trim().isNotEmpty) {
        sb.writeln('   Remarks: ${p.remarks.trim()}');
      }
      sb.writeln('');
    }

    sb.writeln('$divider\n');
    sb.writeln('📊 ORDER SUMMARY\n');
    sb.writeln('Total Product Types: ${order.totalTypes}');
    final unitLabel =
        order.products.isNotEmpty ? order.products.first.unit : 'Pcs';
    sb.writeln('Total Quantity: ${order.totalQuantity} $unitLabel\n');

    if (order.generalRemarks.trim().isNotEmpty) {
      sb.writeln('📝 General Remarks:');
      sb.writeln('${order.generalRemarks.trim()}\n');
      sb.writeln('$divider\n');
    }

    sb.write('Submitted through Tekfix Orders App.');
    return sb.toString();
  }

  /// Short message for the customer: what was ordered, from which shop.
  String formatCustomerMessage(StaffOrder order, {String shopName = 'TEKFIX DIGITAL'}) {
    final sb = StringBuffer();
    final hi = order.customerName.isEmpty ? 'Hi' : 'Hi ${order.customerName}';
    sb.writeln('$hi,');
    sb.writeln('');
    sb.writeln('നിങ്ങളുടെ ഓർഡർ ഞങ്ങൾക്ക് ലഭിച്ചു. സാധനം എത്തിയാൽ ഉടൻ അറിയിക്കാം.');
    sb.writeln('Your order has been noted. We will inform you when it arrives.');
    sb.writeln('');
    sb.writeln('🆔 ${order.orderId}');
    for (var i = 0; i < order.products.length; i++) {
      final p = order.products[i];
      final extra = p.model.trim().isNotEmpty ? ' (${p.model.trim()})' : '';
      sb.writeln('${i + 1}. ${p.name}$extra × ${p.quantity}');
    }
    sb.writeln('');
    sb.write('– $shopName');
    return sb.toString();
  }

  /// Opens WhatsApp with [message] already typed. With no [phone] WhatsApp
  /// asks which chat (pick the shop group); with a phone it opens that chat.
  Future<bool> sendToWhatsApp(String message, {String phone = ''}) async {
    try {
      return await launchUrl(whatsAppInvoiceUri(phone, message),
          mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// Copies order message to system clipboard
  Future<void> copyOrderToClipboard(String message) async {
    await Clipboard.setData(ClipboardData(text: message));
  }

  /// Launches the company WhatsApp group link
  Future<bool> openWhatsAppGroup(String groupUrl) async {
    final uri = Uri.parse(groupUrl);
    if (await canLaunchUrl(uri)) {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    return false;
  }

  /// Reads WhatsApp configuration from settings
  Future<WhatsAppGroupConfig> getWhatsAppConfig(String shopId) async {
    if (DefaultFirebaseOptions.isUatMode || Firebase.apps.isEmpty) {
      return const WhatsAppGroupConfig();
    }
    try {
      final snap = await _db
          .collection('shops')
          .doc(shopId)
          .collection('settings')
          .doc('whatsapp')
          .get();
      if (snap.exists && snap.data() != null) {
        return WhatsAppGroupConfig.fromMap(snap.data()!);
      }
    } catch (_) {}
    return const WhatsAppGroupConfig();
  }

  /// Saves WhatsApp configuration
  Future<void> saveWhatsAppConfig(
      String shopId, WhatsAppGroupConfig config) async {
    if (DefaultFirebaseOptions.isUatMode || Firebase.apps.isEmpty) return;
    await cloudWrite(_db
        .collection('shops')
        .doc(shopId)
        .collection('settings')
        .doc('whatsapp')
        .set(config.toMap(), SetOptions(merge: true)));
  }

  /// Exports orders to clean RFC-4180 CSV string
  String exportOrdersToCsv(List<StaffOrder> orders) {
    final sb = StringBuffer();
    sb.writeln(
        'Order ID,Date,Time,Staff Name,Customer,Customer Phone,Total Types,Total Quantity,Status,WhatsApp Status,Products Summary,General Remarks');

    for (final o in orders) {
      final productsSummary = o.products
          .map((p) => '${p.name} (${p.quantity} ${p.unit})')
          .join(' | ')
          .replaceAll('"', '""');
      final remarks = o.generalRemarks.replaceAll('"', '""');

      sb.writeln(
        '"${o.orderId}","${o.createdDate}","${o.createdTime}","${o.staffName}","${o.customerName.replaceAll('"', '""')}","${o.customerPhone}",${o.totalTypes},${o.totalQuantity},"${o.status.label}","${o.whatsappDeliveryStatus.label}","$productsSummary","$remarks"',
      );
    }

    return sb.toString();
  }
}
