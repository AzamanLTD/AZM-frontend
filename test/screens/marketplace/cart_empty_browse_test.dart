import 'package:azaman/router/route_registry.dart';
import 'package:azaman/router/top_route_observer.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';
import 'package:azaman/widgets/marketplace/store_bag_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _browse = ValueKey('cart-browse-marketplace');

Future<GoRouter> _open(
  WidgetTester t,
  String location, {
  bool bag = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(360, 720);
  addTearDown(t.view.reset);
  Widget page(BuildContext context, String title) => Scaffold(
    body: TextButton(
      onPressed: () => openStoreBag(context),
      child: Text(title),
    ),
  );
  final router = GoRouter(
    initialLocation: location,
    observers: [topRouteObserver],
    routes: [
      GoRoute(
        path: AzRoutes.shell,
        builder: (context, _) => page(context, 'Shell'),
      ),
      GoRoute(path: '/store', builder: (context, _) => page(context, 'Store')),
      GoRoute(
        path: AzRoutes.businessMarketHome,
        builder: (context, state) => page(
          context,
          state.uri.queryParameters['category'] ?? 'Marketplace',
        ),
      ),
      GoRoute(
        path: AzRoutes.cart,
        builder: (_, _) => const CartScreen.external(),
      ),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    ProviderScope(child: MaterialApp.router(routerConfig: router)),
  );
  await t.pumpAndSettle();
  if (bag) {
    await t.tap(find.byType(TextButton));
  } else if (location != AzRoutes.cart) {
    router.push<void>(AzRoutes.cart);
  }
  await t.pumpAndSettle();
  expect(find.text('Browse marketplace'), findsOneWidget);
  expect(t.getSize(find.byKey(_browse)).height, greaterThanOrEqualTo(48));
  return router;
}

void main() {
  setUp(() {
    appShellBus.debugReset();
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(appShellBus.debugReset);

  testWidgets(
    'a direct cart link opens marketplace without an empty cart underneath',
    (t) async {
      final router = await _open(t, AzRoutes.cart);
      await t.tap(find.byKey(_browse));
      await t.pumpAndSettle();
      expect(find.text('Marketplace'), findsOneWidget);
      expect(router.canPop(), isFalse);
    },
  );

  for (final bag in [false, true]) {
    testWidgets(
      'returns to the existing category without resetting it, bag $bag',
      (t) async {
        final router = await _open(
          t,
          AzRoutes.businessMarket(category: 'RETAIL'),
          bag: bag,
        );
        await t.tap(find.byKey(_browse));
        await t.pumpAndSettle();
        expect(find.text('RETAIL'), findsOneWidget);
        expect(router.canPop(), isFalse);
      },
    );

    testWidgets(
      'returns to the mounted shell and selects Marketplace only once, bag $bag',
      (t) async {
        final requested = <int>[];
        appShellBus.engage(onTabRequest: requested.add);
        final router = await _open(t, AzRoutes.shell, bag: bag);
        final browse = t.widget<FilledButton>(find.byKey(_browse)).onPressed!;
        browse();
        browse();
        await t.pumpAndSettle();
        expect(requested, [AppShellBus.marketplaceTab]);
        expect(find.text('Shell'), findsOneWidget);
        expect(router.canPop(), isFalse);
      },
    );

    testWidgets(
      'two quick taps leave one marketplace, back returns to the store, bag $bag',
      (t) async {
        final router = await _open(t, '/store', bag: bag);
        final browse = t.widget<FilledButton>(find.byKey(_browse)).onPressed!;
        browse();
        browse();
        await t.pumpAndSettle();
        expect(find.text('Marketplace'), findsOneWidget);
        router.pop();
        await t.pumpAndSettle();
        expect(find.text('Store'), findsOneWidget);
        expect(router.canPop(), isFalse);
      },
    );
  }
}
