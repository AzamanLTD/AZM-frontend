// lib/screens/friends/friend_chat_gate.dart
// =============================================================================
// Opens a direct chat when only its id is known (a tapped notification).
//
// The chat screen needs the friend's name and id. They are in the member's
// own chat list, which may not be loaded yet when a notification starts the
// app, so this waits for it. A chat that is not in the list is said to be so;
// it is never opened under a made-up name.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/az_loading.dart';

class FriendChatGate extends ConsumerStatefulWidget {
  const FriendChatGate({super.key, required this.friendshipId, this.messageId});

  final String friendshipId;
  final String? messageId;

  @override
  ConsumerState<FriendChatGate> createState() => _FriendChatGateState();
}

class _FriendChatGateState extends ConsumerState<FriendChatGate> {
  InboxEntry? _entry;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _entry = _find();
    if (_entry == null) {
      _searching = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  InboxEntry? _find() {
    for (final friend in ref.read(friendProvider).friends) {
      final entry = InboxEntry.fromFriend(friend);
      if (entry.id == widget.friendshipId) return entry;
    }
    return null;
  }

  Future<void> _load() async {
    if (!mounted) return;
    if (!_searching) setState(() => _searching = true);
    await ref.read(friendProvider).fetchFriends();
    if (!mounted) return;
    setState(() {
      _entry = _find();
      _searching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    if (entry != null) {
      return FriendChatScreen(
        friendshipId: entry.id,
        messageId: widget.messageId,
        friendUsername: entry.title,
        friendId: entry.friendId ?? 0,
      );
    }
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        title: const Text('Chat'),
      ),
      body: Center(
        child: _searching
            ? Semantics(
                label: 'Opening the chat',
                child: AzTurning(size: 28, color: colors.accent),
              )
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'This chat could not be opened. Check your connection, '
                      'or it may no longer be in your list.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.textPrimary, fontSize: 15),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _load,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
