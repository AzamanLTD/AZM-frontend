// lib/business_people/people_bits.dart
// Small pieces the People pages share. What every business page shares is in
// business_kit/step_kit.dart.

import 'package:flutter/material.dart';

import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:hugeicons_pro/hugeicons.dart';

export 'package:azaman/business_kit/step_kit.dart';

/// "At work", "Off now", "Paused", "Left", or null when the server did not say.
String? stateWords(Person p) => switch (p.state) {
  PersonState.paused => 'Paused',
  PersonState.left => 'Left',
  PersonState.waiting => 'Waiting to join',
  PersonState.working => switch (p.atWork) {
    true => 'At work',
    false => 'Off now',
    null => null,
  },
};

String article(String job) =>
    RegExp(r'^[AEIOU]', caseSensitive: false).hasMatch(job) ? 'an' : 'a';

class PersonPicture extends StatelessWidget {
  const PersonPicture({
    super.key,
    required this.name,
    required this.picture,
    required this.size,
    this.quiet = false,
  });

  final String name;
  final String? picture;
  final double size;
  final bool quiet;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Opacity(
      opacity: quiet ? 0.55 : 1,
      child: ChatAvatar(name: name, imageUrl: picture, size: size),
    ),
  );
}

/// One person of the team on a card.
class PersonRow extends StatelessWidget {
  const PersonRow({
    super.key,
    required this.look,
    required this.person,
    required this.job,
    required this.onTap,
  });

  final SettingsLook look;
  final Person person;
  final String job;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final state = stateWords(person);
    final stack = settingsStacks(context);
    final quiet = TextStyle(color: look.quietInk, fontSize: 13.5);
    final stateText = state == null
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (person.atWork == true && person.state == PersonState.working)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: look.good,
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox.square(dimension: 8),
                  ),
                ),
              Text(state, style: quiet.copyWith(fontWeight: FontWeight.w600)),
            ],
          );
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  AzamanHaptics.nav();
                  onTap!();
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 62),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
              child: Row(
                children: [
                  PersonPicture(
                    name: person.name,
                    picture: person.picture,
                    size: 42,
                    quiet: person.state != PersonState.working,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          person.name,
                          style: TextStyle(
                            color: look.ink,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(job, style: quiet),
                        if (stack) ?stateText,
                      ],
                    ),
                  ),
                  if (!stack && stateText != null) ...[
                    const SizedBox(width: 10),
                    stateText,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What somebody gains and loses, in words, before it is saved.
class ChangesView extends StatefulWidget {
  const ChangesView({
    super.key,
    required this.tone,
    required this.changes,
    this.gainTitle = 'They can now',
    this.loseTitle = 'They can no longer',
  });

  final AzTwoTone tone;
  final RightChanges changes;
  final String gainTitle;
  final String loseTitle;

  /// More than this folds away under "and 5 more".
  static const shown = 5;

  @override
  State<ChangesView> createState() => _ChangesViewState();
}

class _ChangesViewState extends State<ChangesView> {
  final _open = <bool>{};

  List<Widget> _part(SettingsLook look, List<RightWords> rights, bool gain) {
    if (rights.isEmpty) return const [];
    final all = _open.contains(gain) || rights.length <= ChangesView.shown + 1;
    final rows = all ? rights : rights.take(ChangesView.shown);
    return [
      SettingsGroupTitle(
        gain ? widget.gainTitle : widget.loseTitle,
        look: look,
      ),
      SettingsCard(
        tone: widget.tone,
        children: [
          for (final r in rows)
            SettingsRow(
              look: look,
              icon: gain ? HugeIconsStroke.add01 : HugeIconsStroke.remove01,
              danger: !gain,
              title: r.label,
            ),
          if (!all)
            SettingsRow(
              look: look,
              icon: HugeIconsStroke.arrowDown01,
              title: 'And ${rights.length - ChangesView.shown} more',
              trailing: const SizedBox.shrink(),
              onTap: () => setState(() => _open.add(gain)),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(widget.tone);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._part(look, widget.changes.gained, true),
        ..._part(look, widget.changes.lost, false),
      ],
    );
  }
}
