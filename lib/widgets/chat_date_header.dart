import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;
import 'package:azaman/providers/theme_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';

class ChatDateHeader extends ConsumerWidget {
  final DateTime date;
  const ChatDateHeader({super.key, required this.date});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    // Inside a conversation the date line sits on the card-colour ground,
    // so it takes the ground's own soft pill and ink.
    final tone = ChatToneScope.maybeOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color:
                tone?.systemFill ?? colors.softSurface.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            chatDayLabel(date),
            style: TextStyle(
              color: tone?.groundSoftInk ?? colors.textTertiary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ),
    );
  }
}

/// Calendar arithmetic keeps yesterday correct across daylight saving changes.
String chatDayLabel(DateTime timestamp, {DateTime? now}) {
  final date = timestamp.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  if (DateUtils.isSameDay(date, today)) return 'Today';
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  if (DateUtils.isSameDay(date, yesterday)) return 'Yesterday';
  return intl.DateFormat('d MMM yyyy').format(date);
}
