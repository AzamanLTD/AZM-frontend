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

StaffAccess _access(Set<String> perms) => StaffAccess(
  business: BusinessProfile.fromJson({
    'id': 'bp-1',
    'bizId': 'BIZ-1',
    'userId': 20,
    'businessName': 'Labadi Beach Hotel',
    'category': 'HOSPITALITY',
  }),
  permissions: perms,
);

Future<void> _pump(WidgetTester tester, StaffAccess? access) async {
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/worker',
    routes: [
      GoRoute(path: '/worker', builder: (_, _) => const WorkerHubScreen()),
      GoRoute(
        path: '/marketplace/business/checkin',
        builder: (_, _) => const Scaffold(body: Text('scanner open')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        workerDashboardProvider.overrideWith(
          (ref) async => WorkerDashboard.fromJson({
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
  testWidgets('front desk with check-in rights gets the scanner tile', (
    tester,
  ) async {
    await _pump(tester, _access({'reservations.manage', 'shifts.view'}));
    expect(find.text('Work at Labadi Beach Hotel'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('work-checkin')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('scanner open'), findsOneWidget);
  });

  testWidgets('a driver with manifest rights boards from the same tile', (
    tester,
  ) async {
    await _pump(tester, _access({'transit.manifests.manage'}));
    expect(find.byKey(const ValueKey('work-checkin')), findsOneWidget);
  });

  testWidgets('staff without a check-in right see no work tile', (
    tester,
  ) async {
    await _pump(tester, _access({'shifts.view', 'feedback.give'}));
    expect(find.byKey(const ValueKey('work-checkin')), findsNothing);
  });

  testWidgets('no staff access (an older backend): no work tile', (
    tester,
  ) async {
    await _pump(tester, null);
    expect(find.byKey(const ValueKey('work-checkin')), findsNothing);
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

  testWidgets('a housekeeper has my rooms and no front desk', (tester) async {
    await _pump(tester, _access({'hotel.housekeeping.manage', 'shifts.view'}));
    expect(find.byKey(const ValueKey('work-my-rooms')), findsOneWidget);
    expect(find.byKey(const ValueKey('work-front-desk')), findsNothing);
    expect(find.byKey(const ValueKey('work-checkin')), findsNothing);
  });
}
