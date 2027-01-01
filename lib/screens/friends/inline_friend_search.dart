import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/found_messages_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/chat/message_search_screen.dart'
    show findLoadedFriendMessages;
import 'package:azaman/widgets/chat/chat_tone.dart';

/// The parent keys this field by account, thread and search mode. A query
/// typed for local-only search must never become a network request.
class InlineFriendSearch extends ConsumerStatefulWidget {
  const InlineFriendSearch({
    required super.key,
    required this.friendshipId,
    required this.mode,
    required this.messages,
    required this.tone,
    required this.canOpen,
    required this.open,
  });

  final String friendshipId;
  final FriendSearch mode;
  final List<ChatMessage> messages;
  final ChatTone tone;
  final bool Function(String id) canOpen;
  final Future<void> Function(String id, bool Function() current) open;

  @override
  ConsumerState<InlineFriendSearch> createState() => _InlineFriendSearchState();
}

class _InlineFriendSearchState extends ConsumerState<InlineFriendSearch> {
  String _query = '';
  int _index = 0;
  int _revision = 0;

  @override
  Widget build(BuildContext context) {
    final ink = widget.tone.header.textPrimary;
    if (widget.mode == FriendSearch.unavailable) {
      return Text(
        'Search unavailable. Check your connection.',
        style: TextStyle(color: ink),
      );
    }
    final local = widget.mode == FriendSearch.onDevice;
    final where = (words: _query, group: null, friendship: widget.friendshipId);
    final results = _query.length < 2
        ? null
        : local
        ? AsyncData(
            findLoadedFriendMessages(
              widget.friendshipId,
              widget.messages,
              _query,
            ),
          )
        : ref.watch(foundMessagesProvider(where));
    final matches = <FoundText>[
      for (final row in results?.asData?.value ?? const <FoundText>[])
        if (!row.inGroup && row.conversationId == widget.friendshipId) row,
    ];
    final index = _index.clamp(0, matches.isEmpty ? 0 : matches.length - 1);
    final match = matches.isEmpty ? null : matches[index];

    Future<void> show(int target) async {
      final id = matches[target].id;
      if (!widget.canOpen(id)) return;
      FocusScope.of(context).unfocus();
      final revision = ++_revision;
      setState(() => _index = target);
      await widget.open(
        id,
        () => mounted && revision == _revision && widget.canOpen(id),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const ValueKey('friend-search-field'),
          autofocus: true,
          enableSuggestions: false,
          autocorrect: false,
          enableIMEPersonalizedLearning: false,
          style: TextStyle(color: ink),
          decoration: InputDecoration(
            hintText: local ? 'Search on this phone' : 'Search this chat',
            hintStyle: TextStyle(color: widget.tone.header.textSecondary),
            filled: true,
            fillColor: widget.tone.chipFill,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 10,
            ),
          ),
          onChanged: (text) => setState(() {
            _revision++;
            _query = text.trim();
            _index = 0;
          }),
          textInputAction: TextInputAction.search,
          onSubmitted: (_) {
            if (match != null) show(index);
          },
        ),
        if (local)
          Text(
            'Only messages loaded on this phone',
            style: TextStyle(fontSize: 12, color: ink),
          ),
        if (results != null)
          Row(
            children: [
              if (results.hasError)
                TextButton(
                  onPressed: () => ref.invalidate(foundMessagesProvider(where)),
                  child: const Text('Retry search'),
                )
              else if (match == null)
                Expanded(
                  child: Text(
                    results.isLoading ? 'Searching…' : 'No matches',
                    style: TextStyle(color: ink),
                  ),
                )
              else ...[
                Expanded(
                  child: TextButton(
                    key: ValueKey('found-${match.id}'),
                    onPressed: () => show(index),
                    child: Text(
                      '${index + 1} of ${matches.length}',
                      style: TextStyle(color: ink),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Previous match',
                  color: ink,
                  onPressed: index > 0 ? () => show(index - 1) : null,
                  icon: const Icon(HugeIconsStroke.arrowUp01, size: 20),
                ),
                IconButton(
                  tooltip: 'Next match',
                  color: ink,
                  onPressed: index + 1 < matches.length
                      ? () => show(index + 1)
                      : null,
                  icon: const Icon(HugeIconsStroke.arrowDown01, size: 20),
                ),
              ],
            ],
          ),
      ],
    );
  }
}
