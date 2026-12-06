import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/theme_provider.dart';
import '../../theme/balance_card_brand.dart';

/// TWO-TONE HOME (PR 1a) — the dark upper panel.
///
/// Home is split into a dark upper panel (header, greeting, reminder deck,
/// balance and Visa deck) and the app's normal surface below it. In light
/// mode the widgets inside the panel must draw light-on-dark, but the global
/// theme stays light for everything else (and the theme selector keeps
/// writing the global provider). So the panel publishes its own colour set
/// through this scope, and the Home widgets that live inside it read
/// [homeColors] instead of the global provider directly.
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

/// The panel fill: pure black in BOTH modes. Light mode reads as two
/// tones (black panel, light page). Dark mode stays true black like the
/// rest of the app — no tinted or blue-ish dark; the panel edge is drawn
/// by a neutral hairline instead ([homePanelEdge]).
Color homePanelFill(bool appIsDark) => const Color(0xFF000000);

/// The panel's edge line: only in dark mode, where fill and page are the
/// same black. Neutral white at 8%, the dark palette's own border tone.
Color? homePanelEdge(bool appIsDark) =>
    appIsDark ? const Color(0x14FFFFFF) : null;

/// The colour set used inside the panel: the dark palette with the user's
/// card brand accent, surfaces re-based on [homePanelFill].
AzamanColors homePanelColors(ThemeProvider theme) {
  final appIsDark = theme.colors.isDark;
  final key = (appIsDark, theme.cardVariant);
  final cached = _panelCache;
  if (cached != null && cached.$1 == key) return cached.$2;
  final fill = homePanelFill(appIsDark);
  final colors = ThemeProvider.getColors(AzamanTheme.dark)
      .withBrand(brandAccentFor(theme.cardVariant, true))
      .copyWith(
        background: fill,
        scaffoldBackground: fill,
        surface: Color.alphaBlend(const Color(0x0DFFFFFF), fill),
        softSurface: Color.alphaBlend(const Color(0x08FFFFFF), fill),
        card: Color.alphaBlend(const Color(0x14FFFFFF), fill),
      );
  _panelCache = (key, colors);
  return colors;
}

// One entry is enough: the key only changes when the theme or the card
// variant changes, and reusing the instance keeps [HomePanelScope] from
// notifying its dependents on every Home rebuild.
((bool, BalanceCardVariant), AzamanColors)? _panelCache;

/// The material theme used inside the panel, for widgets that read
/// `Theme.of(context)` (the wallet deck, the Visa sheet).
ThemeData homePanelThemeData(ThemeProvider theme) {
  final cached = _panelThemeCache;
  if (cached != null && cached.$1 == theme.cardVariant) return cached.$2;
  final data = ThemeProvider.getThemeData(
    AzamanTheme.dark,
    variant: theme.cardVariant,
  );
  _panelThemeCache = (theme.cardVariant, data);
  return data;
}

(BalanceCardVariant, ThemeData)? _panelThemeCache;

/// Colours for a Home widget: the panel's set inside the panel, the app's
/// set everywhere else. Always watches the theme so a theme change rebuilds.
AzamanColors homeColors(BuildContext context, WidgetRef ref) {
  final global = ref.watch(themeProvider).colors;
  return HomePanelScope.maybeOf(context) ?? global;
}
