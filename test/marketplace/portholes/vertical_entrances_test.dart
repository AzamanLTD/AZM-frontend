import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:azaman/marketplace/browse/tilted_carousel.dart';
import 'package:azaman/marketplace/portholes/category_art.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/marketplace/portholes/vertical_entrance_chips.dart';
import 'package:azaman/marketplace/portholes/vertical_entrance_hero.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/visual/az_tier.dart';

class _QuietSearch extends BusinessSearchNotifier {
  _QuietSearch() : super(BusinessService());

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {}
}

Future<void> _pumpHome(
  WidgetTester tester, {
  required String? category,
  bool reducedMotion = false,
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  final search = _QuietSearch();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [businessSearchProvider.overrideWith((ref) => search)],
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(360, 800),
          disableAnimations: reducedMotion,
        ),
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: MarketplaceHomeScreen(initialCategory: category),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _pumpHero(
  WidgetTester tester,
  PortholeVertical v,
  AzTier tier, {
  bool dark = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: VerticalEntranceHero(
          vertical: v,
          isDark: dark,
          tier: tier,
          ink: dark ? Colors.white : Colors.black,
          mutedInk: Colors.grey,
        ),
      ),
    ),
  );
}

VerticalBackdropPainter _backdrop(WidgetTester tester, PortholeVertical v) =>
    tester
            .widget<CustomPaint>(
              find.byKey(ValueKey('entrance-backdrop-${v.name}')),
            )
            .painter!
        as VerticalBackdropPainter;

const _withWire = [
  (PortholeVertical.eat, 'FOOD_BEVERAGE'),
  (PortholeVertical.shop, 'RETAIL'),
  (PortholeVertical.stay, 'HOSPITALITY'),
  (PortholeVertical.ride, 'LOGISTICS'),
];

