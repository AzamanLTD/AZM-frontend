// =============================================================================
// AZAMAN — WHAT EACH WAITING FEATURE LOOKS AND SAYS LIKE
//
// The accent colour, the Hugeicon and the one honest sentence of the
// early-access screen and sheet. No amounts, no balances, no digits:
// unknown values are "—".
// =============================================================================

import 'package:flutter/widgets.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/launch_edition.dart';

class LaunchFeatureStyle {
  const LaunchFeatureStyle({
    required this.accent,
    required this.icon,
    required this.tagline,
    required this.sheetLine,
  });

  /// The button and tile colour.
  final Color accent;
  final IconData icon;

  /// One line under the title of the screen.
  final String tagline;

  /// The sentence in the early-access sheet.
  final String sheetLine;

  static LaunchFeatureStyle of(LaunchFeature f) => switch (f) {
    LaunchFeature.save => const LaunchFeatureStyle(
      accent: Color(0xFF1F8F5F),
      icon: HugeIconsSolid.piggyBank,
      tagline: 'A pot for every goal',
      sheetLine:
          'Pots with a target and a date. Tell us you want Save and we will '
          'let you know when it opens for you.',
    ),
    LaunchFeature.susu => const LaunchFeatureStyle(
      accent: Color(0xFFD9892B),
      icon: HugeIconsSolid.userGroup,
      tagline: 'Rotating circles with people you trust',
      sheetLine:
          'Rotating savings with friends, every turn shown to everyone. Tell '
          'us you want Susu and we will let you know when it opens for you.',
    ),
    LaunchFeature.bills => const LaunchFeatureStyle(
      accent: Color(0xFF2F6FD0),
      icon: HugeIconsSolid.invoice01,
      tagline: 'Power, water, airtime and TV',
      sheetLine:
          'Pay and split bills from one place. Tell us you want Bills and we '
          'will let you know when it opens for you.',
    ),
    LaunchFeature.send => const LaunchFeatureStyle(
      accent: Color(0xFF6B5BD2),
      icon: HugeIconsSolid.arrowUpRight01,
      tagline: 'Money inside a chat',
      sheetLine:
          'Send and request money inside a chat. Chatting, photos and voice '
          'notes work as usual. Tell us you want it and we will let you know '
          'when it opens for you.',
    ),
    LaunchFeature.walletTools => const LaunchFeatureStyle(
      accent: Color(0xFF2A7F86),
      icon: HugeIconsSolid.wallet01,
      tagline: 'Move money in and out',
      sheetLine:
          'More ways to use your wallet. Tell us you want them and we will '
          'let you know when they open for you.',
    ),
  };
}
