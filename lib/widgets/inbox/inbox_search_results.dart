/// What the chat list shows while somebody searches in Personal.
///
/// In this order: the member's own chats and groups (on the phone, at once),
/// messages that hold the words, and people they are not friends with yet.
/// Each part loads and fails by itself, so a slow part hides nothing.
library;

import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/found_messages_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/chat/found_text_line.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/inbox/inbox_row.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';
import 'package:azaman/widgets/inbox/search_friendship.dart';
import 'package:azaman/widgets/team_badge.dart';

/// The chats whose name holds [words].
List<InboxEntry> chatsNamed(List<InboxEntry> chats, String words) {
  final look = words.trim().toLowerCase();
  if (look.isEmpty) return const [];
  return [
    for (final chat in chats)
      if (chat.title.toLowerCase().contains(look) ||
          chat.otherNames.toLowerCase().contains(look))
        chat,
  ];
}

class InboxSearchResults extends ConsumerStatefulWidget {
  const InboxSearchResults({
    super.key,
    required this.words,
    required this.chats,
    required this.people,
    required this.tone,
    required this.bottom,
    required this.onChat,
    required this.onPerson,
    required this.onAdd,
    required this.onSearchPeopleAgain,
  });

  final String words;

  /// Every chat of the member, archived ones too.
  final List<InboxEntry> chats;
  final FriendProvider people;
  final InboxTone tone;

  /// Room under the last row.
  final double bottom;

  /// Opens a chat, at [messageId] when a message was tapped.
  final void Function(InboxEntry chat, {String? messageId}) onChat;
  final void Function(Map<String, dynamic> user, SearchFriendship status)
  onPerson;
  final void Function(Map<String, dynamic> user) onAdd;
  final VoidCallback onSearchPeopleAgain;

  @override
  ConsumerState<InboxSearchResults> createState() => _InboxSearchResultsState();
}

class _InboxSearchResultsState extends ConsumerState<InboxSearchResults> {
  /// Messages shown before "Show all".
  static const _few = 5;
  bool _all = false;

  @override
  void didUpdateWidget(InboxSearchResults old) {
    super.didUpdateWidget(old);
    if (old.words != widget.words) _all = false;
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.words.trim();
    final people = widget.people;
    final chats = chatsNamed(widget.chats, words);
    final asked = words.length >= 2;

    final where = (words: words, group: null, friendship: null);
    final answer = asked ? ref.watch(foundMessagesProvider(where)) : null;
    final byId = {
      for (final chat in widget.chats)
        if (chat.id.isNotEmpty) (chat.kind, chat.id): chat,
    };
    // A message of a chat that is not in the list (no longer friends, left the
    // group) could not be opened, so it is not offered.
    final messages = [
      for (final m in answer?.valueOrNull ?? const <FoundText>[])
        if (byId[(
              m.inGroup ? InboxKind.group : InboxKind.friend,
              m.conversationId,
            )]
            case final chat?)
          (m, chat),
    ];

    final listed = {
      for (final chat in chats)
        if (chat.friendId != null) chat.friendId,
    };
    final others = [
      for (final user in asked ? people.searchResults : const [])
        if (!listed.contains(int.tryParse('${user['id']}'))) user,
    ];

    final loading =
        asked && ((answer?.isLoading ?? false) || people.isSearchingUsers);
    final failed = asked && (answer?.hasError == true);
    final peopleFailed = asked && people.searchError != null;
    final nothing =
        chats.isEmpty &&
        messages.isEmpty &&
        others.isEmpty &&
        !loading &&
        !failed &&
        !peopleFailed;

    final shown = _all ? messages : messages.take(_few).toList();
    final myId = ref.watch(authProvider.select((a) => a.user?.id));

    final rows = <Widget>[
      if (chats.isNotEmpty) ...[
        _Part('Your chats', widget.tone),
        for (final chat in chats)
          InboxRow(
            key: ValueKey('search-chat-${chat.kind.name}-${chat.id}'),
            entry: chat,
            onTap: () => widget.onChat(chat),
          ),
      ],
      if (messages.isNotEmpty || failed) _Part('Messages', widget.tone),
      if (failed)
        _Failed(
          line: "Couldn't search your messages.",
          tone: widget.tone,
          onRetry: () => ref.invalidate(foundMessagesProvider(where)),
        ),
      for (final (m, chat) in shown)
        _MessageRow(
          found: m,
          chat: chat,
          words: words,
          mine: '${m.senderId}' == myId,
          tone: widget.tone,
          onTap: () => widget.onChat(chat, messageId: m.id),
        ),
      if (messages.length > shown.length)
        _More(
          count: messages.length,
          tone: widget.tone,
          onTap: () => setState(() => _all = true),
        ),
      if (others.isNotEmpty || peopleFailed) _Part('People', widget.tone),
      if (peopleFailed)
        _Failed(
          line: "Couldn't look for people.",
          tone: widget.tone,
          onRetry: widget.onSearchPeopleAgain,
        ),
      for (final user in others)
        _PersonRow(
          user: user,
          tone: widget.tone,
          onTap: widget.onPerson,
          onAdd: widget.onAdd,
        ),
      if (loading)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: AzTurning(size: 24, color: widget.tone.unreadInk),
          ),
        ),
      if (nothing) _Nothing(words: words, asked: asked, tone: widget.tone),
    ];

    return ListView.builder(
      key: const ValueKey('friends_search_results_list'),
      padding: EdgeInsets.only(top: 14, bottom: widget.bottom),
      itemCount: rows.length,
      itemBuilder: (context, i) => rows[i],
    );
  }
}

