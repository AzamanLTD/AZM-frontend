// Table alerts in Work mode: what is read and when, what clears the line, what
// a dismissal means, and the opt-in chime.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/screens/worker/floor/waiter_table_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/eat/floor_attention.dart';
import 'package:azaman/work/work_ui.dart';

const _path = '/dine-in/floor/attention';

Map<String, dynamic> _alert(
  String tabId,
  String kind, {
  String? table,
  bool mine = false,
}) => {'tabId': tabId, 'tableName': table, 'kind': kind, 'mine': mine};

Map<String, dynamic> _body(
  List<Map<String, dynamic>> alerts, {
  bool onDuty = true,
}) => {'success': true, 'onDuty': onDuty, 'alerts': alerts};

class _Server extends ApiClient {
  Map<String, dynamic>? body = _body([]);
  Completer<http.Response>? held;
  final jobs = <String?>[];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint == _path) {
      jobs.add(headers?['x-azaman-business']);
      if (held != null) return held!.future;
      if (body != null) return http.Response(jsonEncode(body), 200);
    }
    throw ApiException(message: 'Not available', statusCode: 503);
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Server server, {
  String job = 'eat',
  bool active = true,
  VoidCallback? chime,
  DateTime Function()? clock,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(server),
        floorAlertChimeProvider.overrideWithValue(() async => chime?.call()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: FloorAttentionBar(
            workplaceId: job,
            active: active,
            tone: WorkTone.of(null),
            clock: clock ?? () => DateTime.utc(2026, 12, 23, 12),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _tick(WidgetTester tester) async {
  await tester.pump(kFloorAttentionEvery);
  await tester.pump();
}

void _life(WidgetTester tester, List<AppLifecycleState> states) {
  for (final s in states) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

final _open = find.byKey(const ValueKey('floor-alert-open'));
final _dismiss = find.byKey(const ValueKey('floor-alert-dismiss'));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('an answer off the contract throws; an unknown kind is left out', () {
    for (final bad in <Map<String, dynamic>>[
      {},
      {'success': false, 'onDuty': true, 'alerts': []},
      {'success': true, 'alerts': []},
      {'success': true, 'onDuty': true},
      _body([
        {'tabId': 't1', 'tableName': 'T1', 'kind': 'BILL'},
      ]),
    ]) {
      expect(() => FloorAttention.fromJson(bad), throwsFormatException);
    }
    final read = FloorAttention.fromJson(
      _body([_alert('t1', 'LATER'), _alert('t2', 'READY', mine: true)]),
    );
    expect(read.alerts.single.tabId, 't2');
    expect(read.alerts.single.tableName, isNull);
    expect(read.alerts.single.kind, FloorAlertKind.ready);
  });

  testWidgets('reads for the job every 15 seconds, own tables first', (
    tester,
  ) async {
    final server = _Server()
      ..body = _body([
        _alert('t1', 'ARRIVAL'),
        _alert('t2', 'BILL', table: 'Table 2', mine: true),
      ]);
    await _pump(tester, server);
    expect(find.text('Table 2 · Bill requested'), findsOneWidget);
    expect(find.text('Your table · 1 more'), findsOneWidget);
    await tester.pump(const Duration(seconds: 14));
    expect(server.jobs, ['eat']);
    await tester.pump(const Duration(seconds: 1));
    expect(server.jobs, ['eat', 'eat']);
  });

  testWidgets('a dismissed alert returns only after the server dropped it', (
    tester,
  ) async {
    final bill = _alert('t1', 'BILL', table: 'T1');
    final server = _Server()..body = _body([bill, _alert('t2', 'ORDER')]);
    await _pump(tester, server);
    await tester.tap(_dismiss);
    await tester.pump();
    expect(find.text('A table · Order to confirm'), findsOneWidget);
    await tester.tap(_dismiss);
    await tester.pump();
    expect(_open, findsNothing);

    await _tick(tester);
    expect(_open, findsNothing);
    server.body = _body([]);
    await _tick(tester);
    server.body = _body([bill]);
    await _tick(tester);
    expect(find.text('T1 · Bill requested'), findsOneWidget);
  });

  testWidgets('a waiter can distinguish estimates without duplicating alerts', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Map<String, dynamic> board(Object? dishes) => {
      ..._body([]),
      'estimates': [
        {
          'tabId': 'tab',
          'tableName': 'Veranda',
          'ticketId': 'k',
          'ticketNumber': 13,
          'readyBy': '2026-12-23T12:10:00Z',
          'dishes': dishes,
        },
      ],
    };
    final lines = [
      {'name': '  Jollof  ', 'quantity': 2},
      {'name': 'Beef\n  Suya', 'quantity': 1},
      {'name': 'Fish', 'quantity': 4},
      {'name': 'Water', 'quantity': 1},
    ];
    final server = _Server()..body = board(lines);
    await _pump(tester, server);
    expect(
      find.text('#13 · Your table · 2 × Jollof · 1 × Beef Suya · +2 more'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(_dismiss);
    server.body = board(lines.reversed.toList());
    await _tick(tester);
    expect(_open, findsNothing);
    for (final bad in [
      null,
      'unknown',
      [],
      [
        ...lines,
        {'quantity': 0, 'name': 'Soup'},
      ],
    ]) {
      final alert = FloorAttention.fromJson(board(bad)).alerts.single;
      expect(alert.ticketNumber, 13);
      expect(alert.dishSummary, isNull);
    }
    expect(
      FloorAttention.fromJson({...board(lines), 'onDuty': false}).alerts,
      isEmpty,
    );
  });

  testWidgets('service calls precede the oldest missed kitchen time', (
    tester,
  ) async {
    Map<String, dynamic> estimate(String id, int minute) => {
      'tabId': id,
      'tableName': id,
      'ticketId': 'ticket-$id',
      'readyBy': DateTime.utc(2026, 12, 23, 12, minute).toIso8601String(),
    };
    final server = _Server()
      ..body = {
        ..._body([_alert('bill', 'BILL', table: 'Patio')]),
        'estimates': [
          estimate('Later', 20),
          estimate('Recent', 9),
          estimate('Oldest', 1),
        ],
      };
    var rings = 0;
    await _pump(
      tester,
      server,
      clock: () => DateTime.utc(2026, 12, 23, 12, 10),
      chime: () => rings++,
    );
    for (final label in [
      'Patio · Bill requested',
      'Oldest · Estimate passed',
      'Recent · Estimate passed',
      'Later · Estimated ready',
    ]) {
      expect(find.textContaining(label), findsOneWidget);
      await tester.tap(_dismiss);
      await tester.pump();
    }
    await _tick(tester);
    expect(_open, findsNothing);
    expect(rings, 0);
  });

  testWidgets('crossing the estimate never rings or reopens a dismissal', (
    tester,
  ) async {
    final due = DateTime.utc(2026, 12, 23, 12, 10);
    var now = due.subtract(kFloorAttentionEvery);
    var rings = 0;
    Map<String, dynamic> board(DateTime time) => {
      ..._body([]),
      'estimates': [
        {
          'tabId': 't',
          'tableName': 'T4',
          'ticketId': 'k',
          'readyBy': time.toIso8601String(),
        },
      ],
    };
    final server = _Server()..body = board(due);
    await _pump(tester, server, clock: () => now, chime: () => rings++);
    expect(find.textContaining('T4 · Estimated ready'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('floor-alert-sound')));
    await tester.pump();
    expect(rings, 1);
    now = due;
    await _tick(tester);
    expect(find.textContaining('T4 · Estimate passed'), findsOneWidget);
    expect(find.textContaining('Ready to serve'), findsNothing);
    expect(rings, 1);
    final revised = due.add(const Duration(minutes: 5));
    server.body = board(revised);
    await _tick(tester);
    expect(find.textContaining('T4 · Estimated ready'), findsOneWidget);
    expect(rings, 2);
    await tester.tap(_dismiss);
    now = revised;
    await _tick(tester);
    expect(_open, findsNothing);
    expect(rings, 2);
    server.body = _body([_alert('t', 'READY', table: 'T4', mine: true)]);
    await _tick(tester);
    expect(find.text('T4 · Ready to serve'), findsOneWidget);
    expect(rings, 3);
  });

  testWidgets('each revised estimate and each ready dish alerts once', (
    tester,
  ) async {
    Map<String, dynamic> estimate(String by) => {
      ..._body([]),
      'estimates': [
        {
          'tabId': 't',
          'tableName': 'T4',
          'ticketId': 'k',
          'ticketNumber': 7,
          'readyBy': by,
        },
      ],
    };
    final server = _Server()..body = estimate('2026-12-23T12:10:00Z');
    await _pump(tester, server);
    expect(find.textContaining('T4 · Estimated ready'), findsOneWidget);
    expect(find.text('#7 · Your table'), findsOneWidget);
    await tester.tap(_dismiss);
    await _tick(tester);
    expect(_open, findsNothing);
    server.body = estimate('2026-12-23T12:20:00Z');
    await _tick(tester);
    expect(find.textContaining('T4 · Estimated ready'), findsOneWidget);
    for (final ticket in ['k', 'next']) {
      server.body = _body([
        {..._alert('t', 'READY', table: 'T4', mine: true), 'ticketId': ticket},
      ]);
      await _tick(tester);
      expect(find.text('T4 · Ready to serve'), findsOneWidget);
      await tester.tap(_dismiss);
      await _tick(tester);
      expect(_open, findsNothing);
    }
  });

  testWidgets('a private time change rereads only this job, once per burst', (
    tester,
  ) async {
    final server = _Server();
    await _pump(tester, server);
    void change(String job) => SocketService.instance.dispatchTestEvent(
      'waiter_estimate_changed',
      {'businessProfileId': job, 'text': 'Never display socket text'},
    );
    change('other');
    await tester.pump(const Duration(milliseconds: 300));
    expect(server.jobs, ['eat']);
    server.body = {
      ..._body([]),
      'estimates': [
        {
          'tabId': 't',
          'tableName': 'T4',
          'ticketId': 'k',
          'ticketNumber': 7,
          'readyBy': '2026-12-23T12:20:00Z',
        },
      ],
    };
    change('eat');
    change('eat');
    expect(_open, findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(server.jobs, ['eat', 'eat']);
    expect(find.textContaining('T4 · Estimated ready'), findsOneWidget);
    expect(find.text('Never display socket text'), findsNothing);
    server.body = _body([_alert('t', 'READY', table: 'T4', mine: true)]);
    SocketService.instance.dispatchTestEvent('waiter_pass_ready', {
      'businessProfileId': 'eat',
    });
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('T4 · Ready to serve'), findsOneWidget);
    expect(find.textContaining('Estimated ready'), findsNothing);
    change('eat');
    await _pump(tester, server, active: false);
    change('eat');
    await tester.pump(const Duration(milliseconds: 300));
    expect(server.jobs, hasLength(3));
    expect(_open, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    change('eat');
    await tester.pump(const Duration(milliseconds: 300));
    expect(server.jobs, hasLength(3));
  });

  testWidgets(
    'a ticket change during a read drops the old answer and queues one follow-up',
    (tester) async {
      final old = Completer<http.Response>();
      final server = _Server()..held = old;
      await _pump(tester, server);
      for (final event in [
        'waiter_estimate_changed',
        'waiter_confirm_needed',
      ]) {
        SocketService.instance.dispatchTestEvent(event, {
          'businessProfileId': 'eat',
        });
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(server.jobs, hasLength(1));
      server
        ..held = null
        ..body = _body([_alert('t', 'READY', table: 'New')]);
      old.complete(
        http.Response(
          jsonEncode(_body([_alert('t', 'BILL', table: 'Old')])),
          200,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(_open, findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(server.jobs, hasLength(2));
      expect(find.text('New · Ready to serve'), findsOneWidget);
      expect(find.textContaining('Old'), findsNothing);
    },
  );

  testWidgets('a failed read and the end of duty clear the line', (
    tester,
  ) async {
    final on = _body([_alert('t1', 'READY')]);
    final server = _Server()..body = on;
    await _pump(tester, server);
    for (final gone in [
      null,
      <String, dynamic>{},
      _body([_alert('t1', 'READY')], onDuty: false),
    ]) {
      expect(_open, findsOneWidget);
      server.body = gone;
      await _tick(tester);
      expect(_open, findsNothing);
      server.body = on;
      await _tick(tester);
    }
    await _pump(tester, server, active: false);
    expect(_open, findsNothing);
    final reads = server.jobs.length;
    await _tick(tester);
    expect(server.jobs.length, reads);
  });

  testWidgets('a late answer for the old job is dropped', (tester) async {
    final old = Completer<http.Response>();
    final server = _Server()..held = old;
    await _pump(tester, server, job: 'one');
    server
      ..held = null
      ..body = _body([]);
    await _pump(tester, server, job: 'two');
    old.complete(http.Response(jsonEncode(_body([_alert('t1', 'BILL')])), 200));
    await tester.pump();
    await tester.pump();
    expect(server.jobs, ['one', 'two']);
    expect(_open, findsNothing);
  });

  testWidgets('nothing is read in the background; coming back reads at once', (
    tester,
  ) async {
    final server = _Server()..body = _body([_alert('t1', 'BILL')]);
    await _pump(tester, server);
    _life(tester, const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    await _tick(tester);
    expect(server.jobs.length, 1);
    _life(tester, const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await tester.pump();
    await tester.pump();
    expect(server.jobs.length, 2);
    expect(_open, findsOneWidget);
  });

  testWidgets('a tap opens that table; reading waits until the way back', (
    tester,
  ) async {
    final server = _Server()..body = _body([_alert('t7', 'READY')]);
    await _pump(tester, server);
    await tester.tap(_open);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.widget<WaiterTableScreen>(find.byType(WaiterTableScreen)).tabId,
      't7',
    );
    await _tick(tester);
    expect(server.jobs.length, 1);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(server.jobs.length, 2);
    expect(_open, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the chime is off until chosen, then rings once per new alert', (
    tester,
  ) async {
    var rings = 0;
    final server = _Server()..body = _body([_alert('t1', 'BILL')]);
    await _pump(tester, server, chime: () => rings++);
    expect(rings, 0);
    await tester.tap(find.byKey(const ValueKey('floor-alert-sound')));
    await tester.pump();
    expect(rings, 1, reason: 'turning it on plays it once');
    await _tick(tester);
    expect(rings, 1, reason: 'the same alert does not ring again');
    server.body = _body([_alert('t1', 'BILL'), _alert('t2', 'READY')]);
    await _tick(tester);
    expect(rings, 2);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(FloorAlertSound.prefsKey), isTrue);
  });

  test('the chime is a well-formed WAV', () {
    final wav = floorChimeWav();
    expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
    expect(ascii.decode(wav.sublist(8, 16)), 'WAVEfmt ');
    expect(
      wav.buffer.asByteData().getUint32(40, Endian.little),
      wav.length - 44,
    );
  });
}
