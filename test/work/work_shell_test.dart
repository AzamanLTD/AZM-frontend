// Work mode, as a member sees it: a General manager lands on My Business with
// On Shift one tap away, staff land on Today, a clock-in says "Clocking in" until
// the server answers, and unknown figures read "—".
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/work_session.dart';
import 'package:azaman/work/work_shell_screen.dart';

class _Server extends ApiClient {
  _Server(this.answer);
  final Completer<http.Response> answer;
  final posts = <String>[];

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
  }) async => http.Response('{}', 404);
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
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final server = _Server(Completer<http.Response>());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(server),
        workSessionProvider.overrideWith(
          (ref) => WorkSessionNotifier(
            ref,
            minPending: Duration.zero,
            retryEvery: const Duration(hours: 1),
          ),
        ),
        myWorkplacesProvider.overrideWith(
          (ref) async => [_job(gm: gm, shift: shift)],
        ),
        workerDashboardProvider.overrideWith((ref) async => _dash(gm: gm)),
        staffAccessProvider.overrideWith((ref) async => null),
        myShiftsProvider.overrideWith((ref) async => <Shift>[]),
        workTodayProvider.overrideWith(
          (ref) async => const WorkToday(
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
      child: const MaterialApp(home: WorkShellScreen()),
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
    'a General manager lands on My Business, On Shift is one tap away',
    (tester) async {
      await _pump(tester, gm: true);
      expect(
        find.byKey(const ValueKey('work-business-start-shift')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('work-tab-band')), findsNothing);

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

  testWidgets('Me shows pay in cedi only', (tester) async {
    await _pump(tester, gm: false);
    await tester.tap(find.byKey(const ValueKey('work-tab-Me')));
    await _settle(tester);
    expect(find.byKey(const ValueKey('work-me-accrued')), findsOneWidget);
    expect(find.textContaining('GH₵'), findsWidgets);
    expect(find.textContaining(r'$'), findsNothing);
    expect(find.textContaining('USDC'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
