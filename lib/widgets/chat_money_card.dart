// =============================================================================
// CHAT MONEY CARD  (rebuilt 2026-12-15 as a document)
//
// Money sent or requested in a P2P chat, handed into the thread as a
// DOCUMENT ([ChatDocumentCard]): its own centred ticket shape, a band in the
// sender's colour carrying their mark, the amount in large tabular figures,
// a status chip, the reference as an itemised line and the actions inside the
// paper. It no longer looks like a chat bubble.
//
//   * SENT / RECEIVED -> a transfer; once the server says "completed" it
//     carries the Azaman seal;
//   * REQUEST (isMe=false, pending) -> Decline / Accept & Pay inside the card;
//   * RECEIVED + completed -> the first time it is seen, it drops into place
//     like an Eat / Shop checkout (ChatPaidMoment, 2026-12-09).
//
// A card skin the sender owns (gold, midnight, emerald, sunset) now sets the
// band colour; the looping shimmer animations are gone with the bubble-like
// bank-card look.
//
// Usage:
//   ChatMoneyCard(
//     amount: 50.0,
//     currency: 'USDC',
//     isMe: true,
//     contactName: 'Kwame',
//     status: 'completed',   // 'completed' | 'pending' | 'failed'
//     isRequest: false,
//     reference: '#TXN-0001',
//     memo: 'For the logo work',
//     timestamp: msg.createdAt,
//     onAccept: () { ... },
//     onDecline: () { ... },
//     onDownloadReceipt: () { ... },
//   )
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat/chat_document_card.dart';
import 'package:azaman/widgets/chat/chat_paid_moment.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/home/money_lock_blocked_feedback.dart';

/// Money that arrives in a CHAT is still money. A transfer card carries the
/// amount, the reference and, on an inbound request, an Accept & Pay control —
/// so it reads the same gate as the wallet. While the gate is shut the figures
/// are replaced (never merely dimmed) and the buttons refuse; the conversation
/// itself stays readable, because a chat is not a financial surface.
class ChatMoneyCard extends ConsumerWidget {
  /// Null when the message did not carry an amount: the card shows "—".
  final double? amount;
  final String currency;

  /// true = I sent / requested; false = I received / was requested
  final bool isMe;
  final String contactName;
  final String? contactAvatar;

  /// 'completed' | 'pending' | 'failed'
  final String status;

  /// true = this is a payment REQUEST (not a send)
  final bool isRequest;

  final String? reference;
  final String? memo;
  final DateTime timestamp;
  final String? skinId;

  /// One message, one key, for the delivery entrance; null never plays it.
  final String? deliveryKey;

  /// Called when the non-sender taps Accept on a pending request.
  final VoidCallback? onAccept;

  /// Called when the non-sender taps Decline on a pending request.
  final VoidCallback? onDecline;

  /// Called to export PDF receipt.
  final VoidCallback? onDownloadReceipt;

  const ChatMoneyCard({
    super.key,
    required this.amount,
    required this.currency,
    required this.isMe,
    required this.contactName,
    required this.status,
    this.contactAvatar,
    this.isRequest = false,
    this.reference,
    this.memo,
    required this.timestamp,
    this.skinId,
    this.deliveryKey,
    this.onAccept,
    this.onDecline,
    this.onDownloadReceipt,
    this.onOpen,
  });

  /// Opens the ticket's detail page; null leaves the card untappable.
  final VoidCallback? onOpen;

  /// The band colour a card skin sets; null keeps the issuer's own.
  Color? get _skinColor => switch (skinId) {
    'gold' => const Color(0xFFB8901C),
    'midnight' => const Color(0xFF15152B),
    'emerald' => const Color(0xFF047857),
    'sunset' => const Color(0xFFC2410C),
    _ => null,
  };

  ChatDocStatus get _status => switch (status) {
    'completed' => const ChatDocStatus.confirmed('Paid'),
    'pending' => const ChatDocStatus.waiting('Pending'),
    'declined' => const ChatDocStatus.closed('Declined'),
    'expired' => const ChatDocStatus.closed('Expired'),
    _ => const ChatDocStatus.closed('Failed'),
  };