class _Part extends StatelessWidget {
  const _Part(this.name, this.tone);
  final String name;
  final InboxTone tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
    child: Semantics(
      header: true,
      child: Text(
        name,
        style: TextStyle(
          color: tone.secondaryInk,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class _Failed extends StatelessWidget {
  const _Failed({
    required this.line,
    required this.tone,
    required this.onRetry,
  });
  final String line;
  final InboxTone tone;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Row(
      children: [
        Expanded(
          child: Text(
            line,
            style: TextStyle(color: tone.lower.textPrimary, fontSize: 14),
          ),
        ),
        TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(
            foregroundColor: tone.unreadInk,
            minimumSize: const Size(48, 48),
          ),
          child: const Text('Try again'),
        ),
      ],
    ),
  );
}

class _More extends StatelessWidget {
  const _More({required this.count, required this.tone, required this.onTap});
  final int count;
  final InboxTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Padding(
      padding: const EdgeInsets.only(left: 12),
      child: TextButton(
        key: const ValueKey('search-more-messages'),
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: tone.unreadInk,
          minimumSize: const Size(48, 48),
        ),
        child: Text('Show all $count messages'),
      ),
    ),
  );
}

class _Nothing extends StatelessWidget {
  const _Nothing({
    required this.words,
    required this.asked,
    required this.tone,
  });
  final String words;
  final bool asked;
  final InboxTone tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 24, 32, 0),
    child: Column(
      children: [
        Icon(
          asked ? HugeIconsSolid.search01 : HugeIconsSolid.userSearch01,
          size: 44,
          color: tone.secondaryInk,
        ),
        const SizedBox(height: 14),
        Text(
          asked ? 'Nothing found for “$words”' : 'Keep typing',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: tone.lower.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          asked
              ? 'Look for a name, a username, an Azaman number or a word '
                    'from a message.'
              : 'Two letters are enough to look everywhere.',
          textAlign: TextAlign.center,
          style: TextStyle(color: tone.secondaryInk, fontSize: 13.5),
        ),
      ],
    ),
  );
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.found,
    required this.chat,
    required this.words,
    required this.mine,
    required this.tone,
    required this.onTap,
  });

  final FoundText found;
  final InboxEntry chat;
  final String words;
  final bool mine;
  final InboxTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final who = mine
        ? 'You: '
        : found.inGroup && found.senderName.isNotEmpty
        ? '${found.senderName}: '
        : '';
    return InkWell(
      key: ValueKey('search-message-${found.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: personLabel(
                    chat.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tone.lower.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  InboxEntry.relativeTime(found.at),
                  style: TextStyle(color: tone.secondaryInk, fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 2),
            FoundTextLine(
              found: found,
              words: words,
              before: who,
              ink: tone.secondaryInk,
              strongInk: tone.lower.textPrimary,
            ),
          ],
        ),
      ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.user,
    required this.tone,
    required this.onTap,
    required this.onAdd,
  });

  final Map<String, dynamic> user;
  final InboxTone tone;
  final void Function(Map<String, dynamic>, SearchFriendship) onTap;
  final void Function(Map<String, dynamic>) onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = tone.lower;
    final status = searchFriendshipState(user);
    final handle = PersonName.handle(user['username']?.toString());
    return InkWell(
      key: ValueKey('search-person-${user['id']}'),
      onTap: () => onTap(user, status),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 14, 6),
        child: Row(
          children: [
            ChatAvatar(
              imageUrl: user['profilePictureUrl']?.toString(),
              name: PersonName.of(user) ?? '?',
              size: 48,
              cornerRadius: 14,
              fallbackFill: tone.muted,
              fallbackInk: tone.mutedInk,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NameWithTeamBadge(
                    badge: TeamBadge.parse(user['teamBadge']),
                    ink: colors.textPrimary,
                    paper: tone.lowerFill,
                    name: personLabel(
                      PersonName.of(user) ?? '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  // The handle, never the raw numeric database id.
                  if (handle.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      handle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: tone.secondaryInk, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            _tie(colors, status),
          ],
        ),
      ),
    );
  }

  Widget _tie(AzamanColors colors, SearchFriendship status) => switch (status) {
    SearchFriendship.friends => _Tag('Friends', colors.textPrimary),
    SearchFriendship.requestSent => _Tag('Request sent', tone.secondaryInk),
    SearchFriendship.requestedYou => _Tag(
      'Requested you',
      colors.textPrimary,
      key: const ValueKey('search-requested-you'),
    ),
    SearchFriendship.unavailable => const SizedBox.shrink(),
    SearchFriendship.none => FilledButton(
      onPressed: () => onAdd(user),
      style: FilledButton.styleFrom(
        backgroundColor: tone.badgeFill,
        foregroundColor: tone.badgeInk,
        minimumSize: const Size(56, 40),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      child: const Text('Add'),
    ),
  };
}

class _Tag extends StatelessWidget {
  const _Tag(this.words, this.ink, {super.key});
  final String words;
  final Color ink;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text(
      words,
      style: TextStyle(color: ink, fontSize: 12.5, fontWeight: FontWeight.w600),
    ),
  );
}
