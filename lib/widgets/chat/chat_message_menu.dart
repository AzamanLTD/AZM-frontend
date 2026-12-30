// =============================================================================
// CHAT MESSAGE MENU — what a long press on a bubble opens
//
// The pressed bubble stays where it is (a picture of it, lifted a little), a
// reaction pill floats above it and the actions sit below it, the way iMessage
// (tapback pill over the bubble), Telegram (reaction strip over the message)
// and WhatsApp (emoji row above, menu below) all do it. The old bottom sheet
// is kept as the fallback if the bubble cannot be captured.
//
// Honest by construction:
//   * the pill ring marks the reactions the SERVER holds for the message, never
//     a local guess; tapping asks the server, and the chip under the bubble
//     appears when the server's update arrives;
//   * nothing here moves money. Cards (transfers, bills, finance moments) never
//     reach this menu;
//   * Forward shows only for messages the server agrees to copy, and only in
//     chats that provide a [ChatForwardScope] (friend and group chats).
//
// Effects: Full lifts the bubble, blurs the page a little, springs the pill in
// with its emoji staggered and pops the tapped emoji; Lite is one short fade;
// Still has no motion at all (reduced motion resolves to Still).
// =============================================================================

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/az_message.dart';

/// The quick reactions, in the order they are offered.
const List<String> kChatQuickReactions = [
  '👍',
  '❤️',
  '😂',
  '😮',
  '😢',
  '🙏',
  '🔥',
  '✅',
];

/// A device preference per signed-in member. An empty string turns it off.
String _key(int member) => 'chat.doubleTap.$member';

Future<String?> quickReactionFor(int member) async {
  if (member <= 0) return null;
  try {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_key(member)) ?? '❤️';
    return kChatQuickReactions.contains(value) ? value : null;
  } catch (_) {
    // A failed preference read must not send an unwanted reaction.
    return null;
  }
}

Future<void> _configureReaction(
  BuildContext context,
  int member,
  AzamanColors colors,
  AzTier tier,
) async {
  final current = await quickReactionFor(member);
  if (!context.mounted || ModalRoute.isCurrentOf(context) == false) return;
  final selected = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: colors.card,
    sheetAnimationStyle: switch (tier) {
      AzTier.still => AnimationStyle.noAnimation,
      AzTier.lite => const AnimationStyle(
        duration: Duration(milliseconds: 120),
        reverseDuration: Duration(milliseconds: 120),
      ),
      AzTier.full => null,
    },
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Double-tap reaction',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Double tap text or a sticker in a personal or group chat to add or remove this reaction.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (final emoji in kChatQuickReactions)
                  Semantics(
                    selected: current == emoji,
                    child: IconButton(
                      tooltip: 'Use $emoji',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: current == emoji
                            ? colors.accent.withValues(alpha: .2)
                            : null,
                      ),
                      onPressed: () => Navigator.pop(ctx, emoji),
                      icon: Text.rich(
                        chatGlyphs(emoji),
                        style: const TextStyle(fontSize: 24),
                      ),
                    ),
                  ),
              ],
            ),
            Semantics(
              selected: current == null,
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: colors.textPrimary,
                ),
                onPressed: () => Navigator.pop(ctx, ''),
                child: const Text('Off'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (selected == null) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (await prefs.setString(_key(member), selected)) return;
  } catch (_) {
    // Report a local storage failure below.
  }
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      azMessage('Could not save your reaction.', kind: AzMessageKind.problem),
    );
  }
}

/// Trade time extensions are stored as text whose content is the event's JSON.
final RegExp _tradeEventText = RegExp(r'"type"\s*:\s*"TIME_EXTENSION_');

