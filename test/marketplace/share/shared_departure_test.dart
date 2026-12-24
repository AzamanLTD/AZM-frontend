import 'package:azaman/marketplace/experiences/transit/ride_board.dart';
import 'package:azaman/marketplace/share/shared_departure.dart';
import 'package:azaman/screens/marketplace/transit_seat_selection_screen.dart';
import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:azaman/widgets/seat_selector/seat3d/ride_seat_flow.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_catalogue.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_providers.dart';
import 'package:azaman/widgets/seat_selector/bus_seat_selector.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Ride extends MarketplaceBookingService {
  String status = 'SCHEDULED';
  int reads = 0;
  DateTime? departureAt;
  @override
  Future<TransitTrip?> getTrip(String tripId) async {
    reads++;
    return TransitTrip(
      id: tripId,
      businessProfileId: 'b',
      vehicleId: 'v',
      routeName: 'Express',
      origin: 'Accra',
      destination: 'Kumasi',
      departureAt: departureAt ?? DateTime.now().add(const Duration(days: 2)),
      fareUsdc: 9,
      availableSeats: 1,
      status: TripStatus.scheduled,
    );
  }

  @override
  Future<SeatAvailability> getTripSeats(String tripId) async =>
      SeatAvailability(
        tripId: tripId,
        seats: const [
          TransitSeat(
            seatId: 'A1',
            row: 1,
            col: 1,
            type: SeatType.window,
            status: SeatStatus.available,
            tier: SeatTier.standard,
            fare: 9,
          ),
        ],
        availableCount: 1,
        totalSeats: 1,
        tripStatus: status,
        fareUsdc: 9,
        fareGhs: '95.00',
      );
}

void main() {
  testWidgets('a standalone departure returns to its route on the Ride board', (
    t,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const SharedDeparture(tripId: 'trip-1'),
        ),
        GoRoute(
          path: '/marketplace/transit',
          builder: (_, s) => Text(s.uri.query),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          marketplaceBookingServiceProvider.overrideWithValue(_Ride()),
          seat3dCatalogueProvider.overrideWith(
            (ref) async => Seat3dCatalogue.empty,
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    for (int i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.byTooltip('Browse departures'));
    await t.pumpAndSettle();
    expect(find.text('from=Accra&to=Kumasi'), findsOneWidget);
  });
  test(
    'departure starts at the cheapest available seat on the actual vehicle',
    () {
      SeatAvailability mapWith(SeatStatus status) => SeatAvailability(
        tripId: 'a',
        seats: [
          const TransitSeat(
            seatId: '1A',
            row: 1,
            col: 1,
            type: SeatType.window,
            status: SeatStatus.occupied,
            fareGhs: '120.00',
          ),
          TransitSeat(
            seatId: '1B',
            row: 1,
            col: 2,
            type: SeatType.aisle,
            status: status,
            fareGhs: '144.00',
          ),
          const TransitSeat(
            seatId: 'gap',
            row: 1,
            col: 3,
            type: SeatType.none,
            status: SeatStatus.available,
            fareGhs: '120.00',
          ),
        ],
        availableCount: status == SeatStatus.available ? 1 : 0,
        totalSeats: 2,
        tripStatus: 'SCHEDULED',
        fareUsdc: 0,
        currency: 'GHS',
        fareGhs: '120.00',
      );
      expect(availableSeatFareGhs(mapWith(SeatStatus.available)), '144.00');
      expect(availableSeatFareGhs(mapWith(SeatStatus.held)), isNull);
    },
  );
  test(
    'the timetable link carries only the public departure and cedi fare',
    () {
      final now = DateTime.utc(2027, 1, 1);
      MarketplaceShare? card(String status, {int hours = 3}) =>
          MarketplaceShare.departure(
            id: 'trip-1',
            origin: 'Accra',
            destination: 'Kumasi',
            operatorName: 'Coach',
            departureAt: now.add(Duration(hours: hours)),
            status: status,
            fareGhs: '95.00',
            now: now,
          );
      final share = card('SCHEDULED')!;
      expect(share.text, contains('03:00 GMT'));
      expect(share.text, contains('95.00'));
      expect(share.text, isNot(contains('USDC')));
      expect(share.link, 'https://azaman.tech/ride/trip-1');
      expect(
        marketplaceLocation(Uri.parse('${share.link}?seat=3&passenger=Sam')),
        '/ride/trip-1',
      );
      expect(
        marketplaceLocation(Uri.parse('https://azaman.me/ride/abc%2Fdef')),
        isNull,
      );
      expect(card('CANCELLED'), isNull);
      expect(card('SCHEDULED', hours: -1), isNull);
      PendingDeepLink.hold(Uri.parse(share.link));
      expect(PendingDeepLink.take(), '/ride/trip-1');
    },
  );

  testWidgets(
    'the trip page names the same Ghana time as the next departure, read again '
    'on every opening',
    (t) async {
      // Only a departure still to come opens, so the year follows the clock.
      final year = DateTime.now().toUtc().year + 1;
      final service = _Ride();
      final container = ProviderContainer(
        overrides: [
          marketplaceBookingServiceProvider.overrideWithValue(service),
          seat3dCatalogueProvider.overrideWith(
            (ref) async => Seat3dCatalogue.empty,
          ),
        ],
      );
      addTearDown(container.dispose);

      // Either side of midnight: the operator moved it between two openings.
      for (final (at, words) in [
        (DateTime.utc(year, 12, 26, 23, 30), '26 Dec, 23:30 Ghana time'),
        (DateTime.utc(year, 12, 27, 0, 15), '27 Dec, 00:15 Ghana time'),
      ]) {
        // The app holds trip times in the phone's own zone.
        service.departureAt = at.toLocal();
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: SharedDeparture(tripId: 'trip-1')),
          ),
        );
        for (int i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.textContaining(words), findsOneWidget);
        expect(
          find.textContaining(rideGhanaTimeText(service.departureAt!)),
          findsOneWidget,
        );
        await t.pumpWidget(const SizedBox());
      }
      expect(service.reads, 2);
    },
  );

  for (final status in ['SCHEDULED', 'CANCELLED']) {
    testWidgets(
      'shared departure refreshes seats and isolates selection for $status',
      (t) async {
        final service = _Ride()..status = status;
        final container = ProviderContainer(
          overrides: [
            marketplaceBookingServiceProvider.overrideWithValue(service),
            seat3dCatalogueProvider.overrideWith(
              (ref) async => Seat3dCatalogue.empty,
            ),
          ],
        );
        addTearDown(container.dispose);
        container.read(selectedSeatsProvider.notifier).state = {'existing'};
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: SharedDeparture(tripId: 'trip-1')),
          ),
        );
        for (int i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(service.reads, 1);
        if (status == 'SCHEDULED') {
          expect(find.byTooltip('Share departure'), findsOneWidget);
          await t.tap(find.bySemanticsLabel(RegExp('^Seat A1,')));
          await t.pump();
          await t.pump();
          expect(find.textContaining('Seat preview only'), findsOneWidget);
        } else {
          expect(find.byType(BusSeatSelector), findsNothing);
          expect(find.byType(RideSeatFlow), findsNothing);
          expect(find.text('Find another departure'), findsOneWidget);
        }
        expect(container.read(selectedSeatsProvider), {'existing'});
        expect(find.textContaining('Pay '), findsNothing);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
