import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;

import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/theme/wallet_material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/services/api_client.dart';
import 'package:http/http.dart' as http;
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_page_transitions.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_sheet.dart';
import 'package:hugeicons_pro/hugeicons.dart';

// ============================================================
// AZAMAN THEME ENGINE — V5
//
// Two brightnesses (light / dark) × eight accent identities
// (gold / teal / indigo / rose / blue / violet / emerald / coral). The
// SURFACE ladder is shared by all sixteen combinations; only the accent
// family changes. That is
// deliberate: a user picking an identity must never get a
// different contrast contract, and no screen needs eight sets of
// visual QA.
//
// TASK-025 also lets a Marketplace vertical borrow the accent for
// the duration of a session (see AzVerticalAccentScope), so being
// in Restaurants looks different from being in Hotels without the
// user managing another theme.
//
// Persists across app restarts via SharedPreferences.
// ============================================================

enum AzamanTheme {
  // V4 (2026-08-15): Two identities only. The midnight/purple theme was
  // removed per founder request — the dark theme is now the true-black
  // night experience.
  //   • light — clean white surface with deep navy text + gold accent
  //     (default for new installations, see _loadSavedTheme)
  //   • dark  — true black with teal/emerald accent (NOT gold, NOT Binance)
  light,
  dark,
}

/// The accent identities. Surfaces never change; only the accent family does.
///
/// **Index stability contract:** the persisted `azaman_accent` SharedPreferences
/// value is `AzAccent.values[index]`, so the order of the first four entries is
/// FROZEN — gold/teal/indigo/rose keep indices 0-3 exactly as shipped in
/// TASK-025. New identities (Home/Settings refresh §8, 2026-10-13) are APPENDED
/// only; never reorder, renumber or remove an existing entry.
enum AzAccent {
  gold, // 0 — frozen
  teal, // 1 — frozen
  indigo, // 2 — frozen
  rose, // 3 — frozen
  // Appended 2026-10-13 (Home/Settings refresh §8): indices 4-7 are new,
  // so every existing user keeps the identity they selected.
  blue, // 4
  violet, // 5
  emerald, // 6
  coral, // 7
}

/// Human-readable label for each accent identity — used by the Themes page
/// picker so selection is never colour-only (accessibility: label + selected
/// state, not hue alone).
extension AzAccentLabel on AzAccent {
  String get label => switch (this) {
    AzAccent.gold => 'Gold',
    AzAccent.teal => 'Teal',
    AzAccent.indigo => 'Indigo',
    AzAccent.rose => 'Rose',
    AzAccent.blue => 'Blue',
    AzAccent.violet => 'Violet',
    AzAccent.emerald => 'Emerald',
    AzAccent.coral => 'Coral',
  };
}

/// One accent family in both brightnesses.
///
/// `onAccent` is part of the contract, not an afterthought: gold on white needs
/// dark ink, indigo on black needs white ink. Getting this wrong is how a "theme
/// picker" ships unreadable buttons.
class AzAccentFamily {
  final AzAccent id;
  final Color lightAccent;
  final Color lightOnAccent;
  final Color lightSecondary;
  final Color darkAccent;
  final Color darkOnAccent;
  final Color darkSecondary;

  const AzAccentFamily({
    required this.id,
    required this.lightAccent,
    required this.lightOnAccent,
    required this.lightSecondary,
    required this.darkAccent,
    required this.darkOnAccent,
    required this.darkSecondary,
  });

  Color accentFor(bool isDark) => isDark ? darkAccent : lightAccent;
  Color onAccentFor(bool isDark) => isDark ? darkOnAccent : lightOnAccent;
  Color secondaryFor(bool isDark) => isDark ? darkSecondary : lightSecondary;

