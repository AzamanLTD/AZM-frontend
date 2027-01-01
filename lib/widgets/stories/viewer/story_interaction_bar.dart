// =============================================================================
// AZAMAN — STORY VIEWER: REPLY BAR
//
// Answering a person's story, in words or with one quick reaction. It is
// shown only on a story the server says takes a reply (StoryItem.canReply), so
// an older server, a shop's story and the member's own story have no field.
//
//   - The story waits while the field is open (onFocusChanged).
//   - The words stay in the field until the server has them. They are kept per
//     story for as long as the viewer is open, so moving on and coming back,
//     or a send that failed, loses nothing.
//   - "Reply sent" is said only after the server confirmed it. Trying again
//     after a lost answer sends the same localId, so it is one message.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:azaman/screens/friends/friend_chat_gate.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/widgets/chat/conversation_cues.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/widgets/az_action_reveal.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/idempotency_key.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_message.dart';

/// Keep one draft and a retry ID for each unconfirmed quick reaction.
/// A typed emoji and a tap on the same emoji are different messages.
class StoryDraft {
  String text = '';
  ({String content, String localId})? _reply;
  final _reactions = <String, String>{};

  String? pendingId(String content, {required bool reaction}) {
    if (reaction) return _reactions[content];
    final last = _reply;
    return last != null && last.content == content ? last.localId : null;
  }

  String localIdFor(String content, {required bool reaction}) {
    final pending = pendingId(content, reaction: reaction);
    if (pending != null) return pending;
    final localId = IdempotencyKey.generate();
    if (reaction) {
      _reactions[content] = localId;
    } else {
      _reply = (content: content, localId: localId);
    }
    return localId;
  }

  void sent(String localId) {
    if (_reply?.localId == localId) _reply = null;
    _reactions.removeWhere((_, id) => id == localId);
  }

  void clear() {
    text = '';
    _reply = null;
    _reactions.clear();
  }
}

/// Drafts belong to one viewer session. A replacement member starts empty.
final storyDraftsProvider = Provider.autoDispose<Map<String, StoryDraft>>((
  ref,
) {
  ref.watch(authProvider.select((auth) => auth.user?.id));
  return {};
});

class StoryInteractionBar extends ConsumerStatefulWidget {
  const StoryInteractionBar({
    super.key,
    required this.story,
    required this.authorName,
    required this.authorId,
    required this.onFocusChanged,
  });

  final StoryItem story;
  final String authorName;
  final int authorId;

  /// The open field holds the story; closing it lets the story go on.
  final ValueChanged<bool> onFocusChanged;

  @override
  ConsumerState<StoryInteractionBar> createState() =>
      _StoryInteractionBarState();
}

