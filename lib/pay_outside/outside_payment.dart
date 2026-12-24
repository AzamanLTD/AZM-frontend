// lib/pay_outside/outside_payment.dart
// =============================================================================
// Paying a shop outside Azaman: what the pages need to know.
//
// Azaman does not take the payment. The customer pays the shop with their own
// MoMo or bank, shows the shop that they did, and the shop looks at its own
// account and answers. Only that answer makes a bill paid.
// =============================================================================

import 'package:flutter/foundation.dart';

import 'package:azaman/pay_outside/payment_message.dart';

/// An account the shop is paid on.
@immutable
class ShopAccount {
  const ShopAccount({
    required this.isBank,
    required this.provider,
    required this.name,
    required this.number,
    this.checked = false,
  });

  final bool isBank;

  /// The network or the bank, as people call it.
  final String provider;

  /// The name on the account.
  final String name;
  final String number;

  /// Azaman checked this account.
  final bool checked;

  /// `0245550142` as `024 555 0142`.
  String get printed {
    final n = number.replaceAll(' ', '');
    return !isBank && RegExp(r'^0\d{9}$').hasMatch(n)
        ? '${n.substring(0, 3)} ${n.substring(3, 6)} ${n.substring(6)}'
        : number;
  }
}

/// One thing to pay for: an invoice, a table, an order, a room or a seat.
@immutable
class OutsideBill {
  const OutsideBill({
    required this.shopName,
    required this.amount,
    required this.reference,
    this.shopLogoUrl,
    this.shopAccent,
    this.accounts = const [],
    this.heldUntil,
    this.isTest = false,
  });

  final String shopName;
  final String? shopLogoUrl;
  final String? shopAccent;

  /// Exact cedis with two decimals: `1788.00`.
  final String amount;

  /// What to write on the payment, so the shop can tell who paid.
  final String reference;

  /// Empty when the shop has not said how it is paid.
  final List<ShopAccount> accounts;

  /// Until then nobody else can take the item.
  final DateTime? heldUntil;

  /// One of Azaman's own testing shops, which must never be paid.
  final bool isTest;

  int get pesewas => int.parse(amount.replaceAll('.', ''));
}

/// How the details in a [DetailsProof] were found.
enum ReadFrom {
  picture('PICTURE_TEXT'),
  message('MESSAGE_TEXT'),
  typed('TYPED');

  const ReadFrom(this.wire);
  final String wire;
}

/// What the customer shows the shop.
sealed class OutsideProof {
  const OutsideProof();
}

/// The screenshot as it is, balance and all.
class PictureProof extends OutsideProof {
  const PictureProof(this.bytes);
  final Uint8List bytes;
}

/// Only the parts of the payment, checked by the customer. There is no field
/// for a balance, and the message they came from is not kept.
@immutable
class DetailsProof extends OutsideProof {
  const DetailsProof({
    required this.amount,
    required this.transactionId,
    required this.readFrom,
    this.receiverName,
    this.receiverNumber,
    this.network,
    this.paidAt,
  });

  final String amount;
  final String transactionId;
  final String? receiverName;
  final String? receiverNumber;
  final MomoNetwork? network;
  final DateTime? paidAt;
  final ReadFrom readFrom;
}

/// Where the shop's answer stands.
enum OutsideState { waiting, confirmed, problem }

@immutable
class OutsideAnswer {
  const OutsideAnswer({
    required this.state,
    required this.sentAt,
    this.problem,
    this.canRemind = false,
    this.canAskAzaman = false,
  });

  final OutsideState state;
  final DateTime sentAt;

  /// What the shop says is wrong, in words for the customer.
  final String? problem;

  /// The server allows one more reminder now.
  final bool canRemind;

  /// The shop has been silent long enough for Azaman to step in.
  final bool canAskAzaman;
}