  static const Map<AzAccent, AzAccentFamily> all = {
    AzAccent.gold: AzAccentFamily(
      id: AzAccent.gold,
      lightAccent: Color(0xFFB8860B),
      lightOnAccent: Colors.white,
      lightSecondary: Color(0xFF8B6914),
      darkAccent: Color(0xFFE0AE3A),
      darkOnAccent: Colors.black,
      darkSecondary: Color(0xFFF59E0B),
    ),
    AzAccent.teal: AzAccentFamily(
      id: AzAccent.teal,
      lightAccent: Color(0xFF0E7C7B),
      lightOnAccent: Colors.white,
      lightSecondary: Color(0xFF0F766E),
      darkAccent: Color(0xFF2DD4BF),
      darkOnAccent: Colors.black,
      darkSecondary: Color(0xFF5EEAD4),
    ),
    AzAccent.indigo: AzAccentFamily(
      id: AzAccent.indigo,
      lightAccent: Color(0xFF4338CA),
      lightOnAccent: Colors.white,
      lightSecondary: Color(0xFF3730A3),
      darkAccent: Color(0xFF8B9BFF),
      darkOnAccent: Colors.black,
      darkSecondary: Color(0xFFA5B4FC),
    ),
    AzAccent.rose: AzAccentFamily(
      id: AzAccent.rose,
      lightAccent: Color(0xFFBE123C),
      lightOnAccent: Colors.white,
      lightSecondary: Color(0xFF9F1239),
      darkAccent: Color(0xFFFB7185),
      darkOnAccent: Colors.black,
      darkSecondary: Color(0xFFFDA4AF),
    ),
    // ── Appended identities (Home/Settings refresh §8, 2026-10-13) ──
    // Chosen against the existing surface ladder, not in isolation: light
    // accents are deep 700-range tones that keep white ink readable on
    // controls (WCAG ≥ 3.0, see test/theme/accent_identities_test.dart);
    // dark accents are luminous 400-range tints that stay clean on the
    // true-black dark surface and carry black ink.
    AzAccent.blue: AzAccentFamily(
      id: AzAccent.blue,
      lightAccent: Color(0xFF1D4ED8),
      lightOnAccent: Colors.white,
      lightSecondary: Color(0xFF1E40AF),
      darkAccent: Color(0xFF60A5FA),
      darkOnAccent: Colors.black,
      darkSecondary: Color(0xFF93C5FD),
    ),
    AzAccent.violet: AzAccentFamily(
      id: AzAccent.violet,
      lightAccent: Color(0xFF6D28D9),
      lightOnAccent: Colors.white,
      lightSecondary: Color(0xFF5B21B6),
      darkAccent: Color(0xFFA78BFA),
      darkOnAccent: Colors.black,
      darkSecondary: Color(0xFFC4B5FD),
    ),
    AzAccent.emerald: AzAccentFamily(
      id: AzAccent.emerald,
      lightAccent: Color(0xFF047857),
      lightOnAccent: Colors.white,
      lightSecondary: Color(0xFF065F46),
      darkAccent: Color(0xFF34D399),
      darkOnAccent: Colors.black,
      darkSecondary: Color(0xFF6EE7B7),
    ),
    AzAccent.coral: AzAccentFamily(
      id: AzAccent.coral,
      lightAccent: Color(0xFFEA580C),
      lightOnAccent: Colors.white,
      lightSecondary: Color(0xFFC2410C),
      darkAccent: Color(0xFFFB923C),
      darkOnAccent: Colors.black,
      darkSecondary: Color(0xFFFDBA74),
    ),
  };
}

class ThemeProvider with ChangeNotifier, WidgetsBindingObserver {
  /// Set while the app follows the phone's own light or dark.
  static const kMatchPhoneKey = 'azaman_theme_match_phone';

  AzamanTheme _currentTheme = AzamanTheme.light;
  bool _matchesPhone = false;

  /// THE BRAND IDENTITY. The applied balance card decides the app's accent;
  /// there is no independent accent choice any more. Persisted under its own
  /// key ([kBalanceCardVariantPrefKey]) so it can never be confused with the
  /// retired [kLegacyAccentPrefKey].
  BalanceCardVariant _cardVariant = BalanceCardVariant.night;

  /// The wallet's material. It changes only the pouch, never the accent.
  WalletMaterial _walletMaterial = WalletMaterial.carbonLeather;
  bool _isLoaded = false;

  /// Set in [dispose]. Async work started in the constructor (SharedPreferences
  /// read) or by a pending [setTheme] can resolve after the provider has been
  /// torn down; notifying listeners then throws.
  bool _isDisposed = false;

  AzamanTheme get currentTheme => _currentTheme;

  /// Whether [currentTheme] follows the phone instead of a choice made here.
  bool get matchesPhone => _matchesPhone;

  /// The applied balance card, which is also the app's brand identity.
  BalanceCardVariant get cardVariant => _cardVariant;

  /// The wallet pouch material (default: the original carbon leather).
  WalletMaterial get walletMaterial => _walletMaterial;

  /// The brand accent set currently in force for this brightness.
  BrandAccent get brandAccent =>
      brandAccentFor(_cardVariant, _currentTheme == AzamanTheme.dark);
  bool get isLoaded => _isLoaded;

  /// Backwards-compat shim — older call sites read `resolvedTheme` to
  /// resolve the now-removed `system` mode. With the catalogue trimmed to
  /// three explicit themes, resolved == current.
  AzamanTheme get resolvedTheme => _currentTheme;

