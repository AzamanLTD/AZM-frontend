// =============================================================================
// CHAT MOTION — the small physical touches of a conversation
//
// Three things live here, all additions on top of the existing bubble:
//
//   * [ChatBubbleSettle]  a bubble that has just been sent or has just arrived
//     rises a few points and settles with a little spring;
//   * [ChatRun]           which neighbouring bubbles belong together, so the
//     corners between them tighten (and morph when a new message joins the
//     run);
//   * [ChatTicks]         the delivery ticks, which change only when the
//     message's status changes, and the status only changes when the server
//     says so.
//
// Every effect has Full, Lite and Still (plan U.4). Reduced motion resolves to
// Still through [azTierOf], so nothing here needs its own reduced-motion test.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';

/// How long after a message's own timestamp it still counts as "just now".
/// A message older than this when its bubble is first built (history, a
/// scroll back) never animates.
const Duration kChatFreshWindow = Duration(seconds: 4);

/// The tight corner between two bubbles of one run. A lone bubble keeps its
/// fully rounded corners.
const double kChatRunCorner = 6;

/// Which bubbles sit together.
abstract final class ChatRun {
  /// Kinds drawn as a normal bubble. Cards (money, bills, finance moments,
  /// susu events, system lines) never join a run.
  static bool _isBubble(ChatMessage m) =>
      !m.isDeleted &&
      switch (m.kind) {
        MessageKind.text ||
        MessageKind.image ||
        MessageKind.video ||
        MessageKind.audio ||
        MessageKind.document ||
        MessageKind.link => true,
        _ => false,
      };

  /// True when [a] and [b] are neighbouring bubbles from the same sender,
  /// close in time and on the same day.
  static bool joins(ChatMessage? a, ChatMessage? b) {
    if (a == null || b == null) return false;
    if (!_isBubble(a) || !_isBubble(b)) return false;
    if (a.isMe != b.isMe || a.senderId != b.senderId) return false;
    final gap = a.timestamp.difference(b.timestamp).abs();
    if (gap > const Duration(minutes: 3)) return false;
    return a.timestamp.day == b.timestamp.day &&
        a.timestamp.month == b.timestamp.month;
  }

  /// The corner radii of a bubble. The tight corners sit on the sender's
  /// side (right for me, left for them); [joinsOlder] tightens the top one,
  /// [joinsNewer] the bottom one.
  static BorderRadius radius({
    required bool isMe,
    required bool joinsOlder,
    required bool joinsNewer,
    required double full,
  }) {
    final top = joinsOlder ? kChatRunCorner : full;
    final bottom = joinsNewer ? kChatRunCorner : full;
    return isMe
        ? BorderRadius.only(
            topLeft: Radius.circular(full),
            bottomLeft: Radius.circular(full),
            topRight: Radius.circular(top),
            bottomRight: Radius.circular(bottom),
          )
        : BorderRadius.only(
            topRight: Radius.circular(full),
            bottomRight: Radius.circular(full),
            topLeft: Radius.circular(top),
            bottomLeft: Radius.circular(bottom),
          );
  }
}

/// True when a bubble built now for [message] should play its arrival.
bool chatMessageIsFresh(ChatMessage message, {DateTime? now}) {
  if (message.status == MessageStatus.failed ||
      message.status == MessageStatus.waiting) {
    return false;
  }
  final at = now ?? DateTime.now();
  return at.difference(message.timestamp).abs() <= kChatFreshWindow;
}

// ── Bubble settle ───────────────────────────────────────────────────────────

/// A short-lived position, scoped to the current route. No message text,
/// account or widget is retained. Incoming and restored rows never arm it.
abstract final class ChatLaunch {
  static final _points = Expando<({Offset tip, Stopwatch age})>();

  static void fromButton(BuildContext context) {
    final route = ModalRoute.of(context);
    final box = context.findRenderObject();
    if (route == null ||
        !route.isCurrent ||
        box is! RenderBox ||
        !box.hasSize) {
      return;
    }
    final tip = box.localToGlobal(
      box.size.center(Offset.zero) + const Offset(7, -7),
    );
    if (tip.isFinite) _points[route] = (tip: tip, age: Stopwatch()..start());
  }

  static Offset? take(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return null;
    final point = _points[route];
    _points[route] = null;
    if (point == null || point.age.elapsedMilliseconds > 350) return null;
    return point.tip;
  }
}

/// Plays a bubble's arrival once, when it is first built fresh.
///
///   Full   rises 14 points, scales up from the sender's corner and settles
///          with a small overshoot;
///   Lite   a short fade;
///   Still  nothing: the bubble is simply there.
class ChatBubbleSettle extends ConsumerStatefulWidget {
  const ChatBubbleSettle({
    super.key,
    required this.animate,
    required this.isMe,
    required this.child,
  });

  /// Decided once, when the bubble is first built (see [chatMessageIsFresh]).
  final bool animate;
  final bool isMe;
  final Widget child;

  @override
  ConsumerState<ChatBubbleSettle> createState() => _ChatBubbleSettleState();
}

