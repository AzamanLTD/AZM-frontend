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
  String get printed => printedAccount(number, isBank: isBank);
}

/// `024 555 0142` for a mobile number. A bank number is left as it is.
String printedAccount(String number, {required bool isBank}) {
  final n = number.replaceAll(' ', '');
  return !isBank && RegExp(r'^0\d{9}$').hasMatch(n)
      ? '${n.substring(0, 3)} ${n.substring(3, 6)} ${n.substring(6)}'
      : number;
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

  /// What is owed, in exact cedis with two decimals: `1788.00`. Null while
  /// the shop has not said.
  final String? amount;

  /// What to write on the payment, so the shop can tell who paid.
  final String reference;

  /// Empty when the shop has not said how it is paid.
  final List<ShopAccount> accounts;

  /// Until then nobody else can take the item.
  final DateTime? heldUntil;

  /// One of Azaman's own testing shops, which must never be paid.
  final bool isTest;

  int? get pesewas =>
      amount == null ? null : int.parse(amount!.replaceAll('.', ''));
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

/// The most pictures one payment is shown with.
const mostPictures = 6;

/// The screenshots as they are, balance and all. More than one when the
/// message did not fit on one screen.
class PictureProof extends OutsideProof {
  const PictureProof(this.pictures);
  final List<Uint8List> pictures;
}

/// Only the parts of the payment, checked by the customer. There is no field
/// for a balance, and the message they came from is not kept. Only the amount
/// has to be there: a customer may send what they have, and the shop is told
/// what is missing.
@immutable
class DetailsProof extends OutsideProof {
  const DetailsProof({
    required this.amount,
    required this.readFrom,
    this.transactionId,
    this.reference,
    this.senderName,
    this.senderNumber,
    this.senderId,
    this.receiverName,
    this.receiverNumber,
    this.network,
    this.paidAt,
    this.typed = const {},
  });

  final String amount;
  final String? transactionId;

  /// What the customer wrote on the payment.
  final String? reference;
  final String? senderName;
  final String? senderNumber;

  /// The name the network's text message came from.
  final String? senderId;
  final String? receiverName;
  final String? receiverNumber;
  final MomoNetwork? network;
  final DateTime? paidAt;
  final ReadFrom readFrom;

  /// The server's names of the parts the customer typed or changed by hand,
  /// so nothing typed is passed off as read.
  final Set<String> typed;

  /// What the shop will not find in it. Some networks never print a
  /// reference, so that alone does not make it incomplete.
  List<PaymentPart> get missing {
    final parts = [
      if (transactionId == null) PaymentPart.transactionId,
      if (receiverName == null && receiverNumber == null) PaymentPart.receiver,
    ];
    if (parts.isNotEmpty && reference == null) parts.add(PaymentPart.reference);
    return parts;
  }
}

/// Where the shop's answer stands.
enum OutsideState { waiting, confirmed, problem }

@immutable
class OutsideAnswer {
  const OutsideAnswer({
    required this.state,
    required this.sentAt,
    this.problem,
    this.rest,
    this.canRemind = false,
    this.canAskAzaman = false,
  });

  final OutsideState state;

  /// When the customer sent their receipt. Null when the shop confirmed the
  /// payment without one.
  final DateTime? sentAt;

  /// What the shop says is wrong, in words for the customer.
  final String? problem;

  /// What is left to pay after the shop received less, else null.
  final String? rest;

  /// The server allows one more reminder now.
  final bool canRemind;

  /// The shop has been silent long enough for Azaman to step in.
  final bool canAskAzaman;
}
