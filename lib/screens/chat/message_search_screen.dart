// =============================================================================
// AZAMAN: SEARCH IN ONE CHAT
//
// Finds what was written in one friend or group chat. A tap goes back to the
// chat with the message's id, and the chat goes to it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/found_messages_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/chat/found_text_line.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/load_failed_state.dart';
import 'package:azaman/widgets/team_badge.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class MessageSearchScreen extends ConsumerStatefulWidget {
  const MessageSearchScreen({
    super.key,
    this.conversationId,
    this.conversationContext,
  });

  final String? conversationId;

  /// 'direct' or 'group'. A link that does not say means a friend's chat.
  final String? conversationContext;

  @override
  ConsumerState<MessageSearchScreen> createState() =>
      _MessageSearchScreenState();
}

class _MessageSearchScreenState extends ConsumerState<MessageSearchScreen> {
  final _controller = TextEditingController();

  String get _words => _controller.text.trim();

  FoundWhere get _where {
    final group = widget.conversationContext == 'group';
    return (
      words: _words,
      group: group ? widget.conversationId : null,
      friendship: group ? null : widget.conversationId,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tone = AzTwoTone.of(ref.watch(themeProvider));
    return AzTwoTonePage(
      title: 'Search this chat',
      doodles: DoodlePage.chat,
      upper: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: TextField(
          controller: _controller,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          style: TextStyle(color: tone.upper.textPrimary),
          decoration: InputDecoration(
            hintText: 'Words in a message',
            hintStyle: TextStyle(color: tone.upper.textSecondary),
            prefixIcon: Icon(
              HugeIconsStroke.search01,
              color: tone.upper.textSecondary,
              size: 20,
            ),
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: Icon(
                      HugeIconsStroke.cancel01,
                      color: tone.upper.textPrimary,
                      size: 20,
                    ),
                    onPressed: () => setState(_controller.clear),
                  ),
            filled: true,
            fillColor: tone.chipFill,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
          textInputAction: TextInputAction.search,
        ),
      ),
      body: _results(tone.lower),
    );
  }

  Widget _results(AzamanColors colors) {
    if (_words.length < 2) {
      return _Said(
        icon: HugeIconsStroke.search01,
        title: 'Find what was written here',
        line: 'Type at least two letters.',
        colors: colors,
      );
    }
    return ref
        .watch(foundMessagesProvider(_where))
        .when(
          loading: () => const AzLoadingRows(rows: 3),
          error: (e, _) => ListView(
            children: [
              const SizedBox(height: 40),
              LoadFailedState(
                title: "Couldn't search this chat",
                message: plainError(e),
                onRetry: () => ref.invalidate(foundMessagesProvider(_where)),
              ),
            ],
          ),
          data: (found) => found.isEmpty
              ? _Said(
                  icon: HugeIconsStroke.search01,
                  title: 'Nothing found for “$_words”',
                  line: 'Try another word from the message.',
                  colors: colors,
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(top: 8, bottom: 32),
                  itemCount: found.length,
                  itemBuilder: (context, i) => _FoundRow(
                    found: found[i],
                    words: _words,
                    colors: colors,
                    onTap: () => Navigator.of(context).pop(found[i].id),
                  ),
                ),
        );
  }
}

class _Said extends StatelessWidget {
  const _Said({
    required this.icon,
    required this.title,
    required this.line,
    required this.colors,
  });

  final IconData icon;
  final String title;
  final String line;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
    children: [
      Icon(icon, size: 44, color: colors.textSecondary),
      const SizedBox(height: 14),
      Text(
        title,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: colors.textPrimary,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
      const SizedBox(height: 4),
      Text(
        line,
        textAlign: TextAlign.center,
        style: TextStyle(color: colors.textSecondary, fontSize: 13.5),
      ),
    ],
  );
}

class _FoundRow extends StatelessWidget {
  const _FoundRow({
    required this.found,
    required this.words,
    required this.colors,
    required this.onTap,
  });

  final FoundText found;
  final String words;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = found.senderName.isEmpty ? '—' : found.senderName;
    return InkWell(
      key: ValueKey('found-${found.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AzAvatar(name: name, imageUrl: found.senderAvatar, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: NameWithTeamBadge(
                          badge: found.badge,
                          ink: colors.textPrimary,
                          paper: colors.surface,
                          name: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 14.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        InboxEntry.relativeTime(found.at),
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  FoundTextLine(
                    found: found,
                    words: words,
                    ink: colors.textSecondary,
                    strongInk: colors.textPrimary,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
