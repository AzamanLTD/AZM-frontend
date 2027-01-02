import 'package:azaman/widgets/az_icon_tap.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:azaman/widgets/chat/expiry_pop.dart';
import 'package:azaman/widgets/sticker_sheet.dart';
import 'package:azaman/azaman_id/chat_identity.dart';
// lib/widgets/premium_message_bubble.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/utils/biometric_gate.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart'
    show ChatContextParams;
import 'package:azaman/widgets/chat/thread_media_viewer.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_release.dart';
import 'package:azaman/theme/media_shadow.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:azaman/services/friend_service.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/models/chat_ticket_detail.dart';
import 'package:azaman/screens/chat/ticket_detail_screen.dart';
import 'package:azaman/widgets/chat_media_bubble.dart';
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/widgets/chat/chat_upload_ring.dart';
import 'package:azaman/widgets/inline_link_preview.dart';
import 'package:azaman/widgets/chat_money_card.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_link_text.dart';
import 'package:azaman/widgets/chat/chat_message_menu.dart';
import 'package:azaman/widgets/chat/chat_motion.dart';
import 'package:azaman/widgets/chat/chat_finance_moment.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/widgets/shared_bill/bill_pay_request_card.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// Callback typedef for swipe-to-reply gesture.
typedef OnReplyCallback = void Function(ChatMessage message);
typedef OnReactCallback = void Function(String messageId, String emoji);
typedef OnEditCallback = void Function(ChatMessage message);
typedef OnDeleteCallback = void Function(String messageId);

/// Single unified bubble — paste into any chat ListView.builder.
class PremiumMessageBubble extends ConsumerStatefulWidget {
  final bool isHighlighted;
  final ChatMessage message;
  final ChatContextParams? mediaThread;
  final int? friendId;
  final bool showAvatar; // show sender avatar (groups only)
  final bool showSenderName; // show name above bubble (groups only)
  final int myUserId;
  final OnReplyCallback? onReply;
  final OnReactCallback? onReact;

  /// Display names available to this conversation, never a global directory.
  final Map<int, String> reactionNames;
  final OnEditCallback? onEdit;
  final OnDeleteCallback? onDelete;
  final VoidCallback? onRetry; // called on failed bubble tap

  /// This bubble and the older message above it are one run from the same
  /// sender: the corner between them tightens.
  final bool joinsOlder;

  /// This bubble and the newer message below it are one run.
  final bool joinsNewer;

  const PremiumMessageBubble({
    this.mediaThread,
    this.friendId,
    this.isHighlighted = false,
    this.joinsOlder = false,
    this.joinsNewer = false,
    super.key,
    required this.message,
    required this.myUserId,
    this.showAvatar = false,
    this.showSenderName = false,
    this.onReply,
    this.onReact,
    this.reactionNames = const {},
    this.onEdit,
    this.onDelete,
    this.onRetry,
    this.peerName,
    this.peerAvatar,
    this.onRequestAgain,
    this.onSenderTap,
    this.onQuoteTap,
  });

  /// Opens the page of whoever wrote it, from the face beside the message.
  final void Function(ChatMessage)? onSenderTap;

  /// Goes to the message this one answers.
  final void Function(String messageId)? onQuoteTap;

  /// The other person in a one-to-one thread, for a money ticket's detail
  /// page when the viewer sent the message. Null shows "—".
  final String? peerName;
  final String? peerAvatar;

  /// Opens the thread's request composer ("Request again" on a ticket).
  final VoidCallback? onRequestAgain;

  @override
  ConsumerState<PremiumMessageBubble> createState() => _State();
}

