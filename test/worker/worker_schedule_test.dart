// The member's schedule: a failed or unreadable answer is never shown as "no
// shifts", and one job's shifts are never shown under another.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/azaman_id/azaman_id_hat.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/worker_shifts_screen.dart';
import 'package:azaman/screens/worker/worker_swaps_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/work_session.dart';

const _root = '/business-os/employees';
const _none = 'No shifts scheduled';
const _failed = 'Your shifts could not be loaded.';

Map<String, dynamic> _row(String id, String business, String label) {
  final start = DateTime.now().toUtc().add(const Duration(days: 2));
  return {
    'id': id,
    'businessProfileId': business,
    'employeeId': 'emp-$business',
    'shiftDate': start.toIso8601String(),
    'startTime': start.toIso8601String(),
    'endTime': start.add(const Duration(hours: 8)).toIso8601String(),
    'status': 'SCHEDULED',
    'shiftLabel': label,
  };
}

class _Server extends ApiClient {
  /// The my-shifts body; null is a server that cannot answer.
  Object? shifts = {'success': true, 'shifts': <Object>[]};
  List<Map<String, dynamic>>? workplaces = [
    for (final id in ['eat', 'shop'])
      {'id': id, 'businessName': id, 'vertical': id, 'roleLabel': 'Staff'},
  ];
  List<Map<String, dynamic>> covers = [];
  final shiftReads = <String?>[];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    final Object? body;
    switch (endpoint.split('?').first) {
      case '$_root/my-shifts':
        shiftReads.add(headers?['x-azaman-business']);
        body = shifts;
      case '$_root/my-workplaces':
        body = workplaces == null
            ? null
            : {'success': true, 'workplaces': workplaces};
      case '$_root/my-shift-swaps':
        body = {'success': true, 'swaps': covers};
      case '$_root/shifts/open':
        body = {'success': true, 'swaps': <Object>[]};
      default:
        body = null;
    }
    if (body == null) throw ApiException(message: 'Down', statusCode: 503);
    return http.Response(jsonEncode(body), 200);
  }
}

class _OwnsNothing extends MyBusinessNotifier {
  _OwnsNothing() : super(BusinessService()) {
    state = const MyBusinessState(hasLoaded: true);
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  _Server server, [
  Widget screen = const WorkerShiftsScreen(),
]) async {
  tester.view.physicalSize = const Size(390, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(server)],
      child: MaterialApp(home: screen),
    ),
  );
  await _settle(tester);
  return ProviderScope.containerOf(tester.element(find.byWidget(screen)));
}

