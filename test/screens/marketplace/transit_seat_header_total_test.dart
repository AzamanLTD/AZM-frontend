// The Ride seat screen on a coach with no body, on a narrow phone: the route is
// named once, no empty picture box, and the chosen seats' total is in view.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/screens/marketplace/transit_seat_selection_screen.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_catalogue.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_providers.dart';
import 'package:hugeicons_pro/hugeicons.dart';

TransitTrip _trip({required bool cedi}) => TransitTrip(
  id: 't1',
  businessProfileId: 'b1',
  vehicleId: 'v1',
  routeName: 'Accra - Kumasi',
  origin: 'Accra',
  destination: 'Kumasi',
  departureAt: DateTime(2026, 12, 24, 6),
  fareUsdc: cedi ? 0 : 9,
  fareGhs: cedi ? '120.00' : null,
  availableSeats: 40,
  status: TripStatus.scheduled,
  vehicleType: 'Coach',
  operatorName: 'Adom Express',
);

/// A 2+2 coach whose first row costs more.
SeatAvailability _seats({required bool cedi}) => SeatAvailability(
  tripId: 't1',
  seats: [
    for (var r = 1; r <= 10; r++)
      for (final c in [1, 2, 4, 5])
        TransitSeat(
          seatId: '$r${String.fromCharCode(64 + c)}',
          row: r,
          col: c,
          type: SeatType.window,
          status: SeatStatus.available,
          fare: cedi ? 0 : 9,
          fareGhs: cedi ? (r == 1 ? '180.50' : '120.00') : null,
        ),
  ],
  availableCount: 40,
  totalSeats: 40,
  tripStatus: 'SCHEDULED',
  fareUsdc: cedi ? 0 : 9,
  currency: cedi ? 'GHS' : 'USDC',
  fareGhs: cedi ? '120.00' : null,
);

Finder _seat(String id) => find.bySemanticsLabel(RegExp('^Seat $id,'));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<ProviderContainer> _open(
  WidgetTester tester, {
  required bool cedi,
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view
    ..physicalSize = const Size(320, 640)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      // The preview edition: seats can be looked at, not booked.
      launchEditionServerProvider.overrideWith((ref) => true),
      seat3dCatalogueProvider.overrideWith(
        (ref) async => Seat3dCatalogue.empty,
      ),
      tripDetailProvider('t1').overrideWith((ref) async => _trip(cedi: cedi)),
      seatAvailabilityProvider(
        't1',
      ).overrideWith((ref) async => _seats(cedi: cedi)),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: scale,
          maxScaleFactor: scale,
          child: child!,
        ),
        home: const TransitSeatSelectionScreen(tripId: 't1'),
      ),
    ),
  );
  await _settle(tester);
  return container;
}

Future<void> _close(WidgetTester tester, ProviderContainer container) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  container.dispose();
}

void main() {
  testWidgets(
    'double text keeps the first seat reachable with the key on demand',
    (tester) async {
      final container = await _open(tester, cedi: true, scale: 2);
      await tester.tap(find.text('Seat key'));
      await _settle(tester);
      expect(find.text('Yours'), findsOneWidget);
      expect(find.textContaining('per seat'), findsOneWidget);
      Navigator.of(tester.element(find.text('Yours'))).pop();
      await _settle(tester);
      await tester.tap(_seat('1A'));
      await _settle(tester);
      expect(container.read(selectedSeatsProvider), {'1A'});
      expect(tester.takeException(), isNull);
      await _close(tester, container);
    },
  );

  testWidgets('the header names the trip once, with no empty picture', (
    tester,
  ) async {
    final container = await _open(tester, cedi: true);
    expect(find.textContaining('Kumasi'), findsOneWidget);
    expect(find.textContaining('Adom Express'), findsOneWidget);
    expect(find.byIcon(Icons.directions_bus_rounded), findsNothing);
    expect(find.byIcon(HugeIconsStroke.bus01), findsNothing);
    // Two prices on this coach, so the header says which one it shows.
    expect(find.text('lowest fare'), findsOneWidget);
    for (final id in ['1A', '1E']) {
      final r = tester.getRect(_seat(id));
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(320));
      expect(r.shortestSide, greaterThanOrEqualTo(47.99));
    }
    expect(tester.takeException(), isNull);
    await _close(tester, container);
  });

  testWidgets('the operator can be asked before a seat is chosen', (
    tester,
  ) async {
    final container = await _open(tester, cedi: true);
    final ask = tester.getRect(find.byTooltip('Ask the operator'));
    expect(ask.shortestSide, greaterThanOrEqualTo(48));
    expect(find.text('Choose your seat'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _close(tester, container);
  });

  testWidgets('the total adds up the chosen seats at their own fares', (
    tester,
  ) async {
    final container = await _open(tester, cedi: true);
    expect(find.byKey(const ValueKey('seat-total')), findsNothing);
    await tester.tap(_seat('1A'));
    await _settle(tester);
    await tester.tap(_seat('2B'));
    await _settle(tester);
    expect(container.read(selectedSeatsProvider), {'1A', '2B'});
    final total = tester.widget<Text>(find.byKey(const ValueKey('seat-total')));
    expect(total.data, contains('300.50'));
    expect(find.text('1A, 2B'), findsOneWidget);
    expect(find.byKey(const ValueKey('ride-seat-preview')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _close(tester, container);
  });

  testWidgets('a preview with no cedi fare shows a dash, never USDC or zero', (
    tester,
  ) async {
    final container = await _open(tester, cedi: false);
    await tester.tap(_seat('1A'));
    await _settle(tester);
    final total = tester.widget<Text>(find.byKey(const ValueKey('seat-total')));
    expect(total.data, '\u2014');
    expect(find.textContaining('USDC'), findsNothing);
    await _close(tester, container);
  });
}
