import 'package:azaman/router/app_router.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/marketplace/ride_search_screen.dart';
import 'package:azaman/screens/marketplace/my_parcels_screen.dart';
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

    final retry =
        destination(AzRoutes.parcelDepartures('Accra & Tema', 'Kumasi #1'))
            as RideSearchScreen;
    expect(retry.initialParcel, isTrue);
    expect(retry.initialFrom, 'Accra & Tema');
    expect(retry.initialTo, 'Kumasi #1');
    expect(retry.businessProfileId, isNull);
    expect(
      (destination('/marketplace/transit') as RideSearchScreen).initialParcel,
      isFalse,
    );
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
    final waybill =
        destination('/bookings?tab=trips&parcel=m1') as MoneyRouteGuard;
    expect((waybill.child as MyParcelScreen).parcelId, 'm1');
    for (final id in ['null', 'undefined', '%2F']) {
      expect(
        destination('/bookings?tab=trips&parcel=$id'),
        isA<OrdersBookingsHubScreen>(),
      );
    }
    expect(
      (destination('/bookings?tab=parcels') as MoneyRouteGuard).child,
      isA<MyParcelsScreen>(),
    );
    expect(
      ((destination('/bookings?tab=tables') as MoneyRouteGuard).child
              as OrdersBookingsHubScreen)
          .tablesOnly,
      isTrue,
    );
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
