// =============================================================================
// AZAMAN: STARRED MESSAGES
//
// What this member kept, from every chat they can still read, newest first.
// A tap opens the conversation; the star takes it off the list.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/load_failed_state.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/services/message_action_service.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';

class StarredMessagesScreen extends ConsumerStatefulWidget {
  const StarredMessagesScreen({super.key});

  @override
  ConsumerState<StarredMessagesScreen> createState() =>
      _StarredMessagesScreenState();
}

class _StarredMessagesScreenState extends ConsumerState<StarredMessagesScreen> {
  List<Map<String, dynamic>> _starred = [];
  bool _isLoading = true;

  /// Why the list could not be loaded; null when it was.
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadStarred();
    // A friend's chat is opened by what the friends list knows of it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final people = ref.read(friendProvider);
      if (!people.friendsRead) people.fetchFriends();
    });
  }

  Future<void> _loadStarred() async {
    try {
      final results = await MessageActionService.getStarredMessages();
      if (mounted)
        setState(() {
          _starred = results;
          _isLoading = false;
          _error = null;
        });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = plainError(e);
      });
    }
  }

  void _unstar(int index) async {
    final msg = _starred[index];
    final context = msg['context'] as String? ?? 'direct';
    final id = msg['id'] as String?;

    if (id == null) return;

    // Optimistic removal
    setState(() => _starred.removeAt(index));

    try {
      await MessageActionService.toggleStar(context: context, messageId: id);
    } catch (e) {
      // Revert on failure, and say so: the star came back.
      if (!mounted) return;
      setState(() => _starred.insert(index.clamp(0, _starred.length), msg));
      ScaffoldMessenger.of(
        this.context,
      ).showSnackBar(azMessage('Still starred. ${plainError(e)}'));
    }
  }

  InboxEntry? _friend(Map<String, dynamic> msg) {
    for (final row in ref.watch(friendProvider).friends) {
      final e = InboxEntry.fromFriend(row);
      if (e.id == '${msg['conversationId']}') return e;
    }
    return null;
  }

  /// The chat it sits in; null when this phone cannot name it.
  String? _chatName(Map<String, dynamic> msg) => msg['context'] == 'group'
      ? msg['groupName'] as String?
      : _friend(msg)?.title;

  /// The way into that chat; null when there is none (a closed trade).
  VoidCallback? _opens(Map<String, dynamic> msg) {
    final Widget page;
    if (msg['context'] == 'group') {
      page = GroupChatScreen(
        groupId: '${msg['conversationId']}',
        messageId: msg['id']?.toString(),
      );
    } else {
      final friend = msg['context'] == 'direct' ? _friend(msg) : null;
      if (friend == null) return null;
      page = FriendChatScreen(
        friendshipId: friend.id,
        friendUsername: friend.title,
        friendId: friend.friendId ?? 0,
        messageId: msg['id']?.toString(),
      );
    }
    return () => pushWithVerticalTransition(context, page);
  }

  @override
  Widget build(BuildContext context) {
    return AzTwoTonePage(
      title: 'Starred messages',
      doodles: DoodlePage.chat,
      body: AzPullToRefresh(
        onRefresh: _loadStarred,
        child: _isLoading
            ? const AzLoadingRows()
            : _starred.isEmpty && _error != null
            ? ListView(
                children: [
                  const SizedBox(height: 60),
                  LoadFailedState(
                    title: "Couldn't load your starred messages",
                    message: _error!,
                    onRetry: () {
                      setState(() => _isLoading = true);
                      _loadStarred();
                    },
                  ),
                ],
              )
            : _starred.isEmpty
            ? ListView(
                children: [
                  const SizedBox(height: 120),
                  Center(
                    child: Column(
                      children: [
                        Icon(
                          HugeIconsStroke.star,
                          size: 64,
                          color: Theme.of(context).disabledColor,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No starred messages',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Hold a message and tap Star',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : ListView.builder(
                itemCount: _starred.length,
                itemBuilder: (context, index) {
                  final msg = _starred[index];
                  return _StarredItem(
                    message: msg,
                    mine:
                        '${msg['senderId']}' ==
                        ref.watch(authProvider.select((a) => a.user?.id)),
                    chat: _chatName(msg),
                    onOpen: _opens(msg),
                    onUnstar: () => _unstar(index),
                  );
                },
              ),
      ),
    );
  }
}

class _StarredItem extends StatelessWidget {
  final Map<String, dynamic> message;
  final bool mine;
  final String? chat;
  final VoidCallback? onOpen;
  final VoidCallback onUnstar;

  const _StarredItem({
    required this.message,
    required this.mine,
    required this.chat,
    required this.onOpen,
    required this.onUnstar,
  });

  @override
  Widget build(BuildContext context) {
    final sender = message['senderName'] as String? ?? 'Unknown';
    final content = (message['content'] as String? ?? '').trim();
    final createdAt = DateTime.tryParse(
      message['createdAt'] as String? ?? '',
    )?.toLocal();
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;

    return ListTile(
      key: ValueKey('starred-${message['id']}'),
      onTap: onOpen,
      leading: AzAvatar(
        name: sender,
        imageUrl: message['senderAvatar'] as String?,
        size: 40,
      ),
      title: NameWithTeamBadge(
        badge: TeamBadge.parse(message['senderTeamBadge']),
        ink: scheme.onSurface,
        paper: scheme.surface,
        name: Text(
          mine ? 'You' : sender,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            content.isEmpty ? _kind(message['messageType']) : content,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            [
              if (chat != null && (mine || message['context'] == 'group'))
                chat!,
              if (createdAt != null) _formatDate(createdAt),
            ].join(' · '),
            style: small,
          ),
        ],
      ),
      trailing: IconButton(
        tooltip: 'Remove star',
        onPressed: onUnstar,
        icon: Icon(HugeIconsSolid.star, size: 20, color: scheme.primary),
      ),
    );
  }

  static String _kind(Object? type) => switch ('$type'.toUpperCase()) {
    'IMAGE' => 'Photo',
    'VIDEO' => 'Video',
    'AUDIO' => 'Voice note',
    'DOCUMENT' => 'File',
    'STICKER' => 'Sticker',
    _ => 'Message',
  };

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inDays == 0) {
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } else if (diff.inDays == 1)
      return 'Yesterday';
    else if (diff.inDays < 7)
      return '${diff.inDays}d';
    else
      return '${dt.day}/${dt.month}';
  }
}
