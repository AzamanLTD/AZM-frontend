import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../theme/media_shadow.dart';
import '../az_avatar.dart';
import '../az_loading.dart';
import 'message_input_style.dart';
import 'preview_identity.dart';

import '../../providers/auth_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/theme_provider.dart';
import '../azaman_send_button.dart';
import '../../router/push_taps.dart';
import '../../services/chat_preview_reply.dart';
import '../../services/chat_sounds.dart';
import '../../services/open_conversations.dart';
import '../../visual/az_tier.dart';

typedef PreviewReply = Future<bool> Function(String text);

/// Only the recipient-specific, redacted notification can supply a preview.
/// Never fall back to a message body from a room or the local chat cache.
abstract final class ChatPreviews {
  static final _seen = <(String, String, String), DateTime>{};
  static OverlayEntry? _entry;
  static bool _editing = false;

  static bool get replying => _editing;

  static void clear() {
    _dismiss();
    _seen.clear();
  }

  static void _dismiss() {
    final entry = _entry;
    _entry = null;
    _editing = false;
    entry?.remove();
    entry?.dispose();
  }

  static bool isChat(Map data) =>
      data['type'] == 'FRIEND_CHAT' || data['type'] == 'GROUP_CHAT';

  static void show(
    BuildContext context, {
    required Object? intendedFor,
    required Map data,
    required String title,
    required String body,
  }) {
    if (!context.mounted ||
        !isChat(data) ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final session = container.read(authProvider);
    if (session.sessionUnconfirmed) return;
    final owner = session.user?.id;
    if (owner == null ||
        owner.isEmpty ||
        intendedFor?.toString() != owner ||
        data['senderId']?.toString() == owner) {
      return;
    }
    final group = data['type'] == 'GROUP_CHAT';
    final privateDelivery = !group && data['privateDelivery'] == '1';
    if (privateDelivery) {
      title = 'Azaman';
      body = 'New message';
    }
    final field = group ? 'groupId' : 'friendshipId';
    final id = data[field]?.toString().trim() ?? '';
    final mid = data['messageId']?.toString().trim() ?? '';
    if (id.isEmpty ||
        id == 'null' ||
        mid.isEmpty ||
        mid == 'null' ||
        title.trim().isEmpty) {
      return;
    }
    final thread = group
        ? OpenConversations.group(id)
        : OpenConversations.friend(id);
    final key = (owner, thread, mid);
    final now = DateTime.now();
    _seen.removeWhere(
      (_, at) => now.difference(at).abs() > const Duration(minutes: 5),
    );
    if (_seen.containsKey(key)) return;
    if (_seen.length >= 128) _seen.remove(_seen.keys.first);
    _seen[key] = now;
    if (OpenConversations.isInFront(thread)) return;
    // Dismissing the overlay never changes the notification center. Only
    // opening and seeing a chat, or a separate center action, clears it.
    unawaited(
      container
          .read(notificationProvider.notifier)
          .noteChatPreview(
            ownerId: owner,
            threadKey: thread,
            messageId: mid,
            title: title,
            body: body,
          ),
    );
    ChatSounds.incoming(threadKey: thread, messageId: mid);
    if (_editing) return;
    final overlay =
        Overlay.maybeOf(context, rootOverlay: true) ??
        (context is StatefulElement && context.state is NavigatorState
            ? (context.state as NavigatorState).overlay
            : null);
    if (overlay == null) return;
    _dismiss();
    final identity = privateDelivery
        ? null
        : previewIdentity(container, data, title);
    late final OverlayEntry entry;
    bool active() =>
        identical(_entry, entry) &&
        context.mounted &&
        !container.read(authProvider).sessionUnconfirmed &&
        container.read(authProvider).user?.id == owner &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    void close() {
      if (identical(_entry, entry)) _dismiss();
    }

    entry = OverlayEntry(
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          if (ref.watch(
                authProvider.select(
                  (auth) => auth.sessionUnconfirmed ? null : auth.user?.id,
                ),
              ) !=
              owner) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              close();
            });
            return const SizedBox.shrink();
          }
          return ChatPreviewBanner(
            tier: azTierOf(context, ref),
            palette: ref.watch(themeProvider).colors,
            title: title,
            body: body,
            privateDelivery: privateDelivery,
            avatarName: identity?.name ?? title,
            avatarUrl: identity?.photo,
            onDismiss: close,
            onOpen: () {
              if (!active()) return;
              close();
              PushTaps.tapped({
                'type': group ? 'GROUP_CHAT' : 'FRIEND_CHAT',
                field: id,
              });
            },
            onEdit: () {
              if (active()) _editing = true;
            },
            reply: (text) async =>
                active() &&
                await sendPreviewReply(
                  container,
                  ownerId: owner,
                  threadKey: thread,
                  text: text,
                ),
          );
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }
}

