// Work mode, Stay: guest requests (proposed contract, demo) and arrivals.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/screens/worker/hotel/my_rooms_screen.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/work_stay_handlers.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/stay/stay_requests_data.dart';
import 'package:azaman/work/stay/work_stay_tab.dart';
import 'package:azaman/work/work_tabs.dart';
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

GuestRequestService _svc() => GuestRequestService(_demoApi());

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
    'bizId': 'AZB-STAY01',
    'businessName': 'Labadi Beach Suites',
    'category': 'HOSPITALITY',
  }),
  permissions: rights,
);

void main() {
  test('arrivals distinguish a cleaning task from other room states', () {
    expect(arrivalRoomLabel('OCCUPIED'), 'Occupied');
    expect(arrivalRoomLabel('DIRTY'), 'Needs cleaning');
    expect(arrivalRoomLabel('MAINTENANCE'), 'Maintenance');
    expect(arrivalRoomLabel('CLEANING'), 'Cleaning');
    expect(arrivalRoomLabel('RESERVED'), 'Reserved');
    expect(arrivalRoomLabel(null), '\u2014');
    expect(arrivalRoomLabel('UNREPORTED'), '\u2014');
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    DemoState.instance.reset();
    DemoState.instance.workMode = true;
    demoGuestSeesAfter = const Duration(seconds: 15);
    SocketService.instance.disconnect();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });

  group('the demo requests', () {
    test('display and refresh use only a currently permitted station', () {
      final rooms = _access({'hotel.housekeeping.manage'});
      final desk = _access({'hotel.front_desk.manage'});
      expect(resolveStayStation(rooms, StayView.arrivals), StayView.rooms);
      expect(resolveStayStation(desk, StayView.rooms), StayView.arrivals);
      expect(
        resolveStayStation(_access({'shifts.view'}), StayView.rooms),
        isNull,
      );
    });

    testWidgets('losing all hotel stations hides the header through refresh', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: StayServiceHeader(access: _access({'shifts.view'})),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 31));
      expect(tester.takeException(), isNull);
      expect(find.text('Front desk'), findsNothing);
      expect(find.text('My rooms'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
    test(
      'four open, the urgent one first, and ages come from the server',
      () async {
        final list = await _svc().list();
        expect(list.map((r) => r.title).first, 'AC not cooling');
        expect(list.length, 4);
        final now = DateTime.now();
        expect(
          list.firstWhere((r) => r.id == 'gr1').minutesAgo(now),
          inInclusiveRange(5, 7),
        );
        expect(list.firstWhere((r) => r.id == 'gr3').extraCost, '150.00');
      },
    );

    test(
      'take, escalate and done; a request someone else has is refused',
      () async {
        await _svc().take('gr1');
        expect(
          (await _svc().list()).firstWhere((r) => r.id == 'gr1').mine,
          isTrue,
        );
        await expectLater(
          _svc().take('gr4'),
          throwsA(
            isA<ApiException>().having(
              (e) => e.message,
              'message',
              contains('Fiifi'),
            ),
          ),
        );
        await expectLater(_svc().escalate('gr1'), throwsA(isA<ApiException>()));
        await _svc().escalate('gr2');
        await _svc().done('gr2');
        expect((await _svc().list()).any((r) => r.id == 'gr2'), isFalse);
        await expectLater(_svc().done('gr3'), throwsA(isA<ApiException>()));
      },
    );

    test(
      'a decision is sent, unseen at first, then seen by the guest; deciding twice is refused',
      () async {
        await _svc().decide('gr3', true);
        var r = (await _svc().list()).firstWhere((r) => r.id == 'gr3');
        expect(r.status, 'APPROVED');
        expect(r.guestSeenAt, isNull);
        await expectLater(
          _svc().decide('gr3', false),
          throwsA(isA<ApiException>()),
        );
        demoGuestSeesAfter = Duration.zero;
        r = (await _svc().list()).firstWhere((r) => r.id == 'gr3');
        expect(r.guestSeenAt, isNotNull);
      },
    );

    test('end-of-shift items count the open requests', () async {
      expect(
        workStayOpenItems(DemoState.instance).join(' '),
        contains('4 guest requests'),
      );
      await _svc().take('gr1');
      await _svc().done('gr1');
      expect(
        workStayOpenItems(DemoState.instance).join(' '),
        contains('3 guest requests'),
      );
    });

    test('rights decide the views', () {
      expect(stayViewsFor(_access({'hotel.front_desk.manage'})), [
        StayView.requests,
        StayView.arrivals,
      ]);
      expect(stayViewsFor(_access({'hotel.housekeeping.manage'})), [
        StayView.requests,
      ]);
      expect(stayViewsFor(_access({'shifts.view'})), isEmpty);
    });
  });

  group('screens', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => ThemeProvider()),
            apiClientProvider.overrideWithValue(_demoApi()),
            staffAccessProvider.overrideWith(
              (ref) async => _access({
                'hotel.front_desk.manage',
                'hotel.housekeeping.manage',
              }),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      );
      await _real(tester);
      await _frames(tester, 6);
    }

    testWidgets(
      'a confirmed clean unlocks the arrival on returning to reception',
      (tester) async {
        await pump(
          tester,
          WorkStaySection(
            inShell: true,
            demo: false,
            access: _access({
              'hotel.front_desk.manage',
              'hotel.housekeeping.manage',
            }),
            tone: WorkTone.of(null),
          ),
        );
        expect(find.byKey(const ValueKey('arrival-checkin-s11')), findsNothing);
        Future<void> press(String key) async {
          final target = find.byKey(ValueKey(key));
          await tester.ensureVisible(target);
          await tester.tap(target);
          await _frames(tester, 10);
          await _real(tester);
          await _frames(tester, 10);
        }

        await press('stay-view-rooms');
        await press('task-done-t3');
        await press('done-send');
        await press('stay-view-arrivals');
        expect(
          find.byKey(const ValueKey('arrival-checkin-s11')),
          findsOneWidget,
        );
      },
    );
    testWidgets('the desk opens check-in only for the ready arrival', (
      tester,
    ) async {
      await pump(
        tester,
        WorkStaySection(
          inShell: true,
          demo: false,
          access: _access({'hotel.front_desk.manage'}),
          tone: WorkTone.of(null),
        ),
      );
      expect(find.text('Cleaning'), findsOneWidget);
      expect(find.byKey(const ValueKey('arrival-checkin-s11')), findsNothing);
      expect(find.text('Leaving today'), findsOneWidget);
      expect(find.byKey(const ValueKey('stay-view-rooms')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('arrival-s12')));
      await _frames(tester, 10);
      expect(find.byKey(const Key('checkin-by-id')), findsOneWidget);
      expect(find.byKey(const Key('checkin-scan')), findsOneWidget);
    });

    testWidgets(
      'live housekeeping opens assigned rooms without a guest request feed',
      (tester) async {
        await pump(
          tester,
          WorkStaySection(
            demo: false,
            access: _access({'hotel.housekeeping.manage'}),
            tone: WorkTone.of(null),
          ),
        );
        expect(find.byKey(const ValueKey('stay-view-requests')), findsNothing);
        expect(find.textContaining('Extra towels'), findsNothing);
        expect(find.byType(RoomAssignments), findsOneWidget);
      },
    );

    testWidgets(
      'live dual-role staff can move from arrivals to their assigned rooms and back',
      (tester) async {
        await pump(
          tester,
          WorkStaySection(
            demo: false,
            access: _access({
              'hotel.front_desk.manage',
              'hotel.housekeeping.manage',
            }),
            tone: WorkTone.of(null),
          ),
        );
        expect(find.byKey(const ValueKey('stay-view-requests')), findsNothing);
        expect(
          find.byKey(const ValueKey('arrivals-open-desk')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('stay-view-rooms')));
        await _frames(tester, 4);
        expect(find.byType(RoomAssignments), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('stay-view-arrivals')));
        await _frames(tester, 4);
        expect(find.byType(RoomAssignments), findsNothing);
        expect(
          find.byKey(const ValueKey('arrivals-open-desk')),
          findsOneWidget,
        );
      },
    );

    testWidgets('requests: ordered, with the right buttons for each kind', (
      tester,
    ) async {
      await pump(
        tester,
        WorkStaySection(
          demo: true,
          access: _access({'hotel.front_desk.manage'}),
          tone: WorkTone.of(null),
        ),
      );
      expect(find.text('Requests 4'), findsOneWidget);
      expect(find.text('Extra towels'), findsOneWidget);
      expect(find.byKey(const ValueKey('request-take-gr1')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('request-engineer-gr2')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('request-engineer-gr1')), findsNothing);
      expect(find.byKey(const ValueKey('request-review-gr3')), findsOneWidget);
      expect(find.text('Urgent'), findsOneWidget);
      expect(find.text('Needs approval'), findsOneWidget);
      expect(find.textContaining('Fiifi has it'), findsOneWidget);
    });

    testWidgets(
      'requests: Take it moves the card only after the server says so',
      (tester) async {
        await pump(
          tester,
          WorkStaySection(
            demo: true,
            access: _access({'hotel.front_desk.manage'}),
            tone: WorkTone.of(null),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('request-take-gr1')));
        await tester.pump();
        await _real(tester);
        await _frames(tester, 4);
        expect(find.byKey(const ValueKey('request-done-gr1')), findsOneWidget);
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byKey(const ValueKey('request-pill-gr1')),
                  matching: find.byType(Text),
                ),
              )
              .data,
          'Yours',
        );
      },
    );

    testWidgets(
      'late check-out: the sheet shows the cost, and the reply is unseen until the guest sees it',
      (tester) async {
        await pump(
          tester,
          WorkStaySection(
            demo: true,
            access: _access({'hotel.front_desk.manage'}),
            tone: WorkTone.of(null),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('request-review-gr3')));
        await _frames(tester);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('decision-cost'))).data,
          'GH₵ 150.00',
        );
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('decision-next'))).data,
          contains('15:30'),
        );
        await tester.tap(find.byKey(const ValueKey('decision-approve')));
        await _real(tester);
        await _frames(tester, 4);
        expect(find.byKey(const ValueKey('unseen-gr3')), findsWidgets);
        expect(
          find.text('Reply sent. Guest has not seen it yet.'),
          findsWidgets,
        );
        expect(find.byKey(const ValueKey('decision-approve')), findsNothing);
      },
    );

    testWidgets('requests: housekeeping alone cannot approve', (tester) async {
      await pump(
        tester,
        WorkStaySection(
          demo: true,
          access: _access({'hotel.housekeeping.manage'}),
          tone: WorkTone.of(null),
        ),
      );
      expect(find.byKey(const ValueKey('request-review-gr3')), findsNothing);
      expect(find.text('A front desk role approves this.'), findsOneWidget);
    });

    testWidgets('guest readers see arrivals without desk actions or requests', (
      tester,
    ) async {
      final reader = _access({'hotel.guests.view'});
      expect(reader.canRunFrontDesk, isFalse);
      expect(reader.canCheckIn, isFalse);
      expect(liveStayViewsFor(reader), [StayView.arrivals]);
      await pump(
        tester,
        WorkStaySection(demo: false, access: reader, tone: WorkTone.of(null)),
      );
      await _real(tester);
      await _frames(tester, 4);
      final arrival = find.byKey(const ValueKey('arrival-s11'));
      expect(arrival, findsOneWidget);
      expect(tester.widget<ListTile>(arrival).onTap, isNull);
      expect(find.text('Check in'), findsNothing);
      expect(find.text('Confirm booking'), findsNothing);
      expect(find.byKey(const ValueKey('arrivals-open-desk')), findsNothing);
      expect(find.byKey(const ValueKey('stay-view-requests')), findsNothing);
    });

    testWidgets('arrivals: today’s arrivals with room readiness', (
      tester,
    ) async {
      await pump(
        tester,
        WorkStaySection(
          demo: true,
          access: _access({'hotel.front_desk.manage'}),
          tone: WorkTone.of(null),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('stay-view-arrivals')));
      await _real(tester);
      await _frames(tester, 4);
      expect(find.byKey(const ValueKey('arrival-s11')), findsOneWidget);
      expect(find.text('Ready'), findsWidgets);
      expect(find.byKey(const ValueKey('arrivals-open-desk')), findsOneWidget);
    });

    testWidgets(
      'the Stay Work tab is Requests and Arrivals above the existing tools',
      (tester) async {
        AppConfig.enableDemoMode();
        addTearDown(AppConfig.clearDemoModeOverrideForTest);
        await pump(
          tester,
          SizedBox(
            height: 2200,
            child: WorkToolsTab(
              workplace: const Workplace(
                id: 'stay',
                businessName: 'Labadi Beach Suites',
                vertical: 'Stay',
                roleLabel: 'General manager',
              ),
              tone: WorkTone.of(null),
              bottomInset: 0,
            ),
          ),
        );
        expect(
          find.byKey(const ValueKey('stay-view-requests')),
          findsOneWidget,
        );
        expect(find.text('MORE TOOLS'), findsOneWidget);
      },
    );
  });
}
