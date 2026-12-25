// What one step says above its input: its name, a line of help, and why the
// last try did not work. The same on every page that goes step by step.

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/settings/settings_kit.dart' show settingsShape;
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class StepWords extends StatelessWidget {
  const StepWords({
    super.key,
    required this.tone,
    required this.title,
    required this.words,
    this.error,
    this.errorKey,
  });

  final AzTwoTone tone;
  final String title;
  final String words;
  final String? error;
  final Key? errorKey;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: look.ink,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        if (words.isNotEmpty) ...[
          const SizedBox(height: 6),
          Semantics(
            liveRegion: true,
            child: Text(
              words,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: look.groundInk,
                fontSize: 14,
                height: 1.4,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (error != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              error!,
              key: errorKey,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: readableInk(look.danger, tone.lowerFill),
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

/// The mark under "it is correct" and "it is changed". The words above say it;
/// this is only the picture.
class StepTick extends StatelessWidget {
  const StepTick({super.key, required this.tone});

  /// How long "it is correct" stays before the next step.
  static const Duration sayRight = Duration(milliseconds: 900);

  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: ExcludeSemantics(
      child: Center(
        child: Container(
          width: 84,
          height: 84,
          decoration: ShapeDecoration(
            color: tone.lowerCard,
            shape: settingsShape(40),
          ),
          child: Icon(
            HugeIconsStroke.tick02,
            size: 42,
            color: SettingsLook.of(tone).good,
          ),
        ),
      ),
    ),
  );
}
