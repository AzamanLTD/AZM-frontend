import 'dart:async';
import 'dart:convert';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/eat/service_place.dart';
import 'package:azaman/work/eat/floor_handovers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../fixtures/floor_fixtures.dart';

const _endpoint = '/dine-in/floor/handovers';
const _peer = {'id': 44, 'username': 'Efua'};

class _Api extends ApiClient {
  bool manager = false;
  int? unresolved;
  int reads = 0;
  int floorReads = 0;
  int code = 200;
  final changes = <Map<String, dynamic>>[];
  final businesses = <String?>[];
  final calls = <String>[];
  String? direction;
  bool closed = false;
  bool expired = false;
  Duration lifetime = const Duration(minutes: 10);
  Completer<http.Response>? pending;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    businesses.add(headers?['x-azaman-business']);
    if (endpoint.startsWith('/dine-in/floor') &&
        !endpoint.startsWith(_endpoint)) {
      floorReads++;
      return http.Response(
        jsonEncode({
          'success': true,
          'floor': {...floorFixture(), 'canAssign': manager},
        }),
        200,
      );
    }
    reads++;
    expect(endpoint, _endpoint);
    if (code != 200) {
      throw ApiException(message: 'Unavailable', statusCode: code);
    }
    return http.Response(
      jsonEncode({
        'success': true,
        'review': [
          if (unresolved != null)
            {
              'tabId': 'theirs',
              'waiterUserId': unresolved,
              'reason': 'EXPIRED',
            },
        ],
        'offers': [
          if (!closed && direction != null)
            {
              'id': 'h-1',
              'tabId': direction == 'IN' ? 'theirs' : 'mine-wait',
              'direction': direction,
              'peer': _peer,
              'expiresAt': DateTime.now()
                  .toUtc()
                  .add(expired ? const Duration(minutes: -1) : lifetime)
                  .toIso8601String(),
            },
        ],
        'eligible': [
          if (!closed && direction == null)
            {
              'tabId': 'mine-wait',
              'peers': [_peer],
            },
        ],
      }),
      200,
    );
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    businesses.add(headers?['x-azaman-business']);
    calls.add(endpoint);
    changes.add(body);
    if (pending != null) return pending!.future;
    closed = body.containsKey('decision');
    if (!closed) direction = 'OUT';
    final status = switch (body['decision']) {
      'ACCEPT' => 'ACCEPTED',
      'DECLINE' => 'DECLINED',
      'CANCEL' => 'CANCELLED',
      _ => 'PENDING',
    };
    return http.Response(
      jsonEncode({'success': true, 'status': status, 'id': 'h-1'}),
      200,
    );
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<ProviderContainer> _open(WidgetTester tester, _Api api) async {
  SharedPreferences.setMockInitialValues({});
  SocketService.instance.disconnect();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        serviceOpenProvider.overrideWith((_) => 'east'),
      ],
      child: const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: FloorHandovers())),
      ),
    ),
  );
  await _settle(tester);
  return ProviderScope.containerOf(
    tester.element(find.byType(FloorHandovers)),
    listen: false,
  );
}