  ThemeProvider() {
    _loadSavedTheme();
  }

  Future<void> _loadSavedTheme() async {
    final prefs = await SharedPreferences.getInstance();

    final savedIndex = prefs.getInt('azaman_theme');
    // Legacy midnight (2) follows dark. Fresh installs start in light mode.
    _currentTheme = savedIndex == 2 || savedIndex == AzamanTheme.dark.index
        ? AzamanTheme.dark
        : AzamanTheme.light;
    if (prefs.getBool(kMatchPhoneKey) ?? false) _followPhone();
    // Only unconfigured wallets start with Night. Keep every saved colour.
    final savedCard = prefs.getString(kBalanceCardVariantPrefKey);
    _cardVariant = savedCard == null
        ? BalanceCardVariant.night
        : balanceCardVariantFromStorage(savedCard);
    // New key, nothing to migrate: a missing value is the original pouch.
    _walletMaterial = walletMaterialFromStorage(
      prefs.getString(kWalletMaterialPrefKey),
    );

    // MIGRATION: the retired independent accent preference can no longer
    // influence anything. It is removed on load so a stale gold/teal/indigo/
    // rose choice can never override the card identity later, and the
    // light/dark preference above is untouched.
    if (prefs.containsKey(kLegacyAccentPrefKey)) {
      await prefs.remove(kLegacyAccentPrefKey);
    }
    _isLoaded = true;
    if (_isDisposed) return;
    notifyListeners();
  }

