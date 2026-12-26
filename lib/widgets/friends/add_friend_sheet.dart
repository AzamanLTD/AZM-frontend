import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_button.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/team_badge.dart';

/// Asks somebody to be friends, with a line of the member's own if they want.
/// True once the server has the request.
Future<bool> showAddFriendSheet(
  BuildContext context, {
  required int userId,
  required String name,
  String handle = '',
  String? avatarUrl,
  TeamBadge? badge,
}) async {
  final sent = await AzamanSheet.showPanel<bool>(
    context,
    builder: (_, scroll) => _AddFriend(
      userId: userId,
      name: name,
      handle: handle,
      avatarUrl: avatarUrl,
      badge: badge,
      scroll: scroll,
    ),
  );
  return sent == true;
}

class _AddFriend extends ConsumerStatefulWidget {
  const _AddFriend({
    required this.userId,
    required this.name,
    required this.handle,
    required this.avatarUrl,
    required this.badge,
    required this.scroll,
  });

  final int userId;
  final String name;
  final String handle;
  final String? avatarUrl;
  final TeamBadge? badge;
  final ScrollController scroll;

  @override
  ConsumerState<_AddFriend> createState() => _AddFriendState();
}

class _AddFriendState extends ConsumerState<_AddFriend> {
  final _message = TextEditingController();
  bool _sending = false;
  String? _refusal;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final people = ref.read(friendProvider);
    final sent = await people.sendRequest(widget.userId, _message.text.trim());
    if (!mounted) return;
    if (sent) {
      AzamanHaptics.confirm();
      Navigator.of(context).pop(true);
      return;
    }
    AzamanHaptics.warn();
    setState(() {
      _sending = false;
      _refusal = people.error ?? 'The friend request could not be sent.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    return SingleChildScrollView(
      controller: widget.scroll,
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        28 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        children: [
          ChatAvatar(imageUrl: widget.avatarUrl, name: widget.name, size: 64),
          const SizedBox(height: 12),
          NameWithTeamBadge(
            badge: widget.badge,
            ink: colors.textPrimary,
            paper: colors.surface,
            name: Text(
              widget.name,
              style: AzText.title.copyWith(color: colors.textPrimary),
            ),
          ),
          if (widget.handle.isNotEmpty)
            Text(
              widget.handle,
              style: AzText.bodyS.copyWith(color: colors.textSecondary),
            ),
          const SizedBox(height: 20),
          TextField(
            controller: _message,
            enabled: !_sending,
            maxLength: 200,
            maxLines: 3,
            minLines: 2,
            textCapitalization: TextCapitalization.sentences,
            style: AzText.body.copyWith(color: colors.textPrimary),
            decoration: InputDecoration(
              filled: true,
              fillColor: colors.softSurface,
              hintText: 'Say something (optional)',
              hintStyle: AzText.body.copyWith(color: colors.textTertiary),
              contentPadding: const EdgeInsets.all(14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          if (_refusal case final refusal?)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  refusal,
                  textAlign: TextAlign.center,
                  style: AzText.bodyS.copyWith(color: colors.danger),
                ),
              ),
            ),
          const SizedBox(height: 16),
          AzamanButton(
            key: const ValueKey('add-friend-send'),
            label: 'Send friend request',
            fullWidth: true,
            size: AzamanButtonSize.large,
            isLoading: _sending,
            onPressed: _sending ? null : _send,
          ),
        ],
      ),
    );
  }
}
