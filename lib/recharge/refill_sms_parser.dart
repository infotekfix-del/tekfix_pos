import 'recharge_models.dart';
import 'recharge_period_accounting.dart' show topUpCommissionPaise, topUpCommissionBpFor;

/// A distributor wallet refill read from an operator SMS. Nothing here moves
/// money: it only pre-fills the normal "Add Balance" (distributor credit)
/// form, which the owner confirms.
class DetectedRefill {
  final RechargeOperator operator;
  final int amountPaise; // credited to the wallet (incl. commission)
  final String reference; // order / purchase / transaction id from the SMS
  final int? newBalancePaise; // wallet balance the SMS reports, if any
  final String sender;
  final DateTime receivedAt;

  const DetectedRefill({
    required this.operator,
    required this.amountPaise,
    required this.reference,
    required this.sender,
    required this.receivedAt,
    this.newBalancePaise,
  });

  /// Same refill from any source (Android, iPhone, re-delivery) = same key.
  String get dedupeKey => '${operator.name}:$reference';

  /// Default top-up commission inside [amountPaise] (e.g. Airtel ₹1,039 =
  /// ₹1,000 payable + ₹39 commission). Editable before confirming.
  int get defaultCommissionPaise =>
      topUpCommissionPaise(amountPaise, topUpCommissionBpFor(operator.name));

  int get payablePaise => amountPaise - defaultCommissionPaise;
}

class _Rule {
  final RechargeOperator operator;
  final String senderPart; // matched case-insensitively inside the sender id
  final RegExp amount; // group 1 = credited amount
  final RegExp reference; // group 1 = order / txn id
  final RegExp? balance; // group 1 = new wallet balance
  const _Rule(this.operator, this.senderPart, this.amount, this.reference,
      [this.balance]);
}

/// Reads only the refill/credit SMS of each operator. Any other message
/// (customer recharge, offers, balance enquiry) returns null.
class RefillSmsParser {
  RefillSmsParser._();

  /// Senders whose SMS the phone keeps (everything else is never stored).
  static const senderParts = ['AIRTEL', 'JIONET', 'VICARE'];

  static const _num = r'(\d[\d,]*(?:\.\d{1,2})?)';

  static final _rules = [
    // "Dear Retailer, Rs. 1039.0 has been successfully collected against purchase ID: 1394364595"
    _Rule(
      RechargeOperator.airtel,
      'AIRTEL',
      RegExp('Rs\\.?\\s*$_num\\s+has been successfully collected against purchase', caseSensitive: false),
      RegExp(r'purchase ID\s*:?\s*(\w+)', caseSensitive: false),
    ),
    // "Dear Agent, Your Wallet has been credited with Rs. 1545 against Auto-refill Order 2658981374 ...
    //  Your new balance is Rs. 1954.09."
    _Rule(
      RechargeOperator.jio,
      'JIONET',
      RegExp('Wallet has been credited with Rs\\.?\\s*$_num', caseSensitive: false),
      RegExp(r'Order\s+(\w+)', caseSensitive: false),
      RegExp('new balance is Rs\\.?\\s*$_num', caseSensitive: false),
    ),
    // "Transfer of product(s) eTopUP:2080 has been done by 8593020240. Your new balance of
    //  product(s) eTopUP:2352.79. Transaction ID is KRCT26120610192077"
    _Rule(
      RechargeOperator.vi,
      'VICARE',
      RegExp('Transfer of product\\(s\\) eTopUP\\s*:\\s*$_num\\s+has been done by', caseSensitive: false),
      RegExp(r'Transaction ID is\s*(\w+)', caseSensitive: false),
      RegExp('new balance of product\\(s\\) eTopUP\\s*:\\s*$_num', caseSensitive: false),
    ),
  ];

  static bool isWatchedSender(String sender) {
    final s = sender.toUpperCase();
    return senderParts.any(s.contains);
  }

  static int? _paise(String? v) {
    final d = double.tryParse((v ?? '').replaceAll(',', ''));
    return d == null ? null : (d * 100).round();
  }

  static DetectedRefill? parse(String sender, String body, DateTime receivedAt) {
    final s = sender.toUpperCase();
    for (final r in _rules) {
      if (!s.contains(r.senderPart)) continue;
      final amt = _paise(r.amount.firstMatch(body)?.group(1));
      final ref = r.reference.firstMatch(body)?.group(1);
      if (amt == null || amt <= 0 || ref == null) return null;
      return DetectedRefill(
        operator: r.operator,
        amountPaise: amt,
        reference: ref,
        newBalancePaise: r.balance == null ? null : _paise(r.balance!.firstMatch(body)?.group(1)),
        sender: sender,
        receivedAt: receivedAt,
      );
    }
    return null;
  }
}
