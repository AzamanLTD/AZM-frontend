import 'package:azaman/router/app_router.dart';
import 'package:azaman/screens/marketplace/orders_bookings_hub_screen.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('only ticket and hotel links enter the limited travel view', (
    tester,
  ) async {
    final router = createAppRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final context = tester.element(find.byType(ScaffoldMessenger));
    Widget destination(String path) {
      final matches = router.configuration.findMatch(Uri.parse(path));
      final match = matches.last;
      final state = match.buildState(router.configuration, matches);
      final route = match.route;
      final page = route.pageBuilder?.call(context, state);
      if (page != null) return (page as CustomTransitionPage).child;
      return route.builder!(context, state);
    }

    for (final entry in {
      '/marketplace/transit/my-trips': HubTab.trips,
      '/bookings?tab=trips': HubTab.trips,
      '/bookings?tab=STAYS': HubTab.reservations,
      '/bookings?tab=reservations': HubTab.reservations,
    }.entries) {
      final page = destination(entry.key) as OrdersBookingsHubScreen;
      expect(page.travelOnly, isTrue, reason: entry.key);
      expect(page.initialTab, entry.value);
    }
    for (final path in [
      '/bookings',
      '/bookings?tab=tables',
      '/bookings?tab=orders',
      '/bookings?tab=bills',
      '/bookings?tab=invoices',
      '/bookings?tab=unknown',
      '/my-orders',
      for (final kind in [
        'STAY',
        'SEAT',
        'ORDER',
        'TABLE',
        'INVOICE',
        'TABLE_SHARE',
      ])
        '/pay-outside/$kind/abc',
    ]) {
      expect(destination(path), isA<MoneyRouteGuard>(), reason: path);
    }
  });
}
