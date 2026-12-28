// The work session: nothing is on shift until the server says so, a clock-out
// that cannot reach the server waits and says so, and the same key goes again.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:azaman/work/work_sheets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/employee_models.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/work_session.dart';

class _Call {
  _Call(this.path, this.key);
  final String path;
  final String? key;
}

/// A scripted employer: each post takes the next step, which may answer, fail
/// with a refusal, or throw as a dead network does.
class _BriefEmployer extends _Employer {
  _BriefEmployer() : super([]);
  final headersSeen = <String?>[];
  final payload = <String, dynamic>{
    'success': true,
    'businessProfileId': 'eat',
    'shiftId': 's1',
    'checked': ['Open tabs'],
    'items': [
      {'text': 'Open tabs: 2'},
    ],
    'metrics': [
      {'label': 'Open tabs', 'value': 2},
    ],
  };
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(endpoint, '/business-os/employees/work/brief?shiftId=s1');
    headersSeen.add(headers?['x-azaman-business']);
    return _ok(payload);
  }
}

class _Employer extends ApiClient {
  _Employer(this.steps, {this.schedule});
  final List<FutureOr<http.Response> Function()> steps;

  /// Answers GET my-shifts; null is a server without the list.
  final FutureOr<http.Response> Function()? schedule;
  final calls = <_Call>[];

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    calls.add(_Call(endpoint, idempotencyKey));
    return steps.removeAt(0)();
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => endpoint == '/business-os/employees/my-shifts' && schedule != null
      ? await schedule!()
      : http.Response('{}', 404);
}

/// A shift row as the server's my-shifts sends it, timed around now.
Map<String, dynamic> _row(
  String id, {
  String business = 'eat',
  String status = 'SCHEDULED',
  Duration start = const Duration(minutes: -10),
  Duration end = const Duration(hours: 8),
  String? clockIn,
  String? clockOut,
}) {
  final now = DateTime.now().toUtc();
  return {
    'id': id,
    'businessProfileId': business,
    'employeeId': 'e1',
    'shiftDate': now.add(start).toIso8601String(),
    'startTime': now.add(start).toIso8601String(),
    'endTime': now.add(end).toIso8601String(),
    'status': status,
    'clockInTime': clockIn,
    'clockOutTime': clockOut,
  };
}

http.Response _shifts(List<Map<String, dynamic>> rows) =>
    _ok({'success': true, 'shifts': rows});

http.Response _ok(Map<String, dynamic> b) => http.Response(jsonEncode(b), 200);

http.Response _dead() => throw http.ClientException('no network');

const _eat = Workplace(
  id: 'eat',
  businessName: "Chef Abby's",
  vertical: 'Eat',
  roleLabel: 'Waiter',
  todayShift: null,
);

Workplace _scheduled() => Workplace(
  id: 'eat',
  businessName: "Chef Abby's",
  vertical: 'Eat',
  roleLabel: 'Waiter',
  todayShift: WorkplaceShift(
    id: 'eat-today',
    start: DateTime(2026, 12, 16, 8),
    end: DateTime(2026, 12, 16, 16),
  ),
);

