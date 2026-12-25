// =============================================================================
// MESSAGE STATUS TICKS — Phase 11.1
//
// Animated read receipt transitions: clock → single tick → double grey → blue.
// Uses AnimatedSwitcher for 150ms cross-fade between states.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class MessageStatusTicks extends StatelessWidget {
  final MessageStatus status;
  final bool isOutgoing;
  final Color? accentColor;

  const MessageStatusTicks({
    super.key,
    required this.status,
    this.isOutgoing = true,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (status) {
      MessageStatus.waiting ||
      MessageStatus.sending => (HugeIconsStroke.clock01, Colors.white38),
      MessageStatus.sent => (HugeIconsStroke.tick02, Colors.white54),
      MessageStatus.delivered => (HugeIconsStroke.tickDouble02, Colors.white54),
      MessageStatus.read => (
        HugeIconsStroke.tickDouble02,
        accentColor ?? const Color(0xFF4FC3F7),
      ),
      _ => (HugeIconsStroke.tick02, Colors.white38),
    };
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 150),
      transitionBuilder: (child, anim) =>
          FadeTransition(opacity: anim, child: child),
      child: Icon(icon, key: ValueKey('$status'), size: 15, color: color),
    );
  }
}