/// Whether the server would copy [m] into another chat: something a person
/// wrote or attached, and never the record of an event (a transfer, a bill, a
/// ticket, a Susu or system line). Mirrors `forwardableCopy` in the backend's
/// messageActionController, which has the final say.
bool chatMessageCanForward(ChatMessage m) {
  // Without a server id the message is still being sent, or failed.
  if (m.isEncrypted || m.id.isEmpty || m.isDeleted || m.isExpired) return false;
  final hasText = m.text.trim().isNotEmpty;
  final hasMedia = m.mediaUrl?.isNotEmpty ?? false;
  return switch (m.kind) {
    MessageKind.text => hasText && !_tradeEventText.hasMatch(m.text),
    MessageKind.link => hasText || hasMedia,
    MessageKind.image ||
    MessageKind.video ||
    MessageKind.audio ||
    MessageKind.document => hasMedia,
    MessageKind.sticker => m.stickerAssetPath?.isNotEmpty ?? false,
    _ => false,
  };
}

/// Lets the messages below it be forwarded and starred. A chat that does not
/// provide one (a trade, a ticket) offers neither.
class ChatForwardScope extends InheritedWidget {
  const ChatForwardScope({
    super.key,
    required this.onForward,
    this.onStar,
    required super.child,
  });

  final void Function(ChatMessage message) onForward;

  /// Puts this member's own star on a message, or takes it off.
  final void Function(ChatMessage message)? onStar;

  /// Read when the menu opens, so it does not subscribe [context].
  static void Function(ChatMessage message)? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ChatForwardScope>()?.onForward;

  /// As [maybeOf], for the star.
  static void Function(ChatMessage message)? starOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ChatForwardScope>()?.onStar;

  @override
  bool updateShouldNotify(ChatForwardScope oldWidget) => false;
}

/// Lets the messages other people sent below it be reported and, in a group,
/// their sender be blocked. A chat that does not provide one offers neither.
class ChatSafetyScope extends InheritedWidget {
  const ChatSafetyScope({
    super.key,
    required this.onReport,
    this.onBlock,
    this.canBlock,
    required super.child,
  });

  final void Function(ChatMessage message) onReport;

  /// Null in a one-to-one chat, whose own menu already has Block.
  final void Function(ChatMessage message)? onBlock;

  /// Whether the sender can be blocked: false when they already are.
  final bool Function(ChatMessage message)? canBlock;

  /// Read when the menu opens, so it does not subscribe [context].
  static ChatSafetyScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ChatSafetyScope>();

  bool offersReport(ChatMessage m) => chatMessageCanReport(m);

  bool offersBlock(ChatMessage m) =>
      onBlock != null && chatMessageCanReport(m) && (canBlock?.call(m) ?? true);

  @override
  bool updateShouldNotify(ChatSafetyScope oldWidget) => false;
}

/// Whether [m] can be reported: something another person sent that the server
/// holds.
bool chatMessageCanReport(ChatMessage m) =>
    !m.isMe && m.id.isNotEmpty && !m.isDeleted;

/// What the menu offers for [message]. Pure, so it can be tested.
@immutable
class ChatMenuActions {
  const ChatMenuActions({
    required this.reply,
    required this.forward,
    required this.star,
    required this.copy,
    required this.edit,
    required this.delete,
  });

  final bool reply;
  final bool forward;
  final bool star;
  final bool copy;
  final bool edit;
  final bool delete;

  factory ChatMenuActions.of(ChatMessage m, {required bool isMe}) {
    final mine = isMe && !m.isDeleted;
    return ChatMenuActions(
      reply: !m.isEncrypted && !m.isDeleted,
      forward: chatMessageCanForward(m),
      // The star is kept beside the message the server holds.
      star: !m.isEncrypted && m.id.isNotEmpty && !m.isDeleted && !m.isExpired,
      copy: !m.isEncrypted && m.text.trim().isNotEmpty,
      // Only text can be edited; a photo or a voice note cannot. The server
      // edits what it has, so an unsent message is not offered it.
      edit:
          !m.isEncrypted &&
          mine &&
          m.kind == MessageKind.text &&
          m.id.isNotEmpty,
      delete: mine && !m.isTransactionRecord,
    );
  }
}

/// A picture of a bubble and where it is on screen.
@immutable
class ChatBubbleSnapshot {
  const ChatBubbleSnapshot(this.image, this.rect);
  final ui.Image image;
  final Rect rect;