ProviderContainer _container(_Employer e) {
  final c = ProviderContainer(
    overrides: [
      apiClientProvider.overrideWithValue(e),
      workSessionProvider.overrideWith(
        (ref) => WorkSessionNotifier(
          ref,
          minPending: Duration.zero,
          retryEvery: const Duration(hours: 1),
        ),
      ),
      workerDashboardProvider.overrideWith((ref) async => null),
      myShiftsProvider.overrideWith((ref) async => <Shift>[]),
      myWorkplacesProvider.overrideWith((ref) async => <Workplace>[]),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

class _Member extends AuthProvider {
  @override
  User? user;

  void select(String id) {
    user = User.fromJson({
      'id': id,
      'username': id,
      'email': '$id@example.com',
      'role': 'USER',
    });
    notifyListeners();
  }
}

void main() {
  ProviderContainer working(_BriefEmployer client) {
    final c = _container(client);
    c
        .read(workSessionProvider.notifier)
        .hydrate(
          _eat,
          Shift.fromJson(
            _row(
              's1',
              status: 'CLOCKED_IN',
              clockIn: DateTime.now().toIso8601String(),
            ),
          ),
        );
    return c;
  }

  test('end-shift reads current duties independently of Today', () async {
    final client = _BriefEmployer();
    final c = working(client);
    expect((await c.read(workTodayProvider.future)).metrics.single, (
      'Open tabs',
      '2',
    ));
    client.payload['items'] = [];
    final open = await c.read(workOpenItemsProvider.future);
    expect(open.known, isTrue);
    expect(open.checked, ['Open tabs']);
    expect(open.items, isEmpty);
    expect(open.handOver, isEmpty);
    expect(client.headersSeen, ['eat', 'eat']);
  });

  for (final change in [
    {'businessProfileId': 'other'},
    {'shiftId': 's2'},
    {'success': false},
  ]) {
    test('reject an unrelated or failed shift snapshot $change', () async {
      final c = working(_BriefEmployer()..payload.addAll(change));
      expect((await c.read(workTodayProvider.future)).metrics, isEmpty);
      expect((await c.read(workOpenItemsProvider.future)).known, isFalse);
    });
  }

  test('a malformed task never means nothing is open', () async {
    final c = working(_BriefEmployer()..payload['items'] = [{}]);
    expect((await c.read(workOpenItemsProvider.future)).known, isFalse);
  });

  test(
    'changing workplace discards open items and does not query the previous job',
    () async {
      final client = _BriefEmployer();
      final c = working(client);
      final sub = c.listen(workOpenItemsProvider, (_, __) {});
      addTearDown(sub.close);
      expect((await c.read(workOpenItemsProvider.future)).items, [
        'Open tabs: 2',
      ]);
      c.read(activeWorkplaceProvider.notifier).state = 'west';
      expect((await c.read(workOpenItemsProvider.future)).known, isFalse);
      expect(client.headersSeen, ['eat']);
    },
  );

  testWidgets(
    'a workplace chooser closes on account change without popping a newer page',
    (tester) async {
      final member = _Member()..select('a');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith((_) => member)],
          child: const MaterialApp(home: Scaffold(body: Text('Home'))),
        ),
      );
      final context = tester.element(find.text('Home'));
      final nav = Navigator.of(context);
      final result = showWorkplaceChooser(context, workplaces: [_scheduled()]);
      await tester.pumpAndSettle();
      expect(find.text("Chef Abby's"), findsWidgets);
      member.select('a');
      await tester.pumpAndSettle();
      expect(find.text("Chef Abby's"), findsWidgets);
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('New page')),
        ),
      );
      await tester.pumpAndSettle();
      member.select('b');
      await tester.pumpAndSettle();
      expect(find.text('New page'), findsOneWidget);
      nav.pop();
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(await result, isNull);
    },
  );

  for (final stage in ['clocking in', 'clocking out', 'queued']) {
    testWidgets(
      'switching members while $stage clears the shift and cancels retries',
      (tester) async {
        final member = _Member()..select('a');
        final gate = Completer<http.Response>();
        final e = _Employer([
          if (stage != 'clocking in') () => _ok({'success': true}),
          () => gate.future,
          () => _ok({'success': true}),
        ]);
        final c = ProviderContainer(
          overrides: [
            authProvider.overrideWith((_) => member),
            apiClientProvider.overrideWithValue(e),
          ],
        );
        final sub = c.listen(workSessionProvider, (_, _) {});
        try {
          final n = c.read(workSessionProvider.notifier);
          var pending = n.clockIn(_scheduled());
          if (stage != 'clocking in') {
            await tester.pump(kWorkMinPending);
            await pending;
            pending = n.endShift();
          }
          if (stage == 'queued') {
            gate.completeError(Exception('offline'));
            await tester.pump(kWorkMinPending);
            await pending;
            expect(sub.read().phase, WorkPhase.clockOutQueued);
          }
          final calls = e.calls.length;
          member.select('b');
          await tester.pump();
          if (!gate.isCompleted) gate.complete(_ok({'success': true}));
          await tester.pump(kWorkMinPending);
          await pending;
          await tester.pump(kWorkRetryEvery);
          expect(e.calls, hasLength(calls));
          expect(sub.read().phase, WorkPhase.off);
          expect(sub.read().workplace, isNull);
        } finally {
          c.dispose();
        }
      },
    );
  }

  test('previous schedule is unavailable during a new member read', () async {
    final member = _Member()..select('a');
    final gate = Completer<http.Response>();
    var reads = 0;
    final e = _Employer(
      [],
      schedule: () => ++reads == 1 ? _shifts([_row('a-only')]) : gate.future,
    );
    final c = ProviderContainer(
      overrides: [
        authProvider.overrideWith((_) => member),
        apiClientProvider.overrideWithValue(e),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(workScheduleProvider, (_, _) {});
    await c.read(workScheduleProvider.future);
    expect(sub.read().requireValue.shifts.single.id, 'a-only');
    member.select('b');
    expect(sub.read().valueOrNull?.shifts ?? [], isEmpty);
    gate.complete(_shifts([]));
    expect((await c.read(workScheduleProvider.future)).shifts, isEmpty);
  });

  test('a missing confirmation cannot start or end a shift', () async {
    final e = _Employer([
      () => _ok({}),
      () => _ok({'success': true}),
      () => http.Response('invalid', 200),
      () => _ok({'success': true}),
    ]);
    final c = _container(e);
    final session = c.read(workSessionProvider.notifier);
    await session.clockIn(_scheduled());
    expect(c.read(workSessionProvider).phase, WorkPhase.clockingIn);
    expect(c.read(workSessionProvider).waitingForNetwork, isTrue);
    session.cancelClockIn();
    await session.clockIn(_scheduled());
    expect(c.read(workSessionProvider).phase, WorkPhase.onShift);
    await session.endShift();
    expect(c.read(workSessionProvider).phase, WorkPhase.clockOutQueued);
    await session.endShift();
    expect(c.read(workSessionProvider).phase, WorkPhase.ended);
    expect(e.calls[2].key, e.calls[3].key);
  });

  test('clock-in is not on shift until the server confirms', () async {
    final gate = Completer<http.Response>();
    final e = _Employer([() => gate.future]);
    final c = _container(e);
    final session = c.read(workSessionProvider.notifier);

    final f = session.clockIn(_scheduled());
    await Future<void>.delayed(Duration.zero);
    expect(c.read(workSessionProvider).phase, WorkPhase.clockingIn);
    expect(c.read(workSessionProvider).isOnShift, isFalse);
    expect(
      e.calls.single.path,
      '/business-os/employees/shifts/eat-today/clock-in',
    );
    expect(e.calls.single.key, isNotEmpty);

    gate.complete(
      _ok({
        'success': true,
        'serverTime': '2026-12-16T08:02:07.000',
        'shift': {'id': 'eat-today', 'status': 'CLOCKED_IN'},
      }),
    );
    await f;
    final s = c.read(workSessionProvider);
    expect(s.phase, WorkPhase.onShift);
    expect(s.confirmedAt, DateTime(2026, 12, 16, 8, 2, 7));
  });

  test('the schedule names the shift when the workplace does not', () async {
    final e = _Employer(
      [
        () => _ok({
          'success': true,
          'shift': {
            'id': 'mine',
            'status': 'LATE',
            'clockInTime': '2026-12-16T08:12:00.000Z',
          },
        }),
      ],
      schedule: () => _shifts([
        _row('other-job', business: 'shop', start: const Duration(hours: -1)),
        _row(
          'over',
          start: const Duration(hours: -9),
          end: const Duration(hours: -1),
        ),
        _row('missed', status: 'NO_SHOW'),
        _row('unknown-status', status: 'PAUSED'),
        _row('mine'),
      ]),
    );
    final c = _container(e);
    await c.read(workSessionProvider.notifier).clockIn(_eat);
    expect(e.calls.single.path, '/business-os/employees/shifts/mine/clock-in');
    final s = c.read(workSessionProvider);
    expect(s.phase, WorkPhase.onShift);
    expect(s.confirmedAt, DateTime.utc(2026, 12, 16, 8, 12));
  });

  test('a shift on another day is not started today', () {
    final now = DateTime(2026, 12, 16, 9);
    Shift at(String id, DateTime start, DateTime end) => Shift(
      id: id,
      businessProfileId: 'eat',
      employeeId: 'e1',
      shiftDate: start,
      startTime: start,
      endTime: end,
      status: ShiftStatus.scheduled,
    );
    final tomorrow = at(
      'tomorrow',
      DateTime(2026, 12, 17, 8),
      DateTime(2026, 12, 17, 16),
    );
    final tonight = at(
      'tonight',
      DateTime(2026, 12, 16, 22),
      DateTime(2026, 12, 17, 6),
    );
    expect(
      WorkSchedule(known: true, shifts: [tomorrow]).startableAt('eat', now),
      isNull,
    );
    final both = WorkSchedule(known: true, shifts: [tomorrow, tonight]);
    expect(both.startableAt('eat', now)?.id, 'tonight');
    expect(both.startableAt('shop', now), isNull);
    // After midnight the night shift is still the one to start.
    expect(both.startableAt('eat', DateTime(2026, 12, 17, 1))?.id, 'tonight');
  });

  test('an unreadable schedule sends no clock-in and says why', () async {
    final e = _Employer(
      [],
      schedule: () =>
          throw ApiException(message: 'Server is busy.', statusCode: 503),
    );
    final c = _container(e);
    c.listen(workScheduleProvider, (_, _) {});
    await c.read(workSessionProvider.notifier).clockIn(_eat);
    expect(e.calls, isEmpty);
    expect(c.read(workSessionProvider).phase, WorkPhase.clockInRefused);
    expect(c.read(workSessionProvider).message, 'Server is busy.');
    expect((await c.read(workScheduleProvider.future)).known, isFalse);
  });

  test('a server without unscheduled clock-in is explained', () async {
    final e = _Employer([
      () => throw ApiException(
        message: 'Request failed with status 404',
        statusCode: 404,
      ),
    ], schedule: () => _shifts([]));
    final c = _container(e);
    await c.read(workSessionProvider.notifier).clockIn(_eat);
    expect(e.calls.single.path, '/business-os/employees/clock-in');
    final s = c.read(workSessionProvider);
    expect(s.phase, WorkPhase.clockInRefused);
    expect(s.message, contains('Ask your manager'));
  });

  test('a clock-in that landed without an answer is not a refusal', () async {
    final e = _Employer(
      [
        () =>
            throw ApiException(message: 'Already clocked in.', statusCode: 400),
      ],
      schedule: () => _shifts([
        _row(
          'eat-today',
          status: 'CLOCKED_IN',
          clockIn: '2026-12-16T08:02:00.000Z',
        ),
      ]),
    );
    final c = _container(e);
    await c.read(workSessionProvider.notifier).clockIn(_scheduled());
    final s = c.read(workSessionProvider);
    expect(s.phase, WorkPhase.onShift);
    expect(s.confirmedAt, DateTime.utc(2026, 12, 16, 8, 2));
  });

  test('the wrapped clock-out answer gives the server times', () async {
    final e = _Employer([
      () => _ok({
        'success': true,
        'shift': {'id': 'eat-today', 'status': 'CLOCKED_IN'},
      }),
      () => _ok({
        'success': true,
        'shift': {
          'shift': {
            'id': 'eat-today',
            'status': 'CLOCKED_OUT',
            'clockInTime': '2026-12-16T08:02:00.000Z',
            'clockOutTime': '2026-12-16T16:04:11.000Z',
          },
          'workedHours': 7.53,
          'accruedThisShift': 0,
        },
      }),
    ]);
    final c = _container(e);
    final session = c.read(workSessionProvider.notifier);
    await session.clockIn(_scheduled());
    await session.endShift();
    final s = c.read(workSessionProvider);
    expect(s.phase, WorkPhase.ended);
    expect(s.summary!.rows, contains(('Time after breaks', '7 h 32 min')));
    expect(
      s.summary!.worked,
      const Duration(hours: 8, minutes: 2, seconds: 11),
    );
  });

  test('a clock-out that landed without an answer ends the shift', () async {
    final e = _Employer(
      [
        () => _ok({
          'success': true,
          'shift': {'id': 'eat-today', 'status': 'CLOCKED_IN'},
        }),
        _dead,
        () => throw ApiException(
          message: 'Must be clocked in to clock out.',
          statusCode: 400,
        ),
      ],
      schedule: () => _shifts([
        _row(
          'eat-today',
          status: 'CLOCKED_OUT',
          clockIn: '2026-12-16T08:02:00.000Z',
          clockOut: '2026-12-16T16:02:00.000Z',
        ),
      ]),
    );
    final c = _container(e);
    final session = c.read(workSessionProvider.notifier);
    await session.clockIn(_scheduled());
    await session.endShift();
    expect(c.read(workSessionProvider).phase, WorkPhase.clockOutQueued);
    await session.endShift();
    final s = c.read(workSessionProvider);
    expect(s.phase, WorkPhase.ended);
    expect(s.summary!.worked, const Duration(hours: 8));
    expect(s.summary!.rows, isEmpty, reason: 'No net hours were confirmed');
  });

  test('no scheduled shift: the proposed unscheduled path is used', () async {
    final e = _Employer([
      () => _ok({
        'success': true,
        'serverTime': '2026-12-16T09:00:00.000',
        'shift': {'id': 'eat-open-1', 'status': 'CLOCKED_IN'},
      }),
    ]);
    final c = _container(e);
    await c.read(workSessionProvider.notifier).clockIn(_eat);
    expect(e.calls.single.path, '/business-os/employees/clock-in');
    expect(c.read(workSessionProvider).shiftId, 'eat-open-1');
    expect(c.read(workSessionProvider).phase, WorkPhase.onShift);
  });

  test(
    'a dead network keeps it waiting and never on shift; cancel ends it',
    () async {
      final e = _Employer([_dead]);
      final c = _container(e);
      final session = c.read(workSessionProvider.notifier);
      await session.clockIn(_scheduled());
      var s = c.read(workSessionProvider);
      expect(s.phase, WorkPhase.clockingIn);
      expect(s.waitingForNetwork, isTrue);
      expect(s.isOnShift, isFalse);
      session.cancelClockIn();
      s = c.read(workSessionProvider);
      expect(s.phase, WorkPhase.off);
    },
  );

  test('a refusal says why and stays off shift', () async {
    final e = _Employer([
      () => throw ApiException(
        message: 'This shift does not belong to you.',
        statusCode: 403,
      ),
    ]);
    final c = _container(e);
    await c.read(workSessionProvider.notifier).clockIn(_scheduled());
    final s = c.read(workSessionProvider);
    expect(s.phase, WorkPhase.clockInRefused);
    expect(s.message, 'This shift does not belong to you.');
    expect(s.isOnShift, isFalse);
  });

  test('offline clock-out is queued with one key, then confirmed', () async {
    final e = _Employer([
      () => _ok({
        'success': true,
        'serverTime': '2026-12-16T08:02:00.000',
        'shift': {'id': 'eat-today', 'status': 'CLOCKED_IN'},
      }),
      _dead,
      () => _ok({
        'success': true,
        'serverTime': '2026-12-16T16:04:11.000',
        'shift': {
          'id': 'eat-today',
          'status': 'CLOCKED_OUT',
          'clockedInAt': '2026-12-16T08:02:00.000',
          'clockedOutAt': '2026-12-16T16:04:11.000',
        },
        'summary': {
          'rows': [
            {'label': 'Tables served', 'value': '14'},
            {'label': 'Tips', 'value': null},
          ],
        },
      }),
    ]);
    final c = _container(e);
    final session = c.read(workSessionProvider.notifier);
    await session.clockIn(_scheduled());

    await session.endShift();
    var s = c.read(workSessionProvider);
    expect(s.phase, WorkPhase.clockOutQueued);
    expect(s.isOnShift, isTrue, reason: 'the shift stays open until confirmed');
    expect(s.queuedAt, isNotNull);

    await session.endShift();
    s = c.read(workSessionProvider);
    expect(s.phase, WorkPhase.ended);
    expect(e.calls[1].key, e.calls[2].key, reason: 'same key, counted once');
    expect(
      s.summary!.worked,
      const Duration(hours: 8, minutes: 2, seconds: 11),
    );
    expect(s.summary!.rows[1], ('Tips', null), reason: 'unknown stays unknown');
  });

  test('a refused clock-out leaves the shift open with the reason', () async {
    final e = _Employer([
      () => _ok({
        'success': true,
        'serverTime': '2026-12-16T08:02:00.000',
        'shift': {'id': 'eat-today'},
      }),
      () =>
          throw ApiException(message: 'Close the till first.', statusCode: 409),
    ]);
    final c = _container(e);
    final session = c.read(workSessionProvider.notifier);
    await session.clockIn(_scheduled());
    await session.endShift();
    final s = c.read(workSessionProvider);
    expect(s.phase, WorkPhase.onShift);
    expect(s.message, 'Close the till first.');
  });

  test('a shift for a different workplace cannot attach to this job', () {
    final c = _container(_Employer([]));
    final shift = Shift.fromJson({
      'id': 'other-shift',
      'businessProfileId': 'another-store',
      'status': 'CLOCKED_IN',
      'clockedInAt': '2026-12-16T08:02:00.000',
    });
    final session = c.read(workSessionProvider.notifier);
    session.hydrate(_scheduled(), shift);
    expect(c.read(workSessionProvider).phase, WorkPhase.off);
    session.hydrate(null, shift);
    expect(c.read(workSessionProvider).phase, WorkPhase.off);
  });

  test('the server saying you are clocked in puts the phone on shift', () {
    final c = _container(_Employer([]));
    c
        .read(workSessionProvider.notifier)
        .hydrate(
          _scheduled(),
          Shift.fromJson({
            'id': 'eat-today',
            'status': 'CLOCKED_IN',
            'clockedInAt': '2026-12-16T08:02:00.000',
          }),
        );
    expect(c.read(workSessionProvider).phase, WorkPhase.onShift);
  });
}
