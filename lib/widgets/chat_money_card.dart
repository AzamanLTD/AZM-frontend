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
// Replying (2026-12-21): a money event can be answered like any message.
// [ChatMoneyReply] adds the swipe, a long-press sheet and a screen-reader
// action; [ChatMoneyEvent] is how a reply quotes it. The quote that is SENT is
// only the kind of event ("Money request"): an amount or a status saved in a
// message would escape the money lock and go stale. The amount and status are
// added on screen, from the original message, while it is loaded.
//
// Usage:
//   ChatMoneyCard(
//     amount: 50.0,
//     currency: 'GHS',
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

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/shared_bill_models.dart' show ghsOrDash;
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_document_card.dart';
import 'package:azaman/widgets/chat/chat_finance_moment.dart';
import 'package:azaman/widgets/chat/chat_paid_moment.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/home/money_lock_blocked_feedback.dart';

/// What the server said about a transfer or a request. A word it did not send,
/// or one this build does not know, is "—": never "Paid" and never "Failed".
ChatDocStatus _transferStatus(String? status) =>
    switch (status?.toLowerCase()) {
      'completed' => const ChatDocStatus.confirmed('Paid'),
      'pending' => const ChatDocStatus.waiting('Pending'),
      'declined' => const ChatDocStatus.closed('Declined'),
      'expired' => const ChatDocStatus.closed('Expired'),
      'cancelled' => const ChatDocStatus.closed('Cancelled'),
      'failed' || 'insufficient_funds' => const ChatDocStatus.closed('Failed'),
      _ => const ChatDocStatus.unknown(),
    };

String _currencyLabel(String currency) =>
    currency.toUpperCase() == 'GHS' ? 'GH₵' : currency;

/// The amount in full. A payment is never rounded to "1.23M".
String _moneyText(double? amount, String currency, {required bool locked}) {
  final label = _currencyLabel(currency);
  if (locked) return '$label ••••';
  if (amount == null) return '—';
  return '$label ${NumberFormat('#,##0.00').format(amount)}';
}

/// The sentence the server writes into a transfer message ("Sent 5.00 USDC").
/// It repeats the amount in plain text, so it is never shown as a memo or a
/// quote: that would read past the money lock.
final RegExp _serverSentence = RegExp(
  r'^(Sent|Fulfilled request:|Requested|Declined request for)'
  r'\s+[\d.,]+\s+USDC(\s+sent)?\.?$',
);

/// A money event as a reply quotes it.
@immutable
class ChatMoneyEvent {
  const ChatMoneyEvent._({
    required this.label,
    required this.amountText,
    required this.maskedAmountText,
    this.status,
  });

  /// "Money request", "Money transfer", "Split bill"... This is the only part
  /// that is sent and stored with a reply.
  final String label;
  final String amountText;
  final String maskedAmountText;

  /// "Paid", "Pending"... or null when the server did not say.
  final String? status;

  /// Null when [m] is not drawn as a money card.
  static ChatMoneyEvent? of(ChatMessage m) {
    if (m.isDeleted) return null;
    final meta = m.metadata;
    switch (m.kind) {
      case MessageKind.peerTransfer:
      case MessageKind.transferRequest:
        final currency = m.currency ?? 'GHS';
        final word = meta?['status']?.toString();
        final status = _transferStatus(word);
        final isRequest =
            m.kind == MessageKind.transferRequest ||
            // The record a decline leaves is about a request; no money moved.
            word?.toLowerCase() == 'declined';
        return ChatMoneyEvent._(
          label: isRequest ? 'Money request' : 'Money transfer',
          amountText: _moneyText(m.amount, currency, locked: false),
          maskedAmountText: _moneyText(m.amount, currency, locked: true),
          status: status.kind == ChatDocStatusKind.unknown
              ? null
              : status.label,
        );
      case MessageKind.financeMoment:
        final data = ChatFinanceData.fromMessage(m);
        if (data == null) return null;
        return ChatMoneyEvent._(
          label: switch (data.kind) {
            ChatFinanceKind.request => 'Money request',
            ChatFinanceKind.split => 'Split bill',
            ChatFinanceKind.receipt => 'Receipt',
            ChatFinanceKind.bill => 'Bill',
          },
          amountText: ghsOrDash(data.amountGhs),
          maskedAmountText: 'GH₵ ••••',
          status: switch (data.serverStatus) {
            'PAID' => 'Paid',
            'PENDING' => 'Pending',
            'DECLINED' => 'Declined',
            'EXPIRED' => 'Expired',
            _ => null,
          },
        );
      case MessageKind.billPayRequest:
        if (meta == null || meta['payRequestId'] == null) return null;
        // No status: the message holds the one from the day it was sent, and
        // only the card itself asks the server for the current one.
        return ChatMoneyEvent._(
          label: 'Pay for me',
          amountText: ghsOrDash(meta['amountGhs']?.toString()),
          maskedAmountText: 'GH₵ ••••',
        );
      default:
        return null;
    }
  }

