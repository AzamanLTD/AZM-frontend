// Work mode, as a member sees it: a General manager lands on My Business with
// On Shift one tap away, staff land on Today, a clock-in says "Clocking in" until
// the server answers, and unknown figures read "—".
import 'dart:async';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'dart:convert';
import 'package:azaman/work/shop/work_shop_tab.dart';
import 'package:azaman/work/ride/ride_live_section.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/widgets/navigation/nav_tab_glyph.dart';

import 'package:azaman/models/employee_models.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/work/work_shell_screen.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart' show ToneSeam;
import 'package:azaman/widgets/two_tone/tone_tide.dart';

import '../support/fixed_tier_support.dart';

class _Server extends ApiClient {
  _Server(this.answer);
  final Completer<http.Response> answer;
  final posts = <String>[];
  final gets = <String>[];
  http.Response workplaces = http.Response('{}', 404);

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) {
    posts.add(endpoint);
    return answer.future;
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    gets.add(endpoint);
    if (endpoint.endsWith('/my-workplaces')) {
      if (workplaces.statusCode == 404) {
        throw ApiException(message: 'Not found', statusCode: 404);
      }
      return workplaces;
    }
    return http.Response('{}', 404);
  }
}

Workplace _job({bool gm = true, bool shift = true}) => Workplace(
  id: 'eat',
  businessName: "Chef Abby's",
  vertical: 'Eat',
  roleLabel: gm ? 'General manager' : 'Waiter',
  highestRole: gm,
  hasPresenceDevice: false,
  todayShift: shift
      ? WorkplaceShift(
          id: 'eat-today',
          start: DateTime(2026, 12, 16, 8),
          end: DateTime(2026, 12, 16, 16),
          label: 'Lunch service',
        )
      : null,
);

WorkerDashboard _dash({required bool gm}) => WorkerDashboard.fromJson({
  'employee': {
    'id': 'e1',
    'businessProfileId': 'b1',
    'userId': 'u1',
    'role': gm ? 'MANAGER' : 'STAFF',
    'status': 'ACTIVE',
    'title': gm ? 'General manager' : 'Waiter',
    'createdAt': '2026-01-01T00:00:00.000',
    'businessProfile': {
      'businessName': "Chef Abby's",
      'category': 'FOOD_BEVERAGE',
    },
    'user': {'username': 'kofi'},
  },
  'salaryInfo': {
    'type': 'SALARY',
    'monthlySalary': 3800,
    'expectedAccrued': 1786,
    'netAccrued': 1686,
    'daysUntilPayday': 12,
  },
  'ewaAvailable': 460,
  'teamOnDuty': [
    {'name': 'Abena Owusu', 'role': 'WAITER', 'shiftLabel': 'Floor'},
  ],
});