  /// Apply a balance card. This is the ONE commit point for the brand
  /// identity: the card face and the app accent change together, atomically,
  /// and only here (a selector preview never calls this).
  ///
  /// Local-only persistence, exactly like the theme: a card change must never
  /// wait on, or fail because of, a network round-trip.
  Future<void> setCardVariant(BalanceCardVariant variant) async {
    if (_cardVariant == variant) return;
    _cardVariant = variant;
    if (_isDisposed) return;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kBalanceCardVariantPrefKey, variant.storageValue);
  }

  /// Apply the card and the wallet material together: the selector's single
  /// commit point. Either may be unchanged; listeners hear one notification.
  Future<void> applyWalletLook({
    required BalanceCardVariant card,
    required WalletMaterial material,
  }) async {
    if (_cardVariant == card && _walletMaterial == material) return;
    _cardVariant = card;
    _walletMaterial = material;
    if (_isDisposed) return;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kBalanceCardVariantPrefKey, card.storageValue);
    await prefs.setString(kWalletMaterialPrefKey, material.storageValue);
  }

  @override
  void dispose() {
    _isDisposed = true;
    _stopFollowing();
    super.dispose();
  }

  // ── Match phone ───────────────────────────────────────────────────────────

  static AzamanTheme get _phoneTheme =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark
      ? AzamanTheme.dark
      : AzamanTheme.light;

  void _followPhone() {
    if (_isDisposed) return;
    if (!_matchesPhone) WidgetsBinding.instance.addObserver(this);
    _matchesPhone = true;
    _currentTheme = _phoneTheme;
  }

  void _stopFollowing() {
    if (_matchesPhone) WidgetsBinding.instance.removeObserver(this);
    _matchesPhone = false;
  }

  @override
  void didChangePlatformBrightness() {
    if (!_matchesPhone || _currentTheme == _phoneTheme) return;
    _currentTheme = _phoneTheme;
    notifyListeners();
  }

  /// Follow the phone's light or dark from now on. The last theme picked by
  /// hand stays stored, for app versions that do not know this choice.
  Future<void> matchPhone() async {
    if (_isDisposed) return;
    _followPhone();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kMatchPhoneKey, true);
  }

  Future<void> setTheme(AzamanTheme theme) async {
    _currentTheme = theme;
    _stopFollowing();
    if (_isDisposed) return;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kMatchPhoneKey);
    await prefs.setInt('azaman_theme', theme.index);
    // Fire-and-forget sync to backend for cross-device persistence
    _syncToBackend(theme);
  }

  /// Sync theme choice to backend (fire-and-forget, never blocks UI).
  /// Called automatically on every setTheme() call.
  Future<void> _syncToBackend(AzamanTheme theme) async {
    try {
      await apiClient.put('/users/preferences/theme', {'theme': theme.name});
    } catch (e) {
      // Non-fatal: backend sync failure should never affect local UX, but it
      // must stay diagnosable in debug builds.
      debugPrint('ThemeProvider: theme sync to backend failed: $e');
    }
  }

  /// Push the local theme to the backend when the server has no preference.
  /// Local SharedPreferences is the source of truth; we never override the
  /// active theme from the server so new installs always start in light mode.
  Future<void> loadFromBackend(Future<http.Response> answer) async {
    try {
      final response = await answer;
      // A non-200 is a normal answer (offline, unauthenticated, no preference
      // stored). Log it rather than returning silently, because "the backend
      // never had my theme" and "the request was rejected" are very different
      // bugs and today they look identical in the field.
      if (response.statusCode != 200) {
        debugPrint(
          'ThemeProvider: loadFromBackend got status '
          '${response.statusCode} for /users/preferences — keeping local theme.',
        );
        return;
      }

      final themeStr = _themeNameFromResponseBody(response.body);
      if (themeStr == null) {
        // The server has no usable preference stored: push the local one so
        // the next device signs in with the theme the user actually chose.
        await _syncToBackend(_currentTheme);
      }
    } catch (e) {
      // Non-fatal, but a swallowed error here is impossible to diagnose later.
      debugPrint('ThemeProvider: loadFromBackend failed: $e');
    }
  }

  /// Parses a `/users/preferences` body and returns the stored theme name, or
  /// `null` when the body is absent, unparseable, not an object, or carries no
  /// usable string theme.
  ///
  /// Everything downstream reads fields through pattern matching against
  /// `Map<String, dynamic>` rather than casting the decoded value directly: a
  /// 200 is not a guarantee of shape. Proxies, gateways and maintenance pages
  /// return HTML or an empty body, and a `data` key can legitimately hold a
  /// list or a bare string. Each of those must degrade to "no stored
  /// preference" instead of throwing a `TypeError` that gets swallowed by the
  /// caller's catch — a bare cast is exactly what turns a diagnosable response
  /// into silence.
  static String? _themeNameFromResponseBody(String body) {
    if (body.trim().isEmpty) return null;

    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }

    return switch (decoded) {
      // Shape: {"data": {"theme": "dark"}}
      {'data': final Map<String, dynamic> data} => switch (data['theme']) {
        final String theme when theme.isNotEmpty => theme,
        _ => null,
      },
      // Shape: {"theme": "dark"} — some deployments unwrap `data` already.
      {'theme': final String theme} when theme.isNotEmpty => theme,
      _ => null,
    };
  }

  // --- QUICK ACCESSORS FOR WIDGETS ---
  //
  // Accent-aware: every instance consumer (shell, widgets, settings) sees
  // the user's selected identity. The STATIC getThemeData(theme) /
  // getColors(theme) remain the historical baseline so existing callers and
  // the TASK-004 permanent guard keep their exact visuals.
  ThemeData get themeData => getThemeData(
    _currentTheme,
    variant: _cardVariant,
    material: _walletMaterial,
  );
  AzamanColors get colors =>
      getColors(_currentTheme).withBrand(brandAccent, variant: _cardVariant);

  // ============================================================
  // THEME DEFINITIONS
  // ============================================================

  /// TASK-025: `accent == null` (every pre-existing static call) keeps the
  /// historical visual identity per theme — light gold / dark teal — so
  /// `test/theme/theme_provider_test.dart` and all static callers keep their
  /// exact current visuals. Passing an explicit [accent] resolves it through
  /// the accent family. The INSTANCE getters always pass the user's accent.
  static ThemeData getThemeData(
    AzamanTheme theme, {
    BalanceCardVariant? variant,
    AzAccent? accentOverride,
    WalletMaterial material = WalletMaterial.carbonLeather,
  }) {
    var c = getColors(theme);
    if (variant != null) {
      c = c.withBrand(brandAccentFor(variant, c.isDark), variant: variant);
    }
    // A Marketplace vertical may BORROW the accent for its own session; that
    // is a temporary presentation override, never a stored identity.
    if (accentOverride != null) {
      c = c.withAccent(accentOverride);
    }
    // Derived once and threaded through both ThemeData and its ColorScheme so
    // the two can never disagree about which mode the palette is in.
    final brightness = brightnessOf(c);

    return _buildComponentTheme(c, brightness).copyWith(
      brightness: brightness,
      extensions: [PrintTheme(variant, material)],
      primaryColor: c.accent,
      // Transparent so the ThemedAppBackdrop gradient shows through every
      // Scaffold. Screens that explicitly set backgroundColor: ... still
      // win, but the default is now "let the theme breathe."
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: c.background,
      // fontFamily is set in _buildComponentTheme — ThemeData.copyWith has no
      // such parameter, so it cannot be layered on here.
      // TASK-004 — AzText type scale becomes the app-wide text theme so
      // every widget inherits the premium scale instead of Material defaults.
      // UI-correction Phase A: uiTheme() = the AzText ladder with the
      // bundled Comic Neue family and DELIBERATE weight mapping (800→700,
      // 600/500→400) instead of engine closest-weight fallback.
      textTheme: AzText.uiTheme().apply(
        bodyColor: c.textPrimary,
        displayColor: c.textPrimary,
      ),
      // Phase H — single cohesive slide+fade transition for every Navigator.push,
      // applied via PageTransitionsTheme so existing imperative MaterialPageRoute
      // calls scattered across the app pick it up automatically.
      //
      // iPhone and Mac use the system push instead: it brings the left-edge
      // swipe-back gesture (finger-tracked, cancellable) and the parallax of a
      // native navigation stack, which a custom builder cannot provide.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: AzamanPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.fuchsia: AzamanPageTransitionsBuilder(),
          TargetPlatform.linux: AzamanPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: AzamanPageTransitionsBuilder(),
        },
      ),
      colorScheme: buildColorScheme(c, brightness),
    );
  }

  /// Component-level themes (app bar, cards, buttons, inputs, ...) for the
  /// given palette. Returned as a [ThemeData] shell that [getThemeData] layers
  /// the global concerns (brightness, colours, text, transitions) on top of via
  /// `copyWith`, so the top-level builder stays short and readable.
  ///
  /// Split out of [getThemeData] so component theming can be read, reviewed and
  /// changed without wading through the global concerns. Private because
  /// callers go through [getThemeData], which supplies [brightness] from the
  /// palette so the two cannot disagree.
  static ThemeData _buildComponentTheme(AzamanColors c, Brightness brightness) {
    return ThemeData(
      // The UI family (Inter since 2026-11-27, bundled locally; see the
      // pubspec fonts: section). Read from the one token, never spelled here.
      fontFamily: AzText.uiFamily,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        // TYPE-FAMILY EDGE — the title style MUST carry the UI family
        // explicitly. Without it, AppBar titles resolve the platform's
        // default family, silently diverging from the app's type scale
        // (and rendering as solid glyph blocks in font-pinned captures).
        titleTextStyle: TextStyle(
          color: c.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.bold,
          fontFamily: AzText.uiFamily,
        ),
        iconTheme: IconThemeData(color: c.textPrimary),
      ),
      cardColor: c.card,
      dividerColor: c.divider,
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: c.surface,
        selectedItemColor: c.accent,
        unselectedItemColor: c.textTertiary,
      ),
      snackBarTheme: SnackBarThemeData(
        // The page's ink turned round, so the bar stands out on both tones
        // and under every card colour (lib/widgets/az_message.dart).
        backgroundColor: c.isDark
            ? const Color(0xFFF2F4F7)
            : const Color(0xFF171B22),
        contentTextStyle: TextStyle(
          color: c.isDark ? const Color(0xFF171B22) : Colors.white,
          fontFamily: AzText.uiFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
        actionTextColor: c.isDark
            ? const Color(0xFF1746C9)
            : const Color(0xFF9CC2FF),
        behavior: SnackBarBehavior.floating,
        elevation: 4,
      ),
      // Whatever still opens a plain sheet or a question box gets the same
      // surface, corners and dimming as AzamanSheet.
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: Colors.black.withValues(
          alpha: AzSheetGeometry.panelScrimOpacity,
        ),
        shape: const RoundedRectangleBorder(borderRadius: AzRadius.sheetTop),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        barrierColor: Colors.black.withValues(
          alpha: AzSheetGeometry.panelScrimOpacity,
        ),
        shape: const RoundedRectangleBorder(borderRadius: AzRadius.brXxl),
        titleTextStyle: TextStyle(
          color: c.textPrimary,
          fontFamily: AzText.uiFamily,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          height: 1.3,
        ),
        contentTextStyle: TextStyle(
          color: c.textSecondary,
          fontFamily: AzText.uiFamily,
          fontSize: 14,
          height: 1.4,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent),
      switchTheme: SwitchThemeData(
        // Accent-driven (not success-green): a switch means "on/off" for the
        // user, and the teal/amber accent is the brand's 'live/active' signal.
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return c.accent;
          return c.textTertiary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return c.accent.withValues(alpha: 0.3);
          }
          return c.divider;
        }),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.accent,
          // Brightness-derived rather than c.isDark, so a caller that passes a
          // mismatched pair cannot produce a half-light component theme.
          foregroundColor: brightness == Brightness.dark
              ? Colors.black
              : Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.card,
        hintStyle: TextStyle(color: c.textTertiary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: c.accent.withValues(alpha: 0.5)),
        ),
      ),
    );
  }

  /// The one place the theme's brightness is derived from the palette.
  static Brightness brightnessOf(AzamanColors c) =>
      c.isDark ? Brightness.dark : Brightness.light;

  /// The complete M3 [ColorScheme] bridge.
  ///
  /// Material widgets (DatePicker, Tooltip, Stepper, ProgressIndicator, ...)
  /// read roles straight from the `ColorScheme`. Leaving a role unset makes
  /// the framework substitute its own baseline palette (a purple/lavender
  /// default), which is why framework-rendered surfaces used to look foreign
  /// next to Azaman's own palette. Every role below is derived from
  /// [AzamanColors] so no framework colour can leak in.
  ///
  /// Kept in its own method so role coverage can be reviewed (and tested) as
  /// one list rather than being buried in the middle of a ThemeData literal.
  /// `test/theme/theme_provider_test.dart` asserts each of these.
  ///
  /// [brightness] is passed in by [getThemeData] so it matches the ThemeData's
  /// own brightness; when omitted it is derived from [c] via [brightnessOf].
  ///
  /// Built from [ColorScheme.fromSeed] and then overridden, rather than
  /// constructed from the bare `ColorScheme(...)` constructor. The constructor
  /// requires every role by hand: a role Material adds in a future SDK is
  /// silently absent and falls back to Flutter's *baseline* palette (the
  /// purple/lavender defaults this whole method exists to eliminate).
  /// `fromSeed` guarantees a complete, seed-derived scheme, and the
  /// `copyWith` below then pins the roles Azaman owns to real palette values.
  /// Anything Material adds later therefore arrives seed-derived (gold/teal
  /// tonal palette) instead of purple.
  static ColorScheme buildColorScheme(
    AzamanColors c, [
    Brightness? brightness,
  ]) {
    final resolved = brightness ?? brightnessOf(c);

    return ColorScheme.fromSeed(
      seedColor: c.accent,
      brightness: resolved,
    ).copyWith(
      primary: c.accent,
      onPrimary: c.isDark ? Colors.black : Colors.white,
      primaryContainer: c.accentSurface,
      onPrimaryContainer: c.textPrimary,
      inversePrimary: c.accentSecondary,
      secondary: c.accentSecondary,
      onSecondary: c.isDark ? Colors.black : Colors.white,
      secondaryContainer: c.accentSurface,
      onSecondaryContainer: c.textPrimary,
      tertiary: c.accent,
      onTertiary: c.isDark ? Colors.black : Colors.white,
      // NOT `c.danger`: the error ramp is a fixed Material semantic (red
      // across themes). Seeding it from the accent would let a brand change
      // silently repaint every "something went wrong" state.
      error: c.danger,
      onError: Colors.white,
      errorContainer: c.danger.withValues(alpha: 0.16),
      onErrorContainer: c.danger,
      surface: c.surface,
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      surfaceDim: c.background,
      surfaceBright: c.card,
      surfaceContainerLowest: c.background,
      surfaceContainerLow: c.background,
      surfaceContainer: c.softSurface,
      surfaceContainerHigh: c.softSurface,
      surfaceContainerHighest: c.card,
      surfaceTint: c.accent,
      inverseSurface: c.isDark ? Colors.white : Colors.black,
      onInverseSurface: c.isDark ? Colors.black : Colors.white,
      outline: c.border,
      outlineVariant: c.divider,
      shadow: const Color(0xFF000000),
      scrim: const Color(0xFF000000),
    );
  }

  /// Shared baseline every palette starts from. Each case below only has to
  /// declare what actually differs, so renaming or re-tuning a field is a
  /// one-line change instead of a 20-line duplicated literal.
  // UX-CORRECTION §1 (2026-10-04): Light mode previously shipped
  // #FAFAFB background + white surface + white card — three surfaces a
  // hair's width apart, which read as a blank/unfinished page. The
  // palette now encodes a REAL 4-step hierarchy:
  //   background  #F2F3F5  — the page plane (coolest, darkest step)
  //   surface     #FCFCFD  — sheets/glass wells, one step up
  //   card        #FFFFFF  — raised cards, fully separated by contrast
  //   controls    accent + AzElevation shadows — the active step
  // softSurface drops BELOW the background so pressed/inset wells read
  // as recessed, and dividers deepen one notch so hairlines survive on
  // the new background. Dark mode's ramp (000 → 0A0A0A → 161616) is
  // untouched — it already carries the depth Light was missing.
  static const AzamanColors _paletteDefaults = AzamanColors(
    isDark: false,
    name: "Light",
    icon: HugeIconsStroke.sun03,
    background: Color(0xFFF2F3F5),
    surface: Color(0xFFFCFCFD),
    card: Color(0xFFFFFFFF),
    softSurface: Color(0xFFE9EAEE),
    divider: Color(0xFFE0E1E6),
    accent: Color(0xFFB8860B),
    accentSecondary: Color(0xFF8B6914),
    accentSurface: Color(0xFFFDF6E3),
    success: Color(0xFF018C5C),
    danger: Color(0xFFD32C44),
    warning: Color(0xFFC78A00),
    textPrimary: Color(0xFF111827),
    textSecondary: Color(0xFF374151),
    textTertiary: Color(0xFF6B7280),
    glow: Color(0xFFB8860B),
    scaffoldBackground: Color(0xFFF2F3F5),
    border: Color(0xFFDFE0E5),
  );

  static AzamanColors getColors(AzamanTheme theme) {
    switch (theme) {
      case AzamanTheme.light:
        return _paletteDefaults;

      case AzamanTheme.dark:
        // Only the deltas below differ from [_paletteDefaults].
        // V4 redesign (2026-08-15): True black background with
        // teal/emerald primary accent — deliberately NOT the gold-on-black
        // Binance palette. Amber stays as a secondary accent for warmth.
        //   background: #000000 (true black, not dark gray)
        //   accent: #2DD4BF (teal — fresh, modern, distinctly non-Binance)
        //   accentSecondary: #F59E0B (amber — provides warmth without gold-dominance)
        // 3-step elevation ramp: background → surface → card.
        return _paletteDefaults.copyWith(
          isDark: true,
          name: "Dark",
          icon: HugeIconsStroke.moon02,
          background: const Color(0xFF000000),
          surface: const Color(0xFF0A0A0A),
          card: const Color(0xFF161616),
          softSurface: const Color(0xFF0F0F0F),
          divider: const Color(0x12FFFFFF), // white @ 7%
          accent: const Color(0xFF2DD4BF), // teal — primary CTA color
          accentSecondary: const Color(0xFFF59E0B), // amber — warm secondary
          accentSurface: const Color(0x1A2DD4BF), // teal @ 10%
          success: const Color(0xFF34D399),
          danger: const Color(0xFFF87171),
          warning: const Color(0xFFFBBF24),
          textPrimary: Colors.white,
          textSecondary: Colors.white70,
          // Faint, and still readable on the cards: 5:1 and more.
          textTertiary: Colors.white54,
          glow: const Color(0xFF2DD4BF), // luminous teal glow
          scaffoldBackground: const Color(0xFF000000),
          border: const Color(0x14FFFFFF), // white @ 8%
        );
    }
  }
}

