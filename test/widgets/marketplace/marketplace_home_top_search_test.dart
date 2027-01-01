// =============================================================================
// AZAMAN — MARKETPLACE HOME: top search + two-tone (owner brief, Dec 2026)
//
// Pins the redesigned top of the Marketplace screen:
//   • a bold "Marketplace" title with ONE clean rounded search field under
//     it, at the top of the screen (above stories, the category controls
//     and the results)
//   • the field drives the AUTHORITATIVE marketplace search provider:
//     typing runs the live (debounced) search, the search key commits at
//     once (recent searches recorded) with the selected category kept,
//     and the clear control empties both the field and the results query
//   • two-tone, as on Home: the upper panel follows the MODE, the rest of
//     the screen follows the chosen CARD COLOUR (homeLowerFill), and the
//     result cards take the lower area's colours
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:azaman/widgets/stories/story_rail_collapse.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/marketplace_search_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/glass/az_glass_surface.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/marketplace/business_grid_card.dart';

const _kitchen = BusinessProfile(
  id: 'bp-1',
  bizId: 'BIZ-1',
  businessName: 'Palm Court Kitchen',
  category: 'FOOD_BEVERAGE',
  isVerified: true,
  isSuspended: false,
  kybStatus: 'VERIFIED',
  totalEscrows: 0,
  completedEscrows: 0,
  userId: 1,
  totalVolume: 0,
  averageRating: 0,
  username: 'palm-court',
);

/// Records every search the screen runs and answers with one business.
class _RecordingSearch extends BusinessSearchNotifier {
  _RecordingSearch() : super(BusinessService());

  final calls = <(String, String?)>[];

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {
    calls.add((query, category));
    state = BusinessSearchState(
      results: const [_kitchen],
      query: query,
      category: category,
    );
  }

  @override
  Future<void> loadMore() async {}
}

class _NoopFollowing extends FollowingListNotifier {
  _NoopFollowing(super.api);
  @override
  Future<void> load() async {}
}

class _NoopAds extends AdFeedNotifier {
  _NoopAds(super.api);
  @override
  Future<void> load() async {}
}

