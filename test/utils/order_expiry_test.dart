import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/utils/order_expiry.dart';
import 'package:azaman/widgets/expiry_countdown.dart';

Map<String, dynamic> _order(Map<String, dynamic> extra) => {
  'id': 'o1',
  'businessProfileId': 'b1',
  'orderRef': 'AZM-1',
  'title': 'Jollof',
  'customerId': 1,
  'status': 'AWAITING_PAYMENT',
  'amountUsdc': 1,
  'createdAt': '2026-12-17T10:00:00Z',
  ...extra,
};

void main() {
  group('formatRemaining', () {
    test('minutes and seconds', () {
      expect(formatRemaining(const Duration(minutes: 12)), '12:00');
      expect(formatRemaining(const Duration(seconds: 65)), '01:05');
    });
    test('hours', () {
      expect(formatRemaining(const Duration(hours: 1, minutes: 5)), '1:05:00');
    });
    test('never negative', () {
      expect(formatRemaining(const Duration(seconds: -5)), '00:00');
    });
  });

  group('reasons', () {
    test('plain words for each reason', () {
      expect(
        cancelReasonText('UNPAID_TIMEOUT'),
        'Cancelled because it was not paid in time.',
      );
      expect(
        cancelReasonText('NOT_ACCEPTED_TIMEOUT'),
        contains('did not accept it in time'),
      );
      expect(
        cancelReasonText('UNPAID_TIMEOUT', booking: true),
        contains('released this booking'),
      );
    });
    test('no reason, no invented text', () {
      expect(cancelReasonText(null), isNull);
      expect(cancelReasonText('SOMETHING_NEW'), isNull);
    });
  });

  group('BusinessOrder tolerates the new fields', () {
    test('absent: no deadline, no reason', () {
      final o = BusinessOrder.fromJson(_order({}));
      expect(o.expiresAt, isNull);
      expect(o.cancelReason, isNull);
    });
    test('present: read as sent', () {
      final o = BusinessOrder.fromJson(
        _order({
          'status': 'CANCELLED',
          'expiresAt': '2026-12-17T10:15:00Z',
          'cancelReason': 'unpaid_timeout',
        }),
      );
      expect(o.expiresAt, isNotNull);
      expect(o.cancelReason, 'UNPAID_TIMEOUT');
      expect(o.status, BusinessOrderStatus.cancelled);
    });
  });

  test('booking summaries tolerate the new fields', () {
    final r = ReservationSummary.fromJson({
      'id': 'r1',
      'reservationRef': 'RES-1',
      'status': 'CANCELLED_BUSINESS',
      'businessProfile': {'businessName': 'Hotel'},
      'expiresAt': '2026-12-17T10:15:00Z',
      'cancelReason': 'NOT_ACCEPTED_TIMEOUT',
    });
    expect(r.cancelReason, 'NOT_ACCEPTED_TIMEOUT');
    expect(r.expiresAt, isNotNull);
    final bare = ReservationSummary.fromJson({
      'id': 'r2',
      'reservationRef': 'RES-2',
      'status': 'PENDING',
      'businessProfile': {'businessName': 'Hotel'},
    });
    expect(bare.expiresAt, isNull);
    expect(bare.cancelReason, isNull);
  });

  group('ExpiryCountdown', () {
    testWidgets('counts down on an injected clock and then says Expired', (
      tester,
    ) async {
      var now = DateTime(2026, 12, 17, 10, 0, 0);
      final end = DateTime(2026, 12, 17, 10, 12, 0);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExpiryCountdown(expiresAt: end, now: () => now),
          ),
        ),
      );
      expect(find.text('Pay within 12:00'), findsOneWidget);
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Pay within 11:59'), findsOneWidget);
      now = end.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Expired'), findsOneWidget);
    });

    testWidgets('shows nothing when the server sent no deadline', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ExpiryCountdown(expiresAt: null))),
      );
      expect(find.byKey(const ValueKey('expiry-countdown-text')), findsNothing);
    });

    testWidgets('follows the demo clock skew', (tester) async {
      addTearDown(() => orderExpiryClockSkew = Duration.zero);
      final end = DateTime.now().add(const Duration(minutes: 12, seconds: 30));
      orderExpiryClockSkew = const Duration(minutes: 5);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: ExpiryCountdown(expiresAt: end))),
      );
      expect(find.textContaining('Pay within 07:'), findsOneWidget);
    });
  });
}
