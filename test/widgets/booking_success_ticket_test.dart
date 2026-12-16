// After a ride is paid and confirmed, the main button on the success sheet
// opens the ticket's QR code. Before it was confirmed, or when there is no
// booking to show, it still opens the list of trips.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/widgets/marketplace/booking_success_sheet.dart';

Future<void> _pump(WidgetTester tester, {String? ticketBookingId}) async {
  tester.view
    ..physicalSize = const Size(420, 1800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => BookingSuccessSheet.show(
                  context,
                  bookingRef: 'AZ-123',
                  seatCount: 1,
                  totalFare: 18,
                  route: 'Accra → Kumasi',
                  departureTime: DateTime(2027, 1, 5, 8),
                  paidTotalGhs: '162.00',
                  ticketBookingId: ticketBookingId,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/marketplace/transit/boarding/:bookingId',
        builder: (_, state) =>
            Scaffold(body: Text('ticket ${state.pathParameters['bookingId']}')),
      ),
      GoRoute(
        path: '/bookings',
        builder: (_, state) =>
            Scaffold(body: Text('trips ${state.uri.queryParameters['tab']}')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(child: MaterialApp.router(routerConfig: router)),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  testWidgets('a confirmed booking shows my ticket in one tap', (tester) async {
    await _pump(tester, ticketBookingId: 'bk-9');
    expect(find.text('Show my ticket'), findsOneWidget);
    expect(find.text('View My Trips'), findsNothing);
    await tester.tap(find.text('Show my ticket'));
    await tester.pumpAndSettle();
    expect(find.text('ticket bk-9'), findsOneWidget);
  });

  testWidgets('without a ticket the main button opens my trips', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('View My Trips'));
    await tester.pumpAndSettle();
    expect(find.text('trips trips'), findsOneWidget);
  });
}
