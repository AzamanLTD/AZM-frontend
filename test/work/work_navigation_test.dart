// Finding your way in Work mode: the Work tab is named for what the member's
// rights open, follows the station on screen, keeps 48 point targets on the
// narrowest phones, and says its name, place and state to a screen reader.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/work/work_shell_screen.dart';
import 'package:azaman/work/work_ui.dart';

class _NoServer extends ApiClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => http.Response('{}', 404);
}

const _categories = {
  'Eat': 'FOOD_BEVERAGE',
  'Shop': 'RETAIL',
  'Stay': 'HOSPITALITY',
  'Ride': 'LOGISTICS',
  'Fuel': 'FUEL',
};

Workplace _place(String vertical, {bool gm = false, String id = 'w1'}) =>
    Workplace(
      id: id,
      businessName: 'Test Place',
      vertical: vertical,
      roleLabel: gm ? 'General manager' : 'Assistant',
      highestRole: gm,
    );

StaffAccess _access(String vertical, Set<String> rights) => StaffAccess(
  business: BusinessProfile.fromJson({
    'id': 'w1',
    'bizId': 'BIZ-TEST',
    'businessName': 'Test Place',
    'category': _categories[vertical],
  }),
  permissions: rights,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _open(
  WidgetTester tester,
  String vertical,
  Set<String> rights, {
  bool gm = false,
  bool secondJob = false,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(_NoServer()),
        myWorkplacesProvider.overrideWith(
          (ref) async => [
            _place(vertical, gm: gm),
            if (secondJob) _place('Eat', id: 'w2'),
          ],
        ),
        workerDashboardProvider.overrideWith(
          (ref) async => WorkerDashboard.fromJson({
            'employee': {
              'id': 'e1',
              'businessProfileId': 'w1',
              'userId': 'u1',
              'role': gm ? 'MANAGER' : 'STAFF',
              'status': 'ACTIVE',
              'createdAt': '2026-01-01T00:00:00.000',
              'businessProfile': {
                'businessName': 'Test Place',
                'category': _categories[vertical],
              },
              'user': {'username': 'kofi'},
            },
          }),
        ),
        staffAccessProvider.overrideWith(
          (ref) async => _access(vertical, rights),
        ),
        myShiftsProvider.overrideWith((ref) async => <Shift>[]),
        workScheduleProvider.overrideWith(
          (ref) async => const WorkSchedule(known: true),
        ),
        workTodayProvider.overrideWith((ref) async => WorkToday.none),
      ],
      child: const MaterialApp(home: WorkShellScreen()),
    ),
  );
  await _settle(tester);
}

Finder _tab(String label) => find.byKey(ValueKey('work-tab-$label'));

String _title(WidgetTester tester) =>
    tester.widget<WorkHeaderArt>(find.byType(WorkHeaderArt)).title;