class _State extends ConsumerState<PremiumMessageBubble>
    with SingleTickerProviderStateMixin {
  /// How far the bubble is pulled aside to answer it. Made at the first pull:
  /// most bubbles are never touched.
  AnimationController? _pull;
  bool _replyTicked = false;
  bool _replyCancelled = false;
  int? _replyPointer;
  double _caughtAt = 0;
  double _travel = 0;
  static const double _limit = 64;
  static const double _answersAt = 38;

  /// Decided once: a bubble built the moment its message was sent or
  /// received plays its arrival; history and scroll-backs never do.
  late final bool _arrives = chatMessageIsFresh(widget.message);

  /// The bubble's picture for the long-press menu.
  final GlobalKey _bubbleKey = GlobalKey();

  /// Reactions already on the shelf: only a reaction that arrives while the
  /// bubble is on screen pops in, never the ones loaded with the history.
  late final Set<String> _seenReactions = widget.message.reactions.keys.toSet();

  @override
  void dispose() {
    _pull?.dispose();
    super.dispose();
  }

  /// Whoever wrote it; a tap opens their page where the chat allows it.
  Widget _senderFace(ChatMessage msg) {
    final name = msg.senderUsername ?? '?';
    final face = ChatAvatar(imageUrl: msg.senderAvatar, name: name, size: 28);
    final open = widget.onSenderTap;
    if (open == null) return face;
    return AzIconTap(
      key: ValueKey('sender-face-${msg.localId}'),
      label: 'Profile of $name',
      minSize: null,
      onTap: () => open(msg),
      child: face,
    );
  }

  Widget _replyGesture({required AzTier tier, required Widget child}) {
    if (widget.onReply == null ||
        widget.message.isDeleted ||
        widget.message.isEncrypted) {
      return child;
    }
    // An accepted drag can complete with onEnd even on a pointer cancel.
    return Listener(
      onPointerDown: (event) {
        _replyCancelled = _replyPointer != null;
        _replyPointer = event.pointer;
      },
      onPointerUp: (_) => _replyPointer = null,
      onPointerCancel: (_) {
        _replyPointer = null;
        _replyCancelled = true;
      },
      child: GestureDetector(
        onHorizontalDragStart: (_) {
          if (_replyCancelled) return;
          _replyTicked = false;
          _travel = 0;
          // Catch a settling row where it is, without borrowing its old
          // displacement towards a second reply.
          _pull?.stop();
          _caughtAt = (_pull?.value ?? 0).clamp(0.0, _limit);
        },
        onHorizontalDragUpdate: _onPull,
        onHorizontalDragCancel: () => _onPullEnd(tier),
        onHorizontalDragEnd: (d) =>
            _onPullEnd(tier, _replyCancelled ? null : d),
        child: child,
      ),
    );
  }

  void _onPull(DragUpdateDetails d) {
    if (_replyCancelled || widget.onReply == null || _isDeleted) return;
    final by = (d.primaryDelta ?? 0) * (_isMe ? -1 : 1);
    // Measure finger travel independently of the paint offset. A fast
    // sample and several short samples must give the same resistance.
    _travel += by;
    if (_travel < 0) {
      // A finger moving back can guide a caught spring all the way home.
      _caughtAt = (_caughtAt + _travel).clamp(0.0, _limit);
      _travel = 0;
    }
    if (_pull == null) {
      if (_travel == 0) return;
      setState(() => _pull = AnimationController.unbounded(vsync: this));
    }
    const room = _limit - _answersAt;
    final extra = _travel - _answersAt;
    final x = extra <= 0 ? _travel : _answersAt + room * extra / (room + extra);
    _pull!.value = x + _caughtAt * (1 - x / _limit);
    if (!_replyTicked && _travel >= _answersAt) {
      _replyTicked = true;
      AzamanHaptics.threshold();
    }
  }

  void _onPullEnd(AzTier tier, [DragEndDetails? d]) {
    final pull = _pull;
    if (pull == null || pull.value == 0 || pull.isAnimating) return;
    final reply =
        d != null &&
        _travel >= _answersAt &&
        !_isDeleted &&
        !widget.message.isEncrypted;
    _travel = 0;
    if (tier == AzTier.still || MediaQuery.disableAnimationsOf(context)) {
      pull.value = 0;
    } else {
      // Limit inward speed to a critically damped return without crossing
      // the resting position, even after a very short reverse flick.
      final velocity = (d?.primaryVelocity ?? 0) * (_isMe ? -1 : 1);
      final response = tier == AzTier.full ? .34 : .20;
      pull.release(
        0,
        velocity: velocity.clamp(-pull.value * 6.28 / response, 0.0),
        response: response,
        damping: 1,
      );
    }
    if (reply) widget.onReply?.call(widget.message);
  }

  bool get _isMe => widget.message.isMe;

  ThreadMediaSource? get _mediaSource {
    final thread = widget.mediaThread;
    if (thread == null) return null;
    return ThreadMediaSource(
      thread: thread,
      owner: widget.myUserId.toString(),
      friendId: widget.friendId,
      message: widget.message,
    );
  }

  bool get _isDeleted => widget.message.isDeleted;

  // ── STATUS TICKS ───────────────────────────────────────────────────────
  // Drawn inside the outgoing bubble, so it uses the bubble's own ink. The
  // status is only ever the one the server last confirmed.
  Widget _statusTick(AzamanColors c, ChatTone tone) => ChatTicks(
    status: widget.message.status,
    tone: tone,
    danger: c.danger,
    onRetry: widget.onRetry,
  );

  // ── REPLY QUOTE HEADER ─────────────────────────────────────────────────
  // The quoted message sits inside the bubble as a softer rounded card:
  // the sender's name and one line of what they said. No side bar.
  Widget _replyHeader(ChatTone tone) {
    final msg = widget.message;
    final quoted = msg.replyToId;
    if (quoted == null) return const SizedBox.shrink();
    final ink = _isMe ? tone.outgoingInk : tone.incomingInk;
    final quote = Container(
      key: const ValueKey('bubble_reply_quote'),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
      decoration: BoxDecoration(
        color: _isMe ? tone.outgoingQuoteFill : tone.incomingQuoteFill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            msg.replyToSenderName ?? 'Message',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text.rich(
            chatGlyphs(msg.replyToText ?? 'Original message'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 12.5),
          ),
        ],
      ),
    );
    final go = widget.onQuoteTap;
    if (go == null) return quote;
    return Semantics(
      button: true,
      onTapHint: 'Go to that message',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => go(quoted),
        child: quote,
      ),
    );
  }

  // ── STORY THIS ANSWERS ─────────────────────────────────────────────────
  // A small picture of the story while it is up, and which way it went.
  Widget _storyHeader(ChatTone tone) {
    final story = widget.message.storyReply;
    if (story == null) return const SizedBox.shrink();
    final ink = _isMe ? tone.outgoingInk : tone.incomingInk;
    final what = switch ((_isMe, story.reaction)) {
      (true, false) => 'You replied to their story',
      (true, true) => 'You reacted to their story',
      (false, false) => 'Replied to your story',
      (false, true) => 'Reacted to your story',
    };
    return Padding(
      key: const ValueKey('bubble_story_reply'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (story.picture != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 40,
                height: 56,
                child: story.video
                    ? const ColoredBox(
                        color: Colors.black,
                        child: Icon(
                          HugeIconsStroke.play,
                          color: Colors.white,
                          size: 18,
                        ),
                      )
                    : AzamanNetworkImage(
                        imageUrl: story.picture,
                        width: 40,
                        height: 56,
                        // A story deleted since the chat was opened.
                        errorWidget: (_, __, ___) =>
                            ColoredBox(color: ink.withValues(alpha: 0.12)),
                      ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Flexible(
            child: Text(
              what,
              style: TextStyle(
                color: ink.withValues(alpha: 0.75),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── REACTION SHELF ─────────────────────────────────────────────────────
  String? _participantsFor;
  // A menu can outlive its bubble, including a switch away and back.
  int _menuRevision = 0;

  @override
  void didUpdateWidget(covariant PremiumMessageBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    final replaced =
        widget.message.id != oldWidget.message.id ||
        widget.message.localId != oldWidget.message.localId ||
        widget.message.senderId != oldWidget.message.senderId ||
        widget.message.isEncrypted != oldWidget.message.isEncrypted ||
        widget.myUserId != oldWidget.myUserId;
    if (replaced || widget.message.isDeleted || widget.onReply == null) {
      _replyCancelled = true;
      _replyPointer = null;
      _caughtAt = 0;
      _travel = 0;
      if (_pull != null && _pull!.value != 0) _pull!.value = 0;
    }
    if (replaced ||
        widget.message.isDeleted ||
        (oldWidget.onReact != null && widget.onReact == null) ||
        (oldWidget.onReply != null && widget.onReply == null) ||
        (oldWidget.onDelete != null && widget.onDelete == null) ||
        (oldWidget.onEdit != null && widget.onEdit == null)) {
      _menuRevision++;
    }
    if (replaced || !widget.message.reactions.containsKey(_participantsFor)) {
      _participantsFor = null;
    }
  }

  String _reactionName(int id) {
    if (id <= 0) return '\u2014';
    if (id == widget.myUserId) return 'You';
    final name = widget.reactionNames[id]?.trim() ?? '';
    if (name.isEmpty || RegExp(r'^@?member_[0-9a-f]{12}$').hasMatch(name)) {
      return '\u2014';
    }
    return name;
  }

  // Place the group face and its message on the same baseline. A short
  // reaction strip fits next to the message without moving the chat up.
  // When the strip wraps, the face stays attached to the message itself.
  Widget _messageContent({
    required List<Widget> children,
    required Widget? reactions,
    required bool standaloneEmoji,
  }) {
    final message = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: _isMe
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: !widget.showAvatar && standaloneEmoji && reactions != null
          ? [...children, reactions]
          : children,
    );
    if (!widget.showAvatar && standaloneEmoji) return message;
    // Keep the same parent when a reaction arrives so media stays mounted.
    final body = _isMe || !widget.showAvatar
        ? message
        : Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _senderFace(widget.message),
              const SizedBox(width: 6),
              Flexible(child: message),
            ],
          );
    return Wrap(
      textDirection: _isMe ? TextDirection.rtl : TextDirection.ltr,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 3,
      children: [body, ?reactions],
    );
  }

  Widget _reactionShelf(
    AzamanColors c,
    ChatTone tone,
    AzTier tier, {
    bool atFoot = false,
  }) {
    final reactions = widget.message.reactions;
    if (reactions.isEmpty) return const SizedBox.shrink();
    final fresh = reactions.keys.where((k) => !_seenReactions.contains(k));
    final freshSet = fresh.toSet();
    if (freshSet.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _seenReactions.addAll(reactions.keys);
      });
    }
    return Padding(
      padding: const EdgeInsets.only(top: 1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: _isMe
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 4,
            runSpacing: 4,
            alignment: _isMe ? WrapAlignment.end : WrapAlignment.start,
            children: reactions.entries.map((e) {
              final iMine = e.value.contains(widget.myUserId);
              return ChatReactionPop(
                key: ValueKey('reaction-${e.key}'),
                animate: freshSet.contains(e.key),
                tier: tier,
                child: Semantics(
                  button: true,
                  selected: iMine,
                  expanded: _participantsFor == e.key,
                  onLongPressHint: _participantsFor == e.key
                      ? 'Hide who reacted'
                      : 'Show who reacted',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPress: () => setState(() {
                      _participantsFor = _participantsFor == e.key
                          ? null
                          : e.key;
                    }),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      widget.onReact?.call(widget.message.id, e.key);
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      child: Align(
                        alignment: atFoot
                            ? Alignment.bottomCenter
                            : widget.showAvatar
                            ? Alignment.center
                            : Alignment.topCenter,
                        widthFactor: 1,
                        heightFactor: 1,
                        child: Container(
                          key: ValueKey('reaction_chip_${e.key}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: iMine
                                ? Color.alphaBlend(
                                    tone.accent.withValues(alpha: 0.22),
                                    tone.incomingFill,
                                  )
                                : tone.incomingFill,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text.rich(
                                chatGlyphs(e.key),
                                style: const TextStyle(fontSize: 13),
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '${e.value.length}',
                                style: TextStyle(
                                  color: tone.incomingInk.withValues(
                                    alpha: iMine ? 1 : 0.7,
                                  ),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          if (reactions[_participantsFor] case final ids?)
            Semantics(
              liveRegion: true,
              child: Text(
                ids.map(_reactionName).join(' \u00b7 '),
                key: const ValueKey('reaction_participants'),
                style: TextStyle(color: tone.groundInk, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }

  // ── TRANSFER REQUEST — accept / decline sheet ──────────────────────────
  // Only shown to the payer (the person who received the request, i.e.
  // !isMe on a TRANSFER_REQUEST message). Calls the same endpoints the
  // rest of the app already uses for this (friend_service.dart).
  void _declineTransferRequest(BuildContext ctx, ChatMessage msg) {
    final transferId = (msg.metadata ?? const {})['transferId']?.toString();
    if (transferId == null || _isMe) return; // only the payer can respond
    HapticFeedback.selectionClick();
    _fulfillOrDecline(ctx, transferId, fulfill: false);
  }

  /// What the request asks for, as the server said it; "—" when it did not.
  String _requestedAmount(ChatMessage msg) {
    final amount = msg.amount;
    if (amount != null) {
      return '${amount.toStringAsFixed(2)} ${msg.currency ?? 'GHS'}';
    }
    return ghsOrDash(msg.metadata?['amountGhs']?.toString());
  }

  void _respondToTransferRequest(
    BuildContext ctx,
    AzamanColors c,
    ChatMessage msg,
  ) {
    final meta = msg.metadata ?? const {};
    final transferId = meta['transferId']?.toString();
    if (transferId == null || _isMe) return; // only the payer can respond

    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: ctx,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${msg.senderUsername ?? 'They'} requested ${_requestedAmount(msg)}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: c.accent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () async {
                Navigator.of(sheetCtx).pop();
                await _fulfillOrDecline(ctx, transferId, fulfill: true);
              },
              child: const Text(
                'Pay',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: c.textSecondary,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () async {
                Navigator.of(sheetCtx).pop();
                await _fulfillOrDecline(ctx, transferId, fulfill: false);
              },
              child: const Text('Decline'),
            ),
          ],
        ),
      ),
    );
  }

  /// Opens the ticket's detail page and runs what the viewer chose there on
  /// the same rails the card's own buttons use.
  Future<void> _openTicket(ChatMessage msg) async {
    final user = ref.read(authProvider).user;
    final detail = TicketDetail.fromMessage(
      msg,
      fromMe: _isMe,
      me: TicketParty(
        name: (user?.username.isNotEmpty ?? false) ? user!.username : '—',
        avatarUrl: user?.profilePictureUrl,
        isYou: true,
      ),
      peer: widget.peerName == null
          ? null
          : TicketParty(name: widget.peerName!, avatarUrl: widget.peerAvatar),
    );
    if (detail == null) return;
    final action = await TicketDetailScreen.open(context, detail);
    if (!mounted || action == null) return;
    final id = detail.transferId;
    switch (action) {
      case TicketDetailAction.pay:
        if (id != null) await _fulfillOrDecline(context, id, fulfill: true);
      case TicketDetailAction.decline:
        if (id != null) await _fulfillOrDecline(context, id, fulfill: false);
      case TicketDetailAction.requestAgain:
        widget.onRequestAgain?.call();
    }
  }

  Future<void> _fulfillOrDecline(
    BuildContext ctx,
    String transferId, {
    required bool fulfill,
  }) async {
    final token = ref.read(authProvider).user?.token;
    if (token == null) return;
    try {
      if (fulfill) {
        // Paying a request moves money: it passes the same biometric
        // pre-gate as creating one (opt-in; a cancelled prompt never pays).
        if (!ctx.mounted) return;
        await AzamanBiometricGate.run(
          ctx,
          () => FriendService().fulfillTransfer(transferId, token),
          reason: 'Authenticate to pay this request',
        );
      } else {
        await FriendService().declineTransfer(transferId, token);
      }
      // The socket layer (friend_transfer_* events, already wired backend-
      // side) pushes the resulting TRANSFER_COMPLETED / TRANSFER_DECLINED
      // message into the chat stream — no local state mutation needed here.
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(
            content: Text(
              fulfill
                  ? moneyOutFailureText(
                      e,
                      action: 'payment',
                      // Paying a request carries no idempotency key.
                      sameKeyRetry: false,
                    )
                  : 'Could not decline request',
            ),
          ),
        );
      }
    }
  }

  // ── LONG PRESS ─────────────────────────────────────────────────────────
  // The floating menu (the bubble lifted, a reaction pill above, actions
  // below). If the bubble cannot be captured the old sheet opens instead.
  Future<void> _quickReact() async {
    final member = widget.myUserId;
    final id = widget.message.id;
    final revision = _menuRevision;
    final emoji = await quickReactionFor(member);
    if (!mounted ||
        revision != _menuRevision ||
        id != widget.message.id ||
        emoji == null ||
        !_canQuickReact ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    widget.onReact?.call(id, emoji);
  }

  bool get _canQuickReact {
    final m = widget.message;
    return widget.onReact != null &&
        widget.myUserId > 0 &&
        m.id.isNotEmpty &&
        !m.isDeleted &&
        !m.isExpired &&
        (m.kind == MessageKind.text || m.kind == MessageKind.sticker) &&
        (m.status == MessageStatus.sent ||
            m.status == MessageStatus.delivered ||
            m.status == MessageStatus.read);
  }

  Future<void> _openMessageActions(
    Offset position,
    BuildContext ctx,
    AzamanColors c,
    ChatTone tone,
  ) async {
    if (widget.message.isDeleted || widget.message.isExpired) return;
    final revision = _menuRevision;
    bool current(String id) =>
        mounted &&
        revision == _menuRevision &&
        id == widget.message.id &&
        !widget.message.isDeleted &&
        !widget.message.isExpired;
    void react(String id, String emoji) {
      if (current(id)) widget.onReact?.call(id, emoji);
    }

    final OnReplyCallback? reply = widget.onReply == null
        ? null
        : (m) {
            if (current(m.id)) widget.onReply?.call(widget.message);
          };
    final OnEditCallback? edit = widget.onEdit == null
        ? null
        : (m) {
            if (current(m.id)) widget.onEdit?.call(widget.message);
          };
    final OnDeleteCallback? remove =
        widget.onDelete == null || widget.message.isTransactionRecord
        ? null
        : (id) {
            if (current(id)) widget.onDelete?.call(id);
          };
    final onReact = widget.onReact == null ? null : react;
    final opened = await showChatMessageMenu(
      ctx,
      bubbleKey: _bubbleKey,
      position: position,
      message: widget.message,
      isMe: _isMe,
      tone: tone,
      colors: c,
      tier: azTierOf(ctx, ref),
      myUserId: widget.myUserId,
      onReact: onReact,
      onReply: reply,
      onEdit: edit,
      onDelete: remove,
    );
    if (!opened && ctx.mounted && revision == _menuRevision) {
      _showContextMenu(ctx, c, onReact, reply, edit, remove);
    }
  }

  void _showContextMenu(
    BuildContext ctx,
    AzamanColors c,
    OnReactCallback? onReact,
    OnReplyCallback? reply,
    OnEditCallback? edit,
    OnDeleteCallback? remove,
  ) {
    final forward = ChatForwardScope.maybeOf(ctx);
    final safety = ChatSafetyScope.maybeOf(ctx);
    HapticFeedback.mediumImpact();
    final msg = widget.message;
    showModalBottomSheet(
      context: ctx,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SingleChildScrollView(
        child: _ContextMenuSheet(
          onForward: forward,
          safety: safety,
          message: msg.isEncrypted
              ? msg.copyWith(clearDecryptedText: true)
              : msg,
          colors: c,
          isMe: _isMe,
          onReact: onReact,
          onReply: reply,
          onEdit: edit,
          onDelete: remove,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final c = theme.colors;
    final tone = ChatToneScope.maybeOf(context) ?? ChatTone.of(theme);
    final msg = widget.message;
    // Keep room for one reaction beside a received group photo even on
    // small phones. Reserve this before a reaction arrives to avoid reflow.
    final width = MediaQuery.sizeOf(context).width;
    final bubbleMaxWidth = widget.showAvatar && !_isMe && width >= 300
        ? (width * 0.74).clamp(0.0, width - 20 - 34 - 3 - 48).toDouble()
        : width * 0.74;
    // A photo or video with nothing written around it is drawn edge to edge: no fill,
    // no frame, the time laid on the picture (owner, 23 Dec 2026).
    final bareMedia =
        (msg.kind == MessageKind.image || msg.kind == MessageKind.video) &&
        msg.storyReply == null &&
        msg.hasMedia &&
        msg.text.trim().isEmpty &&
        msg.replyToId == null &&
        !msg.isDeleted;
    final plainSticker =
        msg.kind == MessageKind.sticker &&
        !msg.hasMedia &&
        !msg.isDeleted &&
        msg.text.isEmpty &&
        !msg.isEncrypted;
    final compactReaction =
        plainSticker &&
        msg.reactions.length == 1 &&
        _participantsFor == null &&
        msg.reactions.values.first.length < 100 &&
        MediaQuery.textScalerOf(context).scale(13) <= 16;
    final forwardCap =
        !bareMedia && msg.forwardedFromUser != null && !msg.isDeleted;
    final pastedListing =
        !msg.hasMedia &&
        !msg.isEncrypted &&
        !msg.isDeleted &&
        msg.kind == MessageKind.text &&
        msg.storyReply == null &&
        msg.text.trimLeft().startsWith('https://') &&
        ListingCard.parse(content: msg.text) != null;
    final separateListing =
        (pastedListing || (msg.kind == MessageKind.link && msg.hasMedia)) &&
        msg.replyToId == null &&
        msg.storyReply == null &&
        ListingCard.parse(
              mediaUrl: msg.mediaUrl,
              content: msg.text,
              previewUrl: msg.linkPreview == null
                  ? null
                  : (msg.linkPreview!['url'] ?? '').toString(),
            ) !=
            null;
    final voiceNote = msg.kind == MessageKind.audio && msg.hasMedia;
    final splitLink =
        !pastedListing &&
        !msg.hasMedia &&
        !msg.isEncrypted &&
        !msg.isDeleted &&
        msg.replyToId == null &&
        msg.storyReply == null &&
        msg.text.isNotEmpty &&
        extractUrl(msg.text) != null;
    final linkWidth = bubbleMaxWidth.clamp(0.0, 260.0);
    final emojiSize =
        msg.kind == MessageKind.text &&
            !msg.hasMedia &&
            !msg.isDeleted &&
            msg.replyToId == null &&
            msg.forwardedFromUser == null &&
            msg.storyReply == null
        ? standaloneEmojiSize(msg.text)
        : null;
    final bubbleRadius = ChatRun.radius(
      isMe: _isMe,
      joinsOlder: widget.joinsOlder,
      joinsNewer: widget.joinsNewer,
      full: _kBubbleRadius,
    );

    // Deleted placeholder
    if (_isDeleted) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        child: Row(
          mainAxisAlignment: _isMe
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: tone.systemFill,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.not_interested_rounded,
                    size: 13,
                    color: tone.groundSoftInk,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'This message was deleted',
                    style: TextStyle(
                      color: tone.groundSoftInk,
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Documents (a "pay for me" request, a bill, a payment request, a split
    // or a receipt) are handed into the thread as cards on the sender’s side,
    // not bubbles on a side: they carry the issuer's mark and need no avatar.
    if (msg.kind == MessageKind.billPayRequest &&
        BillPayRequest.fromMessageMetadata(msg.metadata) != null) {
      if (ref.watch(featureLockedProvider(LaunchFeature.bills))) {
        return const SizedBox.shrink();
      }
      return BillPayRequestCard(message: msg, isMe: _isMe);
    }

    final finance = ChatFinanceData.fromMessage(msg);
    if (finance != null) {
      // Launch edition: a request or split card does not appear while
      // sending waits; the row closes up with no gap.
      if (finance.kind != ChatFinanceKind.receipt &&
          ref.watch(featureLockedProvider(LaunchFeature.send))) {
        return const SizedBox.shrink();
      }
      final directOnly = ref.watch(payDirectOnlyProvider);
      return ChatFinanceMomentCard(
        data: finance,
        isMe: _isMe,
        tone: tone,
        senderName: msg.senderUsername,
        senderAvatar: msg.senderAvatar,
        sentAt: msg.timestamp,
        deliveryKey: 'finance:${msg.id.isEmpty ? msg.localId : msg.id}',
        onOpen: finance.kind == ChatFinanceKind.request
            ? () => _openTicket(msg)
            : null,
        // Money moves only from a card the server can settle. Paying a
        // request is the same call the transfer card makes; a split's own row
        // pays through its pay-for-me request.
        onPay: !directOnly && finance.transferId != null && !_isMe
            ? () => _respondToTransferRequest(context, c, msg)
            : null,
        onDecline: finance.transferId != null && !_isMe
            ? () => _declineTransferRequest(context, msg)
            : null,
        onPayShare: directOnly
            ? null
            : (p) {
                final id = p.requestId;
                if (id != null) payBillRequestById(context, ref, id);
              },
      );
    }

    // Peer-to-peer money transfer — rendered as an animated card instead of
    // the normal text bubble chrome (2026-07-06).
    if (msg.kind == MessageKind.peerTransfer ||
        msg.kind == MessageKind.transferRequest) {
      if (ref.watch(featureLockedProvider(LaunchFeature.send))) {
        return const SizedBox.shrink();
      }
      return ChatMoneyCard(
        amount: msg.amount,
        currency: msg.currency ?? 'GHS',
        isMe: _isMe,
        contactName: !_isMe ? (msg.senderUsername ?? 'Unknown') : '',
        contactAvatar: msg.senderAvatar,
        status: msg.metadata?['status']?.toString().toLowerCase() ?? '',
        isRequest: msg.kind == MessageKind.transferRequest,
        reference: msg.metadata?['reference']?.toString(),
        memo: msg.metadata?['memo']?.toString(),
        timestamp: msg.timestamp,
        skinId: msg.metadata?['cardSkin']?.toString(),
        deliveryKey: 'transfer:${msg.id.isEmpty ? msg.localId : msg.id}',
        onOpen: () => _openTicket(msg),
        onAccept:
            !ref.watch(payDirectOnlyProvider) &&
                msg.kind == MessageKind.transferRequest &&
                !_isMe
            ? () => _respondToTransferRequest(context, c, msg)
            : null,
        // Decline declines (it used to open the same Pay sheet as Accept).
        onDecline: msg.kind == MessageKind.transferRequest && !_isMe
            ? () => _declineTransferRequest(context, msg)
            : null,
      );
    }

    // Swipe-to-reply wrapper (Telegram-style)
    final tier = azTierOf(context, ref);
    final bubble = _replyGesture(
      tier: tier,
      child: _PulledAside(
        pull: _pull,
        toLeft: _isMe,
        answersAt: _answersAt,
        caughtAt: () => _caughtAt,
        color: tone.groundInk,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          child: Row(
            mainAxisAlignment: _isMe
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // MAIN BUBBLE
              Flexible(
                child: GestureDetector(
                  onLongPressStart: (details) => _openMessageActions(
                    details.globalPosition,
                    context,
                    c,
                    tone,
                  ),
                  child: ChatBubbleSettle(
                    animate: _arrives,
                    isMe: _isMe,
                    child: RepaintBoundary(
                      key: _bubbleKey,
                      child: _messageContent(
                        standaloneEmoji: emojiSize != null,
                        reactions: compactReaction || msg.reactions.isEmpty
                            ? null
                            : _reactionShelf(c, tone, tier),
                        children: [
                          // Sender name (groups only)
                          if (!_isMe && widget.showSenderName)
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 10,
                                bottom: 3,
                              ),
                              child: NameWithTeamBadge(
                                badge: msg.senderBadge,
                                ink: tone.groundInk,
                                paper: tone.groundFill,
                                name: Text(
                                  (msg.senderUsername ?? '').isEmpty
                                      ? 'Member'
                                      : msg.senderUsername!,
                                  style: TextStyle(
                                    color: tone.groundSoftInk,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),

                          if (splitLink)
                            SizedBox(
                              width: linkWidth,
                              child: InlineLinkPreview(
                                text: msg.text,
                                isMe: _isMe,
                                joined: true,
                                tone: tone,
                                runRadius: bubbleRadius,
                                forwarded: forwardCap,
                              ),
                            )
                          else if (forwardCap)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Container(
                                key: const ValueKey('chat_forward_cap'),
                                constraints: BoxConstraints(
                                  maxWidth: bubbleMaxWidth,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: _isMe
                                      ? tone.outgoingQuoteFill
                                      : tone.incomingQuoteFill,
                                  borderRadius: BorderRadius.only(
                                    topLeft: bubbleRadius.topLeft,
                                    topRight: bubbleRadius.topRight,
                                    bottomLeft: Radius.circular(
                                      _isMe ? 14 : kChatRunCorner,
                                    ),
                                    bottomRight: Radius.circular(
                                      _isMe ? kChatRunCorner : 14,
                                    ),
                                  ),
                                ),
                                child: ForwardedLabel(
                                  ink: _isMe
                                      ? tone.outgoingInk
                                      : tone.incomingInk,
                                ),
                              ),
                            ),
                          // Bubble body: fully rounded (a pill for one line),
                          // a neutral fill for incoming and the accent for
                          // outgoing; only bare media casts a small shadow.
                          AnimatedContainer(
                            key: const ValueKey('message_bubble_body'),
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                            constraints: BoxConstraints(
                              minWidth: splitLink ? linkWidth : 0,
                              maxWidth: splitLink ? linkWidth : bubbleMaxWidth,
                            ),
                            clipBehavior: bareMedia
                                ? Clip.antiAlias
                                : Clip.none,
                            decoration: BoxDecoration(
                              color:
                                  bareMedia ||
                                      ((separateListing || emojiSize != null) &&
                                          !widget.isHighlighted)
                                  ? Colors.transparent
                                  : widget.isHighlighted
                                  ? Color.alphaBlend(
                                      tone.accent.withValues(alpha: 0.35),
                                      _isMe
                                          ? tone.outgoingFill
                                          : tone.incomingFill,
                                    )
                                  : (_isMe
                                        ? tone.outgoingFill
                                        : tone.incomingFill),
                              borderRadius: splitLink
                                  ? bubbleRadius.copyWith(
                                      topLeft: const Radius.circular(
                                        kChatRunCorner,
                                      ),
                                      topRight: const Radius.circular(
                                        kChatRunCorner,
                                      ),
                                    )
                                  : forwardCap
                                  ? bubbleRadius.copyWith(
                                      topLeft: _isMe
                                          ? bubbleRadius.topLeft
                                          : const Radius.circular(
                                              kChatRunCorner,
                                            ),
                                      topRight: _isMe
                                          ? const Radius.circular(
                                              kChatRunCorner,
                                            )
                                          : bubbleRadius.topRight,
                                    )
                                  : bubbleRadius,
                              boxShadow: bareMedia ? mediaShadow : null,
                            ),
                            child: Padding(
                              padding:
                                  bareMedia ||
                                      separateListing ||
                                      emojiSize != null
                                  ? EdgeInsets.zero
                                  : voiceNote &&
                                        msg.replyToId == null &&
                                        msg.storyReply == null
                                  ? const EdgeInsets.fromLTRB(4, 2, 8, 5)
                                  : EdgeInsets.fromLTRB(
                                      msg.replyToId != null ? 6 : 14,
                                      msg.replyToId != null ? 6 : 9,
                                      msg.replyToId != null ? 6 : 14,
                                      9,
                                    ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Reply quote
                                  _replyHeader(tone),
                                  _storyHeader(tone),
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: msg.replyToId != null ? 8 : 0,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (msg.kind == MessageKind.sticker &&
                                            (msg.mediaUrl ?? '').isEmpty &&
                                            !msg.isDeleted)
                                          Stack(
                                            alignment: Alignment.bottomCenter,
                                            children: [
                                              Padding(
                                                padding: EdgeInsets.only(
                                                  bottom: compactReaction
                                                      ? 26
                                                      : 0,
                                                ),
                                                child: GestureDetector(
                                                  onDoubleTap: _canQuickReact
                                                      ? _quickReact
                                                      : null,
                                                  child: PersonalSticker(
                                                    msg.stickerAssetPath,
                                                    messageId:
                                                        msg.localId.isEmpty
                                                        ? msg.id
                                                        : msg.localId,
                                                  ),
                                                ),
                                              ),
                                              if (compactReaction)
                                                SizedBox(
                                                  width: 120,
                                                  child: Wrap(
                                                    alignment: WrapAlignment
                                                        .spaceBetween,
                                                    crossAxisAlignment:
                                                        WrapCrossAlignment.end,
                                                    children: [
                                                      _reactionShelf(
                                                        c,
                                                        tone,
                                                        tier,
                                                        atFoot: true,
                                                      ),
                                                      _meta(c, tone),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                        // Media bubble
                                        if (bareMedia)
                                          _bareMedia(c, tone, bubbleMaxWidth)
                                        else if (msg.hasMedia ||
                                            pastedListing) ...[
                                          _overItsTime(
                                            time:
                                                !separateListing &&
                                                    _captionOf(msg) == null
                                                ? _meta(c, tone)
                                                : null,
                                            media: ChatMediaBubble(
                                              listingFooter: separateListing
                                                  ? _meta(c, tone)
                                                  : null,
                                              sending: _sendingRing,
                                              ink: _isMe
                                                  ? tone.outgoingInk
                                                  : msg.kind ==
                                                        MessageKind.document
                                                  ? tone.incomingInk
                                                  : null,
                                              maxWidth: bubbleMaxWidth - 28,
                                              payload: ChatMediaPayload(
                                                viewerSource: _mediaSource,
                                                messageId: msg.id.isEmpty
                                                    ? msg.localId
                                                    : msg.id,
                                                uploadId: msg.localId,
                                                type: pastedListing
                                                    ? 'LINK'
                                                    : switch (msg.kind) {
                                                        MessageKind.image =>
                                                          'IMAGE',
                                                        MessageKind.video =>
                                                          'VIDEO',
                                                        MessageKind.audio =>
                                                          'AUDIO',
                                                        MessageKind.document =>
                                                          'DOCUMENT',
                                                        MessageKind.link =>
                                                          'LINK',
                                                        _ =>
                                                          (msg.mediaType ??
                                                                  'IMAGE')
                                                              .toUpperCase(),
                                                      },
                                                size: msg.mediaSize,
                                                width:
                                                    msg.mediaDimensions?.width,
                                                height:
                                                    msg.mediaDimensions?.height,
                                                url: msg.mediaUrl,
                                                file: msg.localFile,
                                                mimeType: msg.mediaMimeType,
                                                duration: msg.mediaDuration,
                                                waveformPeaks:
                                                    msg.waveformPeaks,
                                                linkPreview:
                                                    msg.linkPreview != null
                                                    ? LinkPreview.fromJson(
                                                        msg.linkPreview!,
                                                      )
                                                    : null,
                                                caption: msg.text.isNotEmpty
                                                    ? msg.text
                                                    : null,
                                              ),
                                              isMe: _isMe,
                                            ),
                                          ),
                                          // A photo's or file's caption,
                                          // under it (it was never drawn).
                                          // A file's name is its title.
                                          if (_captionOf(msg)
                                              case final caption?)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 6,
                                                bottom: 4,
                                              ),
                                              child: ChatLinkText(
                                                caption,
                                                style: TextStyle(
                                                  color: _isMe
                                                      ? tone.outgoingInk
                                                      : tone.incomingInk,
                                                  fontSize: 15,
                                                  height: 1.35,
                                                ),
                                              ),
                                            ),
                                          if (_captionOf(msg) != null)
                                            _meta(c, tone),
                                        ],
                                        // Text with the time tucked in at the
                                        // end of the last line when it fits.
                                        if (!msg.hasMedia &&
                                            !compactReaction &&
                                            !pastedListing)
                                          _textAndTime(
                                            standalone: emojiSize != null,
                                            children: [
                                              if (msg.isEncrypted)
                                                SelectionContainer.disabled(
                                                  child: Text(
                                                    msg.decryptedText ??
                                                        ChatMessage
                                                            .encryptedLabel,
                                                    style: TextStyle(
                                                      color: _isMe
                                                          ? tone.outgoingInk
                                                          : tone.incomingInk,
                                                      fontSize: 15,
                                                      height: 1.35,
                                                      fontWeight:
                                                          FontWeight.w400,
                                                    ),
                                                  ),
                                                )
                                              else if (msg.text.isNotEmpty)
                                                ChatLinkText(
                                                  msg.text,
                                                  onDoubleTap: _canQuickReact
                                                      ? _quickReact
                                                      : null,
                                                  style: TextStyle(
                                                    color: _isMe
                                                        ? tone.outgoingInk
                                                        : tone.incomingInk,
                                                    fontSize: emojiSize ?? 15,
                                                    height: emojiSize == null
                                                        ? 1.35
                                                        : 1.1,
                                                    fontWeight: FontWeight.w400,
                                                  ),
                                                ),
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  bottom: 1,
                                                ),
                                                child: emojiSize == null
                                                    ? _meta(c, tone)
                                                    : DecoratedBox(
                                                        key: const ValueKey(
                                                          'emoji_time',
                                                        ),
                                                        decoration: BoxDecoration(
                                                          color: _isMe
                                                              ? tone.outgoingFill
                                                              : tone.incomingFill,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                12,
                                                              ),
                                                        ),
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 7,
                                                                vertical: 3,
                                                              ),
                                                          child: _meta(c, tone),
                                                        ),
                                                      ),
                                              ),
                                            ],
                                          ),
                                        if (!msg.isEncrypted &&
                                            !msg.hasMedia &&
                                            !msg.isDeleted)
                                          for (final number in chatIdentities(
                                            msg.text,
                                          ))
                                            ChatIdentity(
                                              number,
                                              _isMe
                                                  ? tone.outgoingInk
                                                  : tone.incomingInk,
                                            ),
                                        if (!splitLink &&
                                            !pastedListing &&
                                            !msg.isEncrypted &&
                                            msg.text.isNotEmpty &&
                                            !msg.hasMedia)
                                          InlineLinkPreview(
                                            text: msg.text,
                                            isMe: _isMe,
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final deadline = msg.expiresAt;
    if (deadline == null ||
        msg.isTransactionRecord ||
        msg.isDeleted ||
        msg.status == MessageStatus.waiting ||
        msg.status == MessageStatus.sending ||
        msg.status == MessageStatus.failed) {
      return bubble;
    }
    return ExpiryPop(
      key: ValueKey((msg.id, deadline)),
      deadline: deadline,
      tier: tier,
      child: bubble,
    );
  }

  /// The words under a photo or a file, and none where they are its title.
  static String? _captionOf(ChatMessage msg) =>
      !msg.hasMedia ||
          msg.text.trim().isEmpty ||
          msg.kind == MessageKind.link ||
          msg.kind == MessageKind.document && documentName(msg.text) != null
      ? null
      : msg.text;

  /// Without words between them, the time sits under the end of the media.
  static Widget _overItsTime({required Widget media, Widget? time}) =>
      time == null
      ? media
      : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [media, const SizedBox(height: 4), time],
        );

  /// While this message's file is on its way up: how far it is, and a way to
  /// stop it.
  ChatRingBuilder? get _sendingRing {
    final msg = widget.message;
    if (!msg.needsUpload || msg.status != MessageStatus.sending) return null;
    return ({required ink, required fill, size = 48}) => ChatUploadRing(
      localId: msg.localId,
      ink: ink,
      fill: fill,
      size: size,
      onCancel: () => widget.onDelete?.call(''),
    );
  }

  Widget _textAndTime({
    required bool standalone,
    required List<Widget> children,
  }) {
    if (standalone) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: _isMe
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: children,
      );
    }
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 8,
      runSpacing: 2,
      children: children,
    );
  }

  /// A photo or video with no caption or reply: the picture is the
  /// bubble, and the time sits on a small pill in its corner.
  Widget _bareMedia(AzamanColors c, ChatTone tone, double maxWidth) {
    final msg = widget.message;
    final dims = msg.mediaDimensions;
    return Stack(
      children: [
        ChatMediaBubble(
          bare: true,
          sending: _sendingRing,
          maxWidth: maxWidth,
          payload: ChatMediaPayload(
            viewerSource: _mediaSource,
            type: msg.kind == MessageKind.video ? 'VIDEO' : 'IMAGE',
            messageId: msg.id.isEmpty ? msg.localId : msg.id,
            uploadId: msg.localId,
            duration: msg.mediaDuration,
            url: msg.mediaUrl,
            file: msg.localFile,
            mimeType: msg.mediaMimeType,
            size: msg.mediaSize,
            width: dims?.width,
            height: dims?.height,
          ),
          isMe: _isMe,
        ),
        if (msg.forwardedFromUser != null)
          Positioned(
            top: 8,
            left: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: _isMe ? tone.outgoingFill : tone.incomingFill,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Text(
                  'Forwarded',
                  style: TextStyle(
                    fontSize: 12,
                    color: _isMe ? tone.outgoingInk : tone.incomingInk,
                  ),
                ),
              ),
            ),
          ),
        Positioned(
          right: 8,
          bottom: 8,
          child: Container(
            key: const ValueKey('chat_photo_time'),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: (_isMe ? tone.outgoingFill : tone.incomingFill).withValues(
                alpha: 0.88,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: _meta(c, tone),
          ),
        ),
      ],
    );
  }

  /// The small time / edited / timer / status line inside the bubble.
  Widget _meta(AzamanColors c, ChatTone tone) {
    final msg = widget.message;
    final meta = _isMe ? tone.outgoingMeta : tone.incomingMeta;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (msg.isStarred == true) ...[
          Icon(
            HugeIconsSolid.star,
            key: const ValueKey('bubble_star'),
            size: 10,
            color: meta,
            semanticLabel: 'Starred',
          ),
          const SizedBox(width: 3),
        ],
        if (msg.disappearAfterSeconds != null) ...[
          Icon(Icons.timer_outlined, size: 11, color: meta),
          const SizedBox(width: 3),
        ],
        if (msg.isEdited)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Text(
              'edited',
              style: TextStyle(
                color: meta,
                fontSize: 10.5,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        Text(
          _fmtTime(msg.timestamp),
          style: TextStyle(color: meta, fontSize: 10.5, height: 1.2),
        ),
        if (_isMe) ...[const SizedBox(width: 4), _statusTick(c, tone)],
      ],
    );
  }

  String _fmtTime(DateTime dt) {
    final h = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m ${dt.hour >= 12 ? "PM" : "AM"}';
  }
}

// ── AVATAR CHIP ─────────────────────────────────────────────────────────────
// The sender's small squircle beside an incoming group bubble.
/// A bubble pulled aside, with the answer arrow in the room it leaves. Only
/// the place changes while it is pulled; the bubble itself is not built again.
class _PulledAside extends StatelessWidget {
  const _PulledAside({
    required this.pull,
    required this.toLeft,
    required this.answersAt,
    required this.caughtAt,
    required this.color,
    required this.child,
  });

  final AnimationController? pull;
  final bool toLeft;
  final double answersAt;
  final double Function() caughtAt;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: pull ?? kAlwaysDismissedAnimation,
    child: child,
    builder: (context, child) {
      final x = pull?.value ?? 0;
      final base = caughtAt();
      final range = answersAt * (1 - base / _State._limit);
      final ready = range > 0 ? ((x - base) / range).clamp(0.0, 1.0) : 0.0;
      return Stack(
        children: [
          if (x > 4)
            Positioned.fill(
              child: Align(
                alignment: toLeft
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Opacity(
                    opacity: ready,
                    child: Transform.scale(
                      scale: .5 + .5 * ready,
                      child: ExcludeSemantics(
                        child: Text(
                          '💬',
                          style: nativeEmojiStyle.copyWith(
                            fontSize: 21,
                            color: color,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(offset: Offset(toLeft ? -x : x, 0), child: child),
        ],
      );
    },
  );
}

/// Bubble corner radius: a one-line bubble (about 40dp tall) reads as a
/// pill, a longer one as a softly rounded card.
const double _kBubbleRadius = 20;

// ── CONTEXT MENU SHEET ───────────────────────────────────────────────────────
// Long-press sheet: reaction bar + actions (Reply, Edit, Delete, Copy, Forward)
class _ContextMenuSheet extends StatelessWidget {
  final ChatMessage message;
  final AzamanColors colors;
  final bool isMe;
  final OnReactCallback? onReact;
  final OnReplyCallback? onReply;
  final OnEditCallback? onEdit;
  final OnDeleteCallback? onDelete;

  final void Function(ChatMessage)? onForward;
  final ChatSafetyScope? safety;
  const _ContextMenuSheet({
    this.onForward,
    this.safety,
    required this.message,
    required this.colors,
    required this.isMe,
    this.onReact,
    this.onReply,
    this.onEdit,
    this.onDelete,
  });

  static const _emojis = ['👍', '❤️', '😂', '😮', '😢', '🙏', '🔥', '✅'];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: colors.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Emoji reaction bar
          Wrap(
            alignment: WrapAlignment.spaceEvenly,
            children: _emojis
                .map(
                  (e) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onReact?.call(message.id, e);
                      Navigator.pop(context);
                    },
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: message.reactions[e]?.isNotEmpty == true
                            ? colors.accent.withValues(alpha: 0.1)
                            : Colors.transparent,
                        shape: BoxShape.circle,
                      ),
                      child: Text(e, style: const TextStyle(fontSize: 24)),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: colors.divider),
          const SizedBox(height: 8),
          // Action list
          if (!message.isEncrypted && onReply != null)
            _ActionRow(
              icon: HugeIconsSolid.arrowTurnBackward,
              label: 'Reply',
              colors: colors,
              onTap: () {
                Navigator.pop(context);
                onReply?.call(message);
              },
            ),
          if (onForward != null && chatMessageCanForward(message))
            _ActionRow(
              icon: HugeIconsSolid.arrowTurnForward,
              label: 'Forward',
              colors: colors,
              onTap: () {
                Navigator.pop(context);
                onForward!(message);
              },
            ),
          if (isMe && !message.isDeleted && !message.isTransactionRecord) ...[
            if (!message.isEncrypted && onEdit != null)
              _ActionRow(
                icon: HugeIconsSolid.pencilEdit01,
                label: 'Edit',
                colors: colors,
                onTap: () {
                  Navigator.pop(context);
                  onEdit?.call(message);
                },
              ),
            _ActionRow(
              icon: HugeIconsSolid.delete01,
              label: message.id.isEmpty ? 'Delete' : 'Delete for everyone',
              colors: colors,
              isDestructive: true,
              onTap: () {
                Navigator.pop(context);
                onDelete?.call(message.id);
              },
            ),
          ],
          if (!message.isEncrypted)
            _ActionRow(
              icon: HugeIconsSolid.copy01,
              label: 'Copy',
              colors: colors,
              onTap: () {
                Clipboard.setData(ClipboardData(text: message.text));
                Navigator.pop(context);
              },
            ),
          if (safety?.offersReport(message) ?? false)
            _ActionRow(
              icon: HugeIconsSolid.flag01,
              label: 'Report',
              colors: colors,
              onTap: () {
                Navigator.pop(context);
                safety!.onReport(message);
              },
            ),
          if (safety?.offersBlock(message) ?? false)
            _ActionRow(
              icon: HugeIconsSolid.userBlock01,
              label: 'Block',
              colors: colors,
              isDestructive: true,
              onTap: () {
                Navigator.pop(context);
                safety!.onBlock!(message);
              },
            ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final AzamanColors colors;
  final VoidCallback onTap;
  final bool isDestructive;
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
    this.isDestructive = false,
  });
  @override
  Widget build(BuildContext context) {
    final color = isDestructive ? colors.danger : colors.textPrimary;
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        onTap: onTap,
        dense: true,
        leading: Icon(icon, size: 20, color: color),
        title: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
