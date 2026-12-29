// Ride: the trip status strip, the real vehicle on the opened ticket and the
// fare in cedis. Every figure is the server's own; unknown shows "—".
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/screens/marketplace/my_transit_trips_screen.dart';
import 'package:azaman/screens/marketplace/transit_boarding_qr_screen.dart';
import 'package:azaman/utils/order_expiry.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/marketplace/transit/ride_ticket_widgets.dart';

class _StillTier extends AzTierController {
  @override
  AzTierState build() =>
      const AzTierState(override: AzTierOverride.still, loaded: true);
}

class _FakeService extends MarketplaceBookingService {
  _FakeService(this.trips);
  final List<TransitBookingSummary> trips;
  int reads = 0;
  @override
  Future<List<TransitBookingSummary>> myTransitBookings() async {
    reads++;
    return List.of(trips);
  }
}

AzamanColors _colors() {
  SharedPreferences.setMockInitialValues({});
  return ThemeProvider().colors;
}

String _at(int h, int m) =>
    DateTime(2026, 12, 24, h, m).toUtc().toIso8601String();

Map<String, dynamic> _booking({
  Map<String, dynamic>? journey,
  Object? amountGhs = '120',
  Object? feeGhs = '6.5',
  Object? currency = 'GHS',
  String status = 'CONFIRMED',
  String payment = 'HELD',
  Map<String, dynamic>? vehicle,
}) => {
  'id': 'b1',
  'bookingRef': 'TRN-1',
  'status': status,
  'pickupAddress': 'Accra',
  'dropoffAddress': 'Kumasi',
  'scheduledAt': _at(6, 20),
  'amountUsdc': 0,
  'currency': currency,
  'amountGhs': amountGhs,
  'feeGhs': feeGhs,
  'payment': payment,
  'journey': journey,
  'vehicle':
      vehicle ??
      {
        'type': 'MINIBUS',
        'make': 'Mercedes-Benz',
        'model': 'Sprinter',
        'licensePlate': 'GR 1234-22',
        'driverName': 'Kofi',
      },
  'businessProfile': {'businessName': 'VIP Jeoun'},
};

TransitBookingSummary _t(Map<String, dynamic> m) =>
    TransitBookingSummary.fromJson(m);

