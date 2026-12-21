// Shift cover in the worker screens: what is sent, that nothing is sent before
// the member confirms, and that only the server's answer changes what is shown.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/employee_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/worker_shifts_screen.dart';
import 'package:azaman/screens/worker/worker_swaps_screen.dart';
import 'package:azaman/services/api_client.dart';

final _start = DateTime.now().toUtc().add(const Duration(days: 2));
final _end = _start.add(const Duration(hours: 8));

Map<String, dynamic> _swap({
  String status = 'PENDING',
  bool isMine = false,
  bool canClaim = true,
  String? blockedCode,
  String? claimer,
}) => {
  'id': 'swap-1',
  'businessProfileId': 'biz-1',
  'requestingShiftId': 'shift-1',
  'status': status,
  'reason': 'Exam day',
  'managerNote': null,
  'isMine': isMine,
  'canClaim': canClaim,
  'blockedCode': blockedCode,
  'claimingEmployeeId': claimer == null ? null : 'emp-2',
  'requestingShift': {
    'id': 'shift-1',
    'startTime': _start.toIso8601String(),
    'endTime': _end.toIso8601String(),
    'shiftLabel': 'Morning',
  },
  'requestingEmployee': {
    'user': {'username': 'ama'},
  },
  'claimingEmployee': claimer == null
      ? null
      : {
          'user': {'username': claimer},
        },
};

class _Server extends ApiClient {
  List<Map<String, dynamic>> open = [];
  List<Map<String, dynamic>> mine = [];
  bool mineFails = false;
  final posts = <(String, Map<String, dynamic>, String?)>[];
  FutureOr<Map<String, dynamic>> Function() onPost = () => {'success': true};

  http.Response _ok(Object body) => http.Response(jsonEncode(body), 200);

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint.startsWith('/business-os/employees/shifts/open')) {
      return _ok({'success': true, 'swaps': open});
    }
    if (endpoint.startsWith('/business-os/employees/my-shift-swaps')) {
      if (mineFails) {
        throw ApiException(message: 'Down', statusCode: 503);
      }
      return _ok({'success': true, 'swaps': mine});
    }
    throw ApiException(message: 'Unexpected $endpoint', statusCode: 404);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    posts.add((endpoint, body, headers?['x-azaman-business']));
    return _ok(await onPost());
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(WidgetTester tester, _Server server, Widget screen) async {
  tester.view.physicalSize = const Size(390, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(server),
        myShiftsProvider.overrideWith(
          (ref) async => [
            Shift(
              id: 'shift-1',
              businessProfileId: 'biz-1',
              employeeId: 'emp-1',
              shiftDate: _start,
              startTime: _start,
              endTime: _end,
              status: ShiftStatus.scheduled,
            ),
            Shift(
              id: 'shift-old',
              businessProfileId: 'biz-1',
              employeeId: 'emp-1',
              shiftDate: _start.subtract(const Duration(days: 9)),
              startTime: _start.subtract(const Duration(days: 9)),
              endTime: _end.subtract(const Duration(days: 9)),
              status: ShiftStatus.scheduled,
            ),
          ],
        ),
      ],
      child: MaterialApp(home: screen),
    ),
  );
  await _settle(tester);
}

