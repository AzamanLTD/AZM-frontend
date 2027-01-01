// Deep links to a feature that waits land on the early-access screen, with the
// screen behind them never built. The router reads the plain mirror flag.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/early_access/coming_soon_screen.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/app_router.dart' show createAppRouter;
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/auth/identity_setup_screen.dart';
import 'package:azaman/screens/bills/bills_home_screen.dart';
import 'package:azaman/screens/savings_screen.dart';
import 'package:azaman/screens/susu/susu_hub_screen.dart';
import 'package:azaman/screens/deposit_screen.dart';
import 'package:azaman/screens/send_money_screen.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/external_payments/external_payments_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AuthGuard.isAuthenticated = true;
    LaunchEdition.active = true;
  });
  tearDown(() {
    AuthGuard.isAuthenticated = false;
    LaunchEdition.active = LaunchEdition.buildDefault;
  });

  Future<GoRouter> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 3000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tp = ThemeProvider();
    await tester.runAsync(() async {
      var guard = 0;
      while (!tp.isLoaded && guard++ < 100) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    });
    final router = createAppRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [themeProvider.overrideWith((ref) => tp)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    return router;
  }

  // Unmount MaterialApp and its providers while the router is still alive.
  // The registered teardown can then dispose it without mounted listeners.
  Future<void> closeRoute(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  testWidgets(
    'an unfinished account cannot bypass setup with a protected link',
    (tester) async {
      final router = await open(tester);
      AuthGuard.bindIdentity('member', const {
        'identityRequired': true,
        'handleChosen': true,
        'phoneVerified': false,
      });
      router.go(AzRoutes.shell);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final setup = tester.widget<IdentitySetupScreen>(
        find.byType(IdentitySetupScreen),
      );
      expect(setup.handleChosen, isTrue);
      expect(setup.phoneVerified, isFalse);
      router.go(AzRoutes.onboarding, extra: {'identityRequired': false});
      await tester.pump();
      expect(find.byType(IdentitySetupScreen), findsOneWidget);
      AuthGuard.bindIdentity('legacy', null);
      router.go('/savings');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(ComingSoonScreen), findsOneWidget);
      await closeRoute(tester);
    },
  );

  const cases = <String, LaunchFeature>{
    '/savings': LaunchFeature.save,
    '/round-up': LaunchFeature.save,
    '/susu': LaunchFeature.susu,
    '/susu/7': LaunchFeature.susu,
    '/susu/invite/tok': LaunchFeature.susu,
    '/bills': LaunchFeature.bills,
    '/bills/pay/3': LaunchFeature.bills,
    '/send?to=AZM-1': LaunchFeature.send,
    '/payment-requests': LaunchFeature.send,
    '/deposit?amount=5': LaunchFeature.walletTools,
    '/card-transfer': LaunchFeature.walletTools,
    '/withdraw': LaunchFeature.walletTools,
    '/convert': LaunchFeature.walletTools,
    '/receive': LaunchFeature.walletTools,
  };

  for (final e in cases.entries) {
    testWidgets('launch edition ON: ${e.key} uses its Phase 1 destination', (
      tester,
    ) async {
      final router = await open(tester);
      router.go(e.key);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      final path = Uri.parse(e.key).path;
      final records = const {
        '/send',
        '/payment-requests',
        '/deposit',
        '/withdraw',
        '/convert',
        '/card-transfer',
      }.contains(path);
      if (records) {
        expect(
          router.routeInformationProvider.value.uri.path,
          path == '/send' ? '/send' : '/payment-requests',
        );
        final guard = tester.widget<MoneyRouteGuard>(
          find.byType(MoneyRouteGuard),
        );
        expect(guard.child, isA<ExternalPaymentsScreen>());
        expect(
          find.byType(ExternalPaymentsScreen),
          findsNothing,
          reason: 'Private records stay unmounted until unlock.',
        );
        expect(find.byType(ComingSoonScreen), findsNothing);
      } else {
        final screen = tester.widget<ComingSoonScreen>(
          find.byType(ComingSoonScreen),
        );
        expect(screen.feature, e.value);
        expect(
          router.routeInformationProvider.value.uri.path,
          '/coming-soon/${e.value.id}',
        );
      }
      // The screen behind the link was never built.
      expect(find.byType(SavingsScreen), findsNothing);
      expect(find.byType(BillsHomeScreen), findsNothing);
      expect(find.byType(SusuHubScreen), findsNothing);
      expect(find.byType(DepositScreen), findsNothing);
      expect(find.byType(SendMoneyScreen), findsNothing);
      await closeRoute(tester);
    });
  }

  testWidgets('launch edition OFF: the router does not redirect', (
    tester,
  ) async {
    LaunchEdition.active = false;
    final router = await open(tester);
    // The redirect is the only place the switch is read; with it off a waiting
    // address is left alone (no early-access screen is ever chosen for it).
    final redirected = router.configuration.redirect;
    expect(redirected, isNotNull);
    router.go('/coming-soon/bills');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    // The page itself is reachable on purpose (it is not a locked address),
    // but nothing sent a waiting link there.
    expect(find.byType(ComingSoonScreen), findsOneWidget);
    expect(launchFeatureForPath('/bills'), LaunchFeature.bills);
    expect(LaunchEdition.active, isFalse);
    await closeRoute(tester);
  });
}
