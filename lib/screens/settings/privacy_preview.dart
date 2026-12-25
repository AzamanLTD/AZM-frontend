import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/choices/privacy_choices.dart';
import 'package:azaman/screens/settings/settings_controls.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The clock behind "Last seen today"; tests fix it.
@visibleForTesting
DateTime Function() previewNow = DateTime.now;

/// The choices as someone else meets them.
class PrivacyPreview extends ConsumerStatefulWidget {
  const PrivacyPreview({
    super.key,
    required this.tone,
    required this.look,
    required this.choices,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final PrivacyChoices choices;

  @override
  ConsumerState<PrivacyPreview> createState() => _PrivacyPreviewState();
}

class _PrivacyPreviewState extends ConsumerState<PrivacyPreview> {
  bool _friend = true;

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone;
    final look = widget.look;
    final user = ref.watch(currentUserProvider).valueOrNull;
    final ink = tone.upper.textPrimary;
    final name = _friend ? user?.profileName : user?.username;
    final shown = name == null || name.isEmpty ? '—' : name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            color: tone.chipFill,
            shape: settingsShape(20),
          ),
          child: SettingsSegments<bool>(
            look: look,
            name: 'Who is looking',
            choices: const [
              (true, 'A friend sees'),
              (false, 'A stranger sees'),
            ],
            value: _friend,
            bare: true,
            onChanged: (v) => setState(() => _friend = v),
          ),
        ),
        const SizedBox(height: 10),
        MergeSemantics(
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: tone.chipFill,
              shape: settingsShape(32),
            ),
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: ChatAvatar(
                      imageUrl: user?.profilePictureUrl,
                      name: shown,
                      size: 62,
                      cornerRadius: 22,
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
                          shown,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          seenLine(widget.choices, friend: _friend),
                          style: TextStyle(
                            color: look.upperQuietInk,
                            fontSize: 13,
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
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          child: Text(
            _friend ? friendLine(widget.choices) : strangerLine(widget.choices),
            style: TextStyle(
              color: tone.upper.textSecondary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

/// Whether they see when the person was here.
String seenLine(PrivacyChoices choices, {required bool friend}) {
  final shown = switch (choices[PrivacyChoice.lastSeen]) {
    Who.everyone => true,
    Who.friends => friend,
    _ => false,
  };
  if (!shown) return 'Last seen is hidden';
  final now = previewNow();
  final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
  final m = '${now.minute}'.padLeft(2, '0');
  return 'Last seen today at $h:$m ${now.hour < 12 ? 'am' : 'pm'}';
}

String friendLine(PrivacyChoices choices) {
  final read = choices.readMarks ? 'see when you read a message' : null;
  final stories = switch (choices[PrivacyChoice.stories]) {
    Who.friends => 'see your stories',
    Who.closeFriends => 'see your stories if they are close friends',
    _ => null,
  };
  return switch ((stories, read)) {
    (null, null) =>
      'Friends do not see your stories, or when you read a message.',
    (final one?, null) || (null, final one?) => 'Friends also $one.',
    (final one?, final other?) => 'Friends also $one, and they $other.',
  };
}

String strangerLine(PrivacyChoices choices) =>
    switch (choices[PrivacyChoice.friendRequests]) {
      Who.everyone =>
        'They can ask to be your friend. They do not see your stories.',
      Who.friendsOfFriends =>
        'They can ask to be your friend only if you share a friend. They do '
            'not see your stories.',
      _ => 'They cannot ask to be your friend, or see your stories.',
    };
