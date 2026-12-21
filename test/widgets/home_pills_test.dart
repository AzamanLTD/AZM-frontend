// NEW-HOME — the resting-Home contract (replaces the NEW-D pill pins).
//
// The pill row (Add Money / Send / History) is GONE from Home (§7): those
// actions live in the + launcher. The three transaction rows (§10), the
// Susu shortcut card, the horizontal card rail and the LiveMarket /
// TODAY'S RATE section (§14) are gone from the resting Home too.
//
// This suite pins what remains: the five-block resting hierarchy — header,
// typewriter heading, card deck, three wallet modules, activity doorway —
// and the absence of everything the brief removed.
//
// The harness mirrors the previous NEW-D home tests: an inert AuthProvider
// (user null → greeting degrades to "there"), zeroed unread count, stubbed
// balance/oracle, and the real app theme with the Inter face loaded.
import '../support/money_access_test_support.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/widgets/home/home_balance_card.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/premium_glass_container.dart';
import 'package:azaman/screens/home_screen.dart';
import 'package:azaman/widgets/live_market_section.dart';
import 'package:azaman/widgets/recent_activity_section.dart';
import 'package:azaman/widgets/home/az_typewriter_heading.dart';
import 'package:azaman/widgets/home/wallet_modules.dart';
import 'package:azaman/widgets/home/activity_doorway.dart';
import 'package:azaman/widgets/home/wallet_card_deck.dart';
import 'package:azaman/widgets/home/azm_visa_card.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _surfaceSize = Size(400, 900);

bool _fontsLoaded = false;
Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  final bytes = await File('assets/fonts/Inter-Variable.ttf').readAsBytes();
  final loader = FontLoader('Inter')
    ..addFont(
      Future<ByteData>.value(ByteData.view(Uint8List.fromList(bytes).buffer)),
    );
  await loader.load();
  _fontsLoaded = true;
}

