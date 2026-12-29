// The one Profile page: it renders with nothing known (no network under test),
// shows dashes rather than invented figures, and carries its main actions.
import 'package:flutter/material.dart';
import 'package:azaman/screens/settings/settings_destination.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/profile_screen.dart';

void main() {
  testWidgets(
    'large print on a small phone keeps Profile shortcuts reachable after Back',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const ProfileScreen()),
          GoRoute(
            path: '/bookings',
            builder: (_, state) => Scaffold(
              body: Text('Opened ${state.uri.queryParameters['tab']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      for (final entry in {
        'orders': 'orders',
        'bookings': 'reservations',
        'parcels': 'parcels',
      }.entries) {
        final row = find.byKey(ValueKey('profile-row-${entry.key}'));
        await tester.scrollUntilVisible(
          row,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(row);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Opened ${entry.value}'), findsOneWidget);
        router.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(row.hitTestable(), findsOneWidget);
      }
    },
  );
  testWidgets('Phone number in Settings opens verification directly', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => SettingsDestination.phone.open(context),
              child: const Text('Phone number'),
            ),
          ),
        ),
        GoRoute(
          path: AzRoutes.verifyPhone,
          builder: (_, _) => const Scaffold(body: Text('Verify by SMS')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.tap(find.text('Phone number'));
    await tester.pumpAndSettle();
    expect(find.text('Verify by SMS'), findsOneWidget);
  });

  testWidgets(
    'the profile phone row opens verification instead of a free text edit',
    (tester) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const ProfileScreen()),
          GoRoute(
            path: AzRoutes.verifyPhone,
            builder: (_, _) => const Scaffold(body: Text('SMS verification')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byKey(const ValueKey('profile-row-phone')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('SMS verification'), findsOneWidget);
    },
  );

  testWidgets('profile shows unknowns as dashes and keeps its actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: ProfileScreen())),
    );
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byKey(const ValueKey('profile-edit')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-share')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-photo')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-id-card')), findsOneWidget);
    // Nothing is known: the name and the handle read "—", never a guess.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('profile-name'))).data,
      '—',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('profile-handle'))).data,
      '—',
    );
    // The friends figure could not be read (no network under test): it is
    // unknown, so it shows a dash and never 0.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('profile-stat-friends')),
        matching: find.text('—'),
      ),
      findsOneWidget,
    );
    expect(find.text('0'), findsNothing);
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Bookings'), findsOneWidget);
    expect(find.text('Parcels'), findsOneWidget);
  });
}