Future<ThemeProvider> _theme({
  required bool dark,
  BalanceCardVariant variant = BalanceCardVariant.blue,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  final p = ThemeProvider();
  var guard = 0;
  while (!p.isLoaded && guard++ < 100) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  await p.setCardVariant(variant);
  return p;
}

Future<_RecordingSearch> _pump(
  WidgetTester tester, {
  ThemeProvider? theme,
  String? initialCategory,
  Size size = const Size(390, 844),
  double textScale = 1.0,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final themeProv =
      theme ?? (await tester.runAsync(() => _theme(dark: false)))!;
  final search = _RecordingSearch();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        businessSearchProvider.overrideWith((ref) => search),
        followingListProvider.overrideWith(
          (ref) => _NoopFollowing(ref.watch(apiClientProvider)),
        ),
        adFeedProvider.overrideWith(
          (ref) => _NoopAds(ref.watch(apiClientProvider)),
        ),
        themeProvider.overrideWith((ref) => themeProv),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: MarketplaceHomeScreen(initialCategory: initialCategory),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  return search;
}

ProviderContainer _container(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(MarketplaceHomeScreen)),
);

/// testWidgets, plus a clean teardown: the result list's entrance
/// animations leave zero-length timers that must run before the test ends.
void _testScreen(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('top search', () {
    // M2: the open story row is the row directly under the title row at
    // every phone size and at large text; the search field is pushed below.
    for (final c in <(String, Size, double)>[
      ('360x640', const Size(360, 640), 1.0),
      ('390x844', const Size(390, 844), 1.0),
      ('412x915', const Size(412, 915), 1.0),
      ('390x844 large text', const Size(390, 844), 2.0),
    ]) {
      _testScreen(
        'the story row opens directly under the title row at ${c.$1}',
        (tester) async {
          await _pump(tester, size: c.$2, textScale: c.$3);
          final title = tester.getRect(
            find.byKey(const ValueKey('marketplace-title')),
          );
          final rail = tester.getRect(
            find.byKey(const ValueKey('marketplace_story_rail_extent')),
          );
          final field = tester.getRect(
            find.byKey(const ValueKey('marketplace-top-search-box')),
          );
          expect(rail.height, closeTo(StoryRailCollapse.extentPx, 0.5));
          expect(rail.top, greaterThanOrEqualTo(title.bottom - 1));
          expect(field.top, greaterThanOrEqualTo(rail.bottom - 1));
          expect(tester.takeException(), isNull);
        },
      );
    }

    _testScreen(
      'a bold title, the story row and one clean search field sit at the '
      'TOP, above the category controls and the results',
      (tester) async {
        await _pump(tester);

        final title = find.byKey(const ValueKey('marketplace-title'));
        final field = find.byKey(const ValueKey('marketplace-top-search'));
        expect(title, findsOneWidget);
        expect(find.text('Marketplace'), findsOneWidget);
        expect(field, findsOneWidget);
        expect(find.text('Search shops, food and stays'), findsOneWidget);

        final titleStyle = tester.widget<Text>(title).style!;
        expect(titleStyle.fontWeight, FontWeight.w800);

        final fieldRect = tester.getRect(field);
        expect(fieldRect.top, greaterThan(tester.getRect(title).bottom - 1));
        // M2: the open story row is the row directly under the title row
        // (the collapsed stories' place); the search field sits below it.
        final rail = tester.getRect(
          find.byKey(const ValueKey('marketplace_story_rail_extent')),
        );
        expect(rail.top, greaterThan(tester.getRect(title).bottom - 1));
        expect(fieldRect.top, greaterThan(rail.bottom - 1));
        expect(
          fieldRect.bottom,
          lessThan(
            tester
                .getRect(find.byKey(const ValueKey('marketplace-control-row')))
                .top,
          ),
        );
        expect(
          fieldRect.bottom,
          lessThan(tester.getRect(find.byType(BusinessGridCard).first).top),
        );

        // A full stadium pill on the glass layer, about 52dp tall, with no
        // cast shadow and no outline border on the field.
        final boxFinder = find.byKey(
          const ValueKey('marketplace-top-search-box'),
        );
        final glass = tester.widget<AzGlassSurface>(boxFinder);
        final boxRect = tester.getRect(boxFinder);
        expect(boxRect.height, closeTo(52, 0.5));
        expect(glass.borderRadius.topLeft.x, closeTo(boxRect.height / 2, 0.5));
        expect(glass.borderRadius.bottomRight.x, glass.borderRadius.topLeft.x);
        expect(glass.castShadow, isFalse);
        final input = tester.widget<TextField>(field).decoration!;
        expect(input.border, InputBorder.none);
        expect(input.enabledBorder, InputBorder.none);
        expect(input.focusedBorder, InputBorder.none);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('marketplace-top-search-box')),
            matching: find.byIcon(HugeIconsStroke.search01),
          ),
          findsOneWidget,
        );
      },
    );

    _testScreen('typing drives the AUTHORITATIVE provider and runs the live '
        'search after the debounce', (tester) async {
      final search = await _pump(tester);
      search.calls.clear();

      await tester.enterText(
        find.byKey(const ValueKey('marketplace-top-search')),
        'jollof',
      );
      expect(_container(tester).read(marketplaceSearchProvider).text, 'jollof');
      expect(search.calls, isEmpty, reason: 'debounced, not per keystroke');

      await tester.pump(const Duration(milliseconds: 450));
      expect(search.calls, [('jollof', null)]);
    });

    _testScreen('a store filter never triggers a wider search underneath', (
      tester,
    ) async {
      final search = await _pump(tester, initialCategory: 'FOOD_BEVERAGE');
      search.calls.clear();
      final scope = _container(tester).read(marketplaceSearchProvider.notifier);
      final route = Object();
      scope.changed('waakye');
      scope.enterStore(route, wire: 'FOOD_BEVERAGE', bizId: 'A');
      scope.changed('extra pepper');
      await tester.pump(const Duration(milliseconds: 450));
      expect(search.calls, isEmpty);
      scope.leaveStore(route);
      await tester.pump(const Duration(milliseconds: 450));
      expect(search.calls, [('waakye', 'FOOD_BEVERAGE')]);
    });

    _testScreen('the search key commits at once, records the recent search '
        'and keeps the selected category', (tester) async {
      final search = await _pump(tester, initialCategory: 'FOOD_BEVERAGE');
      search.calls.clear();

      await tester.enterText(
        find.byKey(const ValueKey('marketplace-top-search')),
        'waakye',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(search.calls, [('waakye', 'FOOD_BEVERAGE')]);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      expect(
        _container(tester).read(marketplaceSearchProvider).recent,
        contains('waakye'),
      );

      // The pending debounce was cancelled: no second, duplicate search.
      await tester.pump(const Duration(milliseconds: 450));
      expect(search.calls, hasLength(1));
    });

    _testScreen('the clear control empties the field and the provider and '
        're-runs the unfiltered search', (tester) async {
      final search = await _pump(tester);
      final field = find.byKey(const ValueKey('marketplace-top-search'));

      expect(
        find.byKey(const ValueKey('marketplace-top-search-clear')),
        findsNothing,
        reason: 'no clear control on an empty field',
      );
      await tester.enterText(field, 'kenkey');
      await tester.pump();
      search.calls.clear();

      await tester.tap(
        find.byKey(const ValueKey('marketplace-top-search-clear')),
      );
      await tester.pump();

      expect(_container(tester).read(marketplaceSearchProvider).text, isEmpty);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(search.calls, [('', null)]);
      await tester.pump(const Duration(milliseconds: 450));
    });

    _testScreen('a clear from elsewhere (the provider) empties the field', (
      tester,
    ) async {
      await _pump(tester);
      final field = find.byKey(const ValueKey('marketplace-top-search'));
      await tester.enterText(field, 'barber');
      await tester.pump();

      _container(tester).read(marketplaceSearchProvider.notifier).clear();
      await tester.pump();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      await tester.pump(const Duration(milliseconds: 450));
    });
  });

  group('two-tone', () {
    for (final dark in const [false, true]) {
      for (final variant in const [
        BalanceCardVariant.blue,
        BalanceCardVariant.green,
        BalanceCardVariant.red,
      ]) {
        final mode = dark ? 'dark' : 'light';
        _testScreen('$mode · ${variant.name}: upper panel follows the mode, '
            'the rest follows the card colour', (tester) async {
          final theme = (await tester.runAsync(
            () => _theme(dark: dark, variant: variant),
          ))!;
          await _pump(tester, theme: theme);

          final upper = tester.widget<ColoredBox>(
            find.byKey(const ValueKey('marketplace-upper-panel')),
          );
          expect(upper.color, homePanelFill(dark));

          final scaffold = tester.widget<Scaffold>(
            find.byKey(const ValueKey('marketplace-two-tone')),
          );
          expect(scaffold.backgroundColor, homeLowerFill(dark, variant));

          // The lower area publishes the card-variant colours. Place cards
          // sit directly on it (no card fill of their own), so they always
          // follow the mode and card variant.
          final lower = tester.widget<HomePanelScope>(
            find.byKey(const ValueKey('marketplace-lower-area')),
          );
          final expected = homeLowerColors(theme);
          expect(lower.colors.background, expected.background);
          expect(lower.colors.card, expected.card);
          expect(lower.colors.textPrimary, expected.textPrimary);
          final surface = tester.widget<DecoratedBox>(
            find.byKey(const ValueKey('business-grid-surface-BIZ-1')),
          );
          expect(
            (surface.decoration as BoxDecoration).color,
            Colors.transparent,
          );
        });
      }
    }

    _testScreen('changing the card colour re-tones the lower area live', (
      tester,
    ) async {
      final theme = (await tester.runAsync(() => _theme(dark: false)))!;
      await _pump(tester, theme: theme);
      expect(
        tester
            .widget<Scaffold>(
              find.byKey(const ValueKey('marketplace-two-tone')),
            )
            .backgroundColor,
        homeLowerFill(false, BalanceCardVariant.blue),
      );

      await tester.runAsync(
        () => theme.setCardVariant(BalanceCardVariant.plum),
      );
      await tester.pump();
      expect(
        tester
            .widget<Scaffold>(
              find.byKey(const ValueKey('marketplace-two-tone')),
            )
            .backgroundColor,
        homeLowerFill(false, BalanceCardVariant.plum),
      );
    });
  });
}