void main() {
  group('entrance in the marketplace shell', () {
    for (final (v, wire) in _withWire) {
      testWidgets(
        '${v.label} keeps both primary actions reachable at 320dp with large type',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 640));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await _pumpHome(tester, category: wire, scale: 1.6);
          final left = find.byKey(const ValueKey('marketplace-places'));
          final right = find.byKey(const ValueKey('marketplace-items'));
          expect(left.hitTestable(), findsOneWidget);
          expect(right.hitTestable(), findsOneWidget);
          expect(tester.getSize(left), tester.getSize(right));
          expect(tester.getSize(left).height, greaterThanOrEqualTo(48));
          expect(tester.takeException(), isNull);
        },
      );
      testWidgets('${v.label} opens with its own hero and search controls', (
        tester,
      ) async {
        await _pumpHome(tester, category: wire);
        final sheet = tester.widget<Material>(
          find.byKey(const ValueKey('marketplace-water-sheet')),
        );
        expect(
          find.byKey(const ValueKey('marketplace-sheet-crest')),
          findsOneWidget,
        );
        expect(sheet.type, MaterialType.transparency);
        expect(sheet.clipBehavior, Clip.none);
        expect(find.byKey(ValueKey('entrance-hero-${v.name}')), findsOneWidget);
        expect(find.byKey(ValueKey('entrance-chips-${v.name}')), findsNothing);
        expect(
          find.byKey(const ValueKey('marketplace-places')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('marketplace-items')), findsOneWidget);
        for (final label in entranceChipLabels(v)) {
          expect(find.text(label), findsNothing);
        }
        expect(find.text(v.label), findsWidgets);
        // The hero replaces the blank story-rail band and the porthole row.
        expect(
          find.byKey(const ValueKey('marketplace_story_rail_extent')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('marketplace-portholes')),
          findsNothing,
        );
        // The hero sits directly under the header, above the search field.
        final hero = tester.getRect(
          find.byKey(ValueKey('entrance-hero-${v.name}')),
        );
        final search = tester.getRect(
          find.byKey(const ValueKey('marketplace-top-search-box')),
        );
        // In Eat and Shop the drawn banner is as tall as the turning pictures
        // that take its place on the other side.
        expect(
          hero.height,
          v == PortholeVertical.eat || v == PortholeVertical.shop
              ? kTiltedCarouselHeight
              : kEntranceHeroHeight,
        );
        expect(search.top, greaterThanOrEqualTo(hero.bottom));
        final actions = tester.getRect(
          find.byKey(const ValueKey('marketplace-places-items')),
        );
        expect(actions.top - hero.bottom, inInclusiveRange(0, 24));
        expect(actions.height, greaterThanOrEqualTo(48));
        expect(search.top, greaterThanOrEqualTo(actions.bottom));
      });

      testWidgets('${v.label} chips are 48 dp, selectable and announced', (
        tester,
      ) async {
        await _pumpHome(tester, category: wire);
        if (v == PortholeVertical.ride) {
          expect(find.text('From'), findsOneWidget);
          expect(find.text('To'), findsOneWidget);
          expect(
            tester
                .getSize(
                  find.byKey(const ValueKey('marketplace-top-search-box')),
                )
                .height,
            greaterThanOrEqualTo(48),
          );
        }
        // The reusable control is no longer part of any category home.
        var sort = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, update) => VerticalEntranceChips(
                  vertical: v,
                  selected: sort,
                  ink: Colors.black,
                  isDark: false,
                  onSelected: (index) => update(() => sort = index),
                ),
              ),
            ),
          ),
        );
        final second = find.byKey(ValueKey('entrance-chip-${v.name}-1'));
        expect(tester.getSize(second).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(second).width, greaterThanOrEqualTo(48));
        final handle = tester.ensureSemantics();
        expect(
          tester.getSemantics(second),
          matchesSemantics(
            label: entranceChipLabels(v)[1],
            isButton: true,
            hasTapAction: true,
            isSelected: false,
            hasSelectedState: true,
            hasEnabledState: false,
          ),
        );
        await tester.tap(second);
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          tester.getSemantics(second),
          matchesSemantics(
            label: entranceChipLabels(v)[1],
            isButton: true,
            hasTapAction: true,
            isSelected: true,
            hasSelectedState: true,
            hasEnabledState: false,
          ),
        );
        handle.dispose();
      });
    }

    testWidgets('travel entrances expose the next action', (tester) async {
      await _pumpHome(tester, category: 'LOGISTICS');
      expect(find.text('Find trips'), findsOneWidget);
      expect(
        tester.getSize(find.widgetWithText(TextButton, 'Find trips')).height,
        greaterThanOrEqualTo(48),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpHome(tester, category: 'HOSPITALITY');
      expect(find.text('Browse rooms and events'), findsOneWidget);
      await tester.tap(find.text('Browse rooms and events'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('entrance-hero-stay')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final home in [false, true]) {
      testWidgets(
        'Stay exposes the full rooms and events action at 320px, category home $home',
        (tester) async {
          await tester.binding.setSurfaceSize(const Size(320, 568));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          var taps = 0;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(320, 568),
                    textScaler: TextScaler.linear(2),
                  ),
                  child: VerticalEntranceHero(
                    vertical: PortholeVertical.stay,
                    categoryHome: home,
                    isDark: false,
                    tier: AzTier.still,
                    ink: Colors.black,
                    mutedInk: Colors.grey,
                    onExplore: () => taps++,
                  ),
                ),
              ),
            ),
          );
          final label = find.text('Browse rooms and events');
          final action = find.ancestor(
            of: label,
            matching: find.byType(TextButton),
          );
          expect(action.hitTestable(), findsOneWidget);
          final bounds = tester.getRect(action);
          expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
          expect(bounds.contains(tester.getCenter(label)), isTrue);
          expect(
            tester.getRect(label).width,
            lessThanOrEqualTo(bounds.width + .1),
          );
          await tester.tap(label);
          expect(taps, 1);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('the bare marketplace has no entrance hero', (tester) async {
      await _pumpHome(tester, category: null);
      expect(find.byType(VerticalEntranceHero), findsNothing);
      expect(
        find.byKey(const ValueKey('marketplace_story_rail_extent')),
        findsOneWidget,
      );
    });

    testWidgets('the hotel launcher wire opens the Stay entrance', (
      tester,
    ) async {
      await _pumpHome(tester, category: 'REAL_ESTATE');
      expect(find.byKey(const ValueKey('entrance-hero-stay')), findsOneWidget);
    });

    testWidgets('reduced motion gives Still: the backdrop has no clock', (
      tester,
    ) async {
      await _pumpHome(tester, category: 'LOGISTICS', reducedMotion: true);
      expect(find.byType(CategoryArt), findsOneWidget);
      final art = find.byType(CategoryArt);
      final before = tester.getRect(art);
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getRect(art), before);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('hero tiers', () {
    for (final v in PortholeVertical.values) {
      testWidgets(
        '${v.label}: Full moves, Lite moves slower, Still is static',
        (tester) async {
          await _pumpHero(tester, v, AzTier.full);
          await tester.pump(const Duration(milliseconds: 1000));
          final full = _backdrop(tester, v).clock!.value;
          expect(full, greaterThan(0));

          await _pumpHero(tester, v, AzTier.lite);
          await tester.pump(const Duration(milliseconds: 1000));
          final liteClock = _backdrop(tester, v).clock!.value;
          // Lite steps at 6 frames a second.
          expect((liteClock * 6) % 1, closeTo(0, 1e-9));
          expect(liteClock, greaterThan(0));

          await _pumpHero(tester, v, AzTier.still);
          await tester.pump(const Duration(milliseconds: 1000));
          expect(_backdrop(tester, v).clock, isNull);
          // Still schedules no frames at all.
          expect(tester.hasRunningAnimations, isFalse);
          expect(tester.binding.hasScheduledFrame, isFalse);
        },
      );

      testWidgets('${v.label}: dark and light both paint', (tester) async {
        await _pumpHero(tester, v, AzTier.still, dark: true);
        expect(tester.takeException(), isNull);
        await _pumpHero(tester, v, AzTier.still);
        expect(tester.takeException(), isNull);
        expect(find.byKey(ValueKey('entrance-hero-${v.name}')), findsOneWidget);
      });
    }

    testWidgets('the hero is one labelled header for screen readers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpHero(tester, PortholeVertical.stay, AzTier.still);
      expect(
        find.bySemanticsLabel('Stay. Hotels, rooms and events'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('fuel entrance', () {
    testWidgets('keeps the honest not-open state and shows a dash', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FuelEntranceScreen(isDark: false, tier: AzTier.still),
        ),
      );
      expect(find.byKey(const ValueKey('entrance-hero-fuel')), findsOneWidget);
      expect(find.textContaining('not open yet'), findsOneWidget);
      expect(find.text('Each station says its own prices.'), findsOneWidget);
      // Nothing that looks like a price or a zero.
      expect(find.textContaining('GH'), findsNothing);
      expect(find.text('0'), findsNothing);
      expect(entranceChipLabels(PortholeVertical.fuel), isEmpty);
    });

    testWidgets('back is a 48 dp target', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: FuelEntranceScreen(isDark: true, tier: AzTier.full),
        ),
      );
      final back = find.bySemanticsLabel('Back to the marketplace');
      expect(back, findsOneWidget);
      expect(tester.getSize(find.byType(IconButton)).height, 48);
      await tester.pump(const Duration(milliseconds: 500));
    });
  });
}
