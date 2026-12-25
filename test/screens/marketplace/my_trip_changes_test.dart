// A passenger's trip after they booked: a moved or cancelled trip is said on
// the ticket, the seat can be given up with the money said before, and the
// boarding pass opened once works without a signal.

import 'dart:convert';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/ride_memory.dart';
import 'package:azaman/screens/marketplace/give_up_seat_screen.dart';
import 'package:azaman/screens/marketplace/my_transit_trips_screen.dart';
import 'package:azaman/screens/marketplace/transit_boarding_qr_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/widgets/marketplace/transit/trip_changed_note.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/unlock_test_support.dart';

TransitBookingSummary _trip({
  String payment = 'PAID_DIRECT',
  String status = 'CONFIRMED',
  String journey = 'SCHEDULED',
  String at = '2027-01-04T10:00:00.000Z',
  bool coachChanged = false,
}) => TransitBookingSummary.fromJson({
  'id': 'b1',
  'bookingRef': 'RIDE-7',
  'status': status,
  'pickupAddress': 'Accra',
  'dropoffAddress': 'Ho',
  'scheduledAt': at,
  'amountUsdc': 0,
  'currency': 'GHS',
  'amountGhs': '120',
  'payment': payment,
  'journey': {'status': journey, 'departureAt': at},
  'metadata': {
    if (coachChanged) 'reassigned': {'at': at},
  },
  'businessProfile': {'businessName': 'Volta Coaches'},
});

class _Service extends MarketplaceBookingService {
  _Service(this.trips, {this.code, this.api})
    : super(apiClient: api ?? ApiClient());

  final ApiClient? api;
  List<TransitBookingSummary>? trips;
  Object? code;

  @override
  Future<List<TransitBookingSummary>> myTransitBookings() async =>
      trips ?? (throw const _NoSignal());

  @override
  Future<TransitBoardingCode> transitBoardingCode(String bookingId) async =>
      switch (code) {
        final TransitBoardingCode code => code,
        _ => throw code ?? const _NoSignal(),
      };
}

class _NoSignal implements Exception {
  const _NoSignal();
}