  bool get _known => contactName.isNotEmpty && contactName != 'Unknown';

  String get _typeLabel {
    if (isRequest) return isMe ? 'Payment request sent' : 'Payment requested';
    return isMe
        ? (_known ? 'Sent to $contactName' : 'You sent')
        : (_known ? 'Received from $contactName' : 'You received');
  }

  ChatDocIssuer get _issuer {
    if (isMe) return ChatDocIssuer.person(name: 'You', color: _skinColor);
    if (!_known) return const ChatDocIssuer.azaman();
    return ChatDocIssuer.person(
      name: contactName,
      avatarUrl: contactAvatar,
      color: _skinColor,
    );
  }

  String _fmt(double v) {
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(2)}M';
    return NumberFormat('#,##0.00').format(v);
  }

  String get _currencyLabel => currency == 'GHS' ? 'GH₵' : currency;

  /// Money a friend sent the viewer that the server says has landed. Only
  /// this gets the drop: what you sent, requests and pending/failed
  /// transfers never celebrate.
  bool get _isIncomingPayment => !isMe && !isRequest && status == 'completed';

  /// One payment, one key: its reference when it has one.
  String get _paidMomentKey {
    final ref = reference;
    if (ref != null && ref.isNotEmpty) return 'transfer:$ref';
    return 'transfer:${timestamp.millisecondsSinceEpoch}:$amount:$contactName';
  }

  bool get _showActionButtons =>
      isRequest &&
      !isMe &&
      status == 'pending' &&
      (onAccept != null || onDecline != null);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = !ref.watch(moneyAccessProvider).canViewMoney;
    final tone =
        ChatToneScope.maybeOf(context) ?? ChatTone.of(ref.watch(themeProvider));
    final amountText = locked
        ? '$_currencyLabel ••••'
        : amount == null
        ? '—'
        : '$_currencyLabel ${_fmt(amount!)}';
    final refText = reference;
    final memoText = memo;

    final actions = <ChatDocAction>[
      if (_showActionButtons) ...[
        if (onDecline != null)
          ChatDocAction(
            actionKey: const ValueKey('chat-money-decline'),
            label: 'Decline',
            onTap: locked ? () => blockedMoneyAccessFeedback(ref) : onDecline,
          ),
        if (onAccept != null)
          ChatDocAction(
            actionKey: const ValueKey('chat-money-accept'),
            label: 'Accept & Pay',
            primary: true,
            onTap: locked ? () => blockedMoneyAccessFeedback(ref) : onAccept,
          ),
      ] else if (onDownloadReceipt != null && status == 'completed')
        ChatDocAction(
          actionKey: const ValueKey('chat-money-receipt'),
          label: 'Receipt',
          onTap: onDownloadReceipt,
        ),
    ];

    final card = ChatDocumentCard(
      issuer: _issuer,
      docLabel: isRequest ? 'Request' : 'Transfer',
      tone: tone,
      fromMe: isMe,
      eyebrow: _typeLabel,
      status: _status,
      amountText: amountText,
      amountMasked: locked,
      // A reference identifies a specific payment, so it is masked with the
      // amount rather than shown bare.
      lines: [
        if (refText != null && refText.isNotEmpty)
          ChatDocLine('Reference', locked ? '•••• ••••' : refText),
      ],
      note: memoText != null && memoText.isNotEmpty ? '"$memoText"' : null,
      actions: actions,
      sealConfirmed: status == 'completed',
      sentAt: timestamp,
      deliveryKey: deliveryKey,
      onOpen: onOpen,
    );

    // Getting paid lands like a checkout: once, when fresh, never replayed.
    // The amount stays behind the money gate either way.
    return ChatPaidMoment(
      momentKey: _paidMomentKey,
      at: timestamp,
      landed: _isIncomingPayment,
      child: card,
    );
  }
}
