// =============================================================================
// CHAT RECAP — what has been shared in this thread, at a glance
//
// A small pill floats at the top of the messages ("Recap"). Tapping it opens a
// card with what the thread holds: photos and videos, voice notes, files,
// links, and how long the two of you have been talking. It is a catch-up, not
// a log: it never opens anything and never touches money.
//
// Real values only, counted from the messages the phone has loaded:
//   * when the whole history is loaded the counts are exact (a real 0 shows 0);
//   * when older messages are still on the server a count is a lower bound
//     ("12+"), and a kind with none loaded yet reads "—", never 0;
//   * "Since" needs the first message, so it reads "—" until the whole history
//     is loaded;
//   * deleted and expired messages are not counted.
//
// Effects: the card springs open from the pill in Full, fades in Lite and just
// appears in Still (reduced motion resolves to Still).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart' as intl;

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';

/// The most messages a thread needs before a recap is worth offering.
const int kChatRecapMinMessages = 6;

@immutable
class ChatRecap {
  const ChatRecap({
    required this.photos,
    required this.voice,
    required this.files,
    required this.links,
    required this.since,
    required this.complete,
    required this.loaded,
  });

  final int photos;
  final int voice;
  final int files;
  final int links;

  /// The first message's time; null unless the whole history is loaded.
  final DateTime? since;

  /// True when every message of the thread is loaded (nothing older waits on
  /// the server), so the counts are exact.
  final bool complete;

  /// How many messages were looked at.
  final int loaded;

  /// A recap is only offered once there is enough thread to recap.
  bool get worthShowing => loaded >= kChatRecapMinMessages;

  /// A count as the card prints it: exact when complete, a lower bound ("3+")
  /// when not, and a dash when nothing is known yet.
  String label(int n) {
    if (complete) return '$n';
    return n > 0 ? '$n+' : '—';
  }

  String get sinceLabel =>
      since == null ? '—' : intl.DateFormat('d MMM yyyy').format(since!);

  /// Reads the thread. [messages] is the in-memory list, in any order.
  static ChatRecap from(List<ChatMessage> messages, {required bool hasMore}) {
    var photos = 0, voice = 0, files = 0, links = 0, loaded = 0;
    DateTime? first;
    for (final m in messages) {
      if (m.isDeleted || m.isExpired) continue;
      loaded++;
      if (first == null || m.timestamp.isBefore(first)) first = m.timestamp;
      switch (m.kind) {
        case MessageKind.image:
        case MessageKind.video:
          photos++;
        case MessageKind.audio:
          voice++;
        case MessageKind.document:
          files++;
        case MessageKind.link:
          links++;
        default:
          break;
      }
    }
    return ChatRecap(
      photos: photos,
      voice: voice,
      files: files,
      links: links,
      since: hasMore ? null : first,
      complete: !hasMore,
      loaded: loaded,
    );
  }
}

/// The floating pill and the card it opens. Place it in the message area's
/// Stack, below the tone blend.
class ChatRecapPill extends ConsumerStatefulWidget {
  const ChatRecapPill({super.key, required this.recap, required this.tone});

  final ChatRecap recap;
  final ChatTone tone;

  @override
  ConsumerState<ChatRecapPill> createState() => _ChatRecapPillState();
}

class _ChatRecapPillState extends ConsumerState<ChatRecapPill> {
  bool _open = false;

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _open = !_open);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.recap.worthShowing) return const SizedBox.shrink();
    final tone = widget.tone;
    final tier = azTierOf(context, ref);
    final duration = switch (tier) {
      AzTier.full => const Duration(milliseconds: 280),
      AzTier.lite => const Duration(milliseconds: 140),
      AzTier.still => Duration.zero,
    };
    return Stack(
      children: [
        if (_open)
          Positioned.fill(
            child: GestureDetector(
              key: const ValueKey('chat_recap_scrim'),
              behavior: HitTestBehavior.opaque,
              onTap: _toggle,
            ),
          ),
        Positioned(
          top: 10,
          left: 0,
          right: 0,
          child: Center(
            child: AnimatedSwitcher(
              duration: duration,
              switchInCurve: tier == AzTier.full
                  ? Curves.easeOutBack
                  : Curves.easeOut,
              transitionBuilder: (child, anim) => tier == AzTier.full
                  ? ScaleTransition(
                      alignment: Alignment.topCenter,
                      scale: Tween(begin: 0.85, end: 1.0).animate(anim),
                      child: FadeTransition(opacity: anim, child: child),
                    )
                  : FadeTransition(opacity: anim, child: child),
              child: _open
                  ? _RecapCard(
                      key: const ValueKey('chat_recap_card'),
                      recap: widget.recap,
                      tone: tone,
                      onClose: _toggle,
                    )
                  : _Pill(
                      key: const ValueKey('chat_recap_pill'),
                      tone: tone,
                      onTap: _toggle,
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.tone, required this.onTap});

  final ChatTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Recap of this chat',
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: ShapeDecoration(
          color: tone.systemFill,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(30),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(HugeIconsSolid.album01, size: 14, color: tone.groundSoftInk),
            const SizedBox(width: 6),
            Text(
              'Recap',
              style: TextStyle(
                color: tone.groundSoftInk,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RecapCard extends StatelessWidget {
  const _RecapCard({
    super.key,
    required this.recap,
    required this.tone,
    required this.onClose,
  });

  final ChatRecap recap;
  final ChatTone tone;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final ink = tone.incomingInk;
    final meta = tone.incomingMeta;
    Widget stat(IconData icon, String label, String value) => Expanded(
      child: Semantics(
        label: '$label $value',
        excludeSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: meta),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                color: ink,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: meta,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onClose,
      child: Container(
        width: 300,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: ShapeDecoration(
          color: tone.incomingFill,
          shadows: const [
            BoxShadow(
              color: Color(0x26000000),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(48),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(HugeIconsSolid.album01, size: 15, color: ink),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Recap',
                    style: TextStyle(
                      color: ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Icon(HugeIconsSolid.clock01, size: 13, color: meta),
                const SizedBox(width: 5),
                Text(
                  'Since ${recap.sinceLabel}',
                  key: const ValueKey('chat_recap_since'),
                  style: TextStyle(
                    color: meta,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                stat(
                  HugeIconsSolid.image02,
                  'Photos',
                  recap.label(recap.photos),
                ),
                stat(HugeIconsSolid.mic01, 'Voice', recap.label(recap.voice)),
                stat(HugeIconsSolid.file01, 'Files', recap.label(recap.files)),
                stat(HugeIconsSolid.link01, 'Links', recap.label(recap.links)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
