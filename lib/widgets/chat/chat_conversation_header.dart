/// The conversation header, shared by the friend and group chats.
///
/// Compact, on the mode's upper tone: the back arrow in its own circle, the
/// avatar with the name and one status line (tapping them opens the
/// profile), and the screen's actions grouped in one rounded chip on the
/// right. The header paints the panel colour under the status bar too.
library;

import 'package:flutter/material.dart';

import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// The ground starts immediately below the measured header. Optional banners
/// share it with the messages so they never split the wave in two.
class ChatConversationLayout extends StatelessWidget {
  const ChatConversationLayout({
    super.key,
    required this.header,
    required this.children,
  });

  final ChatConversationHeader header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      header,
      Expanded(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: ToneTide(
                upper: header.tone.headerFill,
                lower: header.tone.groundFill,
                fromTop: ChatToneBlend.height / 2,
              ),
            ),
            TideArrival(lower: true, child: Column(children: children)),
          ],
        ),
      ),
    ],
  );
}

/// One icon in the header's action chip.
class ChatHeaderAction {
  const ChatHeaderAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  /// Overrides the ink (the disappearing-messages timer turns accent when
  /// it is on).
  final Color? color;
}

class ChatConversationHeader extends StatelessWidget {
  const ChatConversationHeader({
    super.key,
    required this.tone,
    required this.onBack,
    required this.avatar,
    required this.title,
    this.onTitleTap,
    this.actions = const [],
    this.trailing,
  });

  final ChatTone tone;
  final VoidCallback onBack;
  final Widget avatar;

  /// The name and status line.
  final Widget title;
  final VoidCallback? onTitleTap;
  final List<ChatHeaderAction> actions;
  final Widget? trailing;

  static const double _button = 40;

  @override
  Widget build(BuildContext context) {
    final ink = tone.header.textPrimary;
    final controls = SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: Row(
          children: [
            Semantics(
              button: true,
              label: 'Back',
              child: GestureDetector(
                key: const ValueKey('chat_header_back'),
                behavior: HitTestBehavior.opaque,
                onTap: onBack,
                child: Container(
                  width: _button,
                  height: _button,
                  decoration: BoxDecoration(
                    color: tone.chipFill,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    HugeIconsStroke.arrowLeft01,
                    color: ink,
                    size: 20,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTitleTap,
                child: Row(
                  children: [
                    avatar,
                    const SizedBox(width: 10),
                    Expanded(child: title),
                  ],
                ),
              ),
            ),
            if (trailing case final button?) ...[
              const SizedBox(width: 8),
              button,
            ] else if (actions.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                key: const ValueKey('chat_header_actions'),
                height: _button,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: tone.chipFill,
                  borderRadius: BorderRadius.circular(_button / 2),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final a in actions)
                      IconButton(
                        tooltip: a.tooltip,
                        onPressed: a.onTap,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: _button,
                          height: _button,
                        ),
                        icon: Icon(a.icon, size: 19, color: a.color ?? ink),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
    return ColoredBox(
      key: const ValueKey('chat_header_tone'),
      color: tone.headerFill,
      child: Stack(
        children: [
          Positioned.fill(
            child: ToneTide(
              upper: tone.headerFill,
              lower: tone.groundFill,
              fromBottom: -ChatToneBlend.height / 2,
              anchor: true,
            ),
          ),
          TideArrival(child: controls),
        ],
      ),
    );
  }
}

/// The soft edge where the header's tone meets the message ground: the
/// messages scrolling up ease into the header instead of meeting a line.
class ChatToneBlend extends StatelessWidget {
  const ChatToneBlend({super.key, required this.tone});

  static const double height = 18;
  final ChatTone tone;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: TideRestingEdge(
        child: SizedBox(
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [tone.headerFill, tone.headerFill.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
