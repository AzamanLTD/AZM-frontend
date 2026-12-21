// test/presence/presence_wire_test.dart
// =============================================================================
// AZAMAN PRESENCE — the HTTP gateway against the server contract.
//
// Drives the REAL HttpPresenceGateway over a recording ApiClient, so every
// path, body field and response field is pinned: status, challenge, resolve
// (with session, bizId, matchedBy, category and trigger), me, end,
// preferences with shareWithVenue, events, and the 404 PRESENCE_DISABLED
// rule ("off", never an error).
// =============================================================================

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/config.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/presence/presence_gateway.dart';
import 'package:azaman/services/presence/presence_models.dart';
import 'package:azaman/services/presence/presence_scanner.dart';

class _Call {
  _Call(this.method, this.path, this.body);
  final String method;
  final String path;
  final Map<String, dynamic>? body;
}

/// Answers from a table of `METHOD path` → (status, body), and throws the
/// same ApiException the real client throws for a non-2xx answer.
class _Client extends ApiClient {
  _Client(this.routes);

  final Map<String, (int, Map<String, dynamic>)> routes;
  final List<_Call> calls = <_Call>[];

  http.Response _answer(String method, String path, Map<String, dynamic>? b) {
    calls.add(_Call(method, path, b));
    final hit = routes['$method $path'];
    if (hit == null) {
      throw ApiException(message: 'no route', statusCode: 404);
    }
    final (status, body) = hit;
    if (status >= 300) {
      throw ApiException(
        message: '${body['message'] ?? 'refused'}',
        statusCode: status,
        code: body['code'] as String?,
        body: body,
      );
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => _answer('GET', endpoint, null);

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async => _answer('POST', endpoint, body);

  @override
  Future<http.Response> put(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => _answer('PUT', endpoint, body);
}

const _disabled = (
  404,
  <String, dynamic>{
    'success': false,
    'code': 'PRESENCE_DISABLED',
    'message': 'Presence is off',
  },
);

Map<String, dynamic> _customerSession() => {
  'id': 'ps_1',
  'role': 'CUSTOMER',
  'method': 'VENUE_SIGNAL',
  'signal': 'DINE_IN_TAB',
  'businessId': 'b-uuid-1',
  'bizId': 'BIZ-EAT01',
  'businessName': 'Kofi’s Kitchen',
  'branchName': 'Osu',
  'locationId': 'loc-1',
  'category': 'FOOD_BEVERAGE',
  'logoUrl': null,
  'startedAt': '2026-12-07T12:00:00.000Z',
  'lastSeenAt': '2026-12-07T12:05:00.000Z',
  'expiresAt': '2026-12-07T12:35:00.000Z',
  'actions': [
    {'type': 'MENU', 'label': 'Menu', 'bizId': 'BIZ-EAT01'},
    {'type': 'TAB', 'label': 'Your table bill', 'tabId': 'tab_42'},
    {'type': 'PAY', 'label': 'Pay', 'bizId': 'BIZ-EAT01'},
    {'type': 'TELEPORT', 'label': 'Something new'},
  ],
  'staff': null,
};

Map<String, dynamic> _staffSession() => {
  'id': 'ps_2',
  'role': 'STAFF',
  'method': 'VENUE_SIGNAL',
  'signal': 'SHIFT',
  'businessId': 'b-uuid-1',
  'bizId': 'BIZ-EAT01',
  'businessName': 'Kofi’s Kitchen',
  'branchName': 'Osu',
  'locationId': 'loc-1',
  'category': 'FOOD_BEVERAGE',
  // A staff session never carries customer actions; even if one slipped
  // through, the app must not render it.
  'actions': [
    {'type': 'PAY', 'label': 'Pay', 'bizId': 'BIZ-EAT01'},
  ],
  'staff': {
    'employeeId': 'emp_9',
    'role': 'SERVER',
    'title': 'Server',
    'onShift': true,
    'shiftId': 'sh_3',
  },
};

void main() {
  setUp(() => AppConfig.setPresenceOverrideForTest(true));
  tearDown(() => AppConfig.setPresenceOverrideForTest(null));

  test(
    'store discovery only calls discover and cannot start a session',
    () async {
      final client = _Client({
        'POST /presence/discover': (
          200,
          <String, dynamic>{'success': true, 'candidates': <dynamic>[]},
        ),
      });
      final result = await HttpPresenceGateway(client).resolve(
        discoveryOnly: true,
        challengeId: 'challenge',
        nonce: 'nonce',
        observations: const [],
      );
      expect(result.session, isNull);
      expect(result.presenceToken, isNull);
      expect(client.calls.single.path, '/presence/discover');
    },
  );
  group('status', () {
    test('GET /presence/status reads enabled and consentVersion', () async {
      final client = _Client({
        'GET /presence/status': (
          200,
          {'success': true, 'enabled': true, 'consentVersion': 1},
        ),
      });
      final status = await HttpPresenceGateway(client).fetchStatus();
      expect(status.enabled, isTrue);
      expect(status.consentVersion, 1);
      expect(client.calls.single.path, '/presence/status');
    });

    test('status answers enabled:false while the flag is off', () async {
      final client = _Client({
        'GET /presence/status': (
          200,
          {'success': true, 'enabled': false, 'consentVersion': 1},
        ),
      });
      final status = await HttpPresenceGateway(client).fetchStatus();
      expect(status.enabled, isFalse);
    });

    test('the build gate off issues no request at all', () async {
      AppConfig.setPresenceOverrideForTest(false);
      final client = _Client({});
      final gateway = HttpPresenceGateway(client);
      expect(gateway.isAvailable, isFalse);
      await expectLater(
        gateway.fetchStatus(),
        throwsA(isA<PresenceUnavailableException>()),
      );
      expect(client.calls, isEmpty);
    });
  });

  group('404 PRESENCE_DISABLED means off', () {
    for (final (method, path) in const [
      ('GET', '/presence/me'),
      ('POST', '/presence/end'),
      ('POST', '/presence/challenge'),
      ('POST', '/presence/resolve'),
      ('GET', '/presence/preferences'),
    ]) {
      test('$method $path → PresenceDisabledException', () async {
        final gateway = HttpPresenceGateway(
          _Client({'$method $path': _disabled}),
        );
        final Future<Object?> call = switch (path) {
          '/presence/me' => gateway.fetchMe(),
          '/presence/end' => gateway.endPresence(),
          '/presence/challenge' => gateway.requestChallenge(),
          '/presence/resolve' => gateway.resolve(
            challengeId: 'c',
            nonce: 'n',
            observations: const [],
          ),
          _ => gateway.fetchPreferences(),
        };
        await expectLater(call, throwsA(isA<PresenceDisabledException>()));
      });
    }

    test('disabled is a kind of unavailable, so older callers hide too', () {
      expect(
        const PresenceDisabledException(),
        isA<PresenceUnavailableException>(),
      );
    });
  });

  group('challenge', () {
    test(
      'POST /presence/challenge with {} returns id, nonce, expiry',
      () async {
        final client = _Client({
          'POST /presence/challenge': (
            200,
            {
              'success': true,
              'challengeId': 'pc_1',
              'nonce': 'A' * 43,
              'expiresAt': '2099-01-01T00:00:00.000Z',
            },
          ),
        });
        final c = await HttpPresenceGateway(client).requestChallenge();
        expect(c.challengeId, 'pc_1');
        expect(c.nonce, hasLength(43));
        expect(c.isExpired, isFalse);
        expect(client.calls.single.body, isEmpty);
      },
    );

    test(
      'CONSENT_REQUIRED and TOO_MANY_CHALLENGES are typed refusals',
      () async {
        final consent = HttpPresenceGateway(
          _Client({
            'POST /presence/challenge': (
              403,
              {'success': false, 'code': 'CONSENT_REQUIRED'},
            ),
          }),
        );
        await expectLater(
          consent.requestChallenge(),
          throwsA(
            isA<PresenceRefusedException>().having(
              (e) => e.isConsentRequired,
              'consent',
              isTrue,
            ),
          ),
        );
        final limited = HttpPresenceGateway(
          _Client({
            'POST /presence/challenge': (
              429,
              {'success': false, 'code': 'TOO_MANY_CHALLENGES'},
            ),
          }),
        );
        await expectLater(
          limited.requestChallenge(),
          throwsA(
            isA<PresenceRefusedException>().having(
              (e) => e.isRateLimited,
              'rate limited',
              isTrue,
            ),
          ),
        );
      },
    );
  });

  group('resolve', () {
    _Client resolveClient(Map<String, dynamic> session) => _Client({
      'POST /presence/resolve': (
        200,
        {
          'success': true,
          'candidates': [
            {
              'locationId': 'loc-1',
              'businessId': 'b-uuid-1',
              'bizId': 'BIZ-EAT01',
              'businessName': 'Kofi’s Kitchen',
              'branchName': 'Osu',
              'logoUrl': null,
              'floor': null,
              'zone': null,
              'proximityHint': null,
              'storefrontMode': 'CATALOGUE_AND_PAYMENT',
              'storefrontRoute': '/business/BIZ-EAT01',
              'gpsCorroboration': false,
              'matchedBy': 'VENUE_SIGNAL',
              'category': 'FOOD_BEVERAGE',
            },
          ],
          'presenceToken': 'tok',
          'tokenExpiresAt': '2099-01-01T00:00:00.000Z',
          'session': session,
        },
      ),
    });

    test('request carries nonce, observations, gps and trigger MANUAL', () async {
      final client = resolveClient(_customerSession());
      final obs = FakePresenceScanner.observation(
        beaconKey:
            'IBEACON:F7826DA6-4FA2-4E98-8024-BC5B71E0893E:1:101', // not canonical
        rssi: -60,
      );
      await HttpPresenceGateway(client).resolve(
        challengeId: 'pc_1',
        nonce: 'n' * 43,
        observations: [obs],
        gps: const PresenceGpsCorroboration(
          lat: 5.55,
          lng: -0.2,
          accuracyM: 12,
        ),
        trigger: PresenceTrigger.manual,
      );
      final call = client.calls.single;
      expect(call.method, 'POST');
      expect(call.path, '/presence/resolve');
      final body = call.body!;
      expect(body.keys.toSet(), {
        'challengeId',
        'nonce',
        'observations',
        'gps',
        'trigger',
      });
      expect(body['trigger'], 'MANUAL');
      expect(body['gps'], {'lat': 5.55, 'lng': -0.2, 'accuracyM': 12.0});
      final o = (body['observations'] as List).single as Map;
      expect(o['beaconKey'], 'IBEACON:f7826da64fa24e988024bc5b71e0893e:1:101');
      expect(o['rssiBucket'], 'STRONG');
      expect(o.keys.toSet(), {
        'beaconKey',
        'rssiBucket',
        'sampleCount',
        'observedAt',
      });
    });

    test('empty observations are allowed (venue signals and GPS)', () async {
      final client = resolveClient(_customerSession());
      await HttpPresenceGateway(
        client,
      ).resolve(challengeId: 'c', nonce: 'n', observations: const []);
      final body = client.calls.single.body!;
      expect(body['observations'], isEmpty);
      expect(body.containsKey('gps'), isFalse);
      expect(body.containsKey('trigger'), isFalse);
    });

    test('never more than 20 observations on the wire', () async {
      final client = resolveClient(_customerSession());
      final many = [
        for (var i = 0; i < 25; i++)
          FakePresenceScanner.observation(
            beaconKey: FakePresenceScanner.keyIBeacon(
              'f7826da64fa24e988024bc5b71e0893e',
              1,
              i,
            ),
            rssi: -70,
          ),
      ];
      await HttpPresenceGateway(
        client,
      ).resolve(challengeId: 'c', nonce: 'n', observations: many);
      expect(client.calls.single.body!['observations'], hasLength(20));
    });

    test(
      'response: candidate bizId/matchedBy/category and the session',
      () async {
        final r = await HttpPresenceGateway(
          resolveClient(_customerSession()),
        ).resolve(challengeId: 'c', nonce: 'n', observations: const []);
        final c = r.candidates.single;
        expect(c.bizId, 'BIZ-EAT01');
        expect(c.matchedBy, PresenceMatchMethod.venueSignal);
        expect(c.category, 'FOOD_BEVERAGE');
        expect(r.presenceToken, 'tok');

        final s = r.session!;
        expect(s.id, 'ps_1');
        expect(s.role, PresenceRole.customer);
        expect(s.isStaff, isFalse);
        expect(s.method, PresenceMatchMethod.venueSignal);
        expect(s.signal, PresenceSignal.dineInTab);
        expect(s.bizId, 'BIZ-EAT01');
        expect(s.venueName, 'Kofi’s Kitchen');
        expect(s.branchName, 'Osu');
        expect(s.category, 'FOOD_BEVERAGE');
        expect(s.expiresAt, DateTime.utc(2026, 12, 7, 12, 35));
        // The unknown TELEPORT action is dropped, never rendered.
        expect(s.actions.map((a) => a.type), [
          PresenceActionType.menu,
          PresenceActionType.tab,
          PresenceActionType.pay,
        ]);
        expect(s.staff, isNull);
      },
    );

    test('a null session means nothing placed the member', () async {
      final client = _Client({
        'POST /presence/resolve': (
          200,
          {
            'success': true,
            'candidates': <Object>[],
            'presenceToken': null,
            'tokenExpiresAt': null,
            'session': null,
          },
        ),
      });
      final r = await HttpPresenceGateway(
        client,
      ).resolve(challengeId: 'c', nonce: 'n', observations: const []);
      expect(r.isEmpty, isTrue);
      expect(r.session, isNull);
    });
  });

  group('me and end', () {
    test('GET /presence/me parses a staff session with no actions', () async {
      final client = _Client({
        'GET /presence/me': (
          200,
          {'success': true, 'enabled': true, 'session': _staffSession()},
        ),
      });
      final me = await HttpPresenceGateway(client).fetchMe();
      expect(me.enabled, isTrue);
      final s = me.session!;
      expect(s.role, PresenceRole.staff);
      expect(s.signal, PresenceSignal.shift);
      expect(s.actions, isEmpty);
      expect(s.staff!.employeeId, 'emp_9');
      expect(s.staff!.title, 'Server');
      expect(s.staff!.onShift, isTrue);
      expect(s.staff!.shiftId, 'sh_3');
    });

    test('GET /presence/me with no session', () async {
      final client = _Client({
        'GET /presence/me': (
          200,
          {'success': true, 'enabled': true, 'session': null},
        ),
      });
      final me = await HttpPresenceGateway(client).fetchMe();
      expect(me.session, isNull);
    });

    test('POST /presence/end sends {} and returns the ended count', () async {
      final client = _Client({
        'POST /presence/end': (200, {'success': true, 'ended': 2}),
      });
      expect(await HttpPresenceGateway(client).endPresence(), 2);
      expect(client.calls.single.body, isEmpty);
    });
  });

  group('preferences', () {
    test('GET reads shareWithVenue; PUT sends every field', () async {
      final client = _Client({
        'GET /presence/preferences': (
          200,
          {
            'nearbyDiscovery': true,
            'notifications': false,
            'personalisation': false,
            'shareWithVenue': true,
            'consentVersion': 1,
            'consentedAt': '2026-12-07T10:00:00.000Z',
          },
        ),
        'PUT /presence/preferences': (
          200,
          {
            'nearbyDiscovery': true,
            'notifications': false,
            'personalisation': false,
            'shareWithVenue': false,
            'consentVersion': 1,
            'consentedAt': '2026-12-07T10:00:00.000Z',
          },
        ),
      });
      final gateway = HttpPresenceGateway(client);
      final got = await gateway.fetchPreferences();
      expect(got.shareWithVenue, isTrue);
      expect(got.allowsDiscovery(1), isTrue);

      await gateway.savePreferences(got.copyWith(shareWithVenue: false));
      final body = client.calls.last.body!;
      expect(body['shareWithVenue'], isFalse);
      expect(body['nearbyDiscovery'], isTrue);
      expect(body['consentVersion'], 1);
      expect(body.containsKey('presenceNotifications'), isFalse);
    });

    test('shareWithVenue defaults off and discovery needs consent', () {
      const p = ServerPresencePreferences.allOff;
      expect(p.shareWithVenue, isFalse);
      expect(p.toJson()['shareWithVenue'], isFalse);
      expect(
        const ServerPresencePreferences(
          nearbyDiscovery: true,
          notifications: false,
          personalisation: false,
        ).allowsDiscovery(1),
        isFalse,
      );
    });
  });

  group('events', () {
    test('POST /presence/events carries the server vocabulary only', () async {
      final client = _Client({
        'POST /presence/events': (
          200,
          {'success': true, 'accepted': 1, 'duplicates': 0},
        ),
      });
      await HttpPresenceGateway(client).submitEvents(
        PresenceEventBatch([
          PresenceEvent(
            type: PresenceEventType.storefrontOpened,
            occurredAt: DateTime.utc(2026, 12, 7, 12),
            locationId: 'loc-1',
          ),
        ]),
      );
      expect(client.calls.single.body, {
        'events': [
          {
            'eventType': 'STOREFRONT_OPENED',
            'occurredAt': '2026-12-07T12:00:00.000Z',
            'locationId': 'loc-1',
          },
        ],
      });
    });
  });

  group('routes are built on the client from ids', () {
    final session = PresenceSession.maybeFromJson(_customerSession())!;

    test('TAB → the dine-in bill, MENU/PAY → the store', () {
      final byType = {for (final a in session.actions) a.type: a};
      expect(
        presenceActionRoute(byType[PresenceActionType.tab]!, session),
        '/business-market/dine-in/tab_42',
      );
      expect(
        presenceActionRoute(byType[PresenceActionType.menu]!, session),
        '/business/BIZ-EAT01',
      );
      expect(
        presenceActionRoute(byType[PresenceActionType.pay]!, session),
        '/business/BIZ-EAT01',
      );
    });

    test('STAY → the stays tab of bookings', () {
      expect(
        presenceActionRoute(
          const PresenceAction(
            type: PresenceActionType.stay,
            label: 'Your stay',
            reservationId: 'r1',
          ),
          session,
        ),
        '/bookings?tab=stays',
      );
    });

    test('an id that is not a plain id never becomes navigation', () {
      for (final bad in ['../admin', 'x/y', 'https://evil', '', 'a b']) {
        expect(
          presenceActionRoute(
            PresenceAction(
              type: PresenceActionType.tab,
              label: 'Tab',
              tabId: bad,
            ),
            session,
          ),
          isNull,
          reason: bad,
        );
        expect(
          presenceActionRoute(
            PresenceAction(
              type: PresenceActionType.menu,
              label: 'Menu',
              bizId: bad.isEmpty ? '../x' : bad,
            ),
            session,
          ),
          isNull,
          reason: bad,
        );
      }
    });
  });

  test('observation fixtures stay canonical', () {
    final o = FakePresenceScanner.observation(
      beaconKey: FakePresenceScanner.keyIBeacon(
        'f7826da64fa24e988024bc5b71e0893e',
        2,
        205,
      ),
      rssi: -86,
    );
    expect(o.bucket, ProximityBucket.far);
  });
}
