/// The conversation screen's two tones, the same pair Home and the chat
/// list use, so a chat reads as part of the same app:
///
///   * the HEADER (back, avatar, name, actions) sits on the mode's panel
///     colour: white in light mode, near-black in dark mode;
///   * the MESSAGE AREA sits on the lower tone that follows the member's
///     card colour ([homeLowerFill]), with Home's ink on it.
///
/// Bubbles do not take the ground's ink: incoming messages sit in a neutral
/// bubble (white in light mode, a lifted tone of the ground in dark mode)
/// and outgoing ones in the card's accent, each with its own legible ink.
///
/// [ChatToneScope] publishes one [ChatTone] to everything in the message
/// area; widgets outside a scope (other screens that reuse a bubble) fall
/// back to [ChatTone.of] for the current theme.
library;

import 'package:azaman/theme/print_field.dart';

import 'package:flutter/material.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';

@immutable
class ChatTone {
  const ChatTone._({
    required this.isDark,
    required this.headerFill,
    required this.groundFill,
    required this.header,
    required this.ground,
    required this.chipFill,
    required this.groundInk,
    required this.groundSoftInk,
    required this.systemFill,
    required this.incomingFill,
    required this.incomingInk,
    required this.incomingMeta,
    required this.outgoingFill,
    required this.outgoingInk,
    required this.outgoingMeta,
    required this.incomingQuoteFill,
    required this.outgoingQuoteFill,
    required this.accent,
  });

  final bool isDark;

  /// The mode's panel colour behind the header.
  final Color headerFill;

  /// The card-colour ground behind the messages and the composer.
  final Color groundFill;

  /// Colours for widgets on the header.
  final AzamanColors header;

  /// Colours for widgets drawn straight on the ground (Home's lower set).
  final AzamanColors ground;

  /// The round header buttons and the action chip. In dark mode the page's
  /// soft surface is nearly the panel's own black, so they are lifted.
  final Color chipFill;

  /// Text drawn straight on the ground (sender names, date lines).
  final Color groundInk;
  final Color groundSoftInk;

  /// The small pill behind a date or system line.
  final Color systemFill;

  final Color incomingFill;
  final Color incomingInk;
  final Color incomingMeta;
  final Color outgoingFill;
  final Color outgoingInk;
  final Color outgoingMeta;

  /// The quoted message inside a reply bubble: a softer step of the
  /// bubble's own fill, never a side bar.
  final Color incomingQuoteFill;
  final Color outgoingQuoteFill;

  /// The app accent (the card's), for glyphs that must read as action.
  final Color accent;

  factory ChatTone.of(ThemeProvider theme) {
    final base = theme.colors;
    final dark = base.isDark;
    final groundFill = homeLowerFill(dark, theme.cardVariant);
    final headerFill = homePanelFill(dark);
    final incomingFill = dark
        ? Color.alphaBlend(const Color(0x24FFFFFF), groundFill)
        : const Color(0xFFFFFFFF);
    final incomingInk = dark ? const Color(0xFFF5F6F8) : base.textPrimary;
    final outgoingInk = base.onAccent;
    return ChatTone._(
      isDark: dark,
      headerFill: headerFill,
      groundFill: groundFill,
      header: homePanelColors(theme),
      ground: homeLowerColors(theme),
      chipFill: dark
          ? Color.alphaBlend(const Color(0x1AFFFFFF), headerFill)
          : base.softSurface,
      groundInk: dark ? base.textPrimary : kHomeLowerInk,
      groundSoftInk: dark
          ? base.textSecondary
          : kHomeLowerInk.withValues(alpha: 0.72),
      systemFill: dark
          ? Color.alphaBlend(const Color(0x14FFFFFF), groundFill)
          : Color.alphaBlend(const Color(0x59FFFFFF), groundFill),
      incomingFill: incomingFill,
      incomingInk: incomingInk,
      incomingMeta: incomingInk.withValues(alpha: 0.5),
      outgoingFill: base.accent,
      outgoingInk: outgoingInk,
      outgoingMeta: outgoingInk.withValues(alpha: 0.68),
      incomingQuoteFill: dark
          ? Color.alphaBlend(const Color(0x14FFFFFF), incomingFill)
          : Color.alphaBlend(const Color(0x0F000000), incomingFill),
      outgoingQuoteFill: Color.alphaBlend(
        outgoingInk.withValues(alpha: 0.16),
        base.accent,
      ),
      accent: base.accent,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ChatTone &&
      other.isDark == isDark &&
      other.headerFill == headerFill &&
      other.groundFill == groundFill &&
      other.outgoingFill == outgoingFill;

  @override
  int get hashCode => Object.hash(isDark, headerFill, groundFill, outgoingFill);
}

/// Publishes the conversation's [ChatTone] to the message area.
class ChatToneScope extends InheritedWidget {
  ChatToneScope({super.key, required this.tone, required Widget child})
    : super(child: PrintField(child: child));

  final ChatTone tone;

  static ChatTone? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChatToneScope>()?.tone;

  @override
  bool updateShouldNotify(ChatToneScope oldWidget) => oldWidget.tone != tone;
}
