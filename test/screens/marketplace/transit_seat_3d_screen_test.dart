// The Ride seat screen with the 3D view: the toggle sits inline in the
// existing screen, a seat chosen in 3D feeds the same selection, hold and
// booking dock as the top view, and reduced motion drops to Still.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/transit/demo_seat_repository.dart';
import 'package:azaman/marketplace/experiences/transit/demo_transit_hold_gateway.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/screens/marketplace/transit_seat_selection_screen.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/seat_selector/bus_seat_selector.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_catalogue.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_providers.dart';

Seat3dBody _voxy() => const Seat3dBody(
  key: 'mpv_voxy',
  frames: 36,
  frameWidth: 384,
  frameHeight: 288,
  elevationDeg: 46,
  worldAcrossWidth: 7.3,
  centreHeight: 0.5,
  cabinXMin: -2.3,
  cabinXMax: 2.3,
  cabinYMin: -0.85,
  cabinYMax: 0.85,
  floorZ: 0.4,
  models: ['voxy'],
  minSeats: 6,
  maxSeats: 8,
  frontPad: 0.75,
  rearPad: 0.4,
  sidePad: 0.1,
);

TransitTrip _trip() => TransitTrip(
  id: 'demo-trip-7',
  businessProfileId: 'b1',
  vehicleId: 'v1',
  routeName: 'Accra - Kumasi',
  origin: 'Accra',
  destination: 'Kumasi',
  departureAt: DateTime(2026, 12, 24, 6),
  arrivalAt: DateTime(2026, 12, 24, 10),
  fareUsdc: 0,
  fareGhs: '120.00',
  availableSeats: 4,
  status: TripStatus.scheduled,
  vehicleType: 'MPV',
  vehicleMake: 'Toyota',
  vehicleModel: 'Voxy',
);

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  bool reduceMotion = false,
}) async {
  tester.view
    ..physicalSize = const Size(400, 800) * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      azBenchmarkProvider.overrideWithValue(() async => Duration.zero),
      seat3dCatalogueProvider.overrideWith(
        (ref) async => Seat3dCatalogue([_voxy()]),
      ),
      tripDetailProvider('demo-trip-7').overrideWith((ref) async => _trip()),
      ...const DemoSeatRepository().overrideFor('demo-trip-7'),
    ],
  );
  _live = container;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 800),
          disableAnimations: reduceMotion,
        ),
        child: MaterialApp(
          home: const TransitSeatSelectionScreen(
            tripId: 'demo-trip-7',
            holdGateway: DemoTransitHoldGateway(),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  return container;
}

ProviderContainer? _live;

/// Unmounts and disposes the container inside the test, so the sun's periodic
/// timer is cancelled before the framework checks for pending timers.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  _live?.dispose();
  _live = null;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'opens on the 3D view of the real model, inline, with a Top toggle',
    (tester) async {
      await _pump(tester);
      expect(find.byKey(const ValueKey('seat3d-surface')), findsOneWidget);
      expect(find.byKey(const ValueKey('seat-view-top')), findsOneWidget);
      // The existing screen is around it: bar, route strip, journey.
      expect(find.text('Choose your seat'), findsOneWidget);
      expect(find.text('Accra → Kumasi'), findsOneWidget);
      expect(find.text('Swipe to turn · tap a seat'), findsOneWidget);
      await _unmount(tester);
    },
  );

  testWidgets('a seat chosen in 3D opens the booking dock and shows in Top', (
    tester,
  ) async {
    final container = await _pump(tester);
    expect(find.byKey(const ValueKey('transit-booking-dock')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('seat3d-chip-2A')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(container.read(selectedSeatsProvider), {'2A'});
    expect(find.byKey(const ValueKey('transit-booking-dock')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('seat-view-top')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(BusSeatSelector), findsOneWidget);
    expect(container.read(selectedSeatsProvider), {'2A'});
    await _unmount(tester);
  });

  testWidgets('a booked seat is not selectable in 3D', (tester) async {
    final container = await _pump(tester);
    await tester.tap(
      find.byKey(const ValueKey('seat3d-chip-2B')),
      warnIfMissed: false,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(selectedSeatsProvider), isEmpty);
    await _unmount(tester);
  });

  testWidgets('reduced motion shows the Still view: no swipe hint', (
    tester,
  ) async {
    await _pump(tester, reduceMotion: true);
    expect(find.byKey(const ValueKey('seat3d-surface')), findsOneWidget);
    expect(find.text('Swipe to turn · tap a seat'), findsNothing);
    await _unmount(tester);
  });

  testWidgets('a coach with no body keeps the top view alone', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 800) * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        azBenchmarkProvider.overrideWithValue(() async => Duration.zero),
        seat3dCatalogueProvider.overrideWith(
          (ref) async => Seat3dCatalogue([_voxy()]),
        ),
        tripDetailProvider('demo-trip-7').overrideWith((ref) async {
          final t = _trip();
          return TransitTrip(
            id: t.id,
            businessProfileId: t.businessProfileId,
            vehicleId: t.vehicleId,
            routeName: t.routeName,
            origin: t.origin,
            destination: t.destination,
            departureAt: t.departureAt,
            arrivalAt: t.arrivalAt,
            fareUsdc: 0,
            fareGhs: '120.00',
            availableSeats: 4,
            status: TripStatus.scheduled,
            vehicleType: 'COACH',
            vehicleMake: 'Yutong',
            vehicleModel: 'ZK6',
          );
        }),
        ...const DemoSeatRepository().overrideFor('demo-trip-7'),
      ],
    );
    _live = container;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: const TransitSeatSelectionScreen(
            tripId: 'demo-trip-7',
            holdGateway: DemoTransitHoldGateway(),
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byKey(const ValueKey('seat-view-threeD')), findsNothing);
    expect(find.byType(BusSeatSelector), findsOneWidget);
    await _unmount(tester);
  });
}