Future<_Server> _pump(
  WidgetTester tester, {
  required bool gm,
  bool shift = true,
  List<Workplace>? jobs,
  bool failAccessOnce = false,
  bool floorAccess = false,
  AzTier? tier,
  bool withTide = false,
  bool reduceMotion = false,
  Set<String>? eatRights,
  String? station,
  Set<String>? hotelRights,
  WorkSchedule schedule = WorkSchedule.unknown,
  Future<WorkToday> Function()? loadToday,
  GoRouter? router,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final server = _Server(Completer<http.Response>());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (tier != null) fixedTier(tier),
        apiClientProvider.overrideWithValue(server),
        workSessionProvider.overrideWith(
          (ref) => WorkSessionNotifier(
            ref,
            minPending: Duration.zero,
            retryEvery: const Duration(hours: 1),
          ),
        ),
        myWorkplacesProvider.overrideWith(
          (ref) async =>
              jobs?.toList() ??
              [
                if (station != null)
                  Workplace(
                    id: station,
                    businessName: 'Test',
                    vertical: station,
                    roleLabel: gm ? 'General manager' : 'Staff',
                    highestRole: gm,
                  )
                else if (hotelRights != null)
                  Workplace(
                    id: 'stay',
                    businessName: 'The Courtyard',
                    vertical: 'Stay',
                    roleLabel: gm ? 'General manager' : 'Housekeeper',
                    highestRole: gm,
                  )
                else
                  _job(gm: gm, shift: shift),
              ],
        ),
        if (hotelRights != null) ...[
          frontDeskDayProvider.overrideWith(
            (ref, day) async =>
                const FrontDeskDay(arrivals: [], departures: [], inHouse: []),
          ),
          myRoomsProvider.overrideWith(
            (ref) async => const MyRooms(mine: [], open: [], doneToday: []),
          ),
        ],
        workerDashboardProvider.overrideWith((ref) async => _dash(gm: gm)),
        staffAccessProvider.overrideWith((ref) async {
          if (failAccessOnce) {
            failAccessOnce = false;
            throw StateError('offline');
          }
          if (station != null) {
            return StaffAccess(
              business: BusinessProfile.fromJson({
                'id': station,
                'bizId': 'BIZ-TEST',
                'businessName': 'Test',
                'category': station == 'Shop' ? 'RETAIL' : 'LOGISTICS',
              }),
              permissions: station == 'Shop'
                  ? {'retail.view', 'orders.view'}
                  : {'transit.counter.sell', 'transit.trips.view'},
            );
          }
          if (hotelRights != null) {
            return StaffAccess(
              business: BusinessProfile.fromJson({
                'id': 'stay',
                'businessName': 'The Courtyard',
                'category': 'HOSPITALITY',
              }),
              permissions: hotelRights,
            );
          }
          if (floorAccess || eatRights != null) {
            return StaffAccess(
              business: BusinessProfile.fromJson({
                'id': 'eat',
                'businessName': 'Restaurant',
                'category': 'FOOD_BEVERAGE',
              }),
              permissions:
                  eatRights?.toSet() ?? const {'restaurant.floor.serve'},
            );
          }
          return null;
        }),
        myShiftsProvider.overrideWith((ref) async => <Shift>[]),
        workScheduleProvider.overrideWith((ref) async => schedule),
        workTodayProvider.overrideWith(
          (ref) async => loadToday != null
              ? await loadToday()
              : const WorkToday(
                  metrics: [('Tables', '5'), ('Orders', '14'), ('Tips', null)],
                  target: WorkTarget(label: 'Drinks upsell', done: 6, of: 10),
                ),
        ),
        workOpenItemsProvider.overrideWith(
          (ref) async => const WorkOpenItems(
            known: true,
            items: ['Table 7: bill GH₵ 186.00 not paid'],
            handOver: [
              WorkHandOver(id: 'h0', name: 'Fiifi Ansah', until: '22:00'),
            ],
          ),
        ),
      ],
      child: router != null
          ? MaterialApp.router(routerConfig: router)
          : MaterialApp(
              builder: withTide
                  ? (context, child) => MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(disableAnimations: reduceMotion),
                      child: ToneTideHost(
                        enabled: tier == AzTier.full,
                        child: child!,
                      ),
                    )
                  : null,
              home: const WorkShellScreen(),
            ),
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return server;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets(
    'Today can retry a failed brief, shows the fourth metric and opens the current schedule',
    (tester) async {
      var available = false;
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const WorkShellScreen()),
          GoRoute(
            path: '/worker/shifts',
            builder: (_, __) => const Scaffold(body: Text('Personal roster')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await _pump(
        tester,
        gm: false,
        router: router,
        loadToday: () async => !available
            ? WorkToday.none
            : const WorkToday(
                metrics: [
                  ('Later today', '0'),
                  ('Cover requests', '1'),
                  ('Waiting at station', '7'),
                  ('You acknowledged', '3'),
                ],
                scheduleLink: (business: 'eat', shift: 'shift1'),
              ),
      );
      tester.view.physicalSize = const Size(390, 2000);
      final c = ProviderScope.containerOf(
        tester.element(find.byType(WorkShellScreen)),
        listen: false,
      );
      c
          .read(workSessionProvider.notifier)
          .hydrate(
            _job(gm: false),
            Shift.fromJson({
              'id': 'shift1',
              'businessProfileId': 'eat',
              'status': 'CLOCKED_IN',
              'clockedInAt': '2026-12-16T08:02:00.000',
            }),
          );
      await _settle(tester);
      final retry = find.byKey(const ValueKey('work-brief-retry'));
      expect(
        find.text('Your shift totals could not be checked.'),
        findsOneWidget,
      );
      available = true;
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await _settle(tester);
      expect(find.text('You acknowledged'), findsOneWidget);
      expect(find.text('Waiting at station'), findsOneWidget);
      expect(retry, findsNothing);
      final open = find.byKey(const ValueKey('work-brief-schedule'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await _settle(tester);
      expect(find.text('Personal roster'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final station in ['Shop', 'Ride']) {
    testWidgets(
      '$station staff can jump to a second permitted station from Today',
      (tester) async {
        final shop = station == 'Shop';
        await _pump(tester, gm: false, station: station);
        final target = find.byKey(
          ValueKey(shop ? 'today-pickups' : 'today-counter'),
        );
        expect(
          find.byKey(ValueKey(shop ? 'today-till' : 'today-trip')),
          findsNothing,
        );
        await tester.ensureVisible(target);
        await tester.tap(target);
        await _settle(tester);
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(WorkShellScreen)),
        );
        if (shop) {
          expect(scope.read(shopStationProvider(station)), ShopView.pickups);
        } else {
          expect(
            scope.read(rideStationProvider(station)),
            RideLiveView.summary,
          );
        }
        await tester.tap(find.byKey(const ValueKey('work-tab-Today')));
        await _settle(tester);
        final first = find.byKey(const ValueKey('today-station'));
        expect(
          find.descendant(
            of: first,
            matching: find.text(shop ? 'Pickups' : 'Trip summary'),
          ),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('Stay staff can open housekeeping directly from Today', (
    tester,
  ) async {
    await _pump(
      tester,
      gm: false,
      hotelRights: {'hotel.front_desk.manage', 'hotel.housekeeping.manage'},
    );
    final housekeeping = find.byKey(const ValueKey('today-rooms'));
    await tester.ensureVisible(housekeeping);
    await tester.tap(housekeeping);
    await _settle(tester);
    expect(find.byKey(const ValueKey('work-tab-Rooms')), findsOneWidget);
    expect(find.text('0 assigned  /  0 to take'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  for (final gm in [true, false]) {
    testWidgets(
      'Stay permits the event tool with only publishing rights (manager $gm)',
      (tester) async {
        await _pump(tester, gm: gm, hotelRights: {'marketing.publish'});
        expect(find.byKey(const ValueKey('work-news')), findsOneWidget);
        expect(find.text('News and events'), findsOneWidget);
        expect(find.byKey(const ValueKey('work-event-entry')), findsNothing);
        expect(find.text('News to followers'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  for (final gm in [true, false]) {
    testWidgets(
      'Stay door attendants get a direct task without marketing rights (manager $gm)',
      (tester) async {
        await _pump(tester, gm: gm, hotelRights: {'hotel.events.admit'});
        expect(find.byKey(const ValueKey('work-event-entry')), findsOneWidget);
        expect(find.byKey(const ValueKey('work-news')), findsNothing);
        expect(find.byKey(const ValueKey('work-rooms')), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('Stay housekeeping alone has no event publishing shortcut', (
    tester,
  ) async {
    await _pump(tester, gm: false, hotelRights: {'hotel.housekeeping.manage'});
    expect(find.byKey(const ValueKey('work-news')), findsNothing);
    expect(find.text('News and events'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Stay staff with marketing view only keep their news shortcut', (
    tester,
  ) async {
    await _pump(tester, gm: false, hotelRights: {'marketing.view'});
    expect(find.text('News to followers'), findsOneWidget);
    expect(find.text('News and events'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Restaurant publishing rights do not grant hotel event access', (
    tester,
  ) async {
    await _pump(tester, gm: false, eatRights: {'marketing.publish'});
    expect(find.byKey(const ValueKey('work-news')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  for (final station in ['Shop', 'Ride']) {
    testWidgets('$station manager opens the chosen permitted tool directly', (
      tester,
    ) async {
      final shop = station == 'Shop';
      await _pump(
        tester,
        gm: true,
        station: station,
        schedule: shop ? const WorkSchedule(known: true) : WorkSchedule.unknown,
      );
      expect(
        find.text(
          shop
              ? 'No shift scheduled for the rest of today'
              : 'Schedule unavailable',
        ),
        findsOneWidget,
      );
      final target = find.byKey(
        ValueKey(shop ? 'manage-shop-pickups' : 'manage-ride-counter'),
      );
      expect(target.hitTestable(), findsOneWidget);
      expect(
        find.byKey(ValueKey(shop ? 'manage-shop-till' : 'manage-ride-trip')),
        findsNothing,
      );
      final back = find.byKey(const ValueKey('work-nav-back'));
      final origin = tester.getCenter(back);
      await tester.tap(target);
      await _settle(tester);
      expect(tester.getCenter(back), origin);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(WorkShellScreen)),
      );
      if (shop) {
        expect(scope.read(shopStationProvider(station)), ShopView.pickups);
      } else {
        expect(scope.read(rideStationProvider(station)), RideLiveView.summary);
      }
    });
  }
  testWidgets(
    'Stay manager opens either station from Business with the same detached Back',
    (tester) async {
      await _pump(
        tester,
        gm: true,
        hotelRights: {'hotel.front_desk.manage', 'hotel.housekeeping.manage'},
      );
      final back = find.byKey(const ValueKey('work-nav-back'));
      final origin = tester.getCenter(back);
      for (final rooms in [true, false]) {
        await tester.tap(find.text(rooms ? 'My rooms' : 'Front desk').first);
        await _settle(tester);
        expect(
          find.byKey(
            ValueKey(rooms ? 'work-tab-Rooms' : 'work-tab-Front desk'),
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            rooms ? '0 assigned  /  0 to take' : '0 arriving  /  0 leaving',
          ),
          findsOneWidget,
        );
        expect(tester.getCenter(back), origin);
        await tester.tap(find.byKey(const ValueKey('work-tab-Business')));
        await _settle(tester);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('an empty list overrides the last active manager dashboard', (
    tester,
  ) async {
    final jobs = [
      const Workplace(
        id: 'b1',
        businessName: 'Restaurant',
        vertical: 'Eat',
        roleLabel: 'General manager',
        highestRole: true,
      ),
    ];
    await _pump(tester, gm: true, jobs: jobs);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(WorkShellScreen)),
      listen: false,
    );
    expect(container.read(workShellWorkplaceProvider)?.highestRole, isTrue);
    jobs.clear();
    container.invalidate(myWorkplacesProvider);
    await _settle(tester);
    expect(container.read(workShellWorkplaceProvider), isNull);
    expect(find.byKey(const ValueKey('work-tab-band')), findsNothing);
    expect(find.text('You are not an active employee'), findsOneWidget);
  });

  test(
    'only a missing workplace endpoint permits the legacy dashboard',
    () async {
      final server = _Server(Completer<http.Response>());
      final scope = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(server),
          businessServiceProvider.overrideWithValue(
            BusinessService(apiClient: server),
          ),
          workerDashboardProvider.overrideWith((ref) async => _dash(gm: true)),
        ],
      );
      addTearDown(scope.dispose);
      await scope.read(workerDashboardProvider.future);
      expect(scope.read(workShellWorkplaceProvider), isNull);
      await expectLater(
        scope.read(myWorkplacesProvider.future),
        throwsA(isA<WorkplaceListUnsupported>()),
      );
      expect(scope.read(workShellWorkplaceProvider)?.id, 'b1');
      for (final response in [
        http.Response('{}', 503),
        http.Response('{}', 403),
        http.Response('{}', 200),
        http.Response('{"workplaces":[{}]}', 200),
      ]) {
        server.workplaces = response;
        scope.invalidate(myWorkplacesProvider);
        await expectLater(
          scope.read(myWorkplacesProvider.future),
          throwsFormatException,
        );
        expect(scope.read(workShellWorkplaceProvider), isNull);
      }
      server.workplaces = http.Response('{"workplaces":[]}', 200);
      scope.invalidate(myWorkplacesProvider);
      await scope.read(myWorkplacesProvider.future);
      expect(scope.read(workShellWorkplaceProvider), isNull);
      expect(await scope.read(staffAccessProvider.future), isNull);
      expect(
        server.gets.every((url) => url.endsWith('/my-workplaces')),
        isTrue,
      );
    },
  );

  testWidgets('a live shift pins the job but never the former manager role', (
    tester,
  ) async {
    final jobs = [_job()];
    await _pump(tester, gm: true, jobs: jobs);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(WorkShellScreen)),
      listen: false,
    );
    container
        .read(workSessionProvider.notifier)
        .hydrate(
          jobs.single,
          Shift.fromJson({
            'id': 'shift1',
            'businessProfileId': 'eat',
            'status': 'CLOCKED_IN',
            'clockedInAt': '2026-12-16T08:02:00.000',
          }),
        );
    await _settle(tester);
    final manager = find.byKey(const ValueKey('work-mode-business'));
    expect(manager, findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    jobs[0] = _job(gm: false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);
    expect(manager, findsNothing);
    expect(container.read(workShellWorkplaceProvider)?.roleLabel, 'Waiter');
    jobs[0] = const Workplace(
      id: 'other',
      businessName: 'Other job',
      vertical: 'Shop',
      roleLabel: 'Manager',
      highestRole: true,
    );
    container.invalidate(myWorkplacesProvider);
    await _settle(tester);
    expect(container.read(workShellWorkplaceProvider), isNull);
    expect(find.byKey(const ValueKey('work-tab-band')), findsNothing);
    expect(find.byKey(const ValueKey('work-end-shift')), findsOneWidget);
    expect(container.read(workSessionProvider).shiftId, 'shift1');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an old grant never opens tasks under another workplace', (
    tester,
  ) async {
    final jobs = [_job(gm: false)];
    await _pump(
      tester,
      gm: false,
      jobs: jobs,
      eatRights: {'customers.messages'},
    );
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(WorkShellScreen)),
      listen: false,
    );
    await tester.tap(find.byKey(const ValueKey('work-tab-Work')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('work-chats')), findsOneWidget);
    jobs[0] = const Workplace(
      id: 'different',
      businessName: 'Another restaurant',
      vertical: 'Eat',
      roleLabel: 'Waiter',
    );
    scope.invalidate(myWorkplacesProvider);
    await _settle(tester);
    expect(find.byKey(const ValueKey('work-chats')), findsNothing);
    expect(find.text('Could not check your workplace.'), findsOneWidget);
    jobs[0] = _job(gm: false);
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('work-chats')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('returning from the background drops a revoked role', (
    tester,
  ) async {
    final rights = {'marketing.view'};
    await _pump(tester, gm: false, eatRights: rights);
    await tester.tap(find.byKey(const ValueKey('work-tab-Work')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('work-reviews')), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    rights.clear();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);
    expect(find.byKey(const ValueKey('work-reviews')), findsNothing);
    expect(find.textContaining('Open Team for shift swaps'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'customer chat access opens the same tool on Work without granting team or money controls',
    (tester) async {
      await _pump(tester, gm: false, eatRights: {'customers.messages'});
      await tester.tap(find.byKey(const ValueKey('work-tab-Work')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('work-chats')), findsOneWidget);
      expect(find.byKey(const ValueKey('work-people')), findsNothing);
      expect(find.byKey(const ValueKey('work-money')), findsNothing);
      expect(find.textContaining('Open Team for shift swaps'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('Stay housekeeping has no reception switch or desk shortcut', (
    tester,
  ) async {
    await _pump(tester, gm: false, hotelRights: {'hotel.housekeeping.manage'});
    await tester.tap(find.byKey(const ValueKey('work-tab-Rooms')));
    await _settle(tester);
    expect(find.text('My rooms'), findsOneWidget);
    expect(find.byKey(const ValueKey('stay-view-arrivals')), findsNothing);
    expect(find.byKey(const ValueKey('work-front-desk')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'a marketer can find reviews without a contradictory empty state',
    (tester) async {
      await _pump(tester, gm: false, eatRights: {'marketing.view'});
      await tester.tap(find.byKey(const ValueKey('work-tab-Work')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('work-reviews')), findsOneWidget);
      expect(find.textContaining('No tools for your role'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'the active tab follows a waiter from Floor to Bookings and back',
    (tester) async {
      await _pump(tester, gm: false, floorAccess: true);
      await tester.tap(find.byKey(const ValueKey('work-tab-Floor')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('eat-view-bookings')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('work-tab-Bookings')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('eat-view-floor')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('work-tab-Floor')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'A failed staff lookup allows a retry before declaring no tools',
    (tester) async {
      await _pump(tester, gm: false, failAccessOnce: true);
      await tester.tap(find.byKey(const ValueKey('work-tab-Floor')));
      await _settle(tester);
      expect(
        find.textContaining('Could not check your permissions'),
        findsOneWidget,
      );
      expect(find.textContaining('No tools for your role'), findsNothing);
      await tester.tap(find.text('Retry'));
      await _settle(tester);
      expect(find.textContaining('No tools for your role'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'a General manager lands on My Business, On Shift is one tap away',
    (tester) async {
      await _pump(tester, gm: true);
      expect(
        find.byKey(const ValueKey('work-business-start-shift')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('work-tab-band')), findsOneWidget);
      final back = find.byKey(const ValueKey('work-nav-back'));
      final position = tester.getCenter(back);
      for (final label in ['Floor', 'Team', 'Me', 'Business']) {
        final tab = find.byKey(ValueKey('work-tab-$label'));
        expect(tester.getSize(tab).shortestSide, greaterThanOrEqualTo(48));
        await tester.tap(tab);
        await _settle(tester);
        expect(tester.getCenter(back), position);
        expect(
          find.byKey(const ValueKey('work-business-start-shift')),
          label == 'Business' ? findsOneWidget : findsNothing,
        );
        if (label == 'Me') {
          expect(find.byKey(const ValueKey('work-me-accrued')), findsOneWidget);
        }
      }

      await tester.tap(find.byKey(const ValueKey('work-mode-shift')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('work-tab-band')), findsOneWidget);
      expect(find.text('You are off shift'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('work-mode-business')));
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('work-business-start-shift')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Work keeps the manager controls clear of the safe area on a small phone',
    (tester) async {
      await _pump(tester, gm: true);
      tester.view.physicalSize = const Size(360, 640);
      tester.view.padding = const FakeViewPadding(bottom: 24);
      await _settle(tester);
      final dock = find.byKey(const ValueKey('work-tab-band'));
      final back = find.byKey(const ValueKey('work-nav-back'));
      expect(tester.getBottomLeft(dock).dy, lessThanOrEqualTo(616));
      expect(tester.getRect(back).right, lessThan(tester.getRect(dock).left));
      for (final label in ['Business', 'Floor', 'Team', 'Me']) {
        final tab = find.byKey(ValueKey('work-tab-$label'));
        expect(tab.hitTestable(), findsOneWidget);
        expect(tester.getSize(tab).shortestSide, greaterThanOrEqualTo(48));
      }
      await tester.tap(find.byKey(const ValueKey('work-tab-Me')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('work-mode-shift')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('work-tab-Today')), findsOneWidget);
      expect(find.byKey(const ValueKey('work-me-accrued')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Today opens the permitted station without going through the tools list',
    (tester) async {
      await _pump(tester, gm: false, floorAccess: true);
      final open = find.byKey(const ValueKey('today-station'));
      await tester.ensureVisible(open);
      await tester.tap(open);
      await _settle(tester);
      expect(find.text('My tables'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'a staff member can open the till directly from Today when authorised',
    (tester) async {
      await _pump(
        tester,
        gm: false,
        eatRights: {
          'orders.manage',
          'restaurant.menu.view',
          'restaurant.dinein.manage',
          'restaurant.kitchen.view',
        },
      );
      final till = find.byKey(const ValueKey('today-till'));
      await tester.ensureVisible(till);
      await tester.tap(till);
      await _settle(tester);
      expect(find.byKey(const ValueKey('work-tab-Till')), findsOneWidget);
      expect(find.text('Takeaway till'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final gm in [false, true]) {
    testWidgets(
      'a station shortcut returns to its dashboard, then the dock clears history (manager $gm)',
      (tester) async {
        await _pump(tester, gm: gm, floorAccess: true);
        final target = gm
            ? find.text('Floor').first
            : find.byKey(const ValueKey('today-station'));
        await tester.ensureVisible(target);
        await tester.pump();
        final before = tester.getCenter(target);
        await tester.tap(target);
        await _settle(tester);
        expect(find.text('My tables'), findsOneWidget);
        final label = gm ? 'Business' : 'Today';
        expect(find.byTooltip('Back to $label'), findsOneWidget);
        if (gm) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.byKey(const ValueKey('work-nav-back')));
        }
        await _settle(tester);
        expect(tester.getCenter(target), before);
        expect(find.byTooltip('Back to Azaman'), findsOneWidget);
        await tester.tap(target);
        await _settle(tester);
        await tester.tap(find.byKey(const ValueKey('work-tab-Me')));
        await _settle(tester);
        expect(find.byTooltip('Back to Azaman'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final (tier, reduced) in [
    (AzTier.full, false),
    (AzTier.full, true),
    (AzTier.lite, false),
    (AzTier.still, false),
  ]) {
    testWidgets(
      'Work moves its measured sheet only with full motion ($tier, reduced $reduced)',
      (tester) async {
        await _pump(
          tester,
          gm: false,
          tier: tier,
          withTide: true,
          reduceMotion: reduced,
        );
        final header = find.byKey(const ValueKey('work-tide-header'));
        final sheet = find.byKey(const ValueKey('work-tide-sheet'));
        final dock = find.byKey(const ValueKey('work-tab-Me'));
        final top = tester.getTopLeft(sheet).dy;
        final anchor = tester.widget<ToneTide>(header);
        final join = find.byKey(const ValueKey('work-tone-seam'));
        final seam = tester.widget<ToneSeam>(join);
        expect(seam.upper, anchor.upper);
        expect(seam.lower, anchor.lower);
        expect(tester.getBottomLeft(join).dy, closeTo(top, .01));
        expect(tester.getSize(join).width, tester.getSize(sheet).width);
        expect(anchor.anchor, isTrue);
        expect(tester.getBottomLeft(header).dy, closeTo(top, .01));
        expect(tester.widget<ToneTide>(sheet).lower, anchor.lower);
        double? origin() =>
            ToneTideHost.departureFraction(tester.element(header));
        expect(origin(), isNull);
        await tester.tap(dock);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        if (tier == AzTier.full && !reduced) {
          expect(origin(), closeTo(top / 844, .001));
        } else {
          expect(origin(), isNull);
        }
        await tester.pump(ToneTideHost.duration);
        expect(origin(), isNull);
        await tester.tap(dock);
        await tester.pump();
        expect(
          origin(),
          isNull,
          reason: 'Reselecting a tab keeps the sheet still.',
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final tier in AzTier.values) {
    testWidgets('Work changes direction on interruption at $tier', (
      tester,
    ) async {
      await _pump(tester, gm: false, tier: tier);
      double offset() => tester
          .widget<FractionalTranslation>(
            find.byKey(const ValueKey('work-panel-travel')),
          )
          .translation
          .dx;
      double opacity() => tester
          .widget<Opacity>(find.byKey(const ValueKey('work-panel-focus')))
          .opacity;
      final today = find.byKey(const ValueKey('work-tab-Today'));
      final point = tester.getCenter(today);
      expect(offset(), 0);
      await tester.tap(find.byKey(const ValueKey('work-tab-Me')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(offset(), tier == AzTier.full ? greaterThan(0) : equals(0));
      expect(opacity(), tier == AzTier.still ? equals(1) : lessThan(1));
      expect(tester.getCenter(today), point);
      await tester.tap(today);
      await tester.pump();
      expect(offset(), tier == AzTier.full ? lessThan(0) : equals(0));
      await _settle(tester);
      expect(offset(), 0);
      expect(opacity(), 1);
      expect(find.text('You are off shift'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Work uses Home navigation sizing and solid selection', (
    tester,
  ) async {
    await _pump(tester, gm: false);
    final band = find.byKey(const ValueKey('work-tab-band'));
    final back = find.byKey(const ValueKey('work-nav-back'));
    Finder tab(String label) => find.byKey(ValueKey('work-tab-$label'));
    Finder glyph(String label, IconData icon) =>
        find.descendant(of: tab(label), matching: find.byIcon(icon));

    expect(tester.getSize(back), const Size.square(NavBandMetrics.sideButton));
    expect(tester.getSize(band).width, NavBandMetrics.maxBarWidth);
    expect(
      tester.getSize(band).height,
      NavBandMetrics.itemHeight + NavBandMetrics.barExtra,
    );
    expect(glyph('Today', HugeIconsSolid.home01), findsOneWidget);
    expect(glyph('Me', HugeIconsStroke.user), findsOneWidget);
    final position = tester.getRect(band);
    await tester.tap(tab('Me'));
    await _settle(tester);
    expect(glyph('Today', HugeIconsStroke.home01), findsOneWidget);
    expect(glyph('Me', HugeIconsSolid.user), findsOneWidget);
    expect(tester.getRect(band), position);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('staff land on Today with no My Business switch', (tester) async {
    await _pump(tester, gm: false);
    expect(find.byKey(const ValueKey('work-mode-business')), findsNothing);
    expect(find.text('You are off shift'), findsOneWidget);
    expect(find.byKey(const ValueKey('work-tab-band')), findsOneWidget);
    expect(find.byTooltip('Back to Azaman'), findsOneWidget);
    expect(find.byKey(const ValueKey('work-back')), findsNothing);
    expect(find.byKey(const ValueKey('work-header-workplace')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('work-nav-back'))).shortestSide,
      greaterThanOrEqualTo(48),
    );
    // The Work tab carries the role's name.
    expect(find.byKey(const ValueKey('work-tab-Floor')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Eat managers can jump straight to the floor without duplicate tools',
    (tester) async {
      await _pump(tester, gm: true, floorAccess: true);
      expect(find.byKey(const ValueKey('work-floor')), findsNothing);
      await tester.tap(find.text('Floor').first);
      await _settle(tester);
      expect(find.text('My tables'), findsOneWidget);
      expect(find.byKey(const ValueKey('work-floor')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a confirmed waiter goes to the floor even after visiting Today',
    (tester) async {
      final server = await _pump(tester, gm: false, floorAccess: true);
      for (final label in ['Floor', 'Today']) {
        await tester.tap(find.byKey(ValueKey('work-tab-$label')));
        await _settle(tester);
      }
      expect(server.gets, isNot(contains('/dine-in/floor/attention')));
      await tester.tap(find.byKey(const ValueKey('work-start-shift')));
      await _settle(tester);
      server.answer.complete(
        http.Response(
          jsonEncode({
            'success': true,
            'serverTime': '2026-12-16T08:02:07.000',
            'shift': {
              'id': 'eat-today',
              'status': 'CLOCKED_IN',
              'clockedInAt': '2026-12-16T08:02:07.000',
            },
          }),
          200,
        ),
      );
      await _settle(tester);
      expect(find.text('You are on shift'), findsOneWidget);
      expect(
        find.text('Confirmed by Chef Abby\'s at 08:02:07'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('work-clock-go-today')));
      await _settle(tester);
      expect(find.text('My tables'), findsOneWidget);
      expect(server.gets, contains('/dine-in/floor/attention'));
      await tester.tap(find.byKey(const ValueKey('work-tab-Today')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('work-end-shift')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('an earlier end-shift sheet cannot close a replacement shift', (
    tester,
  ) async {
    final server = await _pump(tester, gm: false);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(WorkShellScreen)),
      listen: false,
    );
    final session = container.read(workSessionProvider.notifier);
    void restore(String id) => session.hydrate(
      _job(gm: false),
      Shift.fromJson({
        'id': id,
        'businessProfileId': 'eat',
        'status': 'CLOCKED_IN',
        'clockedInAt': '2026-12-16T08:02:00.000',
      }),
    );
    restore('first');
    await _settle(tester);
    final end = find.byKey(const ValueKey('work-end-shift'));
    await tester.ensureVisible(end);
    await tester.tap(end);
    await _settle(tester);
    session.dismiss();
    restore('next');
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('work-end-confirm')));
    await _settle(tester);
    expect(server.posts, isEmpty);
    expect(container.read(workSessionProvider).shiftId, 'next');
    expect(container.read(workSessionProvider).phase, WorkPhase.onShift);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('clock-in waits on the server, then confirms with its time', (
    tester,
  ) async {
    final server = await _pump(tester, gm: false);
    await tester.tap(find.byKey(const ValueKey('work-start-shift')));
    await _settle(tester);

    // Sent, not confirmed: not on shift, hours not counted.
    expect(
      server.posts.single,
      '/business-os/employees/shifts/eat-today/clock-in',
    );
    expect(find.text('Clocking in...'), findsOneWidget);
    expect(find.textContaining('not clocked in'), findsOneWidget);
    expect(find.byKey(const ValueKey('work-clock-cancel')), findsOneWidget);

    server.answer.complete(
      http.Response(
        jsonEncode({
          'success': true,
          'serverTime': '2026-12-16T08:02:07.000',
          'shift': {
            'id': 'eat-today',
            'status': 'CLOCKED_IN',
            'clockedInAt': '2026-12-16T08:02:07.000',
          },
        }),
        200,
      ),
    );
    await _settle(tester);
    expect(find.text('You are on shift'), findsOneWidget);
    expect(find.text('Confirmed by Chef Abby\'s at 08:02:07'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('work-clock-go-today')));
    await _settle(tester);
    // On Today: the timer runs and the end-of-shift button is there.
    expect(find.byKey(const ValueKey('work-end-shift')), findsOneWidget);
    expect(find.text('You are off shift'), findsNothing);
    // Unknown tips read a dash, never zero.
    expect(find.text('—'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Today never calls an unread schedule "no shift"', (
    tester,
  ) async {
    await _pump(tester, gm: false, shift: false);
    expect(
      find.textContaining('could not be read, so today\'s shift is unknown'),
      findsOneWidget,
    );
    expect(find.text('No shift scheduled today'), findsNothing);
    expect(find.text('Nothing scheduled yet.'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Today shows the shift the schedule names', (tester) async {
    final now = DateTime.now();
    await _pump(
      tester,
      gm: false,
      shift: false,
      schedule: WorkSchedule(
        known: true,
        shifts: [
          Shift(
            id: 'mine',
            businessProfileId: 'eat',
            employeeId: 'e1',
            shiftDate: now,
            startTime: now.subtract(const Duration(minutes: 5)),
            endTime: now.add(const Duration(hours: 8)),
            status: ShiftStatus.scheduled,
          ),
        ],
      ),
    );
    expect(find.textContaining('Your shift today is'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a read schedule with nothing in it says so', (tester) async {
    await _pump(
      tester,
      gm: false,
      shift: false,
      schedule: const WorkSchedule(known: true),
    );
    expect(find.text('No shift scheduled today'), findsOneWidget);
    expect(find.text('Nothing scheduled yet.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Shift cover keeps the workplace header and Back returns to Team',
    (tester) async {
      await _pump(tester, gm: false, floorAccess: true);
      await tester.tap(find.byKey(const ValueKey('work-tab-Team')));
      await _settle(tester);
      final back = find.byKey(const ValueKey('work-nav-back'));
      final point = tester.getCenter(back);
      final header = tester.getTopLeft(find.text('My team'));
      await tester.tap(find.byKey(const ValueKey('work-open-swaps')));
      await _settle(tester);
      expect(find.text('Open Shift Swaps'), findsNothing);
      expect(tester.getTopLeft(find.text('Shift swaps')), header);
      expect(tester.getCenter(back), point);
      await tester.tap(back);
      await _settle(tester);
      expect(find.text('My team'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Eat keeps shift tools and personal tools one tap away', (
    tester,
  ) async {
    await _pump(tester, gm: false, floorAccess: true);
    await tester.tap(find.byKey(const ValueKey('work-tab-Team')));
    await _settle(tester);
    expect(find.text('My team'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('work-open-swaps')).hitTestable(),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('work-tab-Me')));
    await _settle(tester);
    for (final key in ['shifts', 'payroll', 'time-off']) {
      expect(
        find.byKey(ValueKey('work-me-$key')).hitTestable(),
        findsOneWidget,
      );
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Me shows pay in cedi only', (tester) async {
    await _pump(tester, gm: false);
    await tester.tap(find.byKey(const ValueKey('work-tab-Me')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('work-me-accrued')), findsOneWidget);
    expect(find.textContaining('GH₵'), findsWidgets);
    expect(find.textContaining(r'$'), findsNothing);
    expect(find.textContaining('USDC'), findsNothing);
    expect(find.text('Withdraw'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