// ============================================================
// AZAMAN COLOR SYSTEM
// Every widget in the app should reference these instead of
// hardcoded hex values. This makes theme switching seamless.
// ============================================================
class AzamanColors {
  final bool isDark;
  final String name;
  final IconData icon;

  final Color background;
  final Color surface;
  final Color card;
  final Color softSurface;
  final Color divider;

  final Color accent;
  final Color accentSecondary;
  final Color accentSurface;

  final Color success;
  final Color danger;
  final Color warning;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  final Color glow;

  final Color scaffoldBackground;
  final Color border;

  /// PASS E (gold hierarchy) — the MUTED accent: supporting feature
  /// icons, secondary product accents, and restrained visual details.
  /// Bright [accent] stays reserved for primary actions, selected
  /// navigation, and the single highest-priority interactive accent.
  Color get mutedAccent => accent.withValues(alpha: 0.72);

  const AzamanColors({
    required this.isDark,
    required this.name,
    required this.icon,
    required this.background,
    required this.surface,
    required this.card,
    required this.softSurface,
    required this.divider,
    required this.accent,
    required this.accentSecondary,
    required this.accentSurface,
    required this.success,
    required this.danger,
    required this.warning,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.glow,
    required this.scaffoldBackground,
    required this.border,
  });

  /// Returns a copy with only the supplied fields replaced; every omitted
  /// field keeps its current value. Used by [ThemeProvider.getColors] so each
  /// palette only declares what differs from the shared defaults.
  AzamanColors copyWith({
    bool? isDark,
    String? name,
    IconData? icon,
    Color? background,
    Color? surface,
    Color? card,
    Color? softSurface,
    Color? divider,
    Color? accent,
    Color? accentSecondary,
    Color? accentSurface,
    Color? success,
    Color? danger,
    Color? warning,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? glow,
    Color? scaffoldBackground,
    Color? border,
  }) {
    return AzamanColors(
      isDark: isDark ?? this.isDark,
      name: name ?? this.name,
      icon: icon ?? this.icon,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      card: card ?? this.card,
      softSurface: softSurface ?? this.softSurface,
      divider: divider ?? this.divider,
      accent: accent ?? this.accent,
      accentSecondary: accentSecondary ?? this.accentSecondary,
      accentSurface: accentSurface ?? this.accentSurface,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      warning: warning ?? this.warning,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      glow: glow ?? this.glow,
      scaffoldBackground: scaffoldBackground ?? this.scaffoldBackground,
      border: border ?? this.border,
    );
  }

