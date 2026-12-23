import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/theme_provider.dart';
import '../../theme/balance_card_brand.dart';

/// TWO-TONE HOME (PR 1a).
///
/// Home has two tones:
///   * the UPPER panel (header, greeting, balance and Visa deck) follows
///     the MODE: white in light mode so the balance card stands out, pure
///     black in dark mode;
///   * the LOWER area (modules, reminders, Recent) follows the user's
///     COLOUR CHOICE: today the balance card variant, later the wallet
///     skins.
///
/// The panel publishes its colour set through this scope, and the Home
/// widgets inside it read [homeColors] instead of the global provider, so
/// the panel can differ from the app's page colour without touching the
/// global theme (which the theme selector also writes).
///
/// Outside the panel [homeColors] is exactly `ref.watch(themeProvider).colors`.
class HomePanelScope extends InheritedWidget {
  const HomePanelScope({super.key, required this.colors, required super.child});

  final AzamanColors colors;

  static AzamanColors? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomePanelScope>()?.colors;

  @override
  bool updateShouldNotify(HomePanelScope oldWidget) =>
      oldWidget.colors != colors;
}

/// The upper panel follows the mode: white in light mode, a deep neutral
/// near-black in dark mode (no blue cast).
Color homePanelFill(bool appIsDark) =>
    appIsDark ? _kDarkPanel : const Color(0xFFFFFFFF);

const Color _kDarkPanel = Color(0xFF121212);

/// A faint glow of the card's own colour behind the card, as if light comes
/// off it. In dark mode it gives the dark top depth; in light mode (owner,
/// 6 Dec 2026) it is gentler, because colour reads stronger on white.
Color homePanelGlow(bool appIsDark, BalanceCardVariant variant) {
  final bright = kCardPalettes[variant]!.bright;
  return bright.withValues(
    alpha: appIsDark ? _kGlowStrengthDark : _kGlowStrengthLight,
  );
}

const double _kGlowStrengthDark = 0.30;
const double _kGlowStrengthLight = 0.26;

/// The lower area follows the balance card's colour family, per mode, and
/// stays clearly coloured (owner, 6 Dec 2026: pale tones washed the colour
/// out, but not so dark that the text has to turn white):
///   * light mode: a medium tone of the card's colour, with dark ink on it
///     ([homeLowerColors]);
///   * dark mode: a deep tone of the same family under the dark top.
Color homeLowerFill(bool appIsDark, BalanceCardVariant variant) {
  switch (variant) {
    case BalanceCardVariant.sun:
      return appIsDark ? const Color(0xFF1D181A) : const Color(0xFFFFE9C4);
    case BalanceCardVariant.cyan:
      return appIsDark ? const Color(0xFF0B203A) : const Color(0xFFEEF6FF);
    case BalanceCardVariant.tide:
      return appIsDark ? const Color(0xFF161D30) : const Color(0xFFEFE2CC);
    case BalanceCardVariant.riso:
      return appIsDark ? const Color(0xFF17193B) : const Color(0xFFF1E9DA);
    case BalanceCardVariant.compass:
      return appIsDark ? const Color(0xFF201F22) : const Color(0xFFF5F1EC);
    case BalanceCardVariant.ember:
      return appIsDark ? const Color(0xFF1A0B07) : const Color(0xFFFF9B3D);
    case BalanceCardVariant.night:
      return appIsDark ? const Color(0xFF0F1218) : const Color(0xFF47C6FF);
    case BalanceCardVariant.blue:
      return appIsDark ? const Color(0xFF0E1D33) : const Color(0xFF6E9BE0);
    case BalanceCardVariant.green:
      return appIsDark ? const Color(0xFF1C2116) : const Color(0xFFDDE3D3);
    case BalanceCardVariant.dark:
      return appIsDark ? const Color(0xFF1A1D22) : const Color(0xFF8A929E);
    case BalanceCardVariant.red:
      return appIsDark ? const Color(0xFF26090F) : const Color(0xFFE2666F);
    case BalanceCardVariant.plum:
      return appIsDark ? const Color(0xFF1F1229) : const Color(0xFFA88BC9);
  }
}

/// The colour set for the widgets in the lower area (modules, reminder
/// deck, Recent). Dark mode: the app's own colours already read on the
/// deep tones. Light mode: the bottom is a medium colour, so every ink
/// role is a near-black (the usual grey secondary text would fade into
/// it), the module buttons use that ink as their tint, and the soft
/// surfaces become white veils. The reminder tickets keep their light
/// shades, like paper cards on the coloured ground.
AzamanColors homeLowerColors(ThemeProvider theme) {
  final base = theme.colors;
  if (base.isDark) {
    final lower = homeLowerFill(true, theme.cardVariant);
    return base.copyWith(
      background: lower,
      scaffoldBackground: lower,
      card: Color.alphaBlend(const Color(0x18ffffff), lower),
    );
  }
  final key = theme.cardVariant;
  final cached = _lowerCache;
  if (cached != null && cached.$1 == key) return cached.$2;
  final fill = homeLowerFill(false, key);
  final colors = base.copyWith(
    background: fill,
    scaffoldBackground: fill,
    surface: Color.alphaBlend(const Color(0x40FFFFFF), fill),
    softSurface: Color.alphaBlend(const Color(0x59FFFFFF), fill),
    card: Color.alphaBlend(const Color(0xC0FFFFFF), fill),
    divider: const Color(0x2915181C),
    border: const Color(0x3315181C),
    accent: kHomeLowerInk,
    accentSurface: const Color(0x1A15181C),
    textPrimary: kHomeLowerInk,
    textSecondary: const Color(0xFF1B1F24),
    textTertiary: const Color(0xFF20242A),
  );
  _lowerCache = (key, colors);
  return colors;
}

/// The near-black ink used on the light-mode lower tones.
const Color kHomeLowerInk = Color(0xFF15181C);

(BalanceCardVariant, AzamanColors)? _lowerCache;

/// The colour set used inside the panel: the app's own colours for the
/// mode, with the page surfaces re-based on [homePanelFill].
AzamanColors homePanelColors(ThemeProvider theme) {
  final base = ThemeProvider.getColors(theme.currentTheme);
  final key = (base.isDark, theme.cardVariant);
  final cached = _panelCache;
  if (cached != null && cached.$1 == key) return cached.$2;
  final fill = homePanelFill(base.isDark);
  final colors = base.copyWith(background: fill, scaffoldBackground: fill);
  _panelCache = (key, colors);
  return colors;
}

// One entry is enough: the key only changes when the mode or the card
// variant changes, and reusing the instance keeps [HomePanelScope] from
// notifying its dependents on every Home rebuild.
((bool, BalanceCardVariant), AzamanColors)? _panelCache;

/// Colours for a Home widget: the panel's set inside the panel, the app's
/// set everywhere else. Always watches the theme so a theme change rebuilds.
AzamanColors homeColors(BuildContext context, WidgetRef ref) {
  final global = ref.watch(themeProvider).colors;
  return HomePanelScope.maybeOf(context) ?? global;
}
