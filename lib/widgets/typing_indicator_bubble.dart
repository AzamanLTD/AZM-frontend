// lib/widgets/typing_indicator_bubble.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';

class TypingBubble extends ConsumerStatefulWidget {
  final AzamanColors colors;
  const TypingBubble({super.key, required this.colors});
  @override
  ConsumerState<TypingBubble> createState() => _TypingState();
}

class _TypingState extends ConsumerState<TypingBubble>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  /// Full bounces, Lite only breathes, Still sits still (reduced motion
  /// resolves to Still). The ticker is stopped, not just hidden, when Still.
  void _sync(AzTier tier) {
    final shouldRun = tier != AzTier.still;
    if (shouldRun == _running) return;
    _running = shouldRun;
    if (shouldRun) {
      _ctrl.repeat();
    } else {
      _ctrl
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final tier = azTierOf(context, ref);
    _sync(tier);
    // In a conversation it matches an incoming bubble on the ground.
    final tone = ChatToneScope.maybeOf(context);
    return Semantics(
      label: 'Typing',
      excludeSemantics: true,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: tone?.incomingFill ?? c.card,
            borderRadius: tone != null
                ? BorderRadius.circular(20)
                : const BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(4),
                    bottomRight: Radius.circular(18),
                  ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(3, (i) {
              return AnimatedBuilder(
                animation: _ctrl,
                builder: (_, __) {
                  final phase = (_ctrl.value + i * 0.15) % 1.0;
                  final wave = -math.sin(phase * math.pi * 2).clamp(-1.0, 0.0);
                  final y = tier == AzTier.full ? wave * 5.0 : 0.0;
                  final alpha = tier == AzTier.still
                      ? 0.5
                      : 0.35 + 0.35 * wave.toDouble();
                  return Transform.translate(
                    offset: Offset(0, y),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: (tone?.incomingInk ?? c.textTertiary).withValues(
                          alpha: alpha,
                        ),
                        shape: BoxShape.circle,
                      ),
                    ),
                  );
                },
              );
            }),
          ),
        ),
      ),
    );
  }
}