  // Aliases used by business_reviews_section.dart
  Color get commentPrimary => textPrimary;
  Color get commentSecondary => textSecondary;
  Color get commentTertiary => textTertiary;

  /// TASK-025: ink that stays readable on the active accent. Part of the
  /// accent contract, not an afterthought — gold on white needs dark ink,
  /// indigo on black needs white ink.
  Color get onAccent => isDark ? Colors.black : Colors.white;

  /// TASK-025: the same surface ladder with a different accent family.
  ///
  /// Purely additive: the constructor is untouched, and every non-accent
  /// field (surfaces, semantic colours, text ladder, borders) is carried
  /// over unchanged. Only `accent`, `accentSecondary`, `accentSurface` and
  /// `glow` change — exactly the fields an identity owns.
  /// The brand identity applied to this surface ladder: only the accent
  /// fields move, exactly as [withAccent] does. Used for the card-driven
  /// identity, where the accent is COMPUTED from the applied card rather
  /// than looked up from the retired user-picked accent family.
  AzamanColors withBrand(BrandAccent brand, {BalanceCardVariant? variant}) {
    final paper = PrintTheme(variant).palette;
    final inks = printInks[variant];
    final page = inks == null
        ? background
        : isDark
        ? Color.lerp(const Color(0xff08090c), inks.body, .18)!
        : inks.paper;
    final panel = inks == null
        ? card
        : isDark
        ? Color.lerp(const Color(0xff14161b), inks.ground, .09)!
        : Color.lerp(Colors.white, inks.ground, .12)!;
    Color tint(Color base, double weight, {bool alternate = false}) {
      if (paper == null) return base;
      final dye = alternate
          ? paper.inkAccent
          : (isDark ? paper.bright : paper.mid);
      return Color.lerp(base, dye, weight)!.withValues(alpha: base.a);
    }

    return AzamanColors(
      isDark: isDark,
      name: name,
      icon: icon,
      background: page,
      surface: inks == null ? surface : Color.lerp(page, panel, .7)!,
      card: panel,
      softSurface: inks == null
          ? softSurface
          : Color.lerp(panel, inks.ground, isDark ? .13 : .3)!,
      divider: tint(divider, .18),
      accent: brand.accent,
      accentSecondary: brand.secondary,
      accentSurface: brand.accent.withValues(alpha: 0.10),
      success: success,
      danger: danger,
      warning: warning,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textTertiary: textTertiary,
      glow: brand.accent,
      scaffoldBackground: inks == null ? scaffoldBackground : page,
      border: tint(border, .16),
    );
  }

