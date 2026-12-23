// =============================================================================
// CHAT TICKET DETAIL — what one in-chat money ticket says, in full.
//
// A money ticket in a thread (a transfer, or a payment request) is a summary.
// Tapping it opens the detail page, which is built from this value. Pure: it
// reads the message and decides, and holds every rule the page must keep.
//
//   * a value the message did not carry is "—", never 0 and never invented;
//   * the state is the server's word: Paid only when the server said so
//     (COMPLETED / PAID), Declined and Expired only when it said so, and
//     anything else is Pending;
//   * the actions are the ones that really exist. The backend can pay and
//     decline a transfer request (the payer's side) and nothing else: there
//     is no cancel and no reminder for the person who asked, so none is
//     offered;
//   * "Request again" only for a request I made that closed unpaid;
//   * a receipt is offered only once the server confirmed the payment.
// =============================================================================

import 'package:flutter/foundation.dart' show immutable;
import 'package:intl/intl.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/widgets/chat/chat_finance_moment.dart';

/// How the ticket stands, as the server said.
enum TicketState { paid, pending, declined, expired, failed, unknown }

/// What the detail page asks the thread to do once it closes.
enum TicketDetailAction { pay, decline, requestAgain }

@immutable
class TicketParty {
  const TicketParty({required this.name, this.avatarUrl, this.isYou = false});

  /// "—" when the message did not say who it is.
  final String name;
  final String? avatarUrl;
  final bool isYou;

  bool get known => name != kActivityUnknown;
}

@immutable
class TicketDetail {
  const TicketDetail({
    required this.isRequest,
    required this.fromMe,
    required this.state,
    required this.me,
    required this.peer,
    required this.currency,
    this.amount,
    this.note,
    this.reference,
    this.method,
    this.at,
    this.transferId,
    this.messageId,
  });

  /// A payment request (someone asking), not a transfer (money moving).
  final bool isRequest;

  /// I sent the message: I sent the money, or I asked for it.
  final bool fromMe;
  final TicketState state;
  final TicketParty me;
  final TicketParty peer;

  /// "GHS" or another code; the amount is in this currency.
  final String currency;
  final double? amount;
  final String? note;
  final String? reference;
  final String? method;
  final DateTime? at;
  final String? transferId;
  final String? messageId;

  bool get open => state == TicketState.pending;
  bool get paid => state == TicketState.paid;
  bool get closedUnpaid =>
      state == TicketState.declined || state == TicketState.expired;

  /// Money moves from me to them: I sent it, or they asked me and I paid.
  bool get outbound => isRequest ? !fromMe : fromMe;

  TicketParty get from => outbound ? me : peer;
  TicketParty get to => outbound ? peer : me;

  /// The payer's side of an open request, the only side the backend lets act.
  bool get canPay => isRequest && !fromMe && open && transferId != null;
  bool get canDecline => canPay;

  /// A receipt exists only for a payment the server confirmed.
  bool get canReceipt => paid;
  bool get canShare => paid;
  bool get canRequestAgain => isRequest && fromMe && closedUnpaid;

  /// The line above the amount.
  String get eyebrow {
    final who = peer.known ? peer.name : 'They';
    if (isRequest) {
      return fromMe ? 'You asked $who for' : '$who is asking you for';
    }
    return fromMe ? 'You sent $who' : '$who sent you';
  }

  String get kindLabel => isRequest ? 'Request' : 'Transfer';

  /// The state in plain words, as the chip says it.
  String get stateLabel => switch (state) {
    TicketState.paid => 'Paid',
    TicketState.pending => 'Pending',
    TicketState.declined => 'Declined',
    TicketState.expired => 'Expired',
    TicketState.failed => 'Failed',
    TicketState.unknown => '\u2014',
  };

  /// One quiet sentence under the chip, or null.
  String? get stateLine {
    final who = peer.known ? peer.name : 'They';
    return switch (state) {
      TicketState.paid => 'Confirmed by Azaman',
      TicketState.pending =>
        isRequest
            ? (fromMe ? 'Waiting for $who to pay' : 'Waiting for you to pay')
            : 'Waiting for confirmation',
      TicketState.declined =>
        fromMe ? '$who declined this request' : 'You declined this request',
      TicketState.expired => 'This request expired unpaid',
      TicketState.failed => 'This did not go through',
      TicketState.unknown => 'Payment status unavailable',
    };
  }

  /// "GH₵ 1,234.50" / "12.00 USDC", or "—" when unknown.
  String amountText() {
    final v = amount;
    if (v == null) return kActivityUnknown;
    final f = NumberFormat('#,##0.00').format(v);
    return currency == 'GHS' ? 'GH\u{20B5} $f' : '$f $currency';
  }

