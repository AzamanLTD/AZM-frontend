import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/screens/settings/kept_chats.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/nav_transitions.dart';

/// The muted chats, or the archived ones, each with the way back.
class KeptChatsScreen extends ConsumerStatefulWidget {
  const KeptChatsScreen.muted({super.key}) : archived = false;
  const KeptChatsScreen.archived({super.key}) : archived = true;

  final bool archived;

  @override
  ConsumerState<KeptChatsScreen> createState() => _KeptChatsScreenState();
}

class _KeptChatsScreenState extends ConsumerState<KeptChatsScreen> {
  /// Chats being changed. They stay on the page until the server answered.
  final _changing = <String, InboxEntry>{};
  final _notSaved = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) readKeptChats(ref);
    });
  }

  static String _idOf(InboxEntry chat) => '${chat.kind.name}:${chat.id}';

  Future<void> _giveBack(InboxEntry chat) async {
    final id = _idOf(chat);
    setState(() {
      _changing[id] = chat;
      _notSaved.remove(id);
    });
    var saved = false;
    try {
      await setKeptChat(
        ref,
        chat,
        muted: widget.archived ? null : false,
        archived: widget.archived ? false : null,
      );
      saved = true;
    } catch (_) {
      // Said on the row.
    }
    if (!mounted) return;
    setState(() {
      _changing.remove(id);
      if (!saved) _notSaved.add(id);
    });
  }

  void _open(InboxEntry chat) {
    AzamanHaptics.nav();
    pushWithVerticalTransition(
      context,
      chat.kind == InboxKind.group
          ? GroupChatScreen(groupId: chat.id)
          : FriendChatScreen(
              friendshipId: chat.id,
              friendUsername: chat.title,
              friendId: chat.friendId ?? 0,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kept = ref.watch(keptChatsProvider);
    final here = widget.archived ? kept.archived : kept.muted;
    final ids = {for (final chat in here ?? const <InboxEntry>[]) _idOf(chat)};
    final chats = here == null
        ? null
        : ([
            ...here,
            for (final MapEntry(:key, :value) in _changing.entries)
              if (!ids.contains(key)) value,
          ]..sort(InboxEntry.compare));
    return SettingsPage(
      title: widget.archived ? 'Archived chats' : 'Muted chats',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (chats == null)
            kept.failed
                ? SettingsProblem(
                    tone: tone,
                    text: 'We could not load your chats.',
                    onRetry: () => readKeptChats(ref),
                  )
                : SettingsNote('Reading your chats…', look: look)
          else if (chats.isEmpty)
            SettingsNote(
              widget.archived
                  ? 'No archived chats. Swipe a chat to put it away.'
                  : 'No muted chats. Swipe a chat to mute it.',
              look: look,
            )
          else ...[
            SettingsCard(
              tone: tone,
              children: [
                for (final chat in chats)
                  _Chat(
                    key: ValueKey('kept-${_idOf(chat)}'),
                    look: look,
                    chat: chat,
                    action: widget.archived ? 'Move back' : 'Unmute',
                    changing: _changing.containsKey(_idOf(chat)),
                    problem: !_notSaved.contains(_idOf(chat))
                        ? null
                        : widget.archived
                        ? 'Not saved. It is still archived.'
                        : 'Not saved. It is still muted.',
                    onAction: () => _giveBack(chat),
                    onOpen: () => _open(chat),
                  ),
              ],
            ),
            SettingsNote(
              widget.archived
                  ? 'An archived chat still tells you about new messages, '
                        'unless it is muted too.'
                  : 'A muted chat sends no notifications. Its messages still '
                        'arrive.',
              look: look,
            ),
          ],
        ],
      ),
    );
  }
}

class _Chat extends StatelessWidget {
  const _Chat({
    super.key,
    required this.look,
    required this.chat,
    required this.action,
    required this.changing,
    required this.problem,
    required this.onAction,
    required this.onOpen,
  });

  final SettingsLook look;
  final InboxEntry chat;
  final String action;
  final bool changing;
  final String? problem;
  final VoidCallback onAction;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final second = changing ? 'Saving…' : problem;
    final button = Semantics(
      label: '$action ${chat.title}',
      excludeSemantics: true,
      button: true,
      enabled: !changing,
      onTap: changing ? null : onAction,
      child: SettingsButton(
        look: look,
        label: action,
        busy: changing,
        onTap: changing ? null : onAction,
      ),
    );
    final stack = settingsStacks(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: MergeSemantics(
                child: Semantics(
                  button: true,
                  child: InkWell(
                    onTap: onOpen,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
                      child: Row(
                        children: [
                          ExcludeSemantics(
                            child: ChatAvatar(
                              imageUrl: chat.avatarUrl,
                              name: chat.title,
                              size: 44,
                              cornerRadius: 14,
                              fallbackFill: look.accent,
                              fallbackInk: look.onAccent,
                            ),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  chat.title,
                                  style: TextStyle(
                                    color: look.ink,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (second != null)
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      second,
                                      style: TextStyle(
                                        color: changing
                                            ? look.quietInk
                                            : look.danger,
                                        fontSize: 12.5,
                                        height: 1.35,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!stack)
              Padding(padding: const EdgeInsets.only(right: 14), child: button),
          ],
        ),
        if (stack)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: button,
          ),
      ],
    );
  }
}
