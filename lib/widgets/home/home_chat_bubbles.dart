// lib/widgets/home/home_chat_bubbles.dart
// =============================================================================
// AZAMAN — HOME: CHATS
//
// A row of the conversations you were last in: people and groups, newest
// first, each a squircle avatar with its name underneath. A number on the
// avatar says how many messages wait. Tap one and its thread opens; the last
// tile opens the whole inbox.
//
// Data is the real chat data (friends and groups, as the Chat tab reads
// them): nothing is invented. Archived chats stay out. Before the first
// answer the row shows quiet placeholders; with no chats at all it says so.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/scale_tap.dart';

/// At most this many conversations on Home.
const int kHomeChatCap = 10;

/// The conversations Home shows: not archived, pinned first, then the most
/// recent. Empty until the friends or groups have loaded.
final homeChatEntriesProvider = Provider<List<InboxEntry>>((ref) {
  final friends = ref.watch(friendProvider).friends;
  final groups =
      ref.watch(groupListProvider).valueOrNull ?? const <GroupSummary>[];
  final me = ref.watch(authProvider).user?.username ?? '';
  final all =
      <InboxEntry>[
        for (final f in friends) InboxEntry.fromFriend(f, currentUsername: me),
        for (final g in groups) InboxEntry.fromGroup(g),
      ].where((e) => e.id.isNotEmpty && !e.archived).toList()..sort(
        InboxEntry.compare,
      );
  return all.take(kHomeChatCap).toList();
});

/// Total unread messages across the chats Home lists, or null while nothing
/// has loaded (unknown is never shown as zero).
final homeUnreadChatsProvider = Provider<int?>((ref) {
  final entries = ref.watch(homeChatEntriesProvider);
  if (entries.isEmpty) return null;
  return entries.fold<int>(0, (sum, e) => sum + e.unread);
});

class HomeChatBubbles extends ConsumerWidget {
  const HomeChatBubbles({super.key});

  static const double avatar = 58;
  static const double tileWidth = 72;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = homeColors(context, ref);
    final entries = ref.watch(homeChatEntriesProvider);

    return Column(
      key: const ValueKey('home-chat-bubbles'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
          child: Row(
            children: [
              Text(
                'Chats',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              const Spacer(),
              Semantics(
                button: true,
                label: 'See all chats',
                excludeSemantics: true,
                child: ScaleTap(
                  onTap: () {
                    AzamanHaptics.nav();
                    context.push(AzRoutes.messages);
                  },
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 40,
                      minWidth: 48,
                    ),
                    child: Align(
                      alignment: Alignment.centerRight,
                      widthFactor: 1,
                      child: Text(
                        'See all',
                        key: const ValueKey('home-chats-see-all'),
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: avatar + 6 + 16 + 6,
          child: entries.isEmpty
              ? _EmptyChats(colors: colors)
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
                  physics: const BouncingScrollPhysics(),
                  itemCount: entries.length + 1,
                  separatorBuilder: (_, __) => const SizedBox(width: 4),
                  itemBuilder: (context, i) {
                    if (i == entries.length) {
                      return _AllChatsTile(colors: colors);
                    }
                    return _ChatTile(entry: entries[i], colors: colors);
                  },
                ),
        ),
      ],
    );
  }
}

class _ChatTile extends ConsumerWidget {
  const _ChatTile({required this.entry, required this.colors});

  final InboxEntry entry;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = entry;
    final label = e.hasUnread
        ? '${e.title}, ${e.unread} unread message${e.unread == 1 ? '' : 's'}'
        : e.title;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: ScaleTap(
        key: ValueKey('home-chat-${e.kind.name}-${e.id}'),
        onTap: () => _open(context, ref),
        child: SizedBox(
          width: HomeChatBubbles.tileWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: HomeChatBubbles.avatar + 8,
                height: HomeChatBubbles.avatar + 4,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.bottomCenter,
                  children: [
                    ChatAvatar(
                      imageUrl: e.avatarUrl,
                      name: e.title,
                      size: HomeChatBubbles.avatar,
                      cornerRadius: 22,
                      isOnline: e.isOnline,
                      showOnlineDot: e.kind == InboxKind.friend && e.isOnline,
                    ),
                    if (e.hasUnread)
                      Positioned(
                        top: 0,
                        right: 0,
                        child: _UnreadBadge(count: e.unread, colors: colors),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                e.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: e.hasUnread
                      ? colors.textPrimary
                      : colors.textSecondary,
                  fontSize: 11.5,
                  fontWeight: e.hasUnread ? FontWeight.w800 : FontWeight.w600,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context, WidgetRef ref) {
    AzamanHaptics.nav();
    final e = entry;
    if (e.kind == InboxKind.group) {
      pushWithVerticalTransition(context, GroupChatScreen(groupId: e.id));
      return;
    }
    pushWithVerticalTransition(
      context,
      FriendChatScreen(
        friendshipId: e.id,
        friendUsername: e.title,
        friendId: e.friendId ?? 0,
      ),
    ).then((_) {
      // The thread may have changed what is unread.
      ref.read(friendProvider).fetchFriends();
      ref.read(friendProvider).fetchUnreadCount();
    });
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count, required this.colors});

  final int count;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final text = count > 99 ? '99+' : '$count';
    return Container(
      key: const ValueKey('home-chat-unread'),
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: ShapeDecoration(
        color: colors.accent,
        shape: StadiumBorder(
          side: BorderSide(color: colors.background, width: 2),
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        text,
        style: TextStyle(
          color: colors.isDark ? const Color(0xFF0B0B0B) : Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
    );
  }
}

/// The last tile: opens the whole inbox.
class _AllChatsTile extends StatelessWidget {
  const _AllChatsTile({required this.colors});

  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Open all chats',
      excludeSemantics: true,
      child: ScaleTap(
        key: const ValueKey('home-chat-all'),
        onTap: () {
          AzamanHaptics.nav();
          context.push(AzRoutes.messages);
        },
        child: SizedBox(
          width: HomeChatBubbles.tileWidth,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: HomeChatBubbles.avatar + 8,
                height: HomeChatBubbles.avatar + 4,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: HomeChatBubbles.avatar,
                    height: HomeChatBubbles.avatar,
                    decoration: ShapeDecoration(
                      color: colors.card.withValues(alpha: 0.6),
                      shape: ContinuousRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          HomeChatBubbles.avatar * 0.5,
                        ),
                        side: BorderSide(
                          color: colors.border.withValues(alpha: 0.8),
                        ),
                      ),
                    ),
                    child: Icon(
                      HugeIconsStroke.bubbleChat,
                      size: 24,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'All chats',
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// No chats yet: say so, and point at the one thing to do.
class _EmptyChats extends StatelessWidget {
  const _EmptyChats({required this.colors});

  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Semantics(
          button: true,
          label: 'No chats yet. Open chats to add a friend',
          excludeSemantics: true,
          child: ScaleTap(
            key: const ValueKey('home-chats-empty'),
            onTap: () {
              AzamanHaptics.nav();
              context.push(AzRoutes.messages);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 56, maxWidth: 360),
              padding: const EdgeInsets.symmetric(
                horizontal: AzSpace.lg,
                vertical: AzSpace.md,
              ),
              decoration: ShapeDecoration(
                color: colors.card.withValues(alpha: 0.5),
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(40),
                  side: BorderSide(color: colors.border.withValues(alpha: 0.8)),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    HugeIconsStroke.userAdd01,
                    size: 20,
                    color: colors.textPrimary,
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'No chats yet. Add a friend to start.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
