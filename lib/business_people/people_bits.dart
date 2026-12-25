// lib/business_people/people_bits.dart
// Small pieces the People pages share.

import 'package:flutter/material.dart';

import 'package:azaman/business_people/people_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:hugeicons_pro/hugeicons.dart';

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

/// "1800" and "15.5" as "1800.00" and "15.50", digit for digit. Null for
/// anything that is not an amount.
String? twoPlaces(String? amount) {
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(amount?.trim() ?? '');
  return m == null ? null : '${m[1]}.${(m[2] ?? '').padRight(2, '0')}';
}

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
                  child: Icon(Icons.circle, size: 8, color: look.good),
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

/// A choice that asks for one answer: a title, a sentence, and a tick.
class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.tone,
    required this.title,
    required this.chosen,
    required this.onTap,
    this.words = '',
    this.note,
  });

  final AzTwoTone tone;
  final String title;
  final String words;

  /// A short word at the end: "Now".
  final String? note;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MergeSemantics(
        child: Semantics(
          button: true,
          selected: chosen,
          child: Material(
            color: tone.lowerCard,
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(
                color: chosen ? look.accent : Colors.transparent,
                width: 2,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                AzamanHaptics.toggle();
                onTap();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 58),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                color: look.ink,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (words.isNotEmpty)
                              Text(
                                words,
                                style: TextStyle(
                                  color: look.quietInk,
                                  fontSize: 13.5,
                                  height: 1.35,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (note != null)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 10),
                          child: Text(
                            note!,
                            style: TextStyle(
                              color: look.quietInk,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      if (chosen)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 10),
                          child: ExcludeSemantics(
                            child: Icon(
                              HugeIconsStroke.tick02,
                              size: 20,
                              color: look.accent,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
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

/// The two buttons at the end of a step.
class StepButtons extends StatelessWidget {
  const StepButtons({
    super.key,
    required this.look,
    required this.label,
    required this.onNext,
    this.onBack,
    this.busy = false,
    this.nextKey,
  });

  final SettingsLook look;
  final String label;
  final VoidCallback? onNext;
  final VoidCallback? onBack;
  final bool busy;
  final Key? nextKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 12),
    child: Row(
      children: [
        if (onBack != null) ...[
          SettingsButton(
            look: look,
            label: 'Back',
            onTap: busy ? null : onBack,
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Opacity(
            opacity: onNext == null && !busy ? 0.45 : 1,
            child: SettingsButton(
              key: nextKey,
              look: look,
              solid: true,
              label: label,
              busy: busy,
              onTap: onNext,
            ),
          ),
        ),
      ],
    ),
  );
}

/// One line at the foot of the page after something was done.
void say(BuildContext context, String words, {bool problem = false}) =>
    ScaffoldMessenger.of(context).showSnackBar(
      azMessage(
        words,
        kind: problem ? AzMessageKind.problem : AzMessageKind.plain,
      ),
    );
