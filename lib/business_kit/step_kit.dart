// lib/business_kit/step_kit.dart
// =============================================================================
// ONE QUESTION AT A TIME, for every page where a business changes something:
// the question with its error, the choices, one field, the two buttons, and
// the line said after. Built on the settings pages, so it is one look.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// "1800" and "15.5" as "1800.00" and "15.50", digit for digit. Null for
/// anything that is not an amount.
String? twoPlaces(String? amount) {
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(amount?.trim() ?? '');
  return m == null ? null : '${m[1]}.${(m[2] ?? '').padRight(2, '0')}';
}

/// Lets only an amount in cedis be typed: digits, and two after the point.
final cedisTyped = FilteringTextInputFormatter.allow(
  RegExp(r'^\d{0,9}(\.\d{0,2})?'),
);

/// A time of day as "08:00", starting from [now]; null when none was chosen.
Future<String?> askTime(BuildContext context, String now) async {
  final parts = now.split(':');
  final at = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(
      hour: (int.tryParse(parts.first) ?? 9) % 24,
      minute: int.tryParse(parts.last) ?? 0,
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  if (at == null) return null;
  String two(int n) => '$n'.padLeft(2, '0');
  return '${two(at.hour)}:${two(at.minute)}';
}

/// A page that saves one thing and leaves. A refusal stays on the page, in
/// words, with what was typed. [SavesOnce.save] says `done`, or `words` when
/// they depend on what the server answered, and leaves with `answer`.
mixin SavesOnce<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool busy = false;
  String? error;

  Future<void> save(
    Future<void> Function() act, {
    String done = 'Saved.',
    VoidCallback? after,
    String Function()? words,
    Object? Function()? answer,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await act();
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        busy = false;
        error = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    after?.call();
    say(context, words?.call() ?? done);
    Navigator.of(context).pop(answer == null ? true : answer());
  }
}

/// What a step asks, a line under it, and what went wrong.
class StepQuestion extends StatelessWidget {
  const StepQuestion(
    this.text, {
    super.key,
    required this.look,
    this.under,
    this.error,
    this.errorKey,
  });

  final String text;
  final SettingsLook look;
  final String? under;
  final String? error;
  final Key? errorKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            text,
            style: TextStyle(
              color: look.ink,
              fontSize: 21,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        if (under != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              under!,
              style: TextStyle(
                color: look.groundInk,
                fontSize: 14,
                height: 1.4,
              ),
            ),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _IntoView(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  key: errorKey,
                  style: TextStyle(
                    color: look.danger,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// What went wrong is written above the answers, and the button is below them:
/// on a small phone the page scrolls back to it.
class _IntoView extends StatefulWidget {
  const _IntoView({required this.child});

  final Widget child;

  @override
  State<_IntoView> createState() => _IntoViewState();
}

class _IntoViewState extends State<_IntoView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One answer to type.
class StepField extends StatelessWidget {
  const StepField({
    super.key,
    required this.tone,
    required this.look,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.onDone,
    this.prefix,
    this.capitals = TextCapitalization.sentences,
    this.keyboard,
    this.only,
    this.autofocus = false,
    this.size = 17,
    this.lines = 1,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final TextEditingController controller;
  final String label;
  final VoidCallback onChanged;

  /// Set on the last field of a step: the keyboard's own button goes on.
  final VoidCallback? onDone;
  final String? prefix;
  final TextCapitalization capitals;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? only;
  final bool autofocus;
  final double size;
  final int lines;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    autocorrect: false,
    textCapitalization: capitals,
    keyboardType: keyboard,
    inputFormatters: only,
    minLines: 1,
    maxLines: lines,
    textInputAction: lines > 1
        ? TextInputAction.newline
        : onDone == null
        ? TextInputAction.next
        : TextInputAction.done,
    onChanged: (_) => onChanged(),
    onSubmitted: onDone == null ? null : (_) => onDone!(),
    style: TextStyle(color: look.ink, fontSize: size),
    cursorColor: look.ink,
    decoration: InputDecoration(
      prefixText: prefix,
      prefixStyle: TextStyle(color: look.quietInk, fontSize: size),
      labelText: label,
      labelStyle: TextStyle(color: look.quietInk),
      filled: true,
      fillColor: tone.lowerCard,
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        borderSide: BorderSide.none,
      ),
    ),
  );
}

/// Small answers to tap: one that fills a field, or several that belong
/// together.
class StepChips extends StatelessWidget {
  const StepChips({
    super.key,
    required this.tone,
    required this.all,
    required this.chosen,
    required this.onTap,
    this.keyName = 'chip',
  });

  final AzTwoTone tone;
  final List<String> all;
  final bool Function(String) chosen;
  final ValueChanged<String> onTap;
  final String keyName;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final one in all)
          Semantics(
            button: true,
            selected: chosen(one),
            child: Material(
              color: chosen(one) ? look.solid : tone.lowerCard,
              shape: settingsShape(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('$keyName-$one'),
                onTap: () {
                  AzamanHaptics.toggle();
                  onTap(one);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 11,
                    ),
                    child: Text(
                      one,
                      style: TextStyle(
                        color: chosen(one) ? look.onSolid : look.ink,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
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

/// One line at the foot of the page after something was done. The newest one
/// is read at once: it takes the place of the one before.
void say(BuildContext context, String words, {bool problem = false}) =>
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        azMessage(
          words,
          kind: problem ? AzMessageKind.problem : AzMessageKind.plain,
        ),
      );
