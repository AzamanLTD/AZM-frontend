// The Ride seat screen with the seat flow: seats are picked on the plan of the
// vehicle seen from above, the tap carries the same vehicle on to the 3D view
// with the booking dock under it, "Change seat" goes back, and reduced motion
// drops to Still. A vehicle with no body gets the same plan in a drawn cabin.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:azaman/launch/launch_edition.dart';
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
import 'package:azaman/widgets/seat_selector/seat3d/seat_stage_painter.dart';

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
  Future<Seat3dCatalogue>? delayedCatalogue,
}) async {
  tester.view
    ..physicalSize = const Size(400, 800) * 2
    ..devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      // Exercise the full-edition wallet contract explicitly.
      launchEditionServerProvider.overrideWith((ref) => false),
      azBenchmarkProvider.overrideWithValue(() async => Duration.zero),
      seat3dCatalogueProvider.overrideWith(
        (ref) => delayedCatalogue ?? Future.value(Seat3dCatalogue([_voxy()])),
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
        child: const MaterialApp(
          home: TransitSeatSelectionScreen(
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
  testWidgets('a cold catalogue never flashes the classic plan', (
    tester,
  ) async {
    final pending = Completer<Seat3dCatalogue>();
    await _pump(tester, delayedCatalogue: pending.future);
    expect(find.byKey(const ValueKey('seat-plan-loading')), findsOneWidget);
    expect(find.byType(BusSeatSelector), findsNothing);
    pending.complete(Seat3dCatalogue([_voxy()]));
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(BusSeatSelector), findsNothing);
    }
    expect(find.byKey(const ValueKey('seat-pick-2A')), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('opens on the plan of the real model, with no 3D toggle', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byKey(const ValueKey('seat3d-surface')), findsOneWidget);
    expect(find.byKey(const ValueKey('seat-pick-2A')), findsOneWidget);
    expect(find.byKey(const ValueKey('seat-view-top')), findsNothing);
    expect(find.byKey(const ValueKey('seat-view-threeD')), findsNothing);
    // The existing screen is around it: bar, route strip, journey.
    expect(find.text('Choose your seat'), findsOneWidget);
    expect(find.text('Accra → Kumasi'), findsOneWidget);
    expect(find.text('Tap a seat'), findsOneWidget);
    expect(find.byKey(const ValueKey('transit-booking-dock')), findsNothing);
    await _unmount(tester);
  });

  testWidgets('a seat tapped on the plan opens the 3D step and the dock', (
    tester,
  ) async {
    final container = await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(container.read(selectedSeatsProvider), {'2A'});
    expect(find.text('Selected seat 2A'), findsOneWidget);
    expect(find.byKey(const ValueKey('transit-booking-dock')), findsOneWidget);
    expect(find.byKey(const ValueKey('seat-change')), findsOneWidget);
    expect(find.byKey(const ValueKey('seat3d-surface')), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('Change seat goes back to the plan and lets the seat go', (
    tester,
  ) async {
    final container = await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.tap(find.byKey(const ValueKey('seat-change')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(container.read(selectedSeatsProvider), isEmpty);
    expect(find.byKey(const ValueKey('transit-booking-dock')), findsNothing);
    expect(find.byKey(const ValueKey('seat-pick-2A')), findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('a booked seat is not selectable on the plan', (tester) async {
    final container = await _pump(tester);
    await tester.tap(
      find.byKey(const ValueKey('seat-pick-2B')),
      warnIfMissed: false,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(selectedSeatsProvider), isEmpty);
    await _unmount(tester);
  });

  testWidgets('reduced motion cuts to the 3D step: no turning hint', (
    tester,
  ) async {
    await _pump(tester, reduceMotion: true);
    await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Selected seat 2A'), findsOneWidget);
    expect(find.text('Drag to turn the vehicle'), findsNothing);
    await _unmount(tester);
  });

  testWidgets('a coach with no body picks and books in a drawn cabin', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(400, 800) * 2
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        // Exercise the full-edition wallet contract explicitly.
        launchEditionServerProvider.overrideWith((ref) => false),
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
        child: const MaterialApp(
          home: TransitSeatSelectionScreen(
            tripId: 'demo-trip-7',
            holdGateway: DemoTransitHoldGateway(),
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(BusSeatSelector), findsNothing);
    SeatStagePainter painter() =>
        tester
                .widget<CustomPaint>(
                  find.byKey(const ValueKey('seat-stage-paint')),
                )
                .painter!
            as SeatStagePainter;
    // Never the Voxy's body, though the seat count would fit it.
    expect(painter().body.drawn, isTrue);
    expect(find.byKey(const ValueKey('transit-booking-dock')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(container.read(selectedSeatsProvider), {'2A'});
    expect(find.byKey(const ValueKey('transit-booking-dock')), findsOneWidget);
    expect(painter().morph.value, 0);
    expect(painter().frame, isNull);
    // Letting the seat go on the plan takes the dock away.
    await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(container.read(selectedSeatsProvider), isEmpty);
    expect(find.byKey(const ValueKey('transit-booking-dock')), findsNothing);
    await _unmount(tester);
  });
}