  /// Captures the repaint boundary behind [key]. Null when it cannot be done
  /// (not laid out, or the platform refuses); callers fall back to the sheet.
  static Future<ChatBubbleSnapshot?> capture(
    GlobalKey key, {
    required double pixelRatio,
  }) async {
    try {
      final ctx = key.currentContext;
      final box = ctx?.findRenderObject();
      if (box is! RenderRepaintBoundary || !box.hasSize) return null;
      final origin = box.localToGlobal(Offset.zero);
      final image = await box.toImage(pixelRatio: pixelRatio);
      return ChatBubbleSnapshot(image, origin & box.size);
    } catch (_) {
      return null;
    }
  }
}

/// Where everything goes. Pure, so the geometry is tested without a screen.
@immutable
class ChatMenuLayout {
  const ChatMenuLayout({
    required this.bubbleTop,
    required this.bubbleHeight,
    required this.pillTop,
    required this.cardTop,
  });

  final double bubbleTop;
  final double bubbleHeight;
  final double pillTop;
  final double cardTop;

  static const double pillHeight = 52;
  static const double gap = 10;

  /// Fits the pill above, the bubble and the card below inside the safe area.
  /// A bubble too tall to fit shows its lower part.
  static ChatMenuLayout compute({
    required Rect bubble,
    required double screenHeight,
    required EdgeInsets safe,
    required double cardHeight,
  }) {
    const edge = 12.0;
    final minTop = safe.top + edge + pillHeight + gap;
    final maxBottom = screenHeight - safe.bottom - edge - cardHeight - gap;
    final room = maxBottom - minTop;
    final height = bubble.height > room ? room : bubble.height;
    var top = bubble.top;
    if (bubble.height > room) {
      top = minTop;
    } else {
      if (top < minTop) top = minTop;
      if (top + height > maxBottom) top = maxBottom - height;
    }
    return ChatMenuLayout(
      bubbleTop: top,
      bubbleHeight: height,
      pillTop: top - gap - pillHeight,
      cardTop: top + height + gap,
    );
  }
}

/// Opens the menu. Returns false when the bubble could not be captured, so the
/// caller can open the old sheet instead.
Future<bool> showChatMessageMenu(
  BuildContext context, {
  required GlobalKey bubbleKey,
  required ChatMessage message,
  required bool isMe,
  required ChatTone tone,
  required AzamanColors colors,
  required AzTier tier,
  required int myUserId,
  void Function(String messageId, String emoji)? onReact,
  void Function(ChatMessage message)? onReply,
  void Function(ChatMessage message)? onEdit,
  void Function(String messageId)? onDelete,
}) async {
  // Encrypted bubbles use the action sheet without capturing their pixels.
  if (message.isEncrypted) return false;
  final onForward = ChatForwardScope.maybeOf(context);
  final onStar = ChatForwardScope.starOf(context);
  final safety = ChatSafetyScope.maybeOf(context);
  final shot = await ChatBubbleSnapshot.capture(
    bubbleKey,
    pixelRatio: MediaQuery.devicePixelRatioOf(context),
  );
  if (shot == null || !context.mounted) return false;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final page = ModalRoute.of(context);
  HapticFeedback.mediumImpact();
  final duration = switch (tier) {
    AzTier.full => const Duration(milliseconds: 320),
    AzTier.lite => const Duration(milliseconds: 140),
    AzTier.still => Duration.zero,
  };
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.transparent,
    transitionDuration: duration,
    pageBuilder: (menuContext, _, __) => _ChatMessageMenu(
      snapshot: shot,
      message: message,
      isMe: isMe,
      tone: tone,
      colors: colors,
      tier: tier,
      myUserId: myUserId,
      onReact: onReact == null
          ? null
          : (id, emoji) {
              final menu = ModalRoute.of(menuContext);
              if (page != null && menu != null) {
                OpenConversations.reacting(page, menu);
              }
              onReact(id, emoji);
            },
      onReply: onReply,
      onForward: onForward,
      onStar: onStar,
      safety: safety,
      onEdit: onEdit,
      onDelete: onDelete,
      onCopied: () => messenger?.showSnackBar(azMessage('Copied')),
    ),
    transitionBuilder: (context, anim, _, child) => child,
  );
  return true;
}

