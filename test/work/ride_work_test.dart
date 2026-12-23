// Work mode, Ride: trip hub, seat sales, counter and vehicle assignment
// (proposed contract, demo).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/work_ride_handlers.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/ride/ride_data.dart';
import 'package:azaman/work/ride/work_ride_tab.dart';
import 'package:azaman/work/work_ui.dart';

ApiClient _demoApi() => ApiClient(
  client: MockClient((req) async {
    final path = req.url.path.replaceFirst(RegExp(r'^.*/api'), '');
    final endpoint = req.url.hasQuery ? '$path?${req.url.query}' : path;
    final body = req.body.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(req.body) as Map);
    final http.Response? res = switch (req.method) {
      'GET' => await DemoServer.get(endpoint),
      'POST' => await DemoServer.post(endpoint, body),
      'PATCH' => await DemoServer.patch(endpoint, body),
      _ => null,
    };
    return res ?? http.Response('{"success":false}', 404);
  }),
);

RideService _svc() => RideService(_demoApi());

Future<void> _frames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _real(WidgetTester tester, [int ms = 250]) =>
    tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));

StaffAccess _access(Set<String> rights) => StaffAccess(
  business: BusinessProfile.fromJson({
    'id': 'b1',
    'bizId': 'AZB-RIDE01',
    'businessName': 'Accra Coach Lines',
    'category': 'LOGISTICS',
  }),
  permissions: rights,
);