  /// One line for the screen: "Money request · GH₵ 150.00 · Pending".
  String line({required bool locked}) => [
    label,
    locked ? maskedAmountText : amountText,
    if (status != null) status!,
  ].join(' · ');

  /// For a screen reader: what it is and who it is from, without the amount
  /// (the card reads that itself, behind the money lock).
  String spoken({required bool isMe, required String friendName}) => [
    isMe ? '$label from you' : '$label from $friendName',
    if (status != null) status!,
  ].join(', ');

  /// The kind of event behind a sentence the server wrote, for a stored quote
  /// whose original message is not loaded. Null for anything a person wrote.
  static String? labelForStoredQuote(String? text) {
    final match = _serverSentence.firstMatch(text?.trim() ?? '');
    if (match == null) return null;
    return switch (match.group(1)) {
      'Requested' || 'Declined request for' => 'Money request',
      _ => 'Money transfer',
    };
  }

  /// How each request in [messages] ended, by transfer id. The server answers
  /// a request with a NEW message and leaves the first one saying PENDING.
  static Map<String, String> outcomes(Iterable<ChatMessage> messages) {
    final out = <String, String>{};
    for (final m in messages) {
      if (m.kind != MessageKind.peerTransfer) continue;
      final id = m.metadata?['transferId']?.toString();
      final status = m.metadata?['status']?.toString().toUpperCase();
      if (id == null || id.isEmpty) continue;
      if (status == 'COMPLETED' ||
          (status == 'DECLINED' && !out.containsKey(id))) {
        out[id] = status!;
      }
    }
    return out;
  }

  /// [m] with the outcome the server has since reported, so a settled request
  /// stops saying Pending and stops offering to pay it again.
  static ChatMessage withOutcome(ChatMessage m, Map<String, String> outcomes) {
    final meta = m.metadata;
    final outcome = outcomes[meta?['transferId']?.toString()];
    if (meta == null || outcome == null) return m;
    if (meta['status']?.toString().toUpperCase() != 'PENDING') return m;
    final isFinance = m.kind == MessageKind.financeMoment;
    if (m.kind != MessageKind.transferRequest && !isFinance) return m;
    return m.copyWith(
      metadata: {
        ...meta,
        'status': isFinance && outcome == 'COMPLETED' ? 'PAID' : outcome,
      },
    );
  }
}

/// Lets a money card be answered: swipe it towards the middle of the thread
/// (the same way as a bubble), or press and hold for a Reply button, or use
/// the screen reader's actions. It never triggers the card's own buttons.
///
/// The card follows the finger, so sliding back before letting go cancels.
/// Full springs back, Lite returns quickly, Still never moves the card and
/// only shows the arrow.
class ChatMoneyReply extends ConsumerStatefulWidget {
  const ChatMoneyReply({
    super.key,
    required this.isMe,
    required this.label,
    required this.onReply,
    required this.child,
  });

  final bool isMe;

  /// [ChatMoneyEvent.spoken]: never an amount.
  final String label;
  final VoidCallback onReply;
  final Widget child;

  /// How far the finger travels before letting go replies.
  static const double trigger = 44;
  static const double maxTravel = 64;

  @override
  ConsumerState<ChatMoneyReply> createState() => _ChatMoneyReplyState();
}