  AzamanColors withAccent(AzAccent accent) {
    final family =
        AzAccentFamily.all[accent] ?? AzAccentFamily.all[AzAccent.gold]!;
    final nextAccent = family.accentFor(isDark);
    return AzamanColors(
      isDark: isDark,
      name: '$name · ${accent.name}',
      icon: icon,
      background: background,
      surface: surface,
      card: card,
      softSurface: softSurface,
      divider: divider,
      accent: nextAccent,
      accentSecondary: family.secondaryFor(isDark),
      accentSurface: nextAccent.withValues(alpha: 0.10),
      success: success,
      danger: danger,
      warning: warning,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      textTertiary: textTertiary,
      glow: nextAccent,
      scaffoldBackground: scaffoldBackground,
      border: border,
    );
  }
}

// =============================================================================
// RIVERPOD HANDLE  (canonical V2 access path)
//
// Read in NEW code via:
//   final colors = ref.watch(themeProvider).colors;
//   ref.read(themeProvider).setTheme(AzamanTheme.dark);
//
// For granular reads (only repaint when colors change, not theme name etc.):
//   final colors = ref.watch(themeProvider.select((t) => t.colors));
// =============================================================================
final themeProvider = ChangeNotifierProvider<ThemeProvider>((ref) {
  return ThemeProvider();
});
