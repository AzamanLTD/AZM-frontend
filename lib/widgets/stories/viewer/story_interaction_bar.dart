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

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/widgets/chat/conversation_cues.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/idempotency_key.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/az_message.dart';

/// The words somebody has written under one story, and the last send that was
/// not confirmed.
class StoryDraft {
  String text = '';
  ({String content, String localId})? _unconfirmed;

  /// The same words keep their id until the server has them; other words are
  /// another message.
  String localIdFor(String content) {
    final last = _unconfirmed;
    if (last != null && last.content == content) return last.localId;
    final localId = IdempotencyKey.generate();
    _unconfirmed = (content: content, localId: localId);
    return localId;
  }

  void sent() => _unconfirmed = null;
}

/// Drafts by story id. The open viewer keeps them.
final storyDraftsProvider = Provider.autoDispose<Map<String, StoryDraft>>(
  (ref) => {},
);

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
  late final _words = TextEditingController(text: _draft.text);
  final _focus = FocusNode();
  bool _sending = false;

  /// Why the last send did not happen. Beside the field, because the keyboard
  /// covers the place where short messages appear.
  String? _problem;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _words.addListener(() => _draft.text = _words.text);
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    setState(() {});
    widget.onFocusChanged(_focus.hasFocus);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.dispose();
    _words.dispose();
    super.dispose();
  }

  Future<void> _send(String raw, {required bool reaction}) async {
    final content = raw.trim();
    if (content.isEmpty || _sending) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final actions = ref.read(storyActionsProvider);
    final draft = _draft;
    void say(String text) {
      if (messenger == null || !messenger.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(azMessage(text));
    }

    setState(() {
      _sending = true;
      _problem = null;
    });
    AzamanHaptics.selection();
    final sender = ref.read(authProvider).user?.id;
    final retry = draft._unconfirmed?.content == content;
    final window = cueWindow;
    final attempt = beginSendCue(reaction: reaction);
    String? confirmedId;
    var quiet = false;
    try {
      final receipt = await actions.reply(
        widget.story.id,
        content,
        reaction: reaction,
        localId: draft.localIdFor(content),
        authorId: widget.authorId,
        senderId: sender,
      );
      if (!cueMemberUnchanged) return;
      if (receipt != null && mounted) {
        cueThread = OpenConversations.friend(receipt.friendshipId);
        confirmedId = retry ? '' : receipt.id;
        quiet =
            ref.read(authProvider).sessionUnconfirmed ||
            quietFriend(receipt.friendshipId);
      } else {
        quiet = true;
      }
      draft.sent();
      // Anything typed since stays.
      final clear = !reaction && draft.text.trim() == content;
      if (clear) draft.text = '';
      AzamanHaptics.confirm();
      say(reaction ? 'Reaction sent' : 'Reply sent');
      if (mounted) {
        if (clear) _words.clear();
        _focus.unfocus();
      }
    } on StoryActionFailure catch (e) {
      mounted ? setState(() => _problem = e.message) : say(e.message);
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
    if (!widget.story.canReply) return const SizedBox.shrink();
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
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AzSpace.sm),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _problem!,
                  key: const ValueKey('story-reply-problem'),
                  style: AzText.body.copyWith(
                    color: Colors.white,
                    shadows: const [Shadow(blurRadius: 8, color: Colors.black)],
                  ),
                ),
              ),
            ),
          if (_focus.hasFocus) _reactions(),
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

  Widget _reactions() => Padding(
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
              onTap: _sending ? null : () => _send(emoji, reaction: true),
              child: SizedBox.square(
                dimension: 48,
                child: Center(
                  child: Text(
                    emoji,
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(fontSize: 28),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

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
