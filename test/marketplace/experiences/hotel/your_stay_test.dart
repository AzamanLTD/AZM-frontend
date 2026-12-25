// YOUR STAY — the guest's page for one stay, from the reservations the
// server sent: the room, the dates, the check-in QR when it can be shown,
// and the money in the stay's own currency (cedis for a cedi stay; an
// unknown price is said, never 0).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/hotel/hotel_experience.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';

const _nb = ' ';

ReservationSummary _stay({
  String status = 'CONFIRMED',
  String currency = 'GHS',
  String? amountGhs = '900.00',
  Object amountUsdc = '0',
  Map<String, dynamic>? escrow,
  Map<String, dynamic>? terms,
  DateTime? start,
}) {
  final s = start ?? DateTime.utc(2026, 12, 11, 14);
  return ReservationSummary.fromJson({
    'id': 'res-1',
    'reservationRef': 'RES-7Q2K',
    'status': status,
    'startDatetime': s.toIso8601String(),
    'endDatetime': s.add(const Duration(days: 2)).toIso8601String(),
    'partySize': 2,
    'currency': currency,
    'amountGhs': amountGhs,
    'amountUsdc': amountUsdc,
    'businessProfile': {
      'businessName': 'Labadi Beach Hotel',
      'bizId': 'BIZ-H',
      'category': 'HOSPITALITY',
    },
    'room': {
      'id': 'room-204',
      'roomNumber': '204',
      'roomType': 'DELUXE_KING',
      'floor': 2,
    },
    'escrow': ?escrow,
    if (terms != null) 'metadata': {'stayTerms': terms},
  });
}

Future<void> _pump(
  WidgetTester tester, {
  required Future<List<ReservationSummary>> Function() stays,
  required DateTime now,
  String id = 'res-1',
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(390, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => YourStayScreen(reservationId: id, now: now),
      ),
      GoRoute(
        path: '/marketplace/booking/checkin-qr/:id',
        builder: (_, s) =>
            Scaffold(body: Text('check-in qr ${s.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/business/:bizId',
        builder: (_, s) =>
            Scaffold(body: Text('hotel ${s.pathParameters['bizId']}')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [myReservationsProvider.overrideWith((ref) => stays())],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('a paid cedi stay: room, dates, cedis, and the QR on the day', (
    tester,
  ) async {
    await _pump(
      tester,
      now: DateTime.utc(2026, 12, 11, 9),
      stays: () async => [
        _stay(
          escrow: {'status': 'FUNDED', 'amountGhs': '900.00', 'feeGhs': '9.00'},
          terms: {'lateCancelHours': 48, 'lateCancelBps': 2000},
        ),
      ],
    );

    expect(find.text('Labadi Beach Hotel'), findsOneWidget);
    expect(find.text('Room 204'), findsOneWidget);
    expect(find.text('Deluxe King · Floor 2'), findsOneWidget);
    expect(find.text('2 nights'), findsOneWidget);
    expect(find.text('2 guests · RES-7Q2K'), findsOneWidget);
    expect(find.text('Confirmed'), findsOneWidget);

    // The payment, stated plainly: the stay and where its money is, the
    // Azaman fee, and the total paid.
    expect(find.text('Stay · 2 nights'), findsOneWidget);
    expect(find.text('GH₵${_nb}900.00'), findsOneWidget);
    expect(find.text('Held until you check in'), findsOneWidget);
    expect(find.text('Azaman fee'), findsOneWidget);
    expect(find.text('GH₵${_nb}9.00'), findsOneWidget);
    expect(find.text('Total paid'), findsOneWidget);
    expect(find.text('GH₵${_nb}909.00'), findsOneWidget);
    expect(find.textContaining('Paid with the fee'), findsNothing);
    expect(find.textContaining('USDC'), findsNothing);
    expect(
      find.text(
        'Cancel within 48 hours of check-in and Labadi Beach Hotel keeps 20% '
        'of the stay price. The Azaman fee is not refunded.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('your-stay-qr')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('check-in qr res-1'), findsOneWidget);
  });

  testWidgets('a request the hotel has not confirmed: no QR, no price as 0', (
    tester,
  ) async {
    await _pump(
      tester,
      now: DateTime.utc(2026, 12, 8),
      stays: () async => [
        _stay(
          status: 'PENDING',
          currency: 'USDC',
          amountGhs: null,
          amountUsdc: '0',
        ),
      ],
    );

    expect(find.text('Requested'), findsOneWidget);
    expect(
      find.text(
        'Labadi Beach Hotel has not confirmed your stay yet. '
        'You will be told when they do.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('your-stay-qr')), findsNothing);
    expect(find.text('No price set'), findsOneWidget);
    expect(find.text('Azaman fee'), findsNothing);
    expect(find.text('Total paid'), findsNothing);
    expect(find.textContaining('0.00'), findsNothing);
    expect(
      find.text(
        'Nothing paid in the app. You pay Labadi Beach Hotel at the hotel.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('You can cancel for free before check-in.'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.byKey(const Key('your-stay-hotel')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('your-stay-hotel')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('hotel BIZ-H'), findsOneWidget);
  });

  testWidgets('a confirmed stay days away: the QR opens 24 hours before', (
    tester,
  ) async {
    await _pump(
      tester,
      now: DateTime.utc(2026, 12, 1),
      stays: () async => [_stay()],
    );
    expect(find.byKey(const Key('your-stay-qr')), findsNothing);
    expect(
      find.text('Your check-in QR opens 24 hours before check-in.'),
      findsOneWidget,
    );
  });

  testWidgets('a stay not in the guest\'s bookings says so', (tester) async {
    await _pump(
      tester,
      id: 'someone-else',
      now: DateTime.utc(2026, 12, 1),
      stays: () async => [_stay()],
    );
    expect(find.text('This stay is not in your bookings.'), findsOneWidget);
  });

  testWidgets('a failed load offers a retry', (tester) async {
    await _pump(
      tester,
      now: DateTime.utc(2026, 12, 1),
      stays: () async => throw Exception('offline'),
    );
    expect(find.text('Could not load your stay.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  test('the terms line says only what the hotel set', () {
    final now = DateTime.utc(2026, 12, 1);
    expect(
      stayTermsLine(
        _stay(escrow: {'status': 'FUNDED', 'amountGhs': '900.00'}),
        now,
      ),
      'You can cancel before check-in and get the stay price back.',
    );
    expect(
      stayTermsLine(_stay(terms: {'noShowBps': 10000}), now),
      'Not arriving costs 100%.',
    );
    expect(stayTermsLine(_stay(status: 'CHECKED_IN'), now), isNull);
  });
}