class _StoryInteractionBarState extends ConsumerState<StoryInteractionBar>
    with WidgetsBindingObserver, ConversationCues<StoryInteractionBar> {
  @override
  late String cueThread;

  late final StoryDraft _draft = ref
      .read(storyDraftsProvider)
      .putIfAbsent(widget.story.id, StoryDraft.new);
  late final _words = PersonNameController(text: _draft.text);
  final _focus = FocusNode();
  bool _sending = false;
  bool _retired = false;

  /// Why the last send did not happen. Beside the field, because the keyboard
  /// covers the place where short messages appear.
  Timer? _clearNotice;
  String? _confirmed;
  String? _problem;
  String? _privateChat;

  void _openPrivate(String id) {
    final auth = ref.read(authProvider);
    if (_retired ||
        !cueMemberUnchanged ||
        !auth.isAuthenticated ||
        auth.sessionUnconfirmed ||
        _sending ||
        id != _privateChat) {
      return;
    }
    // Never put the story draft in navigation state or send it automatically.
    _focus.unfocus();
    pushWithVerticalTransition<void>(context, FriendChatGate(friendshipId: id));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _words.addListener(() => _draft.text = _words.text);
    _focus.addListener(_onFocus);
    ref.listenManual(authProvider.select((auth) => auth.user?.id), (_, _) {
      if (!mounted) return;
      _draft.clear();
      _words.clear();
      _focus.unfocus();
      setState(() => _retired = true);
    });
  }

  void _onFocus() {
    setState(() {});
    widget.onFocusChanged(_focus.hasFocus);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clearNotice?.cancel();
    _focus.dispose();
    _words.dispose();
    super.dispose();
  }

  Future<void> _send(String raw, {required bool reaction}) async {
    final content = raw.trim();
    if (content.isEmpty || _sending || _retired) return;
    final story = widget.story.id;
    final author = widget.authorId;
    final sender = ref.read(authProvider).user?.id;
    if (sender == null || sender.isEmpty) {
      setState(() => _problem = 'Sign in to reply.');
      return;
    }
    bool Function()? openChat;
    String? locallyPrivate;
    bool allowed(String? friendship) {
      if (!mounted ||
          _retired ||
          !cueMemberUnchanged ||
          widget.story.id != story ||
          widget.authorId != author ||
          !widget.story.canReply) {
        return false;
      }
      final auth = ref.read(authProvider);
      if (!auth.isAuthenticated ||
          auth.sessionUnconfirmed ||
          auth.user?.id != sender) {
        return false;
      }
      if (friendship == null) return true;
      // A local approval stops ordinary delivery immediately, even before
      // its server receipt. Do not create a conversation to check its mode.
      final thread = premiumChatProvider(
        ChatContextParams(context: ChatContext.friend, contextId: friendship),
      );
      if (ref.exists(thread)) {
        final chat = ref.read(thread.notifier);
        if (chat.encryptionRequired || chat.privateTextPending) {
          locallyPrivate = friendship;
          return false;
        }
        openChat ??= chat.guardStoryReply();
      }
      return openChat?.call() ?? true;
    }

    final actions = ref.read(storyActionsProvider);
    final draft = _draft;
    _clearNotice?.cancel();
    _confirmed = null;
    setState(() {
      _sending = true;
      _problem = null;
      _privateChat = null;
    });
    AzamanHaptics.selection();
    final retry = draft.pendingId(content, reaction: reaction) != null;
    late String localId;
    final window = cueWindow;
    final attempt = beginSendCue(reaction: reaction);
    String? confirmedId;
    var quiet = false;
    try {
      final receipt = await actions.reply(
        story,
        content,
        reaction: reaction,
        localIdForReply: () =>
            localId = draft.localIdFor(content, reaction: reaction),
        authorId: author,
        senderId: sender,
        allowed: allowed,
      );
      if (!cueMemberUnchanged || _retired) return;
      if (receipt != null && mounted) {
        cueThread = OpenConversations.friend(receipt.friendshipId);
        confirmedId = retry ? '' : receipt.id;
        quiet =
            ref.read(authProvider).sessionUnconfirmed ||
            quietFriend(receipt.friendshipId);
      } else {
        quiet = true;
      }
      draft.sent(localId);
      // Anything typed since stays.
      final clear = !reaction && draft.text.trim() == content;
      if (clear) draft.text = '';
      if (mounted && allowed(null)) {
        AzamanHaptics.confirm();
        // A floating snackbar covers the reply field and the next send.
        _confirmed = reaction ? 'Reaction sent' : 'Reply sent';
        _clearNotice = Timer(kAzMessageStay, () {
          if (mounted) setState(() => _confirmed = null);
        });
        if (clear) _words.clear();
        _focus.unfocus();
      }
    } on StoryActionFailure catch (e) {
      if (mounted && !_retired && cueMemberUnchanged) {
        setState(() {
          _privateChat = e.privateChat ?? locallyPrivate;
          _problem = _privateChat == null
              ? e.message
              : 'Open your private conversation to reply.';
        });
      }
    } finally {
      finishSendCue(
        window,
        attempt,
        confirmedId,
        reaction: reaction,
        quiet: quiet,
      );
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_retired || !widget.story.canReply) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.sm,
        AzSpace.lg,
        AzSpace.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_privateChat case final id?)
            Semantics(
              liveRegion: true,
              child: TextButton(
                key: const ValueKey('story-private-chat'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.black54,
                ),
                onPressed: () => _openPrivate(id),
                child: Text(
                  _problem!,
                  key: const ValueKey('story-reply-problem'),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else if (_problem != null || _confirmed != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AzSpace.sm),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _problem ?? _confirmed!,
                  key: ValueKey(
                    _problem == null
                        ? 'story-reply-confirmed'
                        : 'story-reply-problem',
                  ),
                  style: AzText.body.copyWith(
                    color: Colors.white,
                    shadows: const [Shadow(blurRadius: 8, color: Colors.black)],
                  ),
                ),
              ),
            ),
          if (_focus.hasFocus)
            StoryReactionTray(
              onReact: _sending
                  ? null
                  : (emoji) => _send(emoji, reaction: true),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: _field()),
              const SizedBox(width: AzSpace.sm),
              _sendButton(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _field() => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
    ),
    child: TextField(
      key: const ValueKey('story-reply-field'),
      controller: _words,
      focusNode: _focus,
      minLines: 1,
      maxLines: 4,
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.send,
      textCapitalization: TextCapitalization.sentences,
      inputFormatters: [LengthLimitingTextInputFormatter(kStoryReplyMaxLength)],
      style: AzText.bodyL.copyWith(color: Colors.white),
      cursorColor: Colors.white,
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        hintText: 'Reply to ${widget.authorName}…',
        hintMaxLines: 1,
        hintStyle: AzText.bodyL.copyWith(
          color: Colors.white.withValues(alpha: 0.75),
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AzSpace.lg,
          vertical: 14,
        ),
      ),
      // Keeps the field open: what was not sent must stay in sight.
      onEditingComplete: () {},
      onSubmitted: (text) => _send(text, reaction: false),
    ),
  );

  Widget _sendButton() => ValueListenableBuilder<TextEditingValue>(
    valueListenable: _words,
    builder: (context, value, _) {
      final ready = value.text.trim().isNotEmpty;
      return IconButton(
        key: const ValueKey('story-reply-send'),
        tooltip: 'Send reply',
        onPressed: ready && !_sending
            ? () => _send(_words.text, reaction: false)
            : null,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(48),
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          disabledBackgroundColor: Colors.black.withValues(alpha: 0.55),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.6),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AzRadius.pill),
          ),
        ),
        icon: _sending
            ? const AzTurning(size: 18, color: Colors.white, label: 'Sending')
            : const Icon(HugeIconsStroke.sent, size: 20),
      );
    },
  );
}

/// A single entrance for the whole row. Rebuilding during a send does not
/// replay it, and the tap targets remain full-sized during the transition.
class StoryReactionTray extends StatelessWidget {
  const StoryReactionTray({super.key, required this.onReact});

  final ValueChanged<String>? onReact;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.only(bottom: AzSpace.sm),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final (emoji, name) in kStoryReactions)
            Semantics(
              button: true,
              label: 'React with $name',
              excludeSemantics: true,
              child: InkResponse(
                key: ValueKey('story-react-$name'),
                radius: 28,
                onTap: onReact == null ? null : () => onReact!(emoji),
                child: SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: Text(
                      emoji,
                      textScaler: TextScaler.noScaling,
                      style: nativeEmojiStyle.copyWith(fontSize: 28),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return AzActionReveal(
      transformKey: const ValueKey('story-reactions-entrance'),
      child: row,
    );
  }
}