void main() {
  for (final scenario in [
    (true, 44, true),
    (false, 44, false),
    (true, 39, false),
  ]) {
    testWidgets(
      'unresolved cover checks manager rights and current waiter $scenario',
      (tester) async {
        final api = _Api()
          ..manager = scenario.$1
          ..unresolved = scenario.$2;
        await _open(tester, api);
        expect(
          find.textContaining('Check table cover for T9'),
          scenario.$3 ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining('T9 (offer expired)'),
          scenario.$3 ? findsOneWidget : findsNothing,
        );
        expect(api.changes, isEmpty);
      },
    );
  }

  for (final code in [404, 503]) {
    testWidgets('an unavailable $code server hides the feature and backs off', (
      tester,
    ) async {
      final api = _Api()..code = code;
      final c = await _open(tester, api);
      await c.read(floorControllerProvider.notifier).refresh();
      await _settle(tester);
      expect(api.reads, 1);
      expect(find.byType(TextButton), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('the waiter remains responsible until accepted and may cancel', (
    tester,
  ) async {
    final api = _Api();
    final c = await _open(tester, api);
    await tester.tap(find.text('Offer a table'));
    await tester.pump();
    await tester.tap(find.text('Offer T7 to Efua'));
    await _settle(tester);
    expect(api.changes.single, {'tabId': 'mine-wait', 'toUserId': 44});
    expect(
      c.read(floorControllerProvider).requireValue.byTab('mine-wait')!.mine,
      isTrue,
    );
    expect(find.textContaining('stays with you'), findsOneWidget);
    await tester.tap(find.text('Cancel request'));
    await _settle(tester);
    expect(api.calls, [_endpoint, '$_endpoint/h-1']);
    expect(api.changes.last, {'decision': 'CANCEL'});
    expect(api.businesses, everyElement('east'));
    expect(api.floorReads, greaterThanOrEqualTo(3));
    expect(api.reads, greaterThanOrEqualTo(3));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final decision in ['Accept', 'Decline']) {
    testWidgets(
      'incoming $decision waits for a matching receipt and refreshes both views',
      (tester) async {
        final pending = Completer<http.Response>();
        final api = _Api()
          ..direction = 'IN'
          ..pending = pending;
        await _open(tester, api);
        expect(find.text('Efua offered you T9'), findsOneWidget);
        expect(find.textContaining('Ghana time'), findsOneWidget);
        await tester.tap(find.text(decision));
        await tester.pump();
        expect(api.changes.single, {'decision': decision.toUpperCase()});
        expect(find.textContaining('Handover accepted.'), findsNothing);
        expect(find.textContaining('Handover declined.'), findsNothing);
        expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, decision))
              .onPressed,
          isNull,
        );
        api.closed = true;
        final status = decision == 'Accept' ? 'ACCEPTED' : 'DECLINED';
        pending.complete(
          http.Response(
            jsonEncode({'success': true, 'status': status, 'id': 'h-1'}),
            200,
          ),
        );
        await _settle(tester);
        expect(find.text('Handover ${status.toLowerCase()}.'), findsOneWidget);
        expect(api.floorReads, greaterThanOrEqualTo(2));
        expect(api.reads, greaterThanOrEqualTo(2));
        expect(find.text('Efua offered you T9'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('wrong confirmation id is never treated as success', (
    tester,
  ) async {
    final api = _Api()
      ..direction = 'IN'
      ..pending = Completer<http.Response>();
    await _open(tester, api);
    await tester.tap(find.text('Accept'));
    api.pending!.complete(
      http.Response('{"success":true,"status":"ACCEPTED","id":"other"}', 200),
    );
    await _settle(tester);
    expect(find.textContaining('not confirmed'), findsOneWidget);
    expect(find.text('Handover accepted.'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('switching workplaces invalidates a pending choice', (
    tester,
  ) async {
    final api = _Api()..direction = 'IN';
    final c = await _open(tester, api);
    final old = tester
        .widget<TextButton>(find.widgetWithText(TextButton, 'Accept'))
        .onPressed!;
    api.closed = true;
    c.read(serviceOpenProvider.notifier).state = 'west';
    await _settle(tester);
    old();
    await _settle(tester);
    expect(api.businesses, contains('west'));
    expect(api.changes, isEmpty);
    expect(find.text('Accept'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an idle floor refreshes at expiry without sending a decision', (
    tester,
  ) async {
    final api = _Api()
      ..direction = 'IN'
      ..lifetime = const Duration(seconds: 4);
    await _open(tester, api);
    expect(find.text('Accept'), findsOneWidget);
    final reads = api.reads;
    final floorReads = api.floorReads;
    api.expired = true;
    await tester.pump(const Duration(seconds: 5));
    await _settle(tester);
    expect(api.reads, reads + 1);
    expect(api.floorReads, floorReads);
    expect(find.text('Accept'), findsNothing);
    expect(find.text('Decline'), findsNothing);
    expect(api.changes, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('expired offers do not show actions', (tester) async {
    await _open(
      tester,
      _Api()
        ..direction = 'IN'
        ..expired = true,
    );
    expect(find.text('Accept'), findsNothing);
    expect(find.text('Decline'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a late response cannot affect a second workplace', (
    tester,
  ) async {
    final api = _Api()
      ..direction = 'IN'
      ..pending = Completer<http.Response>();
    final c = await _open(tester, api);
    await tester.tap(find.text('Accept'));
    await tester.pump();
    expect(api.calls, ['$_endpoint/h-1']);
    api.closed = true;
    c.read(serviceOpenProvider.notifier).state = 'west';
    await _settle(tester);
    final reads = api.floorReads;
    api.pending!.complete(
      http.Response('{"success":true,"id":"h-1","status":"ACCEPTED"}', 200),
    );
    await _settle(tester);
    expect(api.floorReads, reads);
    expect(find.text('Handover accepted.'), findsNothing);
    expect(find.text('Accept'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
