// The waiter's floor: my tables first, the next thing to do on each table,
// the buzz from the pass, and one table's confirm / decline / serve, all
// answered by a stand-in server in the shapes AZM-backend
// services/dineInFloorService.js sends.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/floor_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/work/eat/service_place.dart';
import 'package:azaman/screens/worker/floor/floor_widgets.dart';
import 'package:azaman/screens/worker/floor/waiter_floor_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/socket_service.dart';

import 'fixtures/floor_fixtures.dart';

http.Response _json(int status, Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

final _now = DateTime.utc(2026, 12, 8, 13, 0);

/// A server the test can inspect: what it was asked, and what it answers.
class _Server {
  final requests = <String>[];
  final bodies = <String, dynamic>{};
  Map<String, dynamic> floor;
  Map<String, http.Response Function(Map<String, dynamic> body)> posts = {};
  Map<String, Map<String, dynamic>> tables = {};

  int? tableError;
  int? floorError;

  _Server(this.floor);

  MockClient get client => MockClient((req) async {
    final path = req.url.path.replaceFirst(RegExp(r'^.*/api'), '');
    requests.add('${req.method} $path');
    final body = req.body.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(req.body) as Map);
    bodies['${req.method} $path'] = body;
    if (req.method == 'GET' && path == '/dine-in/floor/menu') {
      return _json(200, {'success': true, 'menu': {}});
    }
    if (req.method == 'GET' && path == '/dine-in/floor') {
      if (floorError != null) {
        return _json(floorError!, {'success': false, 'message': 'Unavailable'});
      }
      return _json(200, {'success': true, 'floor': floor});
    }
    if (req.method == 'GET' && path.startsWith('/dine-in/floor/tabs/')) {
      if (tableError != null) {
        return _json(tableError!, {'success': false, 'message': 'Unavailable'});
      }
      final id = path.split('/').last;
      final t =
          tables[id] ??
          (floor['tables'] as List).cast<Map<String, dynamic>>().firstWhere(
            (x) => x['tabId'] == id,
          );
      return _json(200, {'success': true, 'table': t});
    }
    final handler = posts['${req.method} $path'];
    if (handler != null) {
      final res = handler(body);
      // Like the real server, a change shows on the next floor read too.
      final answer = jsonDecode(res.body);
      if (res.statusCode == 200 && answer is Map && answer['table'] is Map) {
        final t = Map<String, dynamic>.from(answer['table'] as Map);
        floor = {
          ...floor,
          'tables': [
            for (final x in (floor['tables'] as List))
              (x as Map)['tabId'] == t['tabId'] ? t : x,
          ],
        };
        tables[t['tabId'] as String] = t;
      }
      return res;
    }
    return _json(404, {
      'success': false,
      'code': 'NOT_IN_TEST',
      'message': path,
    });
  });
}

