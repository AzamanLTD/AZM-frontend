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

/// Dark mode only: a faint glow of the card's own colour behind the card,
/// as if light comes off it, so the dark top has depth instead of reading
/// as a void. Null in light mode.
Color? homePanelGlow(bool appIsDark, BalanceCardVariant variant) {
  if (!appIsDark || _kGlowStrength == 0) return null;
  final bright = kCardPalettes[variant]!.bright;
  return bright.withValues(alpha: _kGlowStrength);
}

const double _kGlowStrength = 0.22;

/// The lower area follows the balance card's colour family, per mode:
///   * light mode: a clear, soft tone of the card's colour (dark ink stays
///     readable on it);
///   * dark mode: a deep tone of the same family under the dark grey panel.
Color homeLowerFill(bool appIsDark, BalanceCardVariant variant) {
  switch (variant) {
    case BalanceCardVariant.blue:
      return appIsDark ? const Color(0xFF0E1D33) : const Color(0xFFD4E2F7);
    case BalanceCardVariant.green:
      return appIsDark ? const Color(0xFF1C2116) : const Color(0xFFDDE1CE);
    case BalanceCardVariant.dark:
      return appIsDark ? const Color(0xFF1A1D22) : const Color(0xFFDCDFE4);
    case BalanceCardVariant.red:
      return appIsDark ? const Color(0xFF26090F) : const Color(0xFFEDD3D7);
  }
}

/// The colour set used inside the panel: the app's own colours for the
/// mode, with the page surfaces re-based on [homePanelFill].
AzamanColors homePanelColors(ThemeProvider theme) {
  final base = theme.colors;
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