void main() {
  final good = _row('s1', 'eat', 'Lunch');

  for (final (name, body) in <(String, Object)>[
    ('a refusal', {'success': false, 'shifts': <Object>[]}),
    ('no confirmation', {'shifts': <Object>[]}),
    ('no list', {'success': true}),
    ('a body that is not an object', <Object>[]),
    (
      'a row with no start time',
      {
        'success': true,
        'shifts': [
          good,
          {...good, 'startTime': null},
        ],
      },
    ),
    (
      'a row with an unknown status',
      {
        'success': true,
        'shifts': [
          {...good, 'status': 'PAUSED'},
        ],
      },
    ),
    (
      'a row with no workplace',
      {
        'success': true,
        'shifts': [
          {...good, 'businessProfileId': null},
        ],
      },
    ),
  ]) {
    test('$name is an error, not an empty schedule', () async {
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(_Server()..shifts = body),
        ],
      );
      addTearDown(container.dispose);
      await expectLater(
        container.read(myShiftsProvider.future),
        throwsFormatException,
      );
    });
  }

  test('an unreadable row leaves the Work schedule unknown', () async {
    final schedule = await readWorkSchedule(
      _Server()
        ..shifts = {
          'success': true,
          'shifts': [
            good,
            {...good, 'id': 's2', 'status': 'PAUSED'},
          ],
        },
    );
    expect(schedule.known, isFalse);
    expect(schedule.shifts.map((Shift s) => s.id), ['s1']);
  });

  testWidgets('a failed read says so, and trying again recovers', (
    tester,
  ) async {
    final server = _Server()..shifts = null;
    await _pump(tester, server);
    expect(find.text(_failed), findsOneWidget);
    expect(find.text(_none), findsNothing);

    server.shifts = {
      'success': true,
      'shifts': [good],
    };
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.text(_failed), findsNothing);
    expect(find.text('Lunch'), findsOneWidget);
  });

  testWidgets('a confirmed empty schedule says there are no shifts', (
    tester,
  ) async {
    await _pump(tester, _Server());
    expect(find.text(_none), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('only the chosen workplace is shown, and it follows a switch', (
    tester,
  ) async {
    final server = _Server()
      ..shifts = {
        'success': true,
        'shifts': [good, _row('s2', 'shop', 'Till')],
      };
    final container = await _pump(tester, server);
    // Nothing picked: the first workplace the server lists.
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('Till'), findsNothing);

    container.read(activeWorkplaceProvider.notifier).state = 'shop';
    await _settle(tester);
    expect(find.text('Lunch'), findsNothing);
    expect(find.text('Till'), findsOneWidget);
    expect(server.shiftReads, [null, 'shop']);
  });

  testWidgets('shifts from two jobs are not mixed when the workplace is '
      'unknown', (tester) async {
    final server = _Server()
      ..shifts = {
        'success': true,
        'shifts': [good, _row('s2', 'shop', 'Till')],
      };
    final workplaces = server.workplaces;
    server.workplaces = null;
    await _pump(tester, server);
    expect(find.text('Lunch'), findsNothing);
    expect(find.text('Till'), findsNothing);
    expect(find.text(_none), findsNothing);
    expect(
      find.textContaining('Your workplaces could not be loaded'),
      findsOneWidget,
    );

    server.workplaces = workplaces;
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('Till'), findsNothing);
  });

  testWidgets('opening the page reads an earlier schedule again', (
    tester,
  ) async {
    final server = _Server();
    final container = ProviderContainer(
      overrides: [apiClientProvider.overrideWithValue(server)],
    );
    addTearDown(container.dispose);
    expect(await container.read(myShiftsProvider.future), isEmpty);
    server.shifts = {
      'success': true,
      'shifts': [good],
    };
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: WorkerShiftsScreen()),
      ),
    );
    await _settle(tester);
    expect(find.text('Lunch'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (business, status, onShift) in [
    ('eat', 'CLOCKED_IN', true),
    ('eat', 'LATE', true),
    ('eat', 'SCHEDULED', false),
    ('shop', 'CLOCKED_IN', false),
  ]) {
    test('the ID at eat with a $status shift at $business', () async {
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(
            _Server()
              ..shifts = {
                'success': true,
                'shifts': [
                  {..._row('s1', business, 'Lunch'), 'status': status},
                ],
              },
          ),
          myBusinessProvider.overrideWith((ref) => _OwnsNothing()),
          staffAccessProvider.overrideWith(
            (ref) async => StaffAccess(
              business: BusinessProfile.fromJson({
                'id': 'eat',
                'bizId': 'BIZ-EAT',
                'businessName': 'Eat',
                'category': 'FOOD_BEVERAGE',
              }),
              permissions: const {},
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(azamanIdHatProvider, (_, _) {});
      final hat = await container.read(azamanIdHatProvider.future);
      expect(hat.kind, AzamanIdHatKind.staff);
      expect(hat.onShift, onShift);
    });
  }

  testWidgets('cover offers from another workplace are left out', (
    tester,
  ) async {
    Map<String, dynamic> offer(String id, String business) => {
      'id': id,
      'businessProfileId': business,
      'requestingShiftId': 'shift-$id',
      'requestingShift': _row('shift-$id', business, id),
      'status': 'PENDING',
      'isMine': false,
      'canClaim': false,
    };
    await _pump(
      tester,
      _Server()..covers = [offer('a', 'eat'), offer('b', 'shop')],
      const WorkerSwapsScreen(),
    );
    expect(find.byKey(const ValueKey('cover-offer-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('cover-offer-b')), findsNothing);
  });
}