  /// "Wed 16 Dec 2026" in the viewer's local time, or "—".
  String dateText() => at == null
      ? kActivityUnknown
      : DateFormat('EEE d MMM yyyy').format(at!.toLocal());

  /// "14:05" in the viewer's local time, or "—".
  String timeText() =>
      at == null ? kActivityUnknown : DateFormat('HH:mm').format(at!.toLocal());

  /// What Share sends: only what the server confirmed.
  String shareText() {
    final b = StringBuffer('Azaman ${kindLabel.toLowerCase()} · ')
      ..write(amountText())
      ..write(' · ')
      ..write(stateLabel);
    if (peer.known) b.write(' · ${outbound ? 'to' : 'from'} ${peer.name}');
    if (at != null) b.write(' · ${dateText()}, ${timeText()}');
    if (reference != null) b.write(' · Ref $reference');
    return b.toString();
  }

  /// The ledger record the existing receipt screen draws. Built only from
  /// what the thread knows; the cedi figure is set only for a cedi ticket.
  ActivityEntry receiptEntry() {
    final ghs = currency == 'GHS' ? amount : null;
    return ActivityEntry(
      TransactionRecord(
        id: reference ?? transferId ?? messageId ?? '',
        rawType: 'INTERNAL_TRANSFER',
        amountUsdc: 0,
        status: 'COMPLETED',
        createdAt: at ?? DateTime.fromMillisecondsSinceEpoch(0),
        providerRef: reference,
        metadata: {
          if (ghs != null) 'amountGhs': ghs,
          'direction': outbound ? 'out' : 'in',
          'feeUnknown': true,
          if (peer.known) 'counterparty': peer.name,
          if (note != null) 'description': note,
          if (method != null) 'provider': method,
        },
      ),
    );
  }

  /// Reads a thread message. Null unless it is a transfer or a payment
  /// request (a bill, split or receipt has its own surface).
  static TicketDetail? fromMessage(
    ChatMessage msg, {
    required bool fromMe,
    required TicketParty me,
    TicketParty? peer,
  }) {
    String? clean(Object? v) {
      final t = v?.toString().trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    final meta = msg.metadata ?? const <String, dynamic>{};
    final other = fromMe
        ? (peer ?? const TicketParty(name: kActivityUnknown))
        : TicketParty(
            name: clean(msg.senderUsername) ?? peer?.name ?? kActivityUnknown,
            avatarUrl: msg.senderAvatar ?? peer?.avatarUrl,
          );
    final method = clean(meta['method']) ?? clean(meta['provider']);

    final finance = ChatFinanceData.fromMessage(msg);
    if (finance != null) {
      if (finance.kind != ChatFinanceKind.request) return null;
      final state = finance.confirmedPaid
          ? TicketState.paid
          : finance.declined
          ? TicketState.declined
          : finance.expired
          ? TicketState.expired
          : TicketState.pending;
      return TicketDetail(
        isRequest: true,
        fromMe: fromMe,
        state: state,
        me: me,
        peer: other,
        currency: 'GHS',
        amount: double.tryParse(finance.amountGhs ?? ''),
        note: finance.title,
        reference: clean(meta['reference']),
        method: method,
        at: msg.timestamp,
        transferId: finance.transferId,
        messageId: msg.id.isEmpty ? msg.localId : msg.id,
      );
    }

    if (msg.kind != MessageKind.peerTransfer &&
        msg.kind != MessageKind.transferRequest) {
      return null;
    }
    final isRequest = msg.kind == MessageKind.transferRequest;
    final raw =
        clean(meta['status'])?.toLowerCase() ??
        (isRequest ? 'pending' : 'unknown');
    final state = switch (raw) {
      'completed' || 'paid' => TicketState.paid,
      'pending' => TicketState.pending,
      'declined' => TicketState.declined,
      'expired' => TicketState.expired,
      'failed' => TicketState.failed,
      _ => TicketState.unknown,
    };
    return TicketDetail(
      isRequest: isRequest,
      fromMe: fromMe,
      state: state,
      me: me,
      peer: other,
      currency: (msg.currency ?? 'GHS').toUpperCase(),
      amount: msg.amount,
      note: clean(meta['memo']) ?? clean(msg.text),
      reference: clean(meta['reference']),
      method: method,
      at: msg.timestamp,
      transferId: clean(meta['transferId']),
      messageId: msg.id.isEmpty ? msg.localId : msg.id,
    );
  }
}
