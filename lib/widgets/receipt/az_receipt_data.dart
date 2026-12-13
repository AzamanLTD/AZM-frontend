// =============================================================================
// RECEIPT DATA
//
// What a shareable receipt says, already reduced to what is safe to put in a
// picture that leaves the app. Rules held here, not in the widget:
//
//   * only a server-confirmed payment is [AzReceiptStatus.paid];
//   * a missing value stays null and the card shows "—", never 0;
//   * the total is a cedi label produced by the app's money formatter, never
//     USDC;
//   * phone-number-like and account-number-like runs of digits in any text are
//     masked, and the pickup code, delivery address and customer name are not
//     part of the data at all.
// =============================================================================

import 'package:flutter/foundation.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';

/// How the payment stands, as the server told us.
enum AzReceiptStatus {
  /// The server confirmed the payment.
  paid('Paid'),

  /// Payment is still to happen or still being confirmed.
  pending('Payment pending'),

  /// The customer pays the store directly; nothing was paid through Azaman.
  payAtStore('Pay at the store'),

  /// The payment or the order did not go through.
  failed('Not paid');

  const AzReceiptStatus(this.label);

  /// The word printed on the receipt.
  final String label;
}

/// Shown in place of any value the server did not give.
const String kReceiptUnknown = '—';

/// One line of the receipt. [amountLabel] is null when the line's price is
/// unknown; the card then prints "—".
@immutable
class AzReceiptLine {
  const AzReceiptLine({
    required this.name,
    required this.quantity,
    this.amountLabel,
  });

  final String name;
  final int quantity;
  final String? amountLabel;
}

@immutable
class AzReceiptData {
  const AzReceiptData({
    required this.status,
    this.merchantName,
    this.lines = const [],
    this.totalLabel,
    this.date,
    this.reference,
    this.storeColor,
  });

  final AzReceiptStatus status;
  final String? merchantName;
  final List<AzReceiptLine> lines;

  /// Cedi total, formatted by the app's money formatter. Null: unknown.
  final String? totalLabel;
  final DateTime? date;
  final String? reference;

  /// The store's own colour (ARGB int) when it has set one.
  final int? storeColor;

  /// Builds the receipt for a customer's shop order. The payment counts as
  /// paid only when the server's payment field says PAID and the order has
  /// not been cancelled or failed.
  factory AzReceiptData.fromShopOrder(ShopOrderView order, {int? storeColor}) {
    final s = order.status.toUpperCase();
    final dead = const {
      'FAILED',
      'CANCELLED',
      'CANCELED',
      'REJECTED',
      'EXPIRED',
      'REFUNDED',
    }.contains(s);
    final status = dead
        ? AzReceiptStatus.failed
        : switch (order.payment) {
            'PAID' => AzReceiptStatus.paid,
            'AT_STORE' => AzReceiptStatus.payAtStore,
            _ => AzReceiptStatus.pending,
          };
    return AzReceiptData(
      status: status,
      merchantName: order.storeName,
      lines: [
        for (final l in order.lines)
          if (l.name.trim().isNotEmpty)
            AzReceiptLine(name: l.name, quantity: l.quantity),
      ],
      totalLabel: order.moneyLabel,
      date: order.createdAt,
      reference: order.orderRef,
      storeColor: storeColor,
    );
  }
}

final RegExp _digitRun = RegExp(r'\+?\d(?:[\d \-]*\d)?');

/// Masks anything that looks like a phone or account number (nine or more
/// digits, counting through spaces and dashes) down to its last three digits:
/// `0244 123 456` becomes `••••••456`. Shorter runs (quantities, short
/// references) and dated references like `20261213-0042` are left alone. Null and blank stay null.
String? azMaskSensitive(String? text) {
  final t = text?.trim();
  if (t == null || t.isEmpty) return null;
  return t.replaceAllMapped(_digitRun, (m) {
    final run = m.group(0)!;
    final digits = run.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 9) return run;
    // Spaced or dashed groups count as one number only when each group is
    // short, as phone numbers are written ("0244 123 456"). A long group
    // beside a short one ("20261213-0042", a dated reference) is not one.
    final groups = run
        .split(RegExp(r'[ \-]+'))
        .map((g) => g.replaceAll(RegExp(r'\D'), ''))
        .where((g) => g.isNotEmpty)
        .toList();
    final oneNumber =
        groups.length == 1 ||
        groups.any((g) => g.length >= 9) ||
        groups.every((g) => g.length <= 4);
    if (!oneNumber) return run;
    return '••••••${digits.substring(digits.length - 3)}';
  });
}

/// "13 Dec 2026, 14:05" in local time, or null when unknown.
String? azReceiptDate(DateTime? d) {
  if (d == null) return null;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final l = d.toLocal();
  final hh = l.hour.toString().padLeft(2, '0');
  final mm = l.minute.toString().padLeft(2, '0');
  return '${l.day} ${months[l.month - 1]} ${l.year}, $hh:$mm';
}
