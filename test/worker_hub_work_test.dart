import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/worker_hub_screen.dart';
import 'package:azaman/services/business_service.dart';

// The worker hub shows the jobs a staff member can do for their employer, by
// permission. Today that is the check-in / boarding scanner; staff without a
// check-in right see no work tile.

StaffAccess _access(Set<String> perms, {String category = 'HOSPITALITY'}) =>
    StaffAccess(
      business: BusinessProfile.fromJson({
        'id': 'bp-1',
        'bizId': 'BIZ-1',
        'userId': 20,
        'businessName': 'Labadi Beach Hotel',
        'category': category,
      }),
      permissions: perms,
    );

Future<void> _pump(
  WidgetTester tester,
  StaffAccess? access, {
  Map<String, dynamic>? nextShift,
}) async {
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/worker',
    routes: [
      GoRoute(path: '/worker', builder: (_, _) => const WorkerHubScreen()),
      GoRoute(
        path: '/marketplace/business/checkin',
        builder: (_, state) {
          expect(state.uri.queryParameters['business'], 'bp-1');
          return const Scaffold(body: Text('scanner open'));
        },
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workerDashboardProvider.overrideWith(
          (ref) async => WorkerDashboard.fromJson({
            'nextShift': nextShift,
            'employee': {
              'id': 'e-1',
              'businessProfileId': 'bp-1',
              'userId': '31',
              'role': 'RECEPTIONIST',
              'status': 'ACTIVE',
            },
          }),
        ),
        staffAccessProvider.overrideWith((ref) async => access),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('a moved shift uses the date of the displayed start time', (
    tester,
  ) async {
    await _pump(
      tester,
      null,
      nextShift: {
        'id': 'moved',
        'businessProfileId': 'bp-1',
        'employeeId': 'e-1',
        'status': 'SCHEDULED',
        'shiftDate': '2027-01-03T00:00:00Z',
        'startTime': '2027-01-05T11:00:00Z',
        'endTime': '2027-01-05T17:00:00Z',
      },
    );
    expect(find.text('Jan 5'), findsOneWidget);
    expect(find.text('Jan 3'), findsNothing);
  });

  testWidgets('front desk with check-in rights gets the scanner tile', (
    tester,
  ) async {
    await _pump(tester, _access({'reservations.manage', 'shifts.view'}));
    expect(find.text('Work at Labadi Beach Hotel'), findsOneWidget);
    expect(find.text('Guest check-in'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('work-checkin')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('scanner open'), findsOneWidget);
  });

  testWidgets('a driver with manifest rights boards from the same tile', (
    tester,
  ) async {
    await _pump(
      tester,
      _access({'transit.manifests.manage'}, category: 'LOGISTICS'),
    );
    expect(find.text('Board passengers'), findsOneWidget);
    expect(find.byKey(const ValueKey('work-checkin')), findsOneWidget);
  });

  testWidgets('a conductor gets the trips tile', (tester) async {
    await _pump(
      tester,
      _access({'transit.manifests.view', 'transit.manifests.manage'}),
    );
    expect(find.byKey(const ValueKey('work-crew-trips')), findsOneWidget);
  });

  testWidgets('staff who may only see the trips get no trips tile', (
    tester,
  ) async {
    await _pump(
      tester,
      _access({'transit.trips.view', 'transit.manifests.view'}),
    );
    expect(find.byKey(const ValueKey('work-crew-trips')), findsNothing);
  });

  testWidgets('staff without a check-in right see no work tile', (
    tester,
  ) async {
    await _pump(tester, _access({'shifts.view', 'feedback.give'}));
    expect(find.byKey(const ValueKey('work-checkin')), findsNothing);
  });

  testWidgets('a cashier can pair this phone with the portal', (tester) async {
    await _pump(tester, _access({'orders.manage'}));
    expect(find.byKey(const ValueKey('work-pair-portal')), findsOneWidget);
    expect(find.text('Pair with the portal'), findsOneWidget);
    expect(find.byKey(const ValueKey('work-checkin')), findsNothing);
  });

  testWidgets('staff who may only see their shifts have nothing to pair', (
    tester,
  ) async {
    await _pump(tester, _access({'shifts.view', 'feedback.give'}));
    expect(find.byKey(const ValueKey('work-pair-portal')), findsNothing);
  });

  testWidgets('a waiter gets the floor and can pair, the tiles apart', (
    tester,
  ) async {
    await _pump(tester, _access({'restaurant.dinein.manage'}));
    final floor = find.byKey(const ValueKey('work-floor'));
    final pair = find.byKey(const ValueKey('work-pair-portal'));
    expect(floor, findsOneWidget);
    expect(pair, findsOneWidget);
    expect(
      tester.getTopLeft(pair).dy - tester.getBottomLeft(floor).dy,
      greaterThanOrEqualTo(10),
    );
  });

  testWidgets('order staff get the store orders tile', (tester) async {
    await _pump(tester, _access({'orders.view'}));
    expect(find.byKey(const ValueKey('work-store-orders')), findsOneWidget);
    expect(
      find.text('See the orders being packed and collected'),
      findsOneWidget,
    );
  });

  testWidgets('no staff access (an older backend): no work tile', (
    tester,
  ) async {
    await _pump(tester, null);
    expect(find.byKey(const ValueKey('work-checkin')), findsNothing);
    expect(find.byKey(const ValueKey('work-pair-portal')), findsNothing);
  });

  testWidgets('a receptionist gets the front desk; a housekeeper, my rooms', (
    tester,
  ) async {
    await _pump(
      tester,
      _access({'hotel.front_desk.manage', 'reservations.manage'}),
    );
    expect(find.byKey(const ValueKey('work-front-desk')), findsOneWidget);
    expect(find.byKey(const ValueKey('work-my-rooms')), findsNothing);
    expect(find.byKey(const ValueKey('work-checkin')), findsOneWidget);
  });

  testWidgets('a hotel supervisor can open room inspections', (tester) async {
    await _pump(
      tester,
      _access({'hotel.housekeeping.manage', 'hotel.housekeeping.inspect'}),
    );
    expect(find.byKey(const ValueKey('work-inspections')), findsOneWidget);
  });

  testWidgets('a housekeeper has my rooms and no front desk', (tester) async {
    await _pump(tester, _access({'hotel.housekeeping.manage', 'shifts.view'}));
    expect(find.byKey(const ValueKey('work-my-rooms')), findsOneWidget);
    expect(find.byKey(const ValueKey('work-inspections')), findsNothing);
    expect(find.byKey(const ValueKey('work-front-desk')), findsNothing);
    expect(find.byKey(const ValueKey('work-checkin')), findsNothing);
  });
}
