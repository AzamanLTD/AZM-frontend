import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ChatUnreadBadge extends ConsumerWidget {
  final int count;
  final double fontSize;

  /// Overrides for a badge that sits on a coloured ground (the chat list's
  /// lower tone). Null keeps the accent badge.
  final Color? color;
  final Color? textColor;

  /// The soft accent glow under the badge. The chat list turns it off: a
  /// flat badge reads cleaner on the coloured ground.
  final bool glow;

  /// The elastic pop-in. Off in the chat list, where rows mount as they
  /// scroll into view and every badge would pop again.
  final bool entrance;

  const ChatUnreadBadge({
    super.key,
    required this.count,
    this.fontSize = 11,
    this.color,
    this.textColor,
    this.glow = true,
    this.entrance = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    if (count <= 0) return const SizedBox.shrink();
    final text = count > 99 ? '99+' : count.toString();
    final fill = color ?? colors.accent;
    final badge = Container(
      constraints: BoxConstraints(minWidth: count > 9 ? 24 : 18, minHeight: 18),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(20),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: fill.withValues(alpha: 0.3),
                  blurRadius: 6,
                  offset: const Offset(0, 1),
                ),
              ]
            : null,
      ),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text,
          semanticsLabel: '$count unread',
          style: TextStyle(
            color: textColor ?? (colors.isDark ? Colors.black : Colors.white),
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
    if (!entrance) return badge;
    return badge.animate().scale(
      begin: const Offset(0.5, 0.5),
      end: const Offset(1.0, 1.0),
      duration: 300.ms,
      curve: Curves.elasticOut,
    );
  }
}
