// =============================================================================
// SETTINGS — inks that read on every card colour.
//
// The lower tone follows the member's card, and the twelve grounds run from
// near white to mid blue. A fixed secondary ink or a fixed red reads on some
// and not on others, so every ink here is checked against the ground it sits
// on and moved until it reaches 4.5 to 1.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The WCAG contrast of two solid colours, 1 to 21.
double contrastOf(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// [want] on [on], made solid and moved towards black or white until it reads
/// at [min]. Unchanged when it already does.
Color readableInk(Color want, Color on, {double min = 4.5}) {
  final solid = Color.alphaBlend(want, on);
  if (contrastOf(solid, on) >= min) return solid;
  final end =
      contrastOf(const Color(0xFF000000), on) >=
          contrastOf(const Color(0xFFFFFFFF), on)
      ? const Color(0xFF000000)
      : const Color(0xFFFFFFFF);
  for (var i = 1; i <= 20; i++) {
    final step = Color.lerp(solid, end, i / 20)!;
    if (contrastOf(step, on) >= min) return step;
  }
  return end;
}

/// The settled colours of one settings page.
@immutable
class SettingsLook {
  const SettingsLook._({
    required this.dark,
    required this.ink,
    required this.quietInk,
    required this.groundInk,
    required this.upperQuietInk,
    required this.danger,
    required this.dangerTint,
    required this.good,
    required this.upperGood,
    required this.accent,
    required this.onAccent,
    required this.iconTint,
    required this.divider,
    required this.solid,
    required this.onSolid,
    required this.onSolidQuiet,
  });

  final bool dark;

  /// Titles on a card.
  final Color ink;

  /// Second lines and values on a card.
  final Color quietInk;

  /// Group titles and notes straight on the lower tone.
  final Color groundInk;

  /// Second lines on the grey cards of the upper tone.
  final Color upperQuietInk;

  final Color danger;
  final Color dangerTint;
  final Color good;
  final Color upperGood;

  /// The chosen part of a control.
  final Color accent;
  final Color onAccent;

  /// Behind a row's icon, and behind the unchosen parts of a control.
  final Color iconTint;
  final Color divider;

  /// The one strong button, and the reminder card.
  final Color solid;
  final Color onSolid;
  final Color onSolidQuiet;

  static final Map<(int, int, int, int), SettingsLook> _cache = {};

  factory SettingsLook.of(AzTwoTone tone) {
    final key = (
      tone.lowerFill.toARGB32(),
      tone.lower.accent.toARGB32(),
      tone.upperFill.toARGB32(),
      tone.chipFill.toARGB32(),
    );
    return _cache[key] ??= SettingsLook._make(tone);
  }

  factory SettingsLook._make(AzTwoTone tone) {
    final dark = tone.upper.isDark;
    final card = tone.lowerCard;
    final ink = tone.lower.textPrimary;
    final red = dark ? const Color(0xFFF87171) : const Color(0xFFA81930);
    final green = dark ? const Color(0xFF34D399) : const Color(0xFF018C5C);
    final accent = dark ? tone.lower.accent : ink;
    final danger = readableInk(red, card);
    final solid = dark ? Colors.white : const Color(0xFF15181C);
    final onSolid = dark ? const Color(0xFF111111) : Colors.white;
    return SettingsLook._(
      dark: dark,
      ink: ink,
      quietInk: readableInk(ink.withValues(alpha: 0.72), card),
      groundInk: readableInk(ink.withValues(alpha: 0.72), tone.lowerFill),
      upperQuietInk: readableInk(tone.upper.textSecondary, tone.chipFill),
      danger: danger,
      dangerTint: danger.withValues(alpha: 0.12),
      good: readableInk(green, card),
      upperGood: readableInk(green, tone.chipFill, min: 3),
      accent: accent,
      onAccent: readableInk(
        contrastOf(const Color(0xFF111111), accent) >=
                contrastOf(Colors.white, accent)
            ? const Color(0xFF111111)
            : Colors.white,
        accent,
      ),
      iconTint: accent.withValues(alpha: dark ? 0.13 : 0.10),
      divider: ink.withValues(alpha: dark ? 0.09 : 0.16),
      solid: solid,
      onSolid: onSolid,
      onSolidQuiet: readableInk(onSolid.withValues(alpha: 0.78), solid),
    );
  }
}
