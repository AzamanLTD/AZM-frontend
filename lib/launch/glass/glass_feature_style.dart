// =============================================================================
// AZAMAN — WHAT EACH LOCKED FEATURE LOOKS AND SAYS LIKE UNDER THE GLASS
//
// The tint of the glass, the Hugeicon, the one honest sentence and the sample
// rows of the non-functional preview. No amounts, no balances, no digits:
// unknown values are "—".
// =============================================================================

import 'package:flutter/widgets.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/launch/launch_edition.dart';

class GlassFeatureStyle {
  const GlassFeatureStyle({
    required this.accent,
    required this.icon,
    required this.tagline,
    required this.figureCaption,
    required this.rows,
    required this.sheetLine,
    required this.lockLabel,
  });

  /// The glass tint and the sheet's button colour.
  final Color accent;
  final IconData icon;

  /// One line under the title of the preview.
  final String tagline;

  /// What the big "—" would be.
  final String figureCaption;

  /// Sample row names for the preview. Values are always "—".
  final List<String> rows;

  /// The sentence in the early-access sheet.
  final String sheetLine;

  /// The chip on the glass.
  final String lockLabel;

  static GlassFeatureStyle of(LaunchFeature f) => switch (f) {
    LaunchFeature.save => const GlassFeatureStyle(
      accent: Color(0xFF1F8F5F),
      icon: HugeIconsSolid.piggyBank,
      tagline: 'A pot for every goal',
      figureCaption: 'Saved so far',
      rows: ['Rent pot', 'Phone fund', 'Trip pot'],
      sheetLine:
          'Pots with a target and a date. Tell us you want Save and we will '
          'let you know when it opens for you.',
      lockLabel: 'Save · early access',
    ),
    LaunchFeature.susu => const GlassFeatureStyle(
      accent: Color(0xFFD9892B),
      icon: HugeIconsSolid.userGroup,
      tagline: 'Rotating circles with people you trust',
      figureCaption: 'Your next payout',
      rows: ['Family circle', 'Office circle', 'Church circle'],
      sheetLine:
          'Rotating savings with friends, every turn shown to everyone. Tell '
          'us you want Susu and we will let you know when it opens for you.',
      lockLabel: 'Susu · early access',
    ),
    LaunchFeature.bills => const GlassFeatureStyle(
      accent: Color(0xFF2F6FD0),
      icon: HugeIconsSolid.invoice01,
      tagline: 'Power, water, airtime and TV',
      figureCaption: 'Due soon',
      rows: ['Electricity', 'Water', 'TV'],
      sheetLine:
          'Pay and split bills from one place. Tell us you want Bills and we '
          'will let you know when it opens for you.',
      lockLabel: 'Bills · early access',
    ),
    LaunchFeature.send => const GlassFeatureStyle(
      accent: Color(0xFF6B5BD2),
      icon: HugeIconsSolid.arrowUpRight01,
      tagline: 'Money inside a chat',
      figureCaption: 'Last sent',
      rows: ['Send to a friend', 'Request from a friend', 'Split with a group'],
      sheetLine:
          'Send and request money inside a chat. Chatting, photos and voice '
          'notes work as usual. Tell us you want it and we will let you know '
          'when it opens for you.',
      lockLabel: 'Send and request · early access',
    ),
    LaunchFeature.walletTools => const GlassFeatureStyle(
      accent: Color(0xFF2A7F86),
      icon: HugeIconsSolid.wallet01,
      tagline: 'Move money in and out',
      figureCaption: 'Wallet',
      rows: ['Receive', 'Convert', 'Card transfer'],
      sheetLine:
          'More ways to use your wallet. Tell us you want them and we will '
          'let you know when they open for you.',
      lockLabel: 'Wallet tools · early access',
    ),
  };
}
