// YOUR STAY AT A GLANCE: each step says only what the server confirmed, a
// request or extra is Pending until the server says otherwise, an unknown
// cedi total is "—" and never 0, and the card never mentions USDC.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/hotel/hotel_experience.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_timeline_section.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/room_bill_models.dart';
import 'package:azaman/models/stay_request_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/room_bill_service.dart';
import 'package:azaman/services/stay_request_service.dart';

ReservationSummary _stay(String status) {
  final s = DateTime.utc(2026, 12, 11, 14);
  return ReservationSummary.fromJson({
    'id': 'res-1',
    'reservationRef': 'RES-7Q2K',
    'status': status,
    'startDatetime': s.toIso8601String(),
    'endDatetime': s.add(const Duration(days: 2)).toIso8601String(),
    'partySize': 2,
    'currency': 'GHS',
    'amountGhs': '900.00',
    'amountUsdc': '0',
    'businessProfile': {
      'businessName': 'Labadi Beach Hotel',
      'bizId': 'BIZ-H',
      'category': 'HOSPITALITY',
    },
    'room': {'id': 'room-204', 'roomNumber': '204', 'floor': 2},
  });
}

StayExtras _extras({
  Object? lateTaken,
  Object? earlyTaken,
  String role = 'HOST',
}) => StayExtras.fromJson({
  'role': role,
  'charging': true,
  'extend': {'possible': false, 'maxNights': 14},
  'lateCheckout': {
    'priceGhs': '150.00',
    'until': '14:00',
    'taken': lateTaken,
    'possible': false,
  },
  'earlyCheckIn': {
    'priceGhs': '100.50',
    'from': '10:00',
    'taken': earlyTaken,
    'possible': false,
  },
});

RoomBill _bill(String status, {Object? total = '320.00', bool totals = true}) =>
    RoomBill.fromJson({
      'enabled': true,
      'status': status,
      'tabId': 'tab-1',
      'items': const [],
      if (totals) 'totals': {'totalGhs': total},
    });

StayStep _step(List<StayStep> s, String id) => s.firstWhere((x) => x.id == id);

void main() {
  group('buildStayTimeline', () {
    test('early check-in asked is Pending, posted is on the bill', () {
      final asked = buildStayTimeline(
        _stay('CONFIRMED'),
        extras: _extras(
          earlyTaken: {
            'from': '10:00',
            'priceGhs': '100.50',
            'status': 'REQUESTED',
          },
        ),
      );
      final a = _step(asked, 'arrive');
      expect(a.state, StayStepState.pending);
      expect(a.chip, 'Pending');
      expect(a.detail, contains('Waiting for the front desk'));
      final posted = buildStayTimeline(
        _stay('CONFIRMED'),
        extras: _extras(
          earlyTaken: {
            'from': '10:00',
            'priceGhs': '100.50',
            'status': 'POSTED',
          },
        ),
      );
      expect(_step(posted, 'arrive').state, StayStepState.confirmed);
      expect(_step(posted, 'arrive').chip, 'On your bill');
    });

    test('an offer is not a booking: it stays unmarked', () {
      final s = buildStayTimeline(_stay('CONFIRMED'), extras: _extras());
      expect(_step(s, 'arrive').state, StayStepState.none);
      expect(_step(s, 'arrive').chip, isNull);
      expect(_step(s, 'arrive').detail, contains('offered'));
    });

    test('times the server does not give show a dash', () {
      final s = buildStayTimeline(_stay('CONFIRMED'));
      expect(_step(s, 'arrive').detail, 'Check-in time: —');
      expect(_step(s, 'leave').detail, 'Check-out time: —');
    });

    test('late checkout confirmed only once it is taken', () {
      final s = buildStayTimeline(
        _stay('CHECKED_IN'),
        extras: _extras(lateTaken: {'until': '14:00', 'priceGhs': '150.00'}),
        requests: const [],
      );
      expect(_step(s, 'leave').state, StayStepState.confirmed);
      expect(
        _step(s, 'leave').detail,
        contains(StayPrice.of(ghs: '150.00')!.label),
      );
    });

    test('open requests are Pending; unloaded requests are a dash', () {
      final open = buildStayTimeline(
        _stay('CHECKED_IN'),
        requests: [
          StayRequest.fromJson(const {
            'id': 'a',
            'statusLabel': 'Asked',
            'done': false,
          }),
          StayRequest.fromJson(const {
            'id': 'b',
            'statusLabel': 'Done',
            'done': true,
          }),
        ],
      );
      expect(_step(open, 'requests').state, StayStepState.pending);
      expect(_step(open, 'requests').detail, '1 with the hotel, not done yet.');
      final unknown = buildStayTimeline(_stay('CHECKED_IN'));
      expect(_step(unknown, 'requests').detail, '—');
    });

    test('never mentions USDC', () {
      for (final st in ['PENDING', 'CONFIRMED', 'CHECKED_IN', 'CHECKED_OUT']) {
        for (final s in buildStayTimeline(
          _stay(st),
          extras: _extras(),
          requests: const [],
        )) {
          expect('${s.title} ${s.detail} ${s.chip}', isNot(contains('USDC')));
        }
      }
    });

    test('a cancelled stay has no timeline', () {
      expect(stayHasTimeline(_stay('CANCELLED_CUSTOMER')), isFalse);
      expect(stayHasTimeline(_stay('CHECKED_IN')), isTrue);
    });
  });

  group('on the Your stay screen', () {
    Future<void> pump(
      WidgetTester tester, {
      required String status,
      required StayExtras extras,
      double scale = 1,
    }) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(390, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => YourStayScreen(
              reservationId: 'res-1',
              now: DateTime.utc(2026, 12, 12, 9),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myReservationsProvider.overrideWith((ref) async => [_stay(status)]),
            roomBillServiceProvider.overrideWithValue(_Bill()),
            stayRequestServiceProvider.overrideWithValue(_Requests(extras)),
          ],
          child: MediaQuery(
            data: MediaQueryData(
              size: const Size(390, 2400),
              textScaler: TextScaler.linear(scale),
            ),
            child: MaterialApp.router(routerConfig: router),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('a companion sees the times the host booked', (tester) async {
      await pump(
        tester,
        status: 'CHECKED_IN',
        extras: _extras(
          role: 'GUEST',
          lateTaken: {'until': '14:00', 'priceGhs': '150.00'},
        ),
      );
      expect(find.byKey(const Key('stay-timeline')), findsOneWidget);
      expect(find.byKey(const Key('stay-step-leave-chip')), findsOneWidget);
      expect(find.text('On your bill'), findsOneWidget);
    });

    testWidgets('large text does not overflow', (tester) async {
      await pump(
        tester,
        status: 'CHECKED_IN',
        extras: _extras(lateTaken: {'until': '14:00', 'priceGhs': '150.00'}),
        scale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('stay-step-leave')), findsOneWidget);
    });

    testWidgets('no timeline for a cancelled stay', (tester) async {
      await pump(tester, status: 'CANCELLED_BUSINESS', extras: _extras());
      expect(find.byKey(const Key('stay-timeline')), findsNothing);
    });
  });
}

class _Bill extends RoomBillService {
  _Bill() : super(ApiClient());
  @override
  Future<RoomBill> bill(String reservationId) async => _bill('OPEN');
}

class _Requests extends StayRequestService {
  _Requests(this._extras) : super(ApiClient());
  final StayExtras _extras;
  @override
  Future<StayExtras> extras(String reservationId) async => _extras;
  @override
  Future<List<StayRequest>> requests(String reservationId) async => const [];
}
