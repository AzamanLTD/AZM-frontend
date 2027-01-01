import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/duty_handovers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Member extends AuthProvider {
  @override
  User? user;
  void select(String? id) {
    user = id == null
        ? null
        : User.fromJson({
            'id': id,
            'username': 'member$id',
            'email': '$id@example.com',
            'role': 'USER',
          });
    notifyListeners();
  }
}

const _path = '/business-os/duty-handovers';
const _peer = {'id': 2, 'username': 'Esi'};

class _Api extends ApiClient {
  final reads = <String>[];
  final writes = <String>[];
  final scopes = <String?>[];
  final bodies = <Map<String, dynamic>>[];
  String? direction;
  String? reviewReason;
  bool empty = false;
  bool expired = false;
  bool twoOffers = false;
  int? error;
  Completer<http.Response>? pending;
  int changed = 0;
  final member = _Member()..select('1');

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(requireAuth, isTrue);
    reads.add(endpoint);
    scopes.add(headers?['x-azaman-business']);
    if (error != null) {
      throw ApiException(statusCode: error!, message: 'Unavailable');
    }
    final task = {
      'jobId': 'j1',
      'label': endpoint.endsWith('ROOM') ? 'Room 22' : 'Count 75',
    };
    return http.Response(
      jsonEncode({
        'success': true,
        'offers': [
          if (twoOffers)
            {
              'id': 'h2',
              'jobId': 'j2',
              'label': 'Room 33',
              'direction': 'IN',
              'peer': _peer,
              'expiresAt': '2099-06-04T01:15:00+02:00',
            },
          if (!empty && direction != null)
            {
              ...task,
              'id': 'h1',
              'direction': direction,
              'peer': _peer,
              'expiresAt': DateTime.now()
                  .toUtc()
                  .add(Duration(minutes: expired ? -5 : 5))
                  .toIso8601String(),
            },
        ],
        'eligible': [
          if (!empty && direction == null)
            {
              ...task,
              'peers': [
                _peer,
                {'id': 1, 'username': 'Me'},
              ],
            },
        ],
        'review': [
          if (!empty && direction == null)
            {'jobId': 'j4', 'label': 'Annex', 'reason': ?reviewReason},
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
    expect(requireAuth, isTrue);
    writes.add(endpoint);
    bodies.add(body);
    scopes.add(headers?['x-azaman-business']);
    if (pending != null) {
      return pending!.future;
    }
    final status = switch (body['decision']) {
      'ACCEPT' => 'ACCEPTED',
      'DECLINE' => 'DECLINED',
      'CANCEL' => 'CANCELLED',
      _ => 'PENDING',
    };
    if (status == 'PENDING') {
      direction = 'OUT';
    } else {
      empty = true;
    }
    return http.Response(
      jsonEncode({'success': true, 'id': 'h1', 'status': status}),
      200,
    );
  }
}

Future<void> _open(
  WidgetTester tester,
  _Api api, {
  String kind = 'ROOM',
  String business = 'east',
  String? jobId,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith((_) => api.member),
        apiClientProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DutyHandovers(
              businessId: business,
              jobId: jobId,
              kind: kind,
              onChanged: () {
                api.changed++;
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final (reason, title) in [
    ('DECLINED', 'Annex (offer declined)'),
    ('EXPIRED', 'Annex (offer expired)'),
    ('SHIFT_UNAVAILABLE', 'Annex (shift or access changed)'),
    ('private detail', 'Annex'),
  ]) {
    testWidgets('review translates $reason without exposing raw information', (
      tester,
    ) async {
      final api = _Api()..reviewReason = reason;
      await _open(tester, api);
      expect(find.text('Review cover for $title.'), findsOneWidget);
      expect(api.writes, isEmpty);
    });
  }

  testWidgets(
    'one scoped refresh reveals an incoming offer even on an empty board',
    (tester) async {
      final api = _Api()..empty = true;
      await _open(tester, api);
      void event(String business, String kind) =>
          SocketService.instance.dispatchTestEvent('duty_handover_changed', {
            'businessProfileId': business,
            'kind': kind,
          });
      event('west', 'ROOM');
      event('east', 'STOCK');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(api.reads, hasLength(1));
      api.empty = false;
      api.direction = 'IN';
      event('east', 'ROOM');
      event('east', 'ROOM');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(api.reads, hasLength(2));
      expect(find.text('Accept'), findsOneWidget);
      expect(api.changed, 1);
    },
  );

  for (final kind in ['STOCK', 'ROOM']) {
    testWidgets(
      '$kind offers only to eligible teammates and retains ownership until acceptance',
      (tester) async {
        final api = _Api();
        await _open(tester, api, kind: kind);
        expect(api.reads, ['$_path?kind=$kind']);
        expect(find.text('Review cover for Annex.'), findsOneWidget);
        final label = kind == 'ROOM' ? 'Room 22' : 'Count 75';
        await tester.tap(
          find.text(
            kind == 'ROOM' ? 'Offer a room task' : 'Offer a stock count',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('to Me'), findsNothing);
        await tester.tap(find.text('Offer $label to Esi'));
        await tester.pumpAndSettle();
        expect(api.bodies.single, {'kind': kind, 'jobId': 'j1', 'toUserId': 2});
        expect(
          find.text('$label stays with you until Esi accepts.'),
          findsOneWidget,
        );
        expect(find.text('Accept'), findsNothing);
        await tester.tap(find.text('Cancel request'));
        await tester.pumpAndSettle();
        expect(api.bodies.last, {'kind': kind, 'decision': 'CANCEL'});
        expect(api.writes, [_path, '$_path/h1']);
        expect(api.scopes, everyElement('east'));
        expect(api.changed, 2);
        expect(api.reads, hasLength(3));
        expect(find.text('Request cancelled.'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final decision in ['Accept', 'Decline']) {
    testWidgets(
      '$decision waits for the exact server receipt and locks concurrent taps',
      (tester) async {
        final api = _Api()
          ..direction = 'IN'
          ..pending = Completer<http.Response>();
        await _open(tester, api);
        expect(find.text('Esi offered you Room 22'), findsOneWidget);
        final tap = tester
            .widget<TextButton>(find.widgetWithText(TextButton, decision))
            .onPressed!;
        tap();
        tap();
        await tester.pump();
        expect(api.writes, ['$_path/h1']);
        expect(api.bodies.single, {
          'kind': 'ROOM',
          'decision': decision.toUpperCase(),
        });
        expect(api.changed, 0);
        final status = decision == 'Accept' ? 'ACCEPTED' : 'DECLINED';
        final success = 'Handover ${status.toLowerCase()}.';
        expect(find.text(success), findsNothing);
        api.empty = true;
        api.pending!.complete(
          http.Response(
            jsonEncode({'success': true, 'id': 'h1', 'status': status}),
            200,
          ),
        );
        await tester.pumpAndSettle();
        expect(api.changed, 1);
        expect(find.text(success), findsOneWidget);
        expect(find.text(decision), findsNothing);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('urgent offers come first with the deadline in Ghana time', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final api = _Api()
      ..direction = 'IN'
      ..twoOffers = true;
    await _open(tester, api);
    expect(
      tester.getTopLeft(find.text('Esi offered you Room 22')).dy,
      lessThan(tester.getTopLeft(find.text('Esi offered you Room 33')).dy),
    );
    expect(find.text('Expires 3 Jun, 23:15 Ghana time'), findsOneWidget);
    expect(api.writes, isEmpty);
  });

  testWidgets('another handover receipt is not a confirmation', (tester) async {
    final api = _Api()
      ..direction = 'IN'
      ..pending = Completer<http.Response>();
    await _open(tester, api);
    await tester.tap(find.text('Accept'));
    api.pending!.complete(
      http.Response('{"success":true,"id":"h2","status":"ACCEPTED"}', 200),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('not confirmed'), findsOneWidget);
    expect(find.text('Handover accepted.'), findsNothing);
    expect(api.reads, hasLength(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('sign out retires stale actions and late writes', (tester) async {
    final api = _Api()
      ..direction = 'IN'
      ..pending = Completer<http.Response>();
    await _open(tester, api);
    final old = tester
        .widget<TextButton>(find.widgetWithText(TextButton, 'Accept'))
        .onPressed!;
    old();
    api.member.select(null);
    await tester.pumpAndSettle();
    expect(find.textContaining('Room 22'), findsNothing);
    api.pending!.complete(
      http.Response('{"success":true,"id":"h1","status":"ACCEPTED"}', 200),
    );
    await tester.pumpAndSettle();
    old();
    expect(api.writes, hasLength(1));
    expect(api.changed, 0);
    expect(api.reads, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new business invalidates a captured choice', (tester) async {
    final api = _Api()..direction = 'IN';
    await _open(tester, api);
    final old = tester
        .widget<TextButton>(find.widgetWithText(TextButton, 'Accept'))
        .onPressed!;
    api.empty = true;
    await _open(tester, api, business: 'west');
    old();
    await tester.pumpAndSettle();
    expect(api.scopes, ['east', 'west']);
    expect(api.writes, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('manual refresh and resume discard stale and expired offers', (
    tester,
  ) async {
    final api = _Api()
      ..direction = 'IN'
      ..expired = true;
    await _open(tester, api);
    expect(find.text('Accept'), findsNothing);
    api.expired = false;
    await tester.tap(find.byTooltip('Refresh handovers'));
    await tester.pumpAndSettle();
    expect(find.text('Accept'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(find.text('Accept'), findsNothing);
    api.empty = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(api.reads, hasLength(3));
    expect(find.text('Accept'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final code in [403, 404, 503]) {
    testWidgets('a $code response leaves no controls or stale names', (
      tester,
    ) async {
      final api = _Api()..direction = 'IN';
      await _open(tester, api);
      api.error = code;
      await tester.tap(find.byTooltip('Refresh handovers'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Esi'), findsNothing);
      expect(find.byTooltip('Refresh handovers'), findsNothing);
      expect(find.text('Accept'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('unscoped jobs never read another workplace', (tester) async {
    final api = _Api();
    await _open(tester, api, business: '');
    await _open(tester, api, kind: 'OTHER');
    expect(api.reads, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an individual stock count shows only its own duties', (
    tester,
  ) async {
    final api = _Api();
    await _open(tester, api, kind: 'STOCK', jobId: 'j1');
    expect(find.text('Offer a stock count'), findsOneWidget);
    expect(find.textContaining('Annex'), findsNothing);
    await _open(tester, api, kind: 'STOCK', jobId: 'j4');
    expect(find.text('Offer a stock count'), findsNothing);
    expect(find.textContaining('Annex'), findsOneWidget);
    api.direction = 'IN';
    await tester.tap(find.byTooltip('Refresh handovers'));
    await tester.pumpAndSettle();
    expect(find.text('Accept'), findsNothing);
    expect(find.textContaining('Esi'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