class _ChatMoneyReplyState extends ConsumerState<ChatMoneyReply>
    with SingleTickerProviderStateMixin {
  /// 0 at rest, 1 at [ChatMoneyReply.maxTravel].
  late final AnimationController _travel = AnimationController(vsync: this);
  bool _armed = false;
  bool _sheetOpen = false;

  /// Read in build, used by the gesture callbacks.
  AzTier _tier = AzTier.still;

  @override
  void dispose() {
    _travel.dispose();
    super.dispose();
  }

  void _drag(DragUpdateDetails d) {
    final towards = widget.isMe ? -d.delta.dx : d.delta.dx;
    _travel.value += towards / ChatMoneyReply.maxTravel;
    final armed =
        _travel.value * ChatMoneyReply.maxTravel >= ChatMoneyReply.trigger;
    if (armed && !_armed) unawaited(AzamanHaptics.threshold());
    _armed = armed;
  }

  void _release({required bool reply}) {
    final fire = reply && _armed;
    _armed = false;
    // A cancel also arrives for every plain tap on the card.
    if (_travel.value == 0) return;
    switch (_tier) {
      case AzTier.full:
        _travel.animateBack(
          0,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      case AzTier.lite:
        _travel.animateBack(0, duration: const Duration(milliseconds: 100));
      case AzTier.still:
        _travel.value = 0;
    }
    if (fire) widget.onReply();
  }

  Future<void> _openSheet() async {
    if (_sheetOpen) return;
    _sheetOpen = true;
    unawaited(AzamanHaptics.threshold());
    final c = ref.read(themeProvider).colors;
    final still = _tier == AzTier.still;
    final reply = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: c.card,
      sheetAnimationStyle: still ? AnimationStyle.noAnimation : null,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(
                  widget.label,
                  style: TextStyle(color: c.textSecondary, fontSize: 13),
                ),
              ),
              ListTile(
                key: const ValueKey('chat-money-reply-action'),
                minTileHeight: 48,
                leading: Icon(
                  HugeIconsSolid.arrowTurnBackward,
                  size: 20,
                  color: c.textPrimary,
                ),
                title: Text('Reply', style: TextStyle(color: c.textPrimary)),
                onTap: () => Navigator.pop(sheet, true),
              ),
            ],
          ),
        ),
      ),
    );
    _sheetOpen = false;
    if (reply == true && mounted) widget.onReply();
  }

  @override
  Widget build(BuildContext context) {
    _tier = azTierOf(context, ref);
    final still = _tier == AzTier.still;
    final tone =
        ChatToneScope.maybeOf(context) ?? ChatTone.of(ref.watch(themeProvider));
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: widget.label,
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Reply'): widget.onReply,
      },
      child: GestureDetector(
        // The drag would be announced as scrolling; the action above says
        // what it really does.
        excludeFromSemantics: true,
        onHorizontalDragUpdate: _drag,
        onHorizontalDragEnd: (_) => _release(reply: true),
        onHorizontalDragCancel: () => _release(reply: false),
        onLongPress: _openSheet,
        child: AnimatedBuilder(
          animation: _travel,
          child: widget.child,
          builder: (context, card) {
            final dx = _travel.value * ChatMoneyReply.maxTravel;
            return Stack(
              children: [
                // Behind the card, and always the first child so the card keeps
                // its state.
                Positioned.fill(
                  child: IgnorePointer(
                    child: Align(
                      // In the space the card leaves; beside the card when
                      // it stays where it is.
                      alignment: widget.isMe == still
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Opacity(
                          opacity: (dx / ChatMoneyReply.trigger).clamp(
                            0.0,
                            1.0,
                          ),
                          child: Icon(
                            HugeIconsSolid.arrowTurnBackward,
                            key: const ValueKey('chat-money-reply-arrow'),
                            size: 20,
                            color: tone.groundInk,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Transform.translate(
                  offset: still
                      ? Offset.zero
                      : Offset(widget.isMe ? -dx : dx, 0),
                  child: card,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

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

  /// The server's word: 'completed' | 'pending' | 'declined' | 'failed'...
  /// Anything else reads "—".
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

  ChatDocStatus get _status => _transferStatus(status);

  bool get _declined => status == 'declined';

  bool get _known => contactName.isNotEmpty && contactName != 'Unknown';

  String get _typeLabel {
    if (isRequest) return isMe ? 'Payment request sent' : 'Payment requested';
    // Only a completed transfer was sent or received. A decline is a message
    // from whoever said no.
    if (_declined) {
      if (isMe) return 'You declined a request';
      return _known ? '$contactName declined your request' : 'Request declined';
    }
    if (status != 'completed') {
      if (!_known) return isMe ? 'Transfer from you' : 'Transfer to you';
      return isMe ? 'Transfer to $contactName' : 'Transfer from $contactName';
    }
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
    final amountText = _moneyText(amount, currency, locked: locked);
    final refText = reference;
    final memoText = memo != null && _serverSentence.hasMatch(memo!.trim())
        ? null
        : memo;

    final actions = <ChatDocAction>[
      if (_showActionButtons) ...[
        if (onDecline != null)
          ChatDocAction(
            actionKey: const ValueKey('chat-money-decline'),
            label: 'Decline',
            onTap: locked ? () => blockedMoneyAccessFeedback(ref) : onDecline,
          ),
        // Nobody is asked to pay an amount the card cannot show.
        if (onAccept != null && amount != null)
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
      docLabel: isRequest || _declined ? 'Request' : 'Transfer',
      tone: tone,
      fromMe: isMe,
      eyebrow: _typeLabel,
      status: _status,
      amountText: amountText,
      amountMasked: locked,
      // Struck through when the server closed it and no money moved.
      amountStruck: amount != null && _status.kind == ChatDocStatusKind.closed,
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
      deliveryKey: _isIncomingPayment ? null : deliveryKey,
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