void main() {
  Finder quick(String label) => find.byKey(ValueKey('work-quick-$label'));

  for (final (vertical, rights, tab, allowed, denied) in [
    ('Eat', {'restaurant.kitchen.view'}, 'Kitchen', 'Kitchen', 'Floor'),
    ('Shop', {'retail.view'}, 'Stock', 'Stock', 'Till'),
    ('Stay', {'hotel.housekeeping.manage'}, 'Rooms', 'My rooms', 'Front desk'),
    ('Ride', {'transit.counter.sell'}, 'Seats', 'Seats', 'Boarding'),
    (
      'Fuel',
      {'fuel.board.manage'},
      'Station',
      'Fuel and prices',
      'Customer chats',
    ),
  ]) {
    testWidgets('$vertical dock only offers authorised shortcuts', (
      tester,
    ) async {
      await _open(tester, vertical, rights, size: const Size(320, 640));
      await tester.longPress(_tab(tab));
      await _settle(tester);
      expect(quick(allowed), findsOneWidget);
      expect(quick(denied), findsNothing);
      expect(tester.getSize(quick(allowed)).height, greaterThanOrEqualTo(48));
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(quick(allowed), findsNothing);
      expect(_tab(tab), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'quick launch opens the chosen station without selecting the first',
    (tester) async {
      await _open(tester, 'Shop', {'retail.view', 'orders.view'});
      await tester.longPress(_tab('Stock'));
      await _settle(tester);
      await tester.tap(quick('Pickups'));
      await _settle(tester);
      expect(_title(tester), 'Pickups');
      expect(find.byTooltip('Back to Today'), findsOneWidget);
      expect(quick('Stock'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('account reset closes the dock sheet and keeps the shell', (
    tester,
  ) async {
    await _open(tester, 'Shop', {'retail.view'});
    final scope = ProviderScope.containerOf(
      tester.element(_tab('Stock')),
      listen: false,
    );
    await tester.longPress(_tab('Stock'));
    await _settle(tester);
    expect(quick('Stock'), findsOneWidget);
    scope.invalidate(workSessionProvider);
    await _settle(tester);
    expect(find.byType(BottomSheet), findsNothing);
    expect(_tab('Stock'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('rights refresh retires an open menu even for the same job', (
    tester,
  ) async {
    final rights = {'retail.view'};
    await _open(tester, 'Shop', rights);
    final scope = ProviderScope.containerOf(
      tester.element(_tab('Stock')),
      listen: false,
    );
    await tester.longPress(_tab('Stock'));
    await _settle(tester);
    expect(quick('Stock'), findsOneWidget);
    rights.clear();
    scope.invalidate(staffAccessProvider);
    await _settle(tester);
    expect(quick('Stock'), findsNothing);
    expect(find.text('Access changed. Close shortcuts'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  group('the Work tab name', () {
    const cases = <(String, Set<String>, String)>[
      ('Eat', {'restaurant.floor.serve'}, 'Floor'),
      ('Eat', {'restaurant.kitchen.view'}, 'Kitchen'),
      ('Eat', {'shifts.view'}, 'Work'),
      ('Shop', {'orders.manage'}, 'Till'),
      ('Shop', {'retail.view'}, 'Stock'),
      ('Shop', {'orders.view'}, 'Pickups'),
      ('Shop', {'shifts.view'}, 'Work'),
      ('Stay', {'hotel.front_desk.manage'}, 'Front desk'),
      ('Stay', {'hotel.guests.view'}, 'Front desk'),
      ('Stay', {'hotel.housekeeping.manage'}, 'Rooms'),
      ('Stay', {'shifts.view'}, 'Work'),
      ('Ride', {'transit.manifests.view', 'transit.manifests.manage'}, 'Trips'),
      ('Ride', {'shifts.view'}, 'Work'),
      ('Ride', {'transit.fleet.manage', 'transit.drivers.manage'}, 'Work'),
      ('Fuel', {'shifts.view'}, 'Station'),
    ];
    for (final (vertical, rights, name) in cases) {
      test('$vertical with ${rights.join(', ')} reads $name', () {
        final place = _place(vertical);
        final access = _access(vertical, rights);
        expect(workTabLabel(place, access: access), name);
        expect(
          workTabIcon(place, access: access) == workTabIcon(null),
          name == 'Work',
          reason: 'only the plain Work tab carries the briefcase',
        );
      });
    }
  });

  for (final (vertical, rights, first, segment, second) in [
    (
      'Shop',
      {'retail.view', 'orders.view'},
      'Stock',
      'shop-view-pickups',
      'Pickups',
    ),
    (
      'Ride',
      {'transit.counter.sell', 'transit.trips.view'},
      'Seats',
      'live-view-summary',
      'Summary',
    ),
  ]) {
    testWidgets('$vertical: tab and header follow the station on screen', (
      tester,
    ) async {
      await _open(tester, vertical, rights);
      await tester.tap(_tab(first));
      await _settle(tester);
      expect(_title(tester), first);

      await tester.tap(find.byKey(ValueKey(segment)));
      await _settle(tester);
      expect(_tab(second), findsOneWidget);
      expect(_tab(first), findsNothing);
      expect(_title(tester), second);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a role with no station is not promised one', (tester) async {
    await _open(tester, 'Ride', {'shifts.view'});
    expect(_tab('Trips'), findsNothing);
    await tester.tap(_tab('Work'));
    await _settle(tester);
    expect(_title(tester), 'Work');
    await tester.pumpWidget(const SizedBox());
  });

  for (final width in [280.0, 320.0]) {
    testWidgets('every control keeps 48 points at ${width.toInt()} wide', (
      tester,
    ) async {
      await _open(
        tester,
        'Shop',
        {'retail.view', 'orders.view'},
        gm: true,
        size: Size(width, 653),
      );
      expect(_title(tester), 'Business');
      for (final target in [
        for (final name in ['Business', 'Stock', 'Team', 'Me']) _tab(name),
        find.byKey(const ValueKey('work-nav-back')),
        find.byKey(const ValueKey('work-mode-business')),
        find.byKey(const ValueKey('work-mode-shift')),
      ]) {
        expect(target.hitTestable(), findsOneWidget);
        expect(tester.getSize(target).shortestSide, greaterThanOrEqualTo(48));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a screen reader hears the name, place and state of each tab', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, 'Shop', {'retail.view'}, gm: true);
    for (final (label, selected) in [
      ('Business, Tab 1 of 4', true),
      ('Stock, Tab 2 of 4', false),
      ('My Business', true),
      ('On Shift', false),
    ]) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(
          label: label,
          isButton: true,
          isSelected: selected,
          hasTapAction: true,
          hasLongPressAction: label.startsWith('Stock,'),
          hint: label.startsWith('Stock,') ? 'Hold for work shortcuts' : null,
        ),
        reason: label,
      );
    }
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  for (final secondJob in [false, true]) {
    testWidgets(
      secondJob
          ? 'two jobs: the header is a button that changes workplace'
          : 'one job: the header is not a button that does nothing',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await _open(tester, 'Shop', {'retail.view'}, secondJob: secondJob);
        final header = find.byKey(const ValueKey('work-header-workplace'));
        expect(tester.widget<InkWell>(header).onTap != null, secondJob);
        expect(
          tester.getSemantics(
            find.bySemanticsLabel('Work mode, Test Place, Assistant'),
          ),
          isSemantics(isButton: secondJob, hasTapAction: secondJob),
        );
        semantics.dispose();
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