void main() {
  const findCover = ValueKey('find-cover-shift-1');
  const claim = ValueKey('claim-swap-1');

  testWidgets(
    'asking for cover waits for a yes, then shows what the server says',
    (tester) async {
      final server = _Server();
      await _pump(tester, server, const WorkerShiftsScreen());
      expect(find.byKey(const ValueKey('find-cover-shift-old')), findsNothing);

      await tester.tap(find.byKey(findCover));
      await _settle(tester);
      await tester.tap(find.text('Not now'));
      await _settle(tester);
      expect(server.posts, isEmpty);

      server.onPost = () {
        server.mine = [_swap(isMine: true)];
        return {'success': true, 'swap': _swap()};
      };
      await tester.tap(find.byKey(findCover));
      await _settle(tester);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Ask for cover'));
      await _settle(tester);

      final (path, body, business) = server.posts.single;
      expect(path, '/business-os/employees/shifts/shift-1/request-swap');
      expect(body, isEmpty);
      expect(business, 'biz-1');
      expect(
        find.text('Cover asked for. Waiting for a colleague.'),
        findsOneWidget,
      );
      expect(find.byKey(findCover), findsNothing);
    },
  );

  testWidgets('no cover is offered while its state cannot be read', (
    tester,
  ) async {
    final server = _Server()..mineFails = true;
    await _pump(tester, server, const WorkerShiftsScreen());
    expect(find.byKey(findCover), findsNothing);
    server.mineFails = false;
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.byKey(findCover), findsOneWidget);
  });

  testWidgets('a colleague who agreed is shown as waiting for the manager', (
    tester,
  ) async {
    final server = _Server()..mine = [_swap(isMine: true, claimer: 'kofi')];
    await _pump(tester, server, const WorkerShiftsScreen());
    expect(
      find.text('kofi agreed to cover. Waiting for a manager.'),
      findsOneWidget,
    );
  });

  testWidgets('covering a shift sends the times shown and names no person', (
    tester,
  ) async {
    final server = _Server()..open = [_swap()];
    await _pump(tester, server, const WorkerSwapsScreen());
    server.onPost = () {
      server.open = [];
      server.mine = [_swap(claimer: 'kofi')];
      return {'success': true, 'swap': _swap(claimer: 'kofi')};
    };
    await tester.tap(find.byKey(claim));
    await _settle(tester);
    expect(server.posts, isEmpty);
    await tester.tap(find.text('Offer to cover'));
    await _settle(tester);

    final (path, body, business) = server.posts.single;
    expect(path, '/business-os/shifts/swaps/swap-1/claim');
    expect(body, {
      'expectedStartTime': _start.toIso8601String(),
      'expectedEndTime': _end.toIso8601String(),
    });
    expect(business, 'biz-1');
    expect(find.text('Waiting for a manager to approve'), findsOneWidget);
    expect(find.byKey(claim), findsNothing);
  });

  testWidgets('embedded offer feedback stays inside Team above navigation', (
    tester,
  ) async {
    final server = _Server()..open = [_swap()];
    await _pump(tester, server, const WorkerSwapsScreen(embedded: true));
    server.onPost = () {
      server.open = [];
      server.mine = [_swap(claimer: 'kofi')];
      return {'success': true, 'swap': _swap(claimer: 'kofi')};
    };
    await tester.tap(find.byKey(claim));
    await _settle(tester);
    await tester.tap(find.text('Offer to cover'));
    await _settle(tester);
    expect(find.byType(SnackBar), findsNothing);
    expect(
      find.text('Offer sent. Waiting for a manager to approve.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Dismiss'));
    await _settle(tester);
    expect(find.text('Waiting for a manager to approve'), findsOneWidget);
  });

  testWidgets('a refusal is explained and the list is read again', (
    tester,
  ) async {
    final server = _Server()..open = [_swap()];
    await _pump(tester, server, const WorkerSwapsScreen());
    server.onPost = () {
      server.open = [];
      throw ApiException(
        message: 'Swap has already been claimed.',
        statusCode: 409,
        code: 'SWAP_ALREADY_CLAIMED',
      );
    };
    await tester.tap(find.byKey(claim));
    await _settle(tester);
    await tester.tap(find.text('Offer to cover'));
    await _settle(tester);
    expect(find.textContaining('Someone else has taken'), findsOneWidget);
    expect(find.text('No open swap requests'), findsOneWidget);
  });

  testWidgets('an answer that does not confirm the swap is not a success', (
    tester,
  ) async {
    final server = _Server()..open = [_swap()];
    await _pump(tester, server, const WorkerSwapsScreen());
    await tester.tap(find.byKey(claim));
    await _settle(tester);
    await tester.tap(find.text('Offer to cover'));
    await _settle(tester);
    expect(find.textContaining('could not confirm'), findsOneWidget);
    expect(find.byKey(claim), findsOneWidget);
  });

  testWidgets('own and clashing shifts say why and offer no button', (
    tester,
  ) async {
    final server = _Server()
      ..open = [
        _swap(isMine: true, canClaim: false, blockedCode: 'OWN_SWAP'),
        {
          ..._swap(canClaim: false, blockedCode: 'SHIFT_OVERLAP'),
          'id': 'swap-2',
        },
      ];
    await _pump(tester, server, const WorkerSwapsScreen());
    expect(find.text('You asked for this cover'), findsOneWidget);
    expect(find.text('You are already busy at this time'), findsOneWidget);
    expect(find.text('Cover this shift'), findsNothing);
  });
}
