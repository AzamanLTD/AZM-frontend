// Inside a category the title in the bottom bar opens the same category
// picker as the Marketplace tab. The new category replaces the old one, so
// one step back always returns to the Marketplace.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/marketplace/portholes/porthole_navigation.dart';
import 'package:azaman/marketplace/portholes/porthole_row.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/router/route_depth.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/router/top_route_observer.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';

class _QuietSearch extends BusinessSearchNotifier {
  _QuietSearch() : super(BusinessService());
  @override
  BusinessSearchNotifier newSession() => _QuietSearch();
  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {}
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

final _title = find.byKey(const Key('contextual-nav-title'));
final _back = find.byKey(const Key('contextual-nav-back'));

Future<GoRouter> _pumpShell(
  WidgetTester tester,
  List<int> requestedTabs,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final router = GoRouter(
    observers: [topRouteObserver],
    routes: [
      GoRoute(
        path: '/',
        name: AzRouteNames.home,
        builder: (_, _) => Consumer(
          builder: (context, ref, _) => Scaffold(
            body: const MarketplaceHomeScreen(categoriesInNavigation: true),
            bottomNavigationBar: TextButton(
              onPressed: () => showMarketplaceCategories(context, ref),
              child: const Text('Marketplace tab'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/business/:id',
        name: AzRouteNames.businessProfile,
        builder: (_, _) => const Scaffold(body: Text('A STORE')),
      ),
    ],
  );
  final tracker = RouteDepthTracker(router);
  appShellBus.engage(onTabRequest: requestedTabs.add);
  addTearDown(appShellBus.debugReset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [businessSearchProvider.overrideWith((ref) => _QuietSearch())],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => RouteDepthTrackerHost(
          tracker: tracker,
          child: NavBandChrome(child: child!),
        ),
      ),
    ),
  );
  await _settle(tester);
  return router;
}

Future<void> _choose(WidgetTester tester, String label) async {
  await _settle(tester);
  await tester.tap(
    find.descendant(of: find.byType(PortholeRow), matching: find.text(label)),
  );
  await _settle(tester);
}

void _expectMarketplaceHome(GoRouter router) {
  expect(topRouteObserver.marketLabel, isNull);
  expect(topRouteObserver.marketRoutes, isEmpty);
  expect(find.text('Marketplace tab').hitTestable(), findsOneWidget);
  expect(router.canPop(), isFalse);
}

void main() {
  testWidgets('switching category replaces it and back returns home', (
    tester,
  ) async {
    final tabs = <int>[];
    final router = await _pumpShell(tester, tabs);
    await tester.tap(find.text('Marketplace tab'));
    await _choose(tester, 'Eat');
    expect(topRouteObserver.marketLabel, 'Eat');

    for (final next in ['Stay', 'Fuel', 'Ride', 'Shop']) {
      await tester.tap(_title);
      await _choose(tester, next);
      expect(topRouteObserver.marketLabel, next);
      expect(topRouteObserver.marketRoutes, hasLength(1));
    }
    expect(tabs, everyElement(AppShellBus.marketplaceTab));
    expect(tabs, hasLength(4));

    await tester.tap(_back);
    await _settle(tester);
    _expectMarketplaceHome(router);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('switching from inside a store closes the store too', (
    tester,
  ) async {
    final router = await _pumpShell(tester, []);
    await tester.tap(find.text('Marketplace tab'));
    await _choose(tester, 'Eat');
    router.push('/business/one');
    await _settle(tester);
    expect(find.text('A STORE'), findsOneWidget);
    expect(topRouteObserver.marketLabel, 'Eat');

    await tester.tap(_title);
    await _choose(tester, 'Fuel');
    expect(find.text('A STORE', skipOffstage: false), findsNothing);
    expect(topRouteObserver.marketLabel, 'Fuel');
    expect(topRouteObserver.marketRoutes, hasLength(1));

    await tester.binding.handlePopRoute();
    await _settle(tester);
    _expectMarketplaceHome(router);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('choosing the open category, or nothing, keeps the page', (
    tester,
  ) async {
    final tabs = <int>[];
    await _pumpShell(tester, tabs);
    await tester.tap(find.text('Marketplace tab'));
    await _choose(tester, 'Eat');
    final page = topRouteObserver.marketRoutes.single;

    await tester.tap(_title);
    await _choose(tester, 'Eat');
    expect(topRouteObserver.marketRoutes.single, same(page));

    await tester.tap(_title);
    await _settle(tester);
    await tester.tap(find.byType(CloseButton));
    await _settle(tester);
    expect(topRouteObserver.marketRoutes.single, same(page));
    expect(topRouteObserver.marketLabel, 'Eat');
    expect(tabs, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