class _ChatMessageMenu extends StatefulWidget {
  const _ChatMessageMenu({
    required this.snapshot,
    required this.message,
    required this.isMe,
    required this.tone,
    required this.colors,
    required this.tier,
    required this.myUserId,
    required this.onCopied,
    this.onReact,
    this.onReply,
    this.onForward,
    this.onStar,
    this.safety,
    this.onEdit,
    this.onDelete,
  });

  final ChatBubbleSnapshot snapshot;
  final ChatMessage message;
  final bool isMe;
  final ChatTone tone;
  final AzamanColors colors;
  final AzTier tier;
  final int myUserId;
  final VoidCallback onCopied;
  final void Function(String messageId, String emoji)? onReact;
  final void Function(ChatMessage message)? onReply;
  final void Function(ChatMessage message)? onForward;
  final void Function(ChatMessage message)? onStar;
  final ChatSafetyScope? safety;
  final void Function(ChatMessage message)? onEdit;
  final void Function(String messageId)? onDelete;

  @override
  State<_ChatMessageMenu> createState() => _ChatMessageMenuState();
}

class _ChatMessageMenuState extends State<_ChatMessageMenu>
    with SingleTickerProviderStateMixin {
  late final AnimationController _in;
  String? _popped;

  @override
  void initState() {
    super.initState();
    final ms = switch (widget.tier) {
      AzTier.full => 380,
      AzTier.lite => 140,
      AzTier.still => 0,
    };
    _in = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: ms),
    );
    if (ms == 0) {
      _in.value = 1;
    } else {
      _in.forward();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    // The menu owns the picture: it is still on screen while the route fades
    // out, so it is released here and not when the route is popped.
    widget.snapshot.image.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).pop();

  Future<void> _react(String emoji) async {
    if (_popped != null ||
        widget.message.id.isEmpty ||
        widget.message.isDeleted ||
        widget.message.isExpired) {
      return;
    }
    HapticFeedback.selectionClick();
    widget.onReact?.call(widget.message.id, emoji);
    if (widget.tier == AzTier.full) {
      setState(() => _popped = emoji);
      await Future<void>.delayed(const Duration(milliseconds: 220));
      if (!mounted) return;
    }
    _close();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => _buildMenu(
        context,
        MediaQuery.of(context).copyWith(size: constraints.biggest),
      ),
    );
  }

  Widget _buildMenu(BuildContext context, MediaQueryData media) {
    final actions = ChatMenuActions.of(widget.message, isMe: widget.isMe);
    final rows = [
      if (actions.reply && widget.onReply != null) _Row.reply,
      if (actions.forward && widget.onForward != null) _Row.forward,
      if (actions.star && widget.onStar != null)
        widget.message.isStarred == true ? _Row.unstar : _Row.star,
      if (actions.copy) _Row.copy,
      if (actions.edit && widget.onEdit != null) _Row.edit,
      if (actions.delete) _Row.delete,
      if (widget.safety?.offersReport(widget.message) ?? false) _Row.report,
      if (widget.safety?.offersBlock(widget.message) ?? false) _Row.block,
    ];
    const rowHeight = 48.0;
    final cardHeight = rows.length * rowHeight + 12;
    final shot = widget.snapshot;
    final layout = ChatMenuLayout.compute(
      bubble: shot.rect,
      screenHeight: media.size.height,
      safe: media.padding,
      cardHeight: rows.isEmpty ? 0 : cardHeight,
    );
    final pillWidth = (9 * 48.0 + 16).clamp(0.0, media.size.width - 24);
    final cardWidth = 224.0.clamp(0.0, media.size.width - 24);
    double leftFor(double w) => widget.isMe
        ? (shot.rect.right - w).clamp(12.0, media.size.width - 12 - w)
        : shot.rect.left.clamp(12.0, media.size.width - 12 - w);
    final tier = widget.tier;
    final c = widget.colors;

    return AnimatedBuilder(
      animation: _in,
      builder: (context, _) {
        final t = _in.value;
        final ease = Curves.easeOutCubic.transform(t);
        final dim = Colors.black.withValues(alpha: 0.38 * ease);
        Widget scrim = ColoredBox(color: dim, child: const SizedBox.expand());
        if (tier == AzTier.full && t > 0) {
          scrim = BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 7 * ease, sigmaY: 7 * ease),
            child: scrim,
          );
        }
        final lift = tier == AzTier.full ? 1 + 0.03 * ease : 1.0;
        return Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('chat_menu_scrim'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _close,
                  child: scrim,
                ),
              ),
              // The pressed bubble, in the same place it was.
              Positioned(
                left: shot.rect.left,
                top: layout.bubbleTop,
                width: shot.rect.width,
                height: layout.bubbleHeight,
                child: IgnorePointer(
                  child: Transform.scale(
                    scale: lift,
                    alignment: widget.isMe
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: ClipRect(
                      // A bubble too tall for the screen shows its lower part.
                      child: OverflowBox(
                        alignment: Alignment.bottomCenter,
                        minWidth: shot.rect.width,
                        maxWidth: shot.rect.width,
                        minHeight: shot.rect.height,
                        maxHeight: shot.rect.height,
                        child: RawImage(image: shot.image, fit: BoxFit.fill),
                      ),
                    ),
                  ),
                ),
              ),
              // Reaction pill above the bubble.
              Positioned(
                left: leftFor(pillWidth),
                top: layout.pillTop,
                width: pillWidth,
                height: ChatMenuLayout.pillHeight,
                child: _enter(
                  t,
                  tier,
                  from: Alignment.bottomCenter,
                  child: _ReactionPill(
                    key: const ValueKey('chat_menu_pill'),
                    message: widget.message,
                    myUserId: widget.myUserId,
                    colors: c,
                    tone: widget.tone,
                    tier: tier,
                    entrance: t,
                    popped: _popped,
                    onPick: _react,
                  ),
                ),
              ),
              // Actions below it.
              if (rows.isNotEmpty)
                Positioned(
                  left: leftFor(cardWidth),
                  top: layout.cardTop,
                  width: cardWidth,
                  child: _enter(
                    t,
                    tier,
                    from: Alignment.topCenter,
                    child: Container(
                      key: const ValueKey('chat_menu_actions'),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: ShapeDecoration(
                        color: c.card,
                        shadows: const [
                          BoxShadow(
                            color: Color(0x33000000),
                            blurRadius: 24,
                            offset: Offset(0, 8),
                          ),
                        ],
                        shape: ContinuousRectangleBorder(
                          borderRadius: BorderRadius.circular(40),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final r in rows)
                            _ActionRow(
                              row: r,
                              sent: widget.message.id.isNotEmpty,
                              colors: c,
                              height: rowHeight,
                              onTap: () => _run(r),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _enter(
    double t,
    AzTier tier, {
    required Alignment from,
    required Widget child,
  }) {
    if (tier == AzTier.still) return child;
    if (tier == AzTier.lite) return Opacity(opacity: t, child: child);
    final pop = Curves.easeOutBack.transform(t.clamp(0.0, 1.0));
    return Opacity(
      opacity: (t * 2.5).clamp(0.0, 1.0),
      child: Transform.scale(
        scale: 0.7 + 0.3 * pop,
        alignment: from,
        child: child,
      ),
    );
  }

  void _run(_Row r) {
    final m = widget.message;
    switch (r) {
      case _Row.reply:
        _close();
        widget.onReply?.call(m);
      case _Row.forward:
        _close();
        widget.onForward?.call(m);
      case _Row.star || _Row.unstar:
        _close();
        widget.onStar?.call(m);
      case _Row.copy:
        Clipboard.setData(ClipboardData(text: m.text));
        _close();
        widget.onCopied();
      case _Row.edit:
        _close();
        widget.onEdit?.call(m);
      case _Row.delete:
        _close();
        widget.onDelete?.call(m.id);
      case _Row.report:
        _close();
        widget.safety?.onReport(m);
      case _Row.block:
        _close();
        widget.safety?.onBlock?.call(m);
    }
  }
}

enum _Row {
  reply('Reply', HugeIconsSolid.arrowTurnBackward),
  forward('Forward', HugeIconsSolid.arrowTurnForward),
  star('Star', HugeIconsSolid.star),
  unstar('Remove star', HugeIconsStroke.star),
  copy('Copy', HugeIconsSolid.copy01),
  edit('Edit', HugeIconsSolid.pencilEdit01),
  delete('Delete', HugeIconsSolid.delete01),
  report('Report', HugeIconsSolid.flag01),
  block('Block', HugeIconsSolid.userBlock01);

  const _Row(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.row,
    required this.sent,
    required this.colors,
    required this.height,
    required this.onTap,
  });

  final _Row row;
  final bool sent;
  final AzamanColors colors;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final danger = row == _Row.delete || row == _Row.block;
    final ink = danger ? colors.danger : colors.textPrimary;
    // One that was never sent is only on this phone.
    final label = row == _Row.delete && sent
        ? 'Delete for everyone'
        : row.label;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('chat_menu_${row.name}'),
        onTap: onTap,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Icon(row.icon, size: 19, color: ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReactionPill extends StatelessWidget {
  const _ReactionPill({
    super.key,
    required this.message,
    required this.myUserId,
    required this.colors,
    required this.tone,
    required this.tier,
    required this.entrance,
    required this.popped,
    required this.onPick,
  });

  final ChatMessage message;
  final int myUserId;
  final AzamanColors colors;
  final ChatTone tone;
  final AzTier tier;
  final double entrance;
  final String? popped;
  final void Function(String emoji) onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: ShapeDecoration(
        color: colors.card,
        shadows: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(52),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < kChatQuickReactions.length; i++)
                    _EmojiButton(
                      emoji: kChatQuickReactions[i],
                      mine:
                          message.reactions[kChatQuickReactions[i]]?.contains(
                            myUserId,
                          ) ??
                          false,
                      ring: tone.accent,
                      scale: _scaleFor(i),
                      pop: popped == kChatQuickReactions[i],
                      onTap: () => onPick(kChatQuickReactions[i]),
                    ),
                ],
              ),
            ),
          ),
          if (myUserId > 0)
            IconButton(
              tooltip: 'Double-tap reaction',
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              onPressed: () =>
                  _configureReaction(context, myUserId, colors, tier),
              icon: Icon(
                HugeIconsStroke.settings02,
                color: colors.textPrimary,
                size: 21,
              ),
            ),
        ],
      ),
    );
  }

  /// Full staggers the emoji in, one after another.
  double _scaleFor(int i) {
    if (tier != AzTier.full) return 1;
    final start = 0.2 + i * 0.05;
    final local = ((entrance - start) / 0.4).clamp(0.0, 1.0);
    return Curves.easeOutBack.transform(local);
  }
}

class _EmojiButton extends StatelessWidget {
  const _EmojiButton({
    required this.emoji,
    required this.mine,
    required this.ring,
    required this.scale,
    required this.pop,
    required this.onTap,
  });

  final String emoji;
  final bool mine;
  final Color ring;
  final double scale;
  final bool pop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: mine,
      onTap: onTap,
      label: mine ? 'Remove $emoji' : 'React $emoji',
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('chat_menu_react_$emoji'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Transform.scale(
              scale: scale,
              child: AnimatedScale(
                scale: pop ? 1.5 : 1,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutBack,
                child: Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: mine
                      ? BoxDecoration(
                          shape: BoxShape.circle,
                          color: ring.withValues(alpha: 0.16),
                          border: Border.all(color: ring, width: 1.5),
                        )
                      : null,
                  child: Text.rich(
                    chatGlyphs(emoji),
                    style: const TextStyle(fontSize: 22),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