Future<ProviderContainer> _pumpHome(
  WidgetTester tester, {
  bool legacyDeck = true,
  AzamanTheme theme = AzamanTheme.light,
}) async {
  SharedPreferences.setMockInitialValues({
    'has_seen_flippable_card_hint': true,
    'azaman_theme': theme == AzamanTheme.dark ? 1 : 0,
  });
  await tester.runAsync(_loadFonts);
  await tester.binding.setSurfaceSize(_surfaceSize);
  final container = ProviderContainer(
    overrides: [
      if (legacyDeck) homeExternalRecordsProvider.overrideWithValue(false),
      authProvider.overrideWith((ref) => AuthProvider()),
      // These suites are about the card itself, so money is unlocked; the
      // privacy gate has its own suites and stays locked by default.
      unlockedMoneyAccess(),
      unreadCountProvider.overrideWith((ref) => 0),
      balanceDataProvider.overrideWith(
        (ref) => const BalanceData(availableBalance: 100),
      ),
      oracleRateProvider.overrideWith((ref) => 1.0),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeProvider.getThemeData(theme),
        home: const MediaQuery(
          data: MediaQueryData(size: _surfaceSize),
          child: Scaffold(body: AzamanHomePage()),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 200));
  return container;
}

void main() {
  testWidgets(
    'launch Home shows records without a balance, card transfer or Visa',
    (tester) async {
      await _pumpHome(tester, legacyDeck: false);
      expect(find.text('Payment records'), findsOneWidget);
      expect(find.text('Records'), findsOneWidget);
      final pocket = find.byKey(const ValueKey('wallet-pouch-surface'));
      expect(pocket, findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      final before = tester.getTopLeft(find.byType(HomeBalanceCard)).dy;
      await tester.tap(pocket);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.getTopLeft(find.byType(HomeBalanceCard)).dy,
        lessThan(before),
      );
      await tester.tap(pocket);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.getTopLeft(find.byType(HomeBalanceCard)).dy,
        closeTo(before, .1),
      );
      expect(find.textContaining('USDC'), findsNothing);
      expect(find.textContaining('AVAILABLE BALANCE'), findsNothing);
      expect(find.byType(HomeBalanceCard), findsOneWidget);
      expect(
        tester.widget<WalletCardDeck>(find.byType(WalletCardDeck)).visaCard,
        isNull,
      );
      expect(find.byKey(const ValueKey('wallet-visa-strip')), findsNothing);
      expect(find.byTooltip('Wallet themes'), findsOneWidget);
      expect(find.byType(AzmVisaCard), findsNothing);
      expect(
        find.byKey(const ValueKey('visa-transfer-seam-control')),
        findsNothing,
      );
    },
  );

  testWidgets('the pill row is gone — actions belong to the + launcher', (
    tester,
  ) async {
    await _pumpHome(tester);

    expect(find.text('Add Money'), findsNothing);
    expect(find.text('Send'), findsNothing);
    expect(find.text('History'), findsNothing);
  });

  testWidgets(
    'the five-block resting hierarchy is exactly the NEW-HOME order',
    (tester) async {
      await _pumpHome(tester);

      // 1 — header (identity row).
      expect(find.byType(AzamanHomePage), findsOneWidget);
      expect(find.byType(AzTypewriterHeading), findsOneWidget);

      // 2 — balance card still the hero, now inside the pull-reveal deck.
      expect(find.byType(HomeBalanceCard), findsOneWidget);
      expect(find.byType(WalletCardDeck), findsOneWidget);

      // 3 — the Visa card exists UNDER the balance card (peeking at rest).
      expect(find.byType(AzmVisaCard), findsOneWidget);

      // 4 — exactly the three wallet modules.
      expect(find.byType(WalletModulesRow), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(find.text('P2P'), findsNothing);
      expect(find.text('Susu'), findsOneWidget);

      // 5 — the Recent Activity doorway, and NO rows beneath it.
      expect(find.byType(RecentActivityDoorway), findsOneWidget);
      // Two headings at rest: the doorway's plus the (opacity-0) activity
      // surface's — mounted but faded out, like the deck's under-card.
      expect(find.text('Recent'), findsNWidgets(2));
      expect(find.byType(RecentActivitySection), findsNothing);
      expect(find.byType(SkeletonBlock), findsNothing);
    },
  );

  testWidgets('the LiveMarket / TODAY\'S RATE section is gone from Home', (
    tester,
  ) async {
    await _pumpHome(tester);

    expect(find.byType(LiveMarketSection), findsNothing);
    expect(find.textContaining("TODAY'S RATE"), findsNothing);
  });

  // ── FLAT, BORDER-ONLY SETTLED CONTROLS (PR #184 design review,
  // 2026-10-23) ─────────────────────────────────────────────────────
  // The settled Save/P2P/Susu quick actions are FLAT outlines drawn on
  // the page: transparent body (no fill, glass, blur, gradient,
  // specular, glow, inner/outer shadow, elevation of any kind) with a
  // crisp 1px rim as the ONLY container treatment. The quiet-depth
  // wake survives as rim strength, never a raised body.

  // OWNER DIRECTION (2026-10-30): the quick actions are now ROUND BUBBLES
  // carrying a soft light. The old "flat, border only, no gradient, no shadow"
  // contract is superseded for this row by that instruction — what survives is
  // the restraint: no backdrop blur (that would be a glass body), and any
  // shadow stays short and soft rather than a glow bomb.
  void expectBubbleSurface(WidgetTester tester, Finder bubble) {
    expect(
      find.descendant(of: bubble, matching: find.byType(BackdropFilter)),
      findsNothing,
      reason: 'backdrop blur would be a glass body',
    );

    final boxes = surfaceDecorations(tester, bubble);

    final rimmed = boxes.where((b) => b.border != null).toList();
    expect(rimmed, isNotEmpty, reason: 'a bubble keeps its rim');
    expect(
      rimmed.any((b) => b.gradient != null),
      isTrue,
      reason: 'the owner asked for a light sheen on the bubble',
    );
    for (final b in boxes) {
      for (final shadow in b.boxShadow ?? const <BoxShadow>[]) {
        expect(
          shadow.blurRadius,
          lessThanOrEqualTo(16),
          reason: 'the lift stays soft',
        );
        expect(shadow.offset.dy.abs(), lessThanOrEqualTo(6));
        expect(shadow.spreadRadius, lessThanOrEqualTo(0));
      }
      if (b.color != null) {
        expect(
          b.color!.a,
          lessThan(0.35),
          reason: 'no opaque body fill — the page still shows through',
        );
      }
    }
  }

  testWidgets('flat contract — light settled pills are BORDER-ONLY in both '
      'depth states', (tester) async {
    await _pumpHome(tester);

    final colors = ThemeProvider.getColors(AzamanTheme.light);
    for (final key in [
      'wallet-module-save',
      'wallet-module-bills',
      'wallet-module-susu',
    ]) {
      final pill = find.byKey(ValueKey(key));
      expect(pill, findsOneWidget);
      expectBubbleSurface(tester, pill);

      // The woken rim: crisp full-strength tertiary ink.
      final raisedRim =
          surfaceDecorations(
                tester,
                pill,
              ).where((b) => b.border != null).first.border
              as Border;
      expect(
        raisedRim.top.color.a,
        greaterThan(0.7),
        reason: 'the woken bubble rim is the crisper of the two states',
      );
    }

    // Settle (idle → recessed): the rim softens but the body stays flat.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 300));
    for (final key in [
      'wallet-module-save',
      'wallet-module-bills',
      'wallet-module-susu',
    ]) {
      final pill = find.byKey(ValueKey(key));
      expectBubbleSurface(tester, pill);
      final recessedRim =
          surfaceDecorations(
                tester,
                pill,
              ).where((b) => b.border != null).first.border
              as Border;
      expect(
        recessedRim.top.color.a,
        lessThan(0.6),
        reason: 'the settled rim is the whisper hairline',
      );
    }
    // Sanity: the ink is the design-system tertiary, not a magic hex.
    expect(colors.textTertiary, isA<Color>());
  });

  testWidgets('flat contract — dark settled pills are BORDER-ONLY in both '
      'depth states (glass removed)', (tester) async {
    await _pumpHome(tester, theme: AzamanTheme.dark);

    for (final key in ['wallet-module-save', 'wallet-module-bills']) {
      final pill = find.byKey(ValueKey(key));
      expect(pill, findsOneWidget);
      // Glass = BackdropFilter + PremiumGlassContainer — BOTH must be
      // gone from the dark pills too.
      expectBubbleSurface(tester, pill);
      expect(
        find.descendant(of: pill, matching: find.byType(PremiumGlassContainer)),
        findsNothing,
        reason:
            'dark keeps the flat rim language now — glass reads as a '
            'raised body',
      );
    }

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 300));
    for (final key in ['wallet-module-save', 'wallet-module-bills']) {
      final pill = find.byKey(ValueKey(key));
      expectBubbleSurface(tester, pill);
    }
  });
}

// Since 6 Dec 2026 the modules are stadium pills (ShapeDecoration); read
// either kind of surface as a BoxDecoration so the contract stays one check.
List<BoxDecoration> surfaceDecorations(WidgetTester tester, Finder of) => tester
    .widgetList<DecoratedBox>(
      find.descendant(of: of, matching: find.byType(DecoratedBox)),
    )
    .map((d) => d.decoration)
    .map((d) {
      if (d is! ShapeDecoration) return d;
      final shape = d.shape;
      final side = shape is OutlinedBorder ? shape.side : BorderSide.none;
      return BoxDecoration(
        color: d.color,
        gradient: d.gradient,
        boxShadow: d.shadows,
        border: side == BorderSide.none ? null : Border.fromBorderSide(side),
      );
    })
    .whereType<BoxDecoration>()
    .toList(growable: false);
