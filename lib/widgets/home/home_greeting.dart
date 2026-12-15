// lib/widgets/home/home_greeting.dart
// =============================================================================
// AZAMAN — HOME: GREETING
//
// Two lines. A small one with the part of the day and your first name, and a
// large one that says the one thing worth saying: how many messages are
// waiting when there are some, otherwise "Where to today?". It never talks
// about money or a locked feature, and it never says "0 waiting" when it has
// not heard from the chat server yet.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/widgets/home/home_chat_bubbles.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';

/// The part of the day for [now].
String homePartOfDay(DateTime now) {
  final h = now.hour;
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}

/// The first word of [username], or null when there is no name to use.
String? homeFirstName(String? username) {
  final n = (username ?? '').trim();
  if (n.isEmpty) return null;
  return n.split(RegExp(r'\s+')).first;
}

/// The large line: waiting messages, or the invitation.
String homeHeadline(int? unread) {
  if (unread == null || unread <= 0) return 'Where to today?';
  return unread == 1 ? '1 message is waiting' : '$unread messages are waiting';
}

class HomeGreeting extends ConsumerWidget {
  const HomeGreeting({super.key, this.now});

  /// Tests pin the clock here; the app leaves it null.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = homeColors(context, ref);
    final name = homeFirstName(ref.watch(authProvider).user?.username);
    final unread = ref.watch(homeUnreadChatsProvider);
    final hello = name == null
        ? homePartOfDay(now ?? DateTime.now())
        : '${homePartOfDay(now ?? DateTime.now())}, $name';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
      child: Column(
        key: const ValueKey('home-greeting'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hello,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            homeHeadline(unread),
            key: const ValueKey('home-headline'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.0,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}