/// A compact variant of the foreground banner. Replying keeps the current
/// screen and its scroll position in place.
class ChatPreviewBanner extends StatefulWidget {
  const ChatPreviewBanner({
    super.key,
    required this.tier,
    this.palette,
    this.privateDelivery = false,
    this.avatarName,
    this.avatarUrl,
    required this.title,
    required this.body,
    required this.onDismiss,
    required this.onOpen,
    required this.onEdit,
    required this.reply,
  });
  final AzTier tier;
  final AzamanColors? palette;
  final bool privateDelivery;
  final String title, body;
  final String? avatarName, avatarUrl;
  final VoidCallback onDismiss, onOpen, onEdit;
  final PreviewReply reply;
  @override
  State<ChatPreviewBanner> createState() => _ChatPreviewBannerState();
}

class _ChatPreviewBannerState extends State<ChatPreviewBanner>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _text = TextEditingController();
  late final AnimationController _motion;
  Timer? _timer;
  bool _editing = false, _sending = false, _error = false, _closing = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 155),
    );
    if (widget.tier == AzTier.still) {
      _motion.value = 1;
    } else {
      _motion.forward();
    }
    _timer = Timer(const Duration(seconds: 6), _close);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) widget.onDismiss();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _text.dispose();
    _motion.dispose();
    super.dispose();
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    _timer?.cancel();
    if (widget.tier == AzTier.still) {
      widget.onDismiss();
      return;
    }
    _motion.reverse().then((_) {
      if (mounted) widget.onDismiss();
    });
  }

  double _drag = 0;
  void _resetDrag() {
    if (!mounted || _closing) return;
    setState(() => _drag = 0);
    if (!_editing) {
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 6), _close);
    }
  }

  void _endDrag(DragEndDetails end) {
    final velocity = end.primaryVelocity ?? 0;
    if (_drag < -24 || velocity < -300) {
      _close();
    } else if (!_editing && (_drag > 24 || velocity > 300)) {
      _edit();
    } else {
      _resetDrag();
    }
  }

  void _edit() {
    _drag = 0;
    if (_closing) return;
    _timer?.cancel();
    // Private replies must go through the verified conversation.
    if (widget.privateDelivery) {
      widget.onOpen();
      return;
    }
    widget.onEdit();
    setState(() => _editing = true);
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (_sending || _closing || text.isEmpty) return;
    setState(() {
      _sending = true;
      _error = false;
    });
    var accepted = false;
    try {
      accepted = await widget.reply(text);
    } catch (_) {
      accepted = false;
    }
    if (!mounted) return;
    if (accepted) {
      _close();
      return;
    }
    setState(() {
      _sending = false;
      _error = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink = widget.palette?.onAccent ?? colors.onPrimary;
    final full = widget.tier == AzTier.full;
    final radius = BorderRadius.circular(22);
    final content = Material(
      color: theme.brightness == Brightness.dark
          ? Color.alphaBlend(const Color(0x10FFFFFF), colors.surface)
          : colors.surface,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        physics: const ClampingScrollPhysics(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              hint: _editing
                  ? null
                  : widget.privateDelivery
                  ? 'Tap or pull down to open the chat, or swipe up to dismiss'
                  : 'Tap to open, pull down to reply or swipe up to dismiss',
              onDismiss: _close,
              customSemanticsActions: _editing || widget.privateDelivery
                  ? null
                  : {const CustomSemanticsAction(label: 'Reply'): _edit},
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (_) {
                  _timer?.cancel();
                  _drag = 0;
                },
                onVerticalDragUpdate: (d) {
                  if (!_closing) {
                    setState(
                      () => _drag = (_drag + d.delta.dy).clamp(-90.0, 90.0),
                    );
                  }
                },
                onVerticalDragCancel: _resetDrag,
                onVerticalDragEnd: _endDrag,
                child: InkWell(
                  onTap: _editing ? null : widget.onOpen,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          14,
                          12,
                          16,
                          _editing ? 12 : 8,
                        ),
                        child: Row(
                          children: [
                            ExcludeSemantics(
                              child: MediaQuery.withClampedTextScaling(
                                maxScaleFactor: 1.3,
                                child: AzAvatar(
                                  name: widget.avatarName ?? widget.title,
                                  imageUrl: widget.avatarUrl,
                                  size: 46,
                                  fallbackInk: colors.onSurface,
                                  fallbackFill: colors.surfaceContainerHighest,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Semantics(
                                liveRegion: true,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    if (widget.body.trim().isNotEmpty)
                                      Text(
                                        widget.body,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!_editing)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: Container(
                            width: 30,
                            height: 3,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(2),
                              color: colors.onSurface.withValues(alpha: .23),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (_editing)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 8, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        decoration: BoxDecoration(
                          color: colors.onSurface.withValues(
                            alpha: theme.brightness == Brightness.dark
                                ? .09
                                : .055,
                          ),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Center(
                          heightFactor: 1,
                          child: TextField(
                            textCapitalization: TextCapitalization.sentences,
                            autofocus: true,
                            controller: _text,
                            readOnly: _sending,
                            minLines: 1,
                            maxLines: 3,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _send(),
                            style: messageInputStyle(
                              widget.palette?.textPrimary ?? colors.onSurface,
                            ),
                            decoration: messageInputDecoration(
                              hint: 'Reply',
                              hintColor:
                                  widget.palette?.textTertiary ??
                                  colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_sending)
                      const SizedBox.square(
                        dimension: 48,
                        child: Center(
                          child: AzTurning(size: 18, label: 'Sending reply'),
                        ),
                      )
                    else
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _text,
                        builder: (context, value, _) => AzamanSendButton(
                          ready: value.text.trim().isNotEmpty,
                          key: const ValueKey('preview-send'),
                          size: 48,
                          margin: EdgeInsets.zero,
                          accentColor: widget.palette?.accent ?? colors.primary,
                          outlineColor: ink,
                          fillColor: ink,
                          isDark:
                              widget.palette?.isDark ??
                              theme.brightness == Brightness.dark,
                          animate: full,
                          onSend: _send,
                        ),
                      ),
                  ],
                ),
              ),
            if (_error)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(
                    'Couldn’t confirm. Check the chat before trying again.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.error,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    final banner = DecoratedBox(
      key: const ValueKey('preview-surface'),
      decoration: BoxDecoration(borderRadius: radius, boxShadow: mediaShadow),
      child: full
          ? AnimatedSize(
              duration: const Duration(milliseconds: 190),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: content,
            )
          : content,
    );
    final motion = _motion.drive(CurveTween(curve: Curves.easeOutCubic));
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        minimum: const EdgeInsets.symmetric(horizontal: 12),
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight:
                    (MediaQuery.sizeOf(context).height -
                            MediaQuery.viewInsetsOf(context).bottom -
                            MediaQuery.paddingOf(context).top -
                            16)
                        .clamp(80.0, 380.0),
              ),
              child: Transform.translate(
                offset: Offset(
                  0,
                  full ? (_drag < 0 ? _drag * .6 : _drag * .24) : 0,
                ),
                child: widget.tier == AzTier.still
                    ? banner
                    : FadeTransition(
                        opacity: motion,
                        child: full
                            ? SlideTransition(
                                position: motion.drive(
                                  Tween(
                                    begin: const Offset(0, -.55),
                                    end: Offset.zero,
                                  ),
                                ),
                                child: banner,
                              )
                            : banner,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