const _crew = {'transit.manifests.view', 'transit.manifests.manage'};
const _dispatch = {..._crew, 'transit.fleet.manage', 'transit.drivers.manage'};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    DemoState.instance.reset();
    DemoState.instance.workMode = true;
    demoRideApproveAfter = const Duration(seconds: 7);
    SocketService.instance.disconnect();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });

  group('the demo trip', () {
    test('seats, vehicle and driver are seeded and agree', () async {
      final t = await _svc().trip();
      expect(t.route, 'Accra to Kumasi');
      expect(t.vehicleName, contains('Coaster'));
      expect(t.driver, 'Kofi A.');
      expect(t.fare, 18000);
      expect(t.total, 33);
      expect(t.soldOnline! + t.soldCounter! + t.free!, 33);
      final map = await _svc().seatMap(t.id);
      expect(map.seats.where((s) => s.status == 'FREE').length, 7);
      expect(map.seats.where((s) => s.status == 'HELD').length, 1);
    });

    test(
      'a cash sale turns the seat sold at once and counts the cash',
      () async {
        final before = await _svc().summary('trip-a');
        final s = await _svc().sell(
          'trip-a',
          seats: ['2B', '2C'],
          name: 'Esi Owusu',
          phone: '',
          method: 'CASH',
          key: 'k1',
        );
        expect(s.paid, isTrue);
        expect(s.amount, 36000);
        final after = await _svc().summary('trip-a');
        expect(after.cash, before.cash! + 36000);
        expect(after.momo, before.momo);
        final map = await _svc().seatMap('trip-a');
        expect(map.seats.firstWhere((x) => x.id == '2B').status, 'SOLD');
      },
    );

    test('the same key never sells twice', () async {
      final a = await _svc().sell(
        'trip-a',
        seats: ['4A'],
        name: 'Kojo',
        phone: '',
        method: 'CASH',
        key: 'same',
      );
      final b = await _svc().sell(
        'trip-a',
        seats: ['4A'],
        name: 'Kojo',
        phone: '',
        method: 'CASH',
        key: 'same',
      );
      expect(b.id, a.id);
      expect((await _svc().summary('trip-a')).tickets, 13);
    });

    test(
      'a sold seat, a missing passenger and a bad phone are refused',
      () async {
        await expectLater(
          _svc().sell(
            'trip-a',
            seats: ['1A'],
            name: 'Ama',
            phone: '',
            method: 'CASH',
            key: 'a',
          ),
          throwsA(
            isA<ApiException>().having((e) => e.code, 'code', 'SEAT_TAKEN'),
          ),
        );
        await expectLater(
          _svc().sell(
            'trip-a',
            seats: ['2B'],
            name: '',
            phone: '',
            method: 'CASH',
            key: 'b',
          ),
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              'PASSENGER_REQUIRED',
            ),
          ),
        );
        await expectLater(
          _svc().sell(
            'trip-a',
            seats: ['2B'],
            name: 'Ama',
            phone: '123',
            method: 'MOMO',
            key: 'c',
          ),
          throwsA(
            isA<ApiException>().having((e) => e.code, 'code', 'BAD_PHONE'),
          ),
        );
      },
    );

    test(
      'MoMo waits for the passenger, then is sold; cancel frees the seat',
      () async {
        final w = await _svc().sell(
          'trip-a',
          seats: ['5B'],
          name: 'Yaa',
          phone: '0244000111',
          method: 'MOMO',
          key: 'm1',
        );
        expect(w.waiting, isTrue);
        expect(
          (await _svc().seatMap(
            'trip-a',
          )).seats.firstWhere((s) => s.id == '5B').status,
          'HELD',
        );
        expect((await _svc().summary('trip-a')).momo, 126000);
        await _svc().cancel(w.id);
        expect(
          (await _svc().seatMap(
            'trip-a',
          )).seats.firstWhere((s) => s.id == '5B').status,
          'FREE',
        );
        demoRideApproveAfter = Duration.zero;
        final p = await _svc().sell(
          'trip-a',
          seats: ['5C'],
          name: 'Yaa',
          phone: '0244000111',
          method: 'MOMO',
          key: 'm2',
        );
        expect((await _svc().sale(p.id)).paid, isTrue);
        expect((await _svc().summary('trip-a')).momo, 126000 + 18000);
      },
    );

    test('the counter closes once, then refuses more sales', () async {
      await _svc().closeCounter('trip-a');
      expect((await _svc().summary('trip-a')).closed, isTrue);
      await expectLater(
        _svc().sell(
          'trip-a',
          seats: ['2B'],
          name: 'Ama',
          phone: '',
          method: 'CASH',
          key: 'z',
        ),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'COUNTER_CLOSED'),
        ),
      );
    });

    test(
      'a vehicle: busy and too-small ones are refused; a free one moves the holds',
      () async {
        await expectLater(
          _svc().assign('trip-a', 'v4'),
          throwsA(isA<ApiException>()),
        );
        await expectLater(
          _svc().assign('trip-a', 'v2'),
          throwsA(isA<ApiException>()),
        );
        final moved = await _svc().assign('trip-a', 'v3');
        expect(moved, 25);
        final v = await _svc().vehicles();
        expect(v.vehicles.firstWhere((x) => x.id == 'v3').status, 'ASSIGNED');
        expect(v.vehicles.firstWhere((x) => x.id == 'v1').status, 'FREE');
      },
    );

    test('end-of-shift items follow the counter', () async {
      expect(
        workRideOpenItems(DemoState.instance).join(' '),
        contains('Counter not closed'),
      );
      await _svc().closeCounter('trip-a');
      expect(
        workRideOpenItems(DemoState.instance).join(' '),
        isNot(contains('Counter not closed')),
      );
    });

    test('rights decide the views', () {
      expect(rideViewsFor(_access(_crew), demo: true), [
        RideView.trip,
        RideView.seats,
        RideView.counter,
      ]);
      expect(
        rideViewsFor(_access(_dispatch), demo: true).last,
        RideView.vehicle,
      );
      expect(rideViewsFor(_access({'shifts.view'}), demo: true), isEmpty);
    });
  });

  group('screens', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(390, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => ThemeProvider()),
            apiClientProvider.overrideWithValue(_demoApi()),
          ],
          child: MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      );
      await _real(tester);
      await _frames(tester, 6);
    }

    Future<void> tap(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pump();
      await _real(tester);
      await _frames(tester, 4);
    }

    Widget section({Set<String> rights = _dispatch}) => WorkRideSection(
      access: _access(rights),
      tone: WorkTone.of(null),
      poll: const Duration(milliseconds: 200),
      demo: true,
    );

    testWidgets('trip: next trip, seat line and the boarded count', (
      tester,
    ) async {
      await pump(tester, section());
      expect(find.byKey(const ValueKey('ride-trip-title')), findsOneWidget);
      final line = tester.widget<Text>(
        find.byKey(const ValueKey('ride-seat-line')),
      );
      expect(line.data, contains('Free 8'));
      expect(find.text('25/33'), findsOneWidget);
      expect(find.text('Boarded 17 of 25 sold'), findsOneWidget);
    });

    testWidgets('seats: pick, name needed, cash sells and says so', (
      tester,
    ) async {
      await pump(tester, section());
      await tap(tester, 'ride-view-seats');
      expect(find.byKey(const ValueKey('seat-2B')), findsOneWidget);
      await tap(tester, 'seat-2B');
      expect(find.text('Seats 2B'), findsOneWidget);
      expect(find.text('GH₵ 180.00'), findsWidgets);
      expect(find.byKey(const ValueKey('sale-needs-who')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('sale-name')),
        'Esi Owusu',
      );
      await tester.pump();
      await tap(tester, 'sale-cash');
      expect(find.byKey(const ValueKey('sale-paid')), findsOneWidget);
      expect(find.textContaining('Confirmed by the server'), findsOneWidget);
      expect(find.textContaining('yours to hand in'), findsOneWidget);
      await tap(tester, 'sale-new');
      expect(
        find.byKey(const ValueKey('seat-2B')).evaluate().isNotEmpty,
        isTrue,
      );
      final s = await _svc().summary('trip-a');
      expect(s.cash, 90000 + 18000);
    });

    testWidgets(
      'seats: MoMo is pending, then paid only after the server says so',
      (tester) async {
        await pump(tester, section());
        await tap(tester, 'ride-view-seats');
        await tap(tester, 'seat-4A');
        await tester.enterText(
          find.byKey(const ValueKey('sale-phone')),
          '0244000111',
        );
        await tester.pump();
        await tap(tester, 'sale-momo');
        expect(find.byKey(const ValueKey('sale-waiting')), findsOneWidget);
        expect(find.byKey(const ValueKey('sale-paid')), findsNothing);
        expect(find.textContaining('Not sold yet'), findsOneWidget);
        demoRideApproveAfter = Duration.zero;
        await tester.pump(const Duration(milliseconds: 250));
        await _real(tester);
        await _frames(tester, 4);
        expect(find.byKey(const ValueKey('sale-paid')), findsOneWidget);
      },
    );

    testWidgets('seats: a refused sale says why and sells nothing', (
      tester,
    ) async {
      await pump(tester, section());
      await tap(tester, 'ride-view-seats');
      await tap(tester, 'seat-4A');
      await tester.enterText(find.byKey(const ValueKey('sale-name')), 'Kojo');
      await tester.pump();
      // Someone else sells the seat first.
      await _svc().sell(
        'trip-a',
        seats: ['4A'],
        name: 'Other',
        phone: '',
        method: 'CASH',
        key: 'other',
      );
      await tap(tester, 'sale-cash');
      expect(find.byKey(const ValueKey('sale-problem')), findsOneWidget);
      expect(find.textContaining('just taken'), findsOneWidget);
      expect(find.byKey(const ValueKey('sale-paid')), findsNothing);
    });

    testWidgets('counter: totals, the unknown ticket and the close prompt', (
      tester,
    ) async {
      await pump(tester, section());
      await tap(tester, 'ride-view-counter');
      expect(find.text('GH₵ 2,160.00'), findsOneWidget);
      expect(find.text('GH₵ 1,260.00'), findsOneWidget);
      expect(find.text('GH₵ 900.00'), findsOneWidget);
      expect(find.text('1 ticket'), findsOneWidget);
      expect(find.text('—'), findsOneWidget); // the unpriced recent ticket
      await tap(tester, 'counter-close');
      await tap(tester, 'close-no');
      expect(find.byKey(const ValueKey('counter-closed')), findsNothing);
      await tap(tester, 'counter-close');
      await tap(tester, 'close-yes');
      expect(find.byKey(const ValueKey('counter-closed')), findsOneWidget);
    });

    testWidgets('vehicle: pills, the hold warning, then confirmed', (
      tester,
    ) async {
      await pump(tester, section());
      await tap(tester, 'ride-view-vehicle');
      expect(find.text('Service due'), findsOneWidget);
      expect(find.text('On another trip'), findsOneWidget);
      expect(find.byKey(const ValueKey('vehicle-assign')), findsNothing);
      await tap(tester, 'vehicle-v3');
      expect(find.byKey(const ValueKey('vehicle-warning')), findsOneWidget);
      await tap(tester, 'vehicle-assign');
      expect(find.byKey(const ValueKey('vehicle-done')), findsOneWidget);
      expect(find.textContaining('25 seat holds moved'), findsOneWidget);
    });

    testWidgets('without the dispatcher right there is no Vehicle view', (
      tester,
    ) async {
      await pump(tester, section(rights: _crew));
      expect(find.byKey(const ValueKey('ride-view-vehicle')), findsNothing);
      expect(find.byKey(const ValueKey('ride-view-seats')), findsOneWidget);
    });

    testWidgets('a server without these routes says so plainly', (
      tester,
    ) async {
      DemoState.instance.workMode = false;
      await pump(tester, section());
      expect(find.byKey(const ValueKey('ride-problem')), findsOneWidget);
    });
  });
}