Future<void> _pump(
  WidgetTester tester,
  TransitBookingSummary trip, {
  _FakeService? service,
  double textScale = 1,
}) async {
  const secure = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    secure,
    (call) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      secure,
      null,
    ),
  );
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        azTierControllerProvider.overrideWith(_StillTier.new),
        marketplaceBookingServiceProvider.overrideWithValue(
          service ?? _FakeService([trip]),
        ),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const MyTransitTripsScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  group('booking from the server', () {
    test('cedi amounts are padded to two decimals, never rounded', () {
      final t = _t(_booking());
      expect(t.amountGhs, '120.00');
      expect(t.feeGhs, '6.50');
      expect(t.isCedi, isTrue);
      expect(t.vehicleMake, 'Mercedes-Benz');
      expect(t.licensePlate, 'GR 1234-22');
      expect(t.driverName, 'Kofi');
    });

    test('a missing or odd amount is unknown, not zero', () {
      final t = _t(_booking(amountGhs: null, feeGhs: '1.234'));
      expect(t.amountGhs, isNull);
      expect(t.feeGhs, isNull);
      expect(t.isCedi, isFalse);
    });

    test('an older booking has no cedi fare', () {
      expect(_t(_booking(currency: null, amountGhs: null)).isCedi, isFalse);
    });
  });

  group('journey words', () {
    test('steps and statement of each status', () {
      RideJourney j(String s, [Map<String, dynamic>? more]) =>
          RideJourney.fromJson({'status': s, ...?more});
      expect(j('SCHEDULED').step, 0);
      expect(j('DELAYED').step, 0);
      expect(j('BOARDING').step, 1);
      expect(j('DEPARTED').step, 2);
      expect(j('ARRIVED').step, 3);
      expect(j('CANCELLED').step, isNull);
      expect(j('CANCELLED').statusText, 'Trip cancelled');
      expect(j('SOMETHING_NEW').step, isNull);
      expect(j('SOMETHING_NEW').statusText, 'Trip status —');
      expect(
        j('SCHEDULED', {'departureAt': _at(6, 20)}).statusText,
        'Scheduled · leaves 06:20',
      );
      expect(
        j('BOARDING', {
          'delay': {'minutes': 10, 'reason': 'Fuel'},
        }).isLate,
        isTrue,
      );
      expect(j('ARRIVED').isLate, isFalse);
    });
  });

  group('fare breakdown', () {
    testWidgets('shows the fare, the fee and their exact total in cedis', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RideFareBreakdown(trip: _t(_booking()), colors: _colors()),
          ),
        ),
      );
      expect(find.text('GH₵ 120.00'), findsOneWidget);
      expect(find.text('GH₵ 6.50'), findsOneWidget);
      expect(find.text('GH₵ 126.50'), findsOneWidget);
      expect(
        find.text('Held safely until you board and the trip ends'),
        findsOneWidget,
      );
      expect(find.textContaining('USDC'), findsNothing);
    });

    testWidgets('an unpaid booking is still to pay the operator', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RideFareBreakdown(
              trip: _t(_booking(feeGhs: null, payment: 'UNPAID')),
              colors: _colors(),
            ),
          ),
        ),
      );
      expect(find.text('Still to pay the operator'), findsOneWidget);
      expect(find.text('GH₵ 120.00'), findsNWidgets(2));
      expect(
        find.text('Not paid yet. Pay the operator from your own MoMo or bank.'),
        findsOneWidget,
      );
      // Azaman takes no fee on it, so none is announced or promised.
      expect(find.text('Azaman fee'), findsNothing);
      expect(find.byKey(const ValueKey('ride-fare-pending')), findsNothing);
      expect(find.textContaining('Paid to'), findsNothing);
    });

    testWidgets('a fare the operator recorded reads paid to the operator', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RideFareBreakdown(
              trip: _t(_booking(feeGhs: null, payment: 'PAID_DIRECT')),
              colors: _colors(),
            ),
          ),
        ),
      );
      expect(find.text('Paid to the operator'), findsOneWidget);
      expect(find.text('GH₵ 120.00'), findsNWidgets(2));
      expect(find.text('—'), findsNothing);
      expect(find.textContaining('Held safely'), findsNothing);
    });

    testWidgets('released seats owe nothing: the fee and total stay "—"', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RideFareBreakdown(
              trip: _t(
                _booking(feeGhs: null, payment: 'UNPAID', status: 'CANCELLED'),
              ),
              colors: _colors(),
            ),
          ),
        ),
      );
      expect(find.text('—'), findsNWidgets(2));
      expect(find.byKey(const ValueKey('ride-fare-pending')), findsOneWidget);
      expect(find.text('Not paid yet'), findsOneWidget);
      expect(find.text('Still to pay the operator'), findsNothing);
    });

    testWidgets('a booking from before cedi fares converts nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RideFareBreakdown(
              trip: _t(_booking(currency: null, amountGhs: null, feeGhs: null)),
              colors: _colors(),
            ),
          ),
        ),
      );
      expect(find.text('—'), findsNWidgets(3));
      expect(find.byKey(const ValueKey('ride-fare-legacy')), findsOneWidget);
      expect(find.textContaining('USDC'), findsNothing);
      expect(find.textContaining(r'$'), findsNothing);
    });
  });

  group('seats reserved and paid to the operator', () {
    setUp(() => orderExpiryNow = () => DateTime(2026, 12, 24, 9));
    tearDown(() => orderExpiryNow = DateTime.now);

    Map<String, dynamic> reserved(DateTime until) => {
      ..._booking(feeGhs: null, payment: 'UNPAID', status: 'PENDING'),
      'expiresAt': until.toUtc().toIso8601String(),
    };

    testWidgets('a reservation says what is owed and until when', (
      tester,
    ) async {
      await _pump(tester, _t(reserved(DateTime(2026, 12, 24, 13))));
      expect(find.textContaining('Reserved · not paid'), findsOneWidget);
      expect(
        find.text('Still to pay the operator: GH₵ 120.00'),
        findsOneWidget,
      );
      expect(find.text('Held until 1:00 PM'), findsOneWidget);
      expect(find.text('Boarding QR'), findsNothing);
    });

    testWidgets('another day is named', (tester) async {
      await _pump(tester, _t(reserved(DateTime(2026, 12, 25, 13))));
      expect(find.text('Held until Fri, Dec 25, 1:00 PM'), findsOneWidget);
    });

    testWidgets('confirmed without payment is never called paid', (
      tester,
    ) async {
      await _pump(tester, _t(_booking(feeGhs: null, payment: 'UNPAID')));
      expect(find.text('Confirmed · pay the operator · TRN-1'), findsOneWidget);
      expect(
        find.text('Still to pay the operator: GH₵ 120.00'),
        findsOneWidget,
      );
      expect(find.textContaining('Paid'), findsNothing);
      expect(find.text('Boarding QR'), findsOneWidget);
    });

    testWidgets('released seats never say the passenger did not pay', (
      tester,
    ) async {
      await _pump(
        tester,
        _t({
          ..._booking(payment: 'UNPAID', status: 'CANCELLED'),
          'cancelReason': 'UNPAID_TIMEOUT',
        }),
      );
      expect(
        find.textContaining('the operator did not confirm in time'),
        findsOneWidget,
      );
      expect(find.textContaining('Still to pay'), findsNothing);
    });

    testWidgets('an unknown fare is a dash', (tester) async {
      await _pump(tester, _t(_booking(amountGhs: null, payment: 'UNPAID')));
      expect(find.text('Still to pay the operator: —'), findsOneWidget);
    });

    testWidgets('a payment the operator recorded', (tester) async {
      await _pump(tester, _t(_booking(feeGhs: null, payment: 'PAID_DIRECT')));
      expect(
        find.text('Paid to the operator · ready to board · TRN-1'),
        findsOneWidget,
      );
      expect(find.textContaining('Still to pay'), findsNothing);
    });

    for (final (payment, words) in [
      ('PAID_DIRECT', 'Scanning it boards you. Paid to the operator.'),
      (
        'UNPAID',
        'Scanning it boards you. Still to pay the operator: GH₵ 120.00.',
      ),
      (
        'HELD',
        'Scanning it boards you. Your fare goes to the operator when the '
            'trip ends.',
      ),
    ]) {
      testWidgets('the boarding pass of a $payment seat', (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              azTierControllerProvider.overrideWith(_StillTier.new),
              marketplaceBookingServiceProvider.overrideWithValue(
                _FakeService([_t(_booking(payment: payment))]),
              ),
              transitBoardingCodeProvider('b1').overrideWith(
                (ref) async => TransitBoardingCode(
                  qrPayload: '{"token":"t","type":"AZAMAN_TRANSIT_CHECKIN"}',
                  expiresAt: DateTime(2026, 12, 24, 10),
                ),
              ),
            ],
            child: const MaterialApp(
              home: TransitBoardingQrScreen(bookingId: 'b1'),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text(words), findsOneWidget);
      });
    }
  });

  test('staff see a fare paid to the operator as paid', () {
    TransitPassengerBooking b(String payment) =>
        TransitPassengerBooking.fromJson({'id': 'b', 'payment': payment});
    expect(b('PAID_DIRECT').isPaid, isTrue);
    expect(b('PAID_DIRECT').isPaidToOperator, isTrue);
    expect(b('CASH').isPaidToOperator, isTrue);
    expect(b('HELD').isPaidToOperator, isFalse);
    expect(b('UNPAID').isPaid, isFalse);
  });

  group('Your trips', () {
    testWidgets('the card shows the type picture and the live status', (
      tester,
    ) async {
      await _pump(
        tester,
        _t(
          _booking(
            journey: {
              'status': 'DELAYED',
              'departureAt': _at(6, 40),
              'delay': {'minutes': 20, 'reason': 'Tyre change'},
            },
          ),
        ),
      );
      // The list shows the type (a minibus is the HiAce picture), not the
      // Sprinter the operator runs.
      expect(
        find.byKey(const ValueKey('az-vehicle-toyota-hiace')),
        findsOneWidget,
      );
      expect(
        find.text('Running 20 min late: Tyre change · now leaves 06:40'),
        findsOneWidget,
      );
      expect(find.text('Step 1 of 4 · Scheduled'), findsOneWidget);
    });

    testWidgets('a trip the server did not describe reads "Trip status —"', (
      tester,
    ) async {
      await _pump(tester, _t(_booking(journey: null)));
      expect(find.text('Trip status —'), findsOneWidget);
    });

    testWidgets(
      'the open ticket updates the terminal and disables obsolete boarding actions',
      (tester) async {
        final before = _t(_booking(journey: {'status': 'BOARDING'}));
        final service = _FakeService([before]);
        await _pump(tester, before, service: service);
        await tester.tap(find.byKey(const ValueKey('my-trip-open-b1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('ride-ticket-qr')), findsOneWidget);
        service.trips[0] = _t(
          _booking(
            journey: {
              'status': 'DEPARTED',
              'origin': 'Accra Circle',
              'destination': 'Kumasi Central',
              'departureAt': _at(7, 10),
              'departedAt': _at(7, 15),
            },
          ),
        );
        final refresh = find.byKey(const ValueKey('ride-journey-refresh'));
        await tester.ensureVisible(refresh);
        await tester.tap(refresh);
        await tester.pumpAndSettle();
        expect(find.text('Accra Circle → Kumasi Central'), findsWidgets);
        expect(find.textContaining('On the road since 07:15'), findsWidgets);
        expect(find.byKey(const ValueKey('ride-ticket-qr')), findsNothing);
        expect(find.byKey(const ValueKey('ride-ticket-give-up')), findsNothing);
        expect(
          service.trips.single.departureAt?.toLocal(),
          DateTime(2026, 12, 24, 7, 10),
        );
      },
    );

    testWidgets(
      'the active sheet refreshes, but a different operator never replaces the ticket',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final before = _t(_booking(journey: {'status': 'SCHEDULED'}));
        final service = _FakeService([before]);
        await _pump(tester, before, service: service);
        await tester.tap(find.byKey(const ValueKey('my-trip-open-b1')));
        await tester.pumpAndSettle();
        final reads = service.reads;
        service.trips[0] = _t({
          ..._booking(),
          'businessProfileId': 'different',
        });
        await tester.pump(const Duration(minutes: 1));
        await tester.pumpAndSettle();
        expect(service.reads, reads + 1);
        expect(
          find.textContaining('We could not verify this ticket'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('ride-ticket-qr')), findsNothing);
        await tester.pump(const Duration(minutes: 1));
        expect(service.reads, reads + 1);
      },
    );

    test('a journey for another trip never replaces the passenger route', () {
      final ticket = _t({
        ..._booking(
          journey: {
            'tripId': 'other',
            'status': 'CANCELLED',
            'origin': 'Wrong',
            'destination': 'Elsewhere',
            'departureAt': _at(9, 0),
          },
        ),
        'tripId': 't1',
      });
      expect(ticket.origin, 'Accra');
      expect(ticket.destination, 'Kumasi');
      expect(ticket.journey, isNull);
      expect(ticket.departureAt?.toUtc().toIso8601String(), _at(6, 20));
    });

    testWidgets('opening the trip shows the real model and the fare', (
      tester,
    ) async {
      await _pump(
        tester,
        _t(_booking(journey: {'status': 'BOARDING', 'boardingAt': _at(6, 0)})),
      );
      await tester.tap(find.byKey(const ValueKey('my-trip-open-b1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ride-ticket-sheet')), findsOneWidget);
      expect(find.text('Mercedes-Benz Sprinter'), findsOneWidget);
      expect(find.text('Plate GR 1234-22 · Driver Kofi'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('az-vehicle-mercedes-benz-sprinter')),
        findsOneWidget,
      );
      expect(find.text('GH₵ 126.50'), findsOneWidget);
      expect(find.text('Boarding now'), findsWidgets);
      expect(find.byKey(const ValueKey('ride-ticket-qr')), findsOneWidget);
    });

    testWidgets(
      'a model with no picture shows a neutral mark, not another van',
      (tester) async {
        await _pump(
          tester,
          _t(
            _booking(
              journey: {'status': 'SCHEDULED'},
              vehicle: {'type': 'MINIBUS', 'make': 'Nissan', 'model': 'Urvan'},
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('my-trip-open-b1')));
        await tester.pumpAndSettle();
        expect(find.text('Nissan Urvan'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('az-vehicle-placeholder')),
          findsOneWidget,
        );
        expect(find.text('Plate — · Driver —'), findsOneWidget);
      },
    );

    testWidgets('holds up at the largest text size', (tester) async {
      tester.view
        ..physicalSize = const Size(360, 740)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        _t(
          _booking(
            journey: {
              'status': 'DELAYED',
              'departureAt': _at(6, 40),
              'delay': {'minutes': 20, 'reason': 'Tyre change on the road'},
            },
          ),
        ),
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('my-trip-open-b1')));
      await tester.pumpAndSettle();
      final e = tester.takeException();
      expect(e?.toString(), isNull);
    });
  });
}