Future<void> _show(
  WidgetTester tester,
  Widget page,
  _Service service, {
  DateTime? now,
  FakePhone? phone,
  double text = 1,
  Size size = const Size(390, 844),
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        marketplaceBookingServiceProvider.overrideWithValue(service),
        rideMemoryNowProvider.overrideWithValue(
          () => now ?? DateTime.utc(2027, 1, 4, 9, 40),
        ),
        phoneLockProvider.overrideWithValue(phone ?? FakePhone(answer: true)),
        appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
      ],
      child: MaterialApp.router(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        routerConfig: GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, _) => page),
            GoRoute(
              path: '/marketplace/transit/boarding/:id',
              builder: (_, s) =>
                  TransitBoardingQrScreen(bookingId: s.pathParameters['id']!),
            ),
          ],
        ),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (_) async => null,
        );
  });

  group('what the operator changed', () {
    test('a cancelled trip says what comes back', () {
      String words(String payment) => tripChange(
        _trip(payment: payment, journey: 'CANCELLED'),
        null,
      )!.words;
      expect(words('PAID_DIRECT'), contains('give you back GH₵\u00A0120.00'));
      expect(words('UNPAID'), contains('You had not paid'));
      expect(words('REFUNDED'), 'Your fare came back to you.');
    });

    test('nothing is said when nothing changed', () {
      expect(tripChange(_trip(), null), isNull);
      expect(
        tripChange(_trip(coachChanged: true), null)!.title,
        'The operator changed the coach',
      );
    });

    testWidgets('a moved trip keeps saying what the time was', (tester) async {
      final service = _Service([_trip()]);
      await _show(tester, const MyTransitTripsScreen(), service);
      expect(find.text('The operator moved this trip'), findsNothing);
      service.trips = [_trip(at: '2027-01-04T13:30:00.000Z')];
      for (var look = 0; look < 2; look++) {
        await _show(tester, const MyTransitTripsScreen(), service);
        expect(find.text('The operator moved this trip'), findsOneWidget);
        expect(find.textContaining('It was Mon 4 Jan, 10:00'), findsOneWidget);
      }
    });
  });

  group('giving the seat up', () {
    (_Service, List<http.Request>) server(int status, Object body) {
      final sent = <http.Request>[];
      final client = MockClient((r) async {
        sent.add(r);
        return http.Response(
          jsonEncode(body),
          status,
          headers: {'content-type': 'application/json'},
        );
      });
      return (_Service([_trip()], api: ApiClient(client: client)), sent);
    }

    testWidgets('the money is said before; two taps give it up once', (
      tester,
    ) async {
      final (service, sent) = server(200, {
        'success': true,
        'seatIds': ['2A'],
        'paidDirectly': {'amountGhs': '120.00'},
        'refund': null,
      });
      final phone = FakePhone(answer: true);
      await _show(
        tester,
        GiveUpSeatScreen(trip: _trip()),
        service,
        phone: phone,
      );
      expect(
        find.textContaining('You paid the operator GH₵\u00A0120.00'),
        findsOneWidget,
      );
      expect(sent, isEmpty);
      await tester.tap(_key('give-up-yes'));
      await tester.tap(_key('give-up-yes'), warnIfMissed: false);
      await _settle(tester);
      expect(phone.asked, 1);
      expect(sent, hasLength(1));
      expect(sent.single.method, 'DELETE');
      expect(
        sent.single.url.path,
        endsWith('/marketplace/transit/bookings/b1'),
      );
      expect(_key('give-up-done'), findsOneWidget);
      expect(find.textContaining('Volta Coaches was told'), findsOneWidget);
    });

    testWidgets('a refusal is said, and the seat is still theirs', (
      tester,
    ) async {
      final (service, _) = server(409, {
        'success': false,
        'code': 'TRIP_LEFT',
        'message': 'This trip has already left.',
      });
      await _show(
        tester,
        GiveUpSeatScreen(trip: _trip(payment: 'UNPAID')),
        service,
        text: 1.6,
        size: const Size(320, 640),
      );
      expect(find.textContaining('You have not paid'), findsOneWidget);
      await tester.ensureVisible(_key('give-up-yes'));
      await tester.pump();
      await tester.tap(_key('give-up-yes'));
      await _settle(tester);
      // The page scrolled back to where it is written.
      expect(
        find.text('This trip has already left.').hitTestable(),
        findsOneWidget,
      );
      expect(_key('give-up-done'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('nothing is sent when it was not proved', (tester) async {
      final (service, sent) = server(200, {'success': true});
      await _show(
        tester,
        GiveUpSeatScreen(trip: _trip()),
        service,
        phone: FakePhone(answer: false),
      );
      await tester.tap(_key('give-up-yes'));
      await _settle(tester);
      await tester.tap(_key('unlock-close'));
      await _settle(tester);
      expect(sent, isEmpty);
      expect(find.text('Give up your seat?'), findsOneWidget);
    });

    testWidgets('offered on the ticket until the coach has left', (
      tester,
    ) async {
      final service = _Service([_trip()]);
      await _show(tester, const MyTransitTripsScreen(), service);
      await tester.tap(_key('my-trip-open-b1'));
      await _settle(tester);
      expect(_key('ride-ticket-give-up'), findsOneWidget);

      expect(_trip(journey: 'DEPARTED').canGiveUp, isFalse);
      expect(_trip(journey: 'CANCELLED').canGiveUp, isFalse);
      expect(_trip(status: 'COMPLETED').canGiveUp, isFalse);
    });
  });

  group('the boarding pass without a signal', () {
    final code = TransitBoardingCode.fromJson({
      'qrPayload': '{"token":"t.sig","type":"AZAMAN_TRANSIT_CHECKIN"}',
      'expiresAt': '2027-01-04T10:05:00.000Z',
    });
    const page = TransitBoardingQrScreen(bookingId: 'b1');

    testWidgets('opened once, it is found again from the trips', (
      tester,
    ) async {
      final service = _Service([_trip()], code: code);
      await _show(tester, page, service);
      expect(_key('boarding-qr-expiry'), findsOneWidget);

      service
        ..trips = null
        ..code = null;
      await _show(tester, const MyTransitTripsScreen(), service);
      expect(find.textContaining('We could not load your trips'), findsOne);
      await tester.tap(_key('kept-pass-b1'));
      await _settle(tester);
      expect(_key('boarding-kept'), findsOneWidget);
      expect(find.textContaining('It works until'), findsOneWidget);
      expect(find.text('RIDE-7'), findsOneWidget);
    });

    testWidgets('after it ended the ticket number is said instead', (
      tester,
    ) async {
      final service = _Service([_trip()], code: code);
      await _show(tester, page, service);
      service.code = null;
      await _show(
        tester,
        page,
        service,
        now: DateTime.utc(2027, 1, 4, 10, 20),
        text: 1.6,
        size: const Size(320, 640),
      );
      expect(find.textContaining('yours ended at'), findsOneWidget);
      expect(find.text('RIDE-7'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("the server's refusal is never answered with an old code", (
      tester,
    ) async {
      final service = _Service([_trip()], code: code);
      await _show(tester, page, service);
      service.code = ApiException(
        message: 'This trip was cancelled.',
        statusCode: 409,
      );
      await _show(tester, page, service);
      expect(find.text('This trip was cancelled.'), findsOneWidget);
      expect(_key('boarding-kept'), findsNothing);
    });
  });
}