Future<void> _pump(WidgetTester tester, _Server server) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final tp = ThemeProvider();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        apiClientProvider.overrideWithValue(ApiClient(client: server.client)),
      ],
      child: MaterialApp(
        home: WaiterFloorScreen(
          businessName: 'Auntie Muni\'s Kitchen',
          clock: () => _now,
        ),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    SocketService.instance.disconnect();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });

  testWidgets(
    'a refusal clears the floor through an outage until access returns',
    (tester) async {
      var code = 200;
      final api = ApiClient(
        client: MockClient(
          (_) async => code == 200
              ? _json(200, {'success': true, 'floor': floorFixture()})
              : _json(code, {'success': false, 'message': 'Unavailable'}),
        ),
      );
      final floor = FloorController(FloorService(api), SocketService.instance);
      try {
        await tester.pump();
        expect(floor.state.valueOrNull?.byTab('mine-wait'), isNotNull);
        code = 503;
        await floor.refresh();
        expect(floor.state.hasValue, isTrue);
        for (final status in [403, 503, 410]) {
          code = status;
          await floor.refresh();
          expect(floor.state.hasError, isTrue);
          expect(floor.state.valueOrNull, isNull);
        }
        code = 200;
        await floor.refresh();
        expect(floor.state.valueOrNull?.byTab('mine-wait'), isNotNull);
      } finally {
        floor.dispose();
      }
    },
  );

  testWidgets(
    'a slow floor read cannot undo a handoff or reopen a paid table',
    (tester) async {
      final pending = Completer<http.Response>();
      final reply = _json(200, {'success': true, 'floor': floorFixture()});
      var reads = 0;
      final api = ApiClient(
        client: MockClient((_) async => ++reads == 1 ? reply : pending.future),
      );
      final floor = FloorController(FloorService(api), SocketService.instance);
      try {
        await tester.pump();
        expect(floor.state.valueOrNull?.byTab('mine-wait'), isNotNull);
        final slow = floor.refresh();
        await tester.pump();
        expect(reads, 2);
        floor.applyTable(
          FloorTable.fromJson(
            table(tabId: 'free', label: 'T2', waiterId: 7, waiterName: 'Ama'),
          ),
        );
        floor.takeOffFloor('mine-wait');
        pending.complete(reply);
        await slow;
        expect(floor.state.valueOrNull?.byTab('free')?.waiter?.id, 7);
        expect(floor.state.valueOrNull?.byTab('mine-wait'), isNull);
      } finally {
        floor.dispose();
      }
    },
  );

  test(
    'a manager sends the waiter they saw and handles a changed table',
    () async {
      final server = _Server(floorFixture());
      const path = 'POST /dine-in/floor/tabs/t/assign';
      server.posts[path] = (_) => _json(409, {
        'success': false,
        'code': 'TABLE_ASSIGNMENT_CHANGED',
        'message': 'Stale assignment.',
      });
      final service = FloorService(ApiClient(client: server.client));
      for (final prior in <int?>[null, 31]) {
        final target = prior == null ? 44 : null;
        await expectLater(
          service.assign('t', target, expectedWaiterUserId: prior),
          throwsA(
            isA<ApiException>().having(
              floorErrorText,
              'message',
              contains('Check the table'),
            ),
          ),
        );
        expect(server.bodies[path], {
          'waiterUserId': target,
          'expectedWaiterUserId': prior,
        });
      }
    },
  );

  testWidgets(
    'my tables come first, each with the next thing to do; the counts are mine',
    (tester) async {
      final server = _Server(floorFixture());
      await _pump(tester, server);

      expect(find.text('Floor'), findsOneWidget);
      expect(find.text('My tables'), findsOneWidget);
      expect(find.text('Nobody\'s tables'), findsOneWidget);
      expect(find.text('Other waiters'), findsOneWidget);
      // Ready to serve: 2 jollof; to confirm: 3 banku. Only my tables count.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('floor-ready')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('floor-to-confirm')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('floor-quick-mine-ready')),
          matching: find.text('Serve'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('floor-quick-mine-wait')),
          matching: find.text('Confirm'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('floor-quick-free')),
          matching: find.text('Take'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('floor-quick-theirs')), findsNothing);
      // A table the server cannot total in cedis shows no amount, never 0.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('floor-table-theirs')),
          matching: find.text('—'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('GH₵ 0'), findsNothing);
      expect(find.text('GH₵ 110.50'), findsOneWidget);
      // The floor follows the kitchen room while it is open.
      expect(SocketService.instance.kitchenJoinedForTesting, isTrue);
      expect(SocketService.instance.floorListenerCount, 1);
    },
  );

  testWidgets(
    'Serve marks the table\'s ready dishes served and shows what the server answered',
    (tester) async {
      final server = _Server(floorFixture());
      final served = table(
        tabId: 'mine-ready',
        label: 'T4',
        waiterId: 31,
        waiterName: 'kojo',
        mine: true,
        total: '110.50',
        lines: [line('l1', 'Jollof', 2, 'SERVED', '70.00')],
      );
      server.posts['POST /dine-in/floor/tabs/mine-ready/served'] = (_) => _json(
        200,
        {'success': true, 'served': [], 'notReady': [], 'table': served},
      );
      await _pump(tester, server);

      await tester.tap(find.byKey(const ValueKey('floor-quick-mine-ready')));
      await _settle(tester);
      expect(
        server.requests,
        contains('POST /dine-in/floor/tabs/mine-ready/served'),
      );
      expect(
        server.bodies['POST /dine-in/floor/tabs/mine-ready/served'],
        isEmpty,
      );
      expect(
        find.byKey(const ValueKey('floor-quick-mine-ready')),
        findsNothing,
      );
    },
  );

  testWidgets('taking a table someone just took says who has it', (
    tester,
  ) async {
    final server = _Server(floorFixture());
    server.posts['POST /dine-in/floor/tabs/free/claim'] = (_) => _json(409, {
      'success': false,
      'code': 'TAB_HAS_WAITER',
      'message': 'Another waiter has just taken this table.',
      'waiter': {'id': 44, 'username': 'efua'},
    });
    await _pump(tester, server);
    await tester.tap(find.byKey(const ValueKey('floor-quick-free')));
    await _settle(tester);
    expect(find.text('efua has this table.'), findsOneWidget);
  });

  testWidgets('a table that asks for its bill is said on the floor', (
    tester,
  ) async {
    final server = _Server(floorFixture());
    await _pump(tester, server);
    SocketService.instance.dispatchTestEvent('waiter_bill_asked', {
      'tabId': 'mine-ready',
      'tableLabel': 'T4',
      'text': 'Table 4 would like the bill',
    });
    await _settle(tester);
    expect(find.text('Table 4 would like the bill'), findsOneWidget);
  });

  testWidgets(
    'restoring a branch discards its predecessor and rebinds the waiter',
    (tester) async {
      final server = _Server(floorFixture());
      await _pump(tester, server);
      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('waiter-floor'))),
        listen: false,
      );
      void buzz(String tab, String text) => SocketService.instance
          .dispatchTestEvent('waiter_bill_asked', {'tabId': tab, 'text': text});
      buzz('mine-ready', 'Before the switch');
      await _settle(tester);
      expect(find.text('Before the switch'), findsOneWidget);
      buzz('mine-ready', 'Still in flight');
      await container.read(serviceBranchProvider.notifier).choose('north');
      await _settle(tester);
      expect(find.byKey(const ValueKey('floor-buzz')), findsNothing);
      expect(container.read(floorControllerProvider.notifier).branch, 'north');
      buzz('other-branch', 'Not on this floor');
      buzz('free', 'No longer assigned');
      await _settle(tester);
      expect(find.byKey(const ValueKey('floor-buzz')), findsNothing);
      buzz('mine-ready', 'Current table');
      await _settle(tester);
      expect(find.text('Current table'), findsOneWidget);

      // A denied read must retract the banner and drop the new notification.
      server.floorError = 403;
      buzz('mine-ready', 'After reassignment');
      await _settle(tester);
      server.floorError = null;
      await container.read(floorControllerProvider.notifier).refresh();
      await _settle(tester);
      expect(find.byKey(const ValueKey('floor-buzz')), findsNothing);
    },
  );

  testWidgets('the pass buzzes the waiter; the banner opens that table', (
    tester,
  ) async {
    final server = _Server(floorFixture());
    await _pump(tester, server);
    double joinHeight() {
      final controls = find.byWidgetPredicate((w) => w is ToneTide && w.anchor);
      final rows = find.byWidgetPredicate(
        (w) => w is ToneTide && w.fromTop == 0,
      );
      final edge = tester.getBottomLeft(controls);
      expect(edge, tester.getTopLeft(rows));
      return edge.dy;
    }

    final resting = joinHeight();
    SocketService.instance.dispatchTestEvent('waiter_pass_ready', {
      'tabId': 'mine-ready',
      'tableLabel': 'T4',
      'text': 'T4: Jollof x2 ready',
    });
    await _settle(tester);
    expect(find.text('T4: Jollof x2 ready'), findsOneWidget);
    expect(joinHeight(), greaterThan(resting));
    // The event also re-reads the floor.
    expect(
      server.requests.where((r) => r == 'GET /dine-in/floor').length,
      greaterThanOrEqualTo(2),
    );

    await tester.tap(find.byKey(const ValueKey('floor-buzz')));
    await _settle(tester);
    expect(find.byKey(const Key('waiter-table')), findsOneWidget);
    expect(
      joinHeight(),
      lessThanOrEqualTo(
        tester.getTopLeft(find.byKey(const ValueKey('serve-all'))).dy,
      ),
    );
    expect(find.byKey(const ValueKey('serve-all')), findsOneWidget);
  });

  testWidgets('the table total leaves room for the guest on a narrow phone', (
    tester,
  ) async {
    await _pump(tester, _Server(floorFixture()));
    await tester.tap(find.byKey(const ValueKey('floor-table-mine-wait')));
    await _settle(tester);
    tester.view.physicalSize = const Size(360, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _settle(tester);
    final total = find.byKey(const ValueKey('table-total'));
    expect(total, findsOneWidget);
    expect(tester.getRect(total).right, lessThanOrEqualTo(344));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an open table updates only the revised estimate at its deadline',
    (tester) async {
      var now = _now;
      var parentBuilds = 0;
      var reads = 0;
      DateTime clock() {
        reads++;
        return now;
      }

      Widget tableView(int seconds) => MaterialApp(
        home: Builder(
          builder: (_) {
            parentBuilds++;
            return FloorEstimateText(
              prefix: 'Cooking',
              readyBy: _now.add(Duration(seconds: seconds)),
              clock: clock,
            );
          },
        ),
      );

      await tester.pumpWidget(tableView(1));
      await tester.pumpWidget(tableView(2));
      final before = parentBuilds;
      final beforeReads = reads;
      now = _now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(reads, beforeReads, reason: 'The old timer must be cancelled');
      expect(find.textContaining('Cooking · Estimated ready'), findsOneWidget);
      now = _now.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Cooking · Estimate passed'), findsOneWidget);
      expect(parentBuilds, before);
      final afterReads = reads;
      await tester.pump(const Duration(minutes: 1));
      expect(
        reads,
        afterReads,
        reason: 'A passed estimate must not keep ticking',
      );
      await tester.pumpWidget(tableView(180));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 4));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a missed estimate keeps the actual kitchen state on the table', (
    tester,
  ) async {
    final server = _Server({
      ...floorFixture(),
      'tables': [
        table(
          tabId: 'cooking',
          label: 'T4',
          waiterId: 31,
          mine: true,
          lines: [
            {
              ...line('a', 'Suya', 1, 'PREPARING'),
              'estimatedReadyAt': _now.toIso8601String(),
            },
            {
              ...line('b', 'Banku', 2, 'SENT'),
              'estimatedReadyAt': _now
                  .add(const Duration(minutes: 5))
                  .toIso8601String(),
            },
          ],
        ),
      ],
    });
    await _pump(tester, server);
    await tester.tap(find.byKey(const ValueKey('floor-table-cooking')));
    await _settle(tester);
    expect(find.textContaining('Cooking · Estimate passed'), findsOneWidget);
    expect(
      find.textContaining('In the kitchen · Estimated ready'),
      findsOneWidget,
    );
    expect(find.textContaining('Ready on the pass'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refused table read withdraws cached details and actions', (
    tester,
  ) async {
    final server = _Server(floorFixture())..tableError = 403;
    await _pump(tester, server);
    await tester.tap(find.byKey(const ValueKey('floor-table-mine-wait')));
    await _settle(tester);

    expect(
      find.text('Table access changed. Return to the floor.'),
      findsOneWidget,
    );
    expect(find.text('Waiting for you'), findsNothing);
    expect(find.byKey(const ValueKey('table-release')), findsNothing);
  });

  testWidgets('the open table survives a timeout but expires on floor denial', (
    tester,
  ) async {
    final server = _Server(floorFixture())..tableError = 503;
    await _pump(tester, server);
    await tester.tap(find.byKey(const ValueKey('floor-table-mine-wait')));
    await _settle(tester);
    expect(find.text('Waiting for you'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const Key('waiter-table'))),
      listen: false,
    );
    final floor = container.read(floorControllerProvider.notifier);
    server.floorError = 403;
    await floor.refresh();
    await _settle(tester);
    server.floorError = null;
    await floor.refresh();
    await _settle(tester);
    expect(
      find.text('Table access changed. Return to the floor.'),
      findsOneWidget,
    );
    expect(find.text('Waiting for you'), findsNothing);
    expect(find.byKey(const ValueKey('table-release')), findsNothing);
  });

  testWidgets('an open dish menu closes its actions after a floor denial', (
    tester,
  ) async {
    final server = _Server(floorFixture());
    await _pump(tester, server);
    await tester.tap(find.byKey(const ValueKey('floor-table-mine-wait')));
    await _settle(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const Key('waiter-table'))),
      listen: false,
    );
    await tester.tap(find.byKey(const ValueKey('table-add-dishes')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('add-dishes-done')), findsOneWidget);
    server.floorError = 403;
    await container.read(floorControllerProvider.notifier).refresh();
    await _settle(tester);
    expect(find.byKey(const ValueKey('add-dishes-done')), findsNothing);
    await tester.tap(find.text('Table access changed. Close menu.'));
    await _settle(tester);
    expect(find.byKey(const ValueKey('table-add-dishes')), findsNothing);
  });

  testWidgets(
    'a large team can review workload and hand off to the last waiter',
    (tester) async {
      final server = _Server({
        ...floorFixture(),
        'canAssign': true,
        'waiters': [
          {'id': 31, 'username': 'kojo', 'role': 'WAITER'},
          {'id': 44, 'username': 'efua', 'role': ''},
          for (var i = 70; i < 95; i++) {'id': i, 'username': 'Staff $i'},
        ],
      });
      const post = 'POST /dine-in/floor/tabs/mine-wait/assign';
      server.posts[post] = (_) => _json(200, {
        'success': true,
        'table': table(tabId: 'mine-wait', label: 'T7', waiterId: 94),
      });
      await _pump(tester, server);
      await tester.tap(find.byKey(const ValueKey('floor-table-mine-wait')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('table-assign')));
      await _settle(tester);
      expect(find.text('Assign T7'), findsOneWidget);
      expect(find.text('1 to confirm'), findsOneWidget);
      expect(find.text('Waiter · 2 tables here · Current'), findsOneWidget);
      expect(find.text('1 table here'), findsOneWidget);
      expect(
        tester.widget<ListTile>(find.byKey(const ValueKey('assign-31'))).onTap,
        isNull,
      );
      expect(server.requests, isNot(contains(post)));
      final target = find.byKey(const ValueKey('assign-94'));
      await tester.scrollUntilVisible(
        target,
        400,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('floor-assign-list')),
          matching: find.byType(Scrollable),
        ),
      );
      await _settle(tester);
      await tester.tap(target);
      await _settle(tester);
      expect(server.requests.where((request) => request == post), hasLength(1));
      expect(server.bodies[post], {
        'waiterUserId': 94,
        'expectedWaiterUserId': 31,
      });
    },
  );

  for (final change in ['permission', 'target', 'unchanged']) {
    testWidgets('the open waiter picker rechecks the floor ($change)', (
      tester,
    ) async {
      final server = _Server({
        ...floorFixture(),
        'canAssign': true,
        'waiters': [
          {'id': 55, 'username': 'ama'},
        ],
      });
      const post = 'POST /dine-in/floor/tabs/mine-wait/assign';
      server.posts[post] = (_) => _json(200, {
        'success': true,
        'table': table(tabId: 'mine-wait', label: 'T7', waiterId: 55),
      });
      await _pump(tester, server);
      await tester.tap(find.byKey(const ValueKey('floor-table-mine-wait')));
      await _settle(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('waiter-table'))),
        listen: false,
      );
      await tester.tap(find.byKey(const ValueKey('table-assign')));
      await _settle(tester);
      final option = find.byKey(const ValueKey('assign-55'));
      final before = tester.widget<ListTile>(option).onTap!;
      if (change == 'permission') server.floor['canAssign'] = false;
      if (change == 'target') server.floor['waiters'] = [];
      await container.read(floorControllerProvider.notifier).refresh();
      await _settle(tester);
      if (change == 'unchanged') {
        await tester.tap(option);
      } else {
        expect(option, findsNothing);
        // Even a tap that started before the change cannot commit the handoff.
        before();
      }
      await _settle(tester);

      expect(server.requests.contains(post), change == 'unchanged');
    });
  }

  testWidgets(
    'one table: confirm one ticket, decline, serve a dish; the bar takes or gives back',
    (tester) async {
      final server = _Server(floorFixture());
      final confirmed = table(
        tabId: 'mine-wait',
        label: 'T7',
        waiterId: 31,
        waiterName: 'kojo',
        mine: true,
        lines: [line('l3', 'Banku', 3, 'SENT', '60.00')],
      );
      server.posts['POST /dine-in/floor/tabs/mine-wait/confirm'] = (_) =>
          _json(200, {
            'success': true,
            'confirmed': ['k9'],
            'table': confirmed,
          });
      await _pump(tester, server);

      await tester.tap(find.byKey(const ValueKey('floor-table-mine-wait')));
      await _settle(tester);
      expect(find.text('Waiting for you'), findsOneWidget);
      expect(find.text('Banku ×3'), findsOneWidget);
      expect(find.byKey(const ValueKey('decline-k9')), findsOneWidget);
      expect(find.byKey(const ValueKey('table-release')), findsOneWidget);
      expect(find.byKey(const ValueKey('table-assign')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('confirm-k9')));
      await _settle(tester);
      expect(server.bodies['POST /dine-in/floor/tabs/mine-wait/confirm'], {
        'orderIds': ['k9'],
      });
      expect(find.text('Waiting for you'), findsNothing);
      expect(find.text('In the kitchen'), findsOneWidget);
    },
  );

  testWidgets('a table the floor cannot total says Amount unknown', (
    tester,
  ) async {
    final server = _Server(floorFixture());
    await _pump(tester, server);
    await tester.tap(find.byKey(const ValueKey('floor-table-theirs')));
    await _settle(tester);
    expect(find.text('Amount unknown'), findsOneWidget);
    // Someone else's table: no take, no give back, no add dishes.
    expect(find.byKey(const ValueKey('table-claim')), findsNothing);
    expect(find.byKey(const ValueKey('table-release')), findsNothing);
    expect(find.byKey(const ValueKey('table-add-dishes')), findsNothing);
  });

  testWidgets('a failed floor read says so and retries, never an empty floor', (
    tester,
  ) async {
    var fail = true;
    final client = MockClient((req) async {
      if (fail) {
        return _json(503, {'success': false, 'message': 'Service unavailable'});
      }
      return _json(200, {'success': true, 'floor': floorFixture()});
    });
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeProvider.overrideWith((ref) => ThemeProvider()),
          apiClientProvider.overrideWithValue(ApiClient(client: client)),
        ],
        child: MaterialApp(home: WaiterFloorScreen(clock: () => _now)),
      ),
    );
    await _settle(tester);
    expect(find.text('My tables'), findsNothing);
    expect(find.byKey(const ValueKey('floor-retry')), findsOneWidget);
    fail = false;
    await tester.tap(find.byKey(const ValueKey('floor-retry')));
    await _settle(tester);
    expect(find.text('My tables'), findsOneWidget);
  });

  test('waiter rights open the floor tile; kitchen rights alone do not', () {
    StaffAccess access(Set<String> p) => StaffAccess(
      business: BusinessProfile.fromJson({
        'id': 'bp',
        'bizId': 'B',
        'userId': 1,
        'businessName': 'X',
        'category': 'FOOD_BEVERAGE',
      }),
      permissions: p,
    );
    expect(access({'restaurant.floor.serve'}).canWaitTables, isTrue);
    expect(access({'restaurant.dinein.manage'}).canWaitTables, isTrue);
    expect(
      access({
        'restaurant.kitchen.manage',
        'restaurant.kitchen.view',
      }).canWaitTables,
      isFalse,
    );
    expect(access({'restaurant.floor.serve'}).hasWorkInApp, isTrue);
  });

  test('floor models: badge, counts and unknown amounts', () {
    final snap = FloorSnapshot.fromJson(floorFixture());
    expect(snap.mine.map((t) => t.badge), ['T4', 'T7']);
    expect(snap.readyForMe, 2);
    expect(snap.toConfirmForMe, 3);
    expect(snap.byTab('theirs')!.totalGhs, isNull);
    expect(floorCedi(null), 'Amount unknown');
    expect(
      FloorTable.fromJson({
        'tabId': 'x',
        'table': {'label': 'Table 12'},
      }).badge,
      '12',
    );
    expect(
      FloorTable.fromJson({
        'tabId': 'x',
        'walkIn': true,
        'guestLabel': 'Ama Serwaa',
      }).badge,
      'AS',
    );
    expect(
      FloorTable.fromJson({
        'tabId': 'x',
        'lines': [
          {'tabItemId': 'a', 'kitchenState': 'SOMETHING_NEW'},
        ],
      }).lines.single.kitchenState,
      isNull,
    );
  });
}