class _ChatBubbleSettleState extends ConsumerState<ChatBubbleSettle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _started = false;
  Offset? _launch;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
      value: 1,
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || !widget.animate) return;
    _started = true;
    final tier = azTierOf(context, ref);
    if (tier == AzTier.still) return;
    if (tier == AzTier.full && widget.isMe) {
      final tip = ChatLaunch.take(context);
      if (tip != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_ctrl.isAnimating) return;
          final box = context.findRenderObject();
          if (box is! RenderBox || !box.hasSize) return;
          final delta =
              box.globalToLocal(tip) - box.size.bottomRight(Offset.zero);
          // Never sweep a tall message across the conversation or fly in
          // from a composer that has already moved with the keyboard.
          if (delta.isFinite &&
              delta.dy >= 0 &&
              delta.distance <= 128 &&
              box.size.height < 160) {
            _launch = delta;
          }
        });
      }
    }
    _ctrl.duration = Duration(milliseconds: tier == AzTier.full ? 420 : 160);
    _ctrl.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) return widget.child;
    final tier = azTierOf(context, ref);
    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (context, child) {
        final t = _ctrl.value;
        if (t >= 1 || tier == AzTier.still) return child!;
        if (tier == AzTier.lite) {
          return Opacity(opacity: Curves.easeOut.transform(t), child: child);
        }
        final rise = Curves.easeOutCubic.transform(t);
        final pop = Curves.easeOutBack.transform(t);
        return Opacity(
          opacity: (t * 3).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: (_launch ?? const Offset(0, 14)) * (1 - rise),
            child: Transform.scale(
              scale: _launch == null ? 0.92 + 0.08 * pop : 0.64 + 0.36 * pop,
              alignment: widget.isMe
                  ? Alignment.bottomRight
                  : Alignment.bottomLeft,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

// ── Delivery ticks ──────────────────────────────────────────────────────────

/// The words a screen reader gives each state.
String chatStatusLabel(MessageStatus status) => switch (status) {
  MessageStatus.waiting => 'Waiting to send',
  MessageStatus.sending => 'Sending',
  MessageStatus.sent => 'Sent',
  MessageStatus.delivered => 'Delivered',
  MessageStatus.read => 'Read',
  MessageStatus.failed => 'Not sent. Tap to try again',
};

/// The ticks inside an outgoing bubble.
///
/// This widget never decides a status. It draws the one it is given, and the
/// status only moves when the server confirms (clock while sending, one tick
/// once the server has the message, two once delivered, accent once read).
/// A change is shown with a small pop in Full, a short fade in Lite and no
/// motion in Still.
class ChatTicks extends ConsumerWidget {
  const ChatTicks({
    super.key,
    required this.status,
    required this.tone,
    required this.danger,
    this.onRetry,
  });

  final MessageStatus status;
  final ChatTone tone;

  /// The colour of the failed mark (the theme's danger colour).
  final Color danger;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tier = azTierOf(context, ref);
    final meta = tone.outgoingMeta;
    final Widget glyph = switch (status) {
      MessageStatus.waiting || MessageStatus.sending => Icon(
        HugeIconsStroke.clock01,
        size: 12,
        color: meta.withValues(alpha: 0.6),
      ),
      MessageStatus.sent => _ticks(1, meta),
      MessageStatus.delivered => _ticks(2, meta),
      MessageStatus.read => _ticks(2, tone.outgoingInk, read: true),
      MessageStatus.failed => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onRetry,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Align(
            alignment: Alignment.bottomRight,
            child: Icon(HugeIconsStroke.alertCircle, size: 16, color: danger),
          ),
        ),
      ),
    };
    final duration = switch (tier) {
      AzTier.full => const Duration(milliseconds: 260),
      AzTier.lite => const Duration(milliseconds: 120),
      AzTier.still => Duration.zero,
    };
    return Semantics(
      label: chatStatusLabel(status),
      button: status == MessageStatus.failed && onRetry != null,
      onTap: status == MessageStatus.failed ? onRetry : null,
      excludeSemantics: true,
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: tier == AzTier.full
            ? Curves.easeOutBack
            : Curves.easeOut,
        transitionBuilder: (child, anim) => tier == AzTier.full
            ? ScaleTransition(
                scale: anim,
                child: FadeTransition(opacity: anim, child: child),
              )
            : FadeTransition(opacity: anim, child: child),
        child: KeyedSubtree(key: ValueKey(status), child: glyph),
      ),
    );
  }

  Widget _ticks(int count, Color color, {bool read = false}) {
    final icon = read
        ? HugeIconsSolid.checkmarkCircle02
        : HugeIconsSolid.checkmarkCircle01;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 11, color: color),
        if (count == 2)
          // Overlap the second tick by 3px (a negative SizedBox width trips a
          // constraints assertion in debug builds).
          Transform.translate(
            offset: const Offset(-3, 0),
            child: Icon(icon, size: 11, color: color),
          ),
      ],
    );
  }
}

// ── Reaction chip ───────────────────────────────────────────────────────────

/// A reaction chip landing on the shelf under a bubble: it pops in with a small
/// spring (Full) or fades (Lite). Only a reaction that arrives while the bubble
/// is on screen animates; the ones loaded with the history are [animate] false.
class ChatReactionPop extends StatelessWidget {
  const ChatReactionPop({
    super.key,
    required this.animate,
    required this.tier,
    required this.child,
  });

  final bool animate;
  final AzTier tier;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!animate || tier == AzTier.still) return child;
    final full = tier == AzTier.full;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: full ? 420 : 140),
      curve: full ? Curves.elasticOut : Curves.easeOut,
      builder: (context, v, child) => full
          ? Transform.scale(scale: 0.5 + 0.5 * v, child: child)
          : Opacity(opacity: v.clamp(0.0, 1.0), child: child),
      child: child,
    );
  }
}
