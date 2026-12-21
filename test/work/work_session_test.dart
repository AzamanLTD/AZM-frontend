// The work session: nothing is on shift until the server says so, a clock-out
// that cannot reach the server waits and says so, and the same key goes again.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/employee_models.dart';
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
class _Employer extends ApiClient {
  _Employer(this.steps);
  final List<FutureOr<http.Response> Function()> steps;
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
  }) async => http.Response('{}', 404);
}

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

void main() {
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
