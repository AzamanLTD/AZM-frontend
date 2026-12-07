/// The chat list's two tones: the same pair Home uses (PR 1a), so the
/// Chat tab reads as the same app as Home.
///
///   * the UPPER section (title, search, story row) sits on the mode's
///     panel colour: white in light mode, near-black in dark mode;
///   * the LIST sits on the lower tone, which follows the member's card
///     colour ([homeLowerFill]), with the ink Home uses on it.
///
/// Every colour the rows paint on the lower tone comes from here, so the
/// rows never reach for a page colour that would not read on the ground.
library;

import 'package:flutter/material.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';

@immutable
class InboxTone {
  const InboxTone._({
    required this.upperFill,
    required this.lowerFill,
    required this.upper,
    required this.lower,
    required this.muted,
    required this.mutedInk,
    required this.secondaryInk,
    required this.unreadInk,
    required this.badgeFill,
    required this.badgeInk,
    required this.onlineRing,
    required this.chipFill,
  });

  /// The mode's panel colour behind the title, search and story row.
  final Color upperFill;

  /// The card-colour ground behind the rows.
  final Color lowerFill;

  /// Colours for widgets on the upper section.
  final AzamanColors upper;

  /// Colours for widgets on the lower tone (Home's lower set).
  final AzamanColors lower;

  /// The calm fill behind an avatar's initials, and its ink.
  final Color muted;
  final Color mutedInk;

  /// Preview and time text on a read row.
  final Color secondaryInk;

  /// Preview and time text on a row with unread messages.
  final Color unreadInk;

  /// The unread count badge.
  final Color badgeFill;
  final Color badgeInk;

  /// The thin ring around a friend who is online.
  final Color onlineRing;

  /// The search field and the round header buttons on the upper tone. In
  /// dark mode the page's soft surface is nearly the panel's own black, so
  /// the chips are lifted a step to stay visible.
  final Color chipFill;

  factory InboxTone.of(ThemeProvider theme) {
    final base = theme.colors;
    final dark = base.isDark;
    final lowerFill = homeLowerFill(dark, theme.cardVariant);
    final lower = homeLowerColors(theme);
    return InboxTone._(
      upperFill: homePanelFill(dark),
      lowerFill: lowerFill,
      upper: homePanelColors(theme),
      lower: lower,
      muted: Color.alphaBlend(
        dark ? const Color(0x1FFFFFFF) : const Color(0x66FFFFFF),
        lowerFill,
      ),
      mutedInk: dark
          ? const Color(0xD9FFFFFF)
          : kHomeLowerInk.withValues(alpha: 0.78),
      secondaryInk: dark
          ? base.textSecondary
          : kHomeLowerInk.withValues(alpha: 0.66),
      unreadInk: dark ? base.accent : kHomeLowerInk,
      badgeFill: dark ? base.accent : kHomeLowerInk,
      badgeInk: dark ? base.onAccent : const Color(0xFFFFFFFF),
      onlineRing: base.success,
      chipFill: dark
          ? Color.alphaBlend(const Color(0x1AFFFFFF), homePanelFill(true))
          : base.softSurface,
    );
  }
}
