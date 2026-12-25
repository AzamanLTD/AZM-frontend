import 'package:flutter/material.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/seat_selector/seat3d/ride_seat_flow.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_catalogue.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_providers.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/marketplace/experiences/transit/demo_transit_hold_gateway.dart';
import 'package:azaman/screens/marketplace/transit_seat_selection_screen.dart';
import 'package:azaman/widgets/seat_selector/bus_seat_selector.dart';
import 'package:hugeicons_pro/hugeicons.dart';

TransitTrip _trip() => TransitTrip(
  id: 'trip-1',
  businessProfileId: 'business-1',
  vehicleId: 'vehicle-1',
  routeName: 'Accra - Kumasi',
  origin: 'Accra',
  destination: 'Kumasi',
  departureAt: DateTime(2026, 9, 1, 8),
  arrivalAt: DateTime(2026, 9, 1, 11),
  fareUsdc: 18,
  availableSeats: 2,
  status: TripStatus.scheduled,
  vehicleType: 'Coach',
);

SeatAvailability _availability() => const SeatAvailability(
  tripId: 'trip-1',
  seats: [
    TransitSeat(
      seatId: 'A1',
      row: 1,
      col: 1,
      type: SeatType.window,
      status: SeatStatus.available,
      tier: SeatTier.standard,
      fare: 18,
    ),
    TransitSeat(
      seatId: 'B1',
      row: 1,
      col: 2,
      type: SeatType.aisle,
      status: SeatStatus.occupied,
      tier: SeatTier.standard,
      fare: 18,
    ),
  ],
  availableCount: 1,
  totalSeats: 2,
  tripStatus: 'SCHEDULED',
  fareUsdc: 18,
);

Future<void> _pump(
  WidgetTester tester, {
  required String tripId,
  required ProviderContainer container,
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: TransitSeatSelectionScreen(
          tripId: tripId,
          holdGateway: const DemoTransitHoldGateway(),
        ),
      ),
    ),
  );
  // The hold ring ticks while a seat is held, so pumpAndSettle() can never
  // observe a settled frame here. Advance time deterministically instead.
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  testWidgets('uses the canonical seat selector and bridges selection state', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        // Exercise the full-edition wallet contract explicitly.
        launchEditionServerProvider.overrideWith((ref) => false),
        // These tests are about booking, holds and money: a vehicle with
        // no body keeps them on the drawn seat plan.
        seat3dCatalogueProvider.overrideWith(
          (ref) async => Seat3dCatalogue.empty,
        ),
        tripDetailProvider('trip-1').overrideWith((ref) async => _trip()),
        seatAvailabilityProvider(
          'trip-1',
        ).overrideWith((ref) async => _availability()),
      ],
    );
    addTearDown(container.dispose);

    await _pump(tester, tripId: 'trip-1', container: container);

    expect(find.byType(RideSeatFlow), findsOneWidget);
    expect(find.byType(BusSeatSelector), findsNothing);
    // The bar says what the screen is for; the strip carries the route.
    expect(find.text('Choose your seat'), findsOneWidget);
    expect(find.text('Accra → Kumasi'), findsOneWidget);
    expect(find.text(r'$18'), findsOneWidget);

    final selectable = find.bySemanticsLabel(RegExp(r'A1'));
    expect(selectable, findsOneWidget);
    await tester.tap(selectable);
    await tester.pump();

    expect(container.read(selectedSeatsProvider), contains('A1'));
  });

  testWidgets('clears stale selection when a fresh trip screen mounts', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        // Exercise the full-edition wallet contract explicitly.
        launchEditionServerProvider.overrideWith((ref) => false),
        // These tests are about booking, holds and money: a vehicle with
        // no body keeps them on the drawn seat plan.
        seat3dCatalogueProvider.overrideWith(
          (ref) async => Seat3dCatalogue.empty,
        ),
        tripDetailProvider('trip-1').overrideWith((ref) async => _trip()),
        seatAvailabilityProvider(
          'trip-1',
        ).overrideWith((ref) async => _availability()),
      ],
    );
    addTearDown(container.dispose);
    container.read(selectedSeatsProvider.notifier).state = {'A1'};

    expect(container.read(selectedSeatsProvider), contains('A1'));
    await _pump(tester, tripId: 'trip-1', container: container);

    expect(container.read(selectedSeatsProvider), isEmpty);
  });

  testWidgets('renders the screen retry state when seat availability fails', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        // Exercise the full-edition wallet contract explicitly.
        launchEditionServerProvider.overrideWith((ref) => false),
        // These tests are about booking, holds and money: a vehicle with
        // no body keeps them on the drawn seat plan.
        seat3dCatalogueProvider.overrideWith(
          (ref) async => Seat3dCatalogue.empty,
        ),
        seatAvailabilityProvider('trip-error').overrideWith(
          (ref) async => throw Exception('seat service unavailable'),
        ),
        tripDetailProvider('trip-error').overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await _pump(tester, tripId: 'trip-error', container: container);

    expect(find.text('Retry seat availability'), findsOneWidget);
    expect(find.byIcon(HugeIconsStroke.seatSelector), findsOneWidget);
  });
}
