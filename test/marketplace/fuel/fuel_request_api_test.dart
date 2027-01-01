import 'dart:async';
import 'dart:convert';

import 'package:azaman/config.dart';
import 'package:azaman/marketplace/fuel/driver_fuel_page.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:azaman/marketplace/fuel/fuel_request_api.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

Map<String, dynamic> _request([Map<String, dynamic> extra = const {}]) => {
  'id': 'r1',
  'businessProfileId': 'b1',
  'locationId': 'loc1',
  'station': 'East',
  'reference': 'AR234K',
  'grade': 'PETROL',
  'amountGhs': '50.01',
  'status': 'PENDING',
  'createdAt': '2026-12-29T09:00:00.000Z',
  'expiresAt': '2026-12-29T09:10:00.000Z',
  'acknowledgedAt': null,
  ...extra,
};

http.Response _reply(Object? row) =>
    http.Response(jsonEncode({'success': true, 'request': row}), 200);

http.Response _locations(List<Object?> locations) =>
    http.Response(jsonEncode({'success': true, 'locations': locations}), 200);

Map<String, dynamic> _location(
  String id,
  String state, {
  Duration age = const Duration(minutes: 1),
}) => {
  'id': id,
  'fuel': [
    {
      'grade': 'PETROL',
      'label': 'Petrol',
      'state': state,
      'saidAt': DateTime.now().toUtc().subtract(age).toIso8601String(),
    },
  ],
};

class _Wire extends ApiClient {
  Future<http.Response> Function()? boardAnswer;
  final boardAuth = <bool>[];
  final paths = <String>[];
  final bodies = <Map<String, dynamic>>[];
  Future<http.Response> Function() answer = () async => _reply(_request());

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    if (endpoint.endsWith('/locations')) {
      // This second GET can run while pump() drains the first GET. Assert
      // outside the client's catch block once the widget has settled.
      boardAuth.add(requireAuth);
      paths.add(endpoint);
      return boardAnswer!();
    }
    expect(requireAuth, isTrue);
    paths.add(endpoint);
    return answer();
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) {
    expect(requireAuth, isTrue);
    paths.add(endpoint);
    bodies.add(body);
    return answer();
  }
}

class _Member extends AuthProvider {
  @override
  bool sessionUnconfirmed = false;
  String? id = '7';
  @override
  User? get user => id == null ? null : User.fromJson({'id': id});

  void change(String? next) {
    id = next;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Wire wire;
  late FuelRequestApi api;
  setUp(() {
    wire = _Wire();
    api = FuelRequestApi(wire, userId: '7');
  });
  tearDown(() {
    expect(wire.boardAuth, everyElement(isFalse));
  });
  Future<FuelRequest> send({
    String amount = '50.01',
    String grade = 'PETROL',
    String location = 'loc1',
  }) => api.create(
    businessProfileId: 'b1',
    locationId: location,
    grade: grade,
    amountGhs: amount,
  );
  final unknown = throwsA(
    isA<FuelRequestError>().having((e) => e.uncertain, 'uncertain', isTrue),
  );
  final rejected = throwsA(
    isA<FuelRequestError>().having((e) => e.uncertain, 'uncertain', isFalse),
  );

  test(
    'a read requires an explicit answer and never creates a request',
    () async {
      wire.answer = () async => _reply(null);
      expect(await api.current(), isNull);
      expect(wire.paths.single, '/business/fuel-requests/current');
      for (final broken in [
        '{}',
        '{"success":true}',
        '{"success":false,"request":null}',
        '[]',
        'offline',
      ]) {
        wire.answer = () async => http.Response(broken, 200);
        await expectLater(api.current(), rejected);
      }
      expect(wire.bodies, isEmpty);
    },
  );

  test('preview cannot read or submit driver requests', () async {
    addTearDown(AppConfig.clearDemoModeOverrideForTest);
    AppConfig.enableDemoMode();
    await expectLater(send(), rejected);
    await expectLater(api.current(), rejected);
    expect(wire.paths, isEmpty);
  });

  test(
    'send carries exact cedis and the station identity, with a fresh UUID per confirmed action',
    () async {
      final request = await send();
      expect(request.isPending, isTrue);
      expect(request.station, 'East');
      expect(wire.paths.single, '/business/fuel-requests');
      expect(wire.bodies.single, {
        'businessProfileId': 'b1',
        'locationId': 'loc1',
        'amountGhs': '50.01',
        'grade': 'PETROL',
        'requestId': matches(
          RegExp(
            r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
          ),
        ),
      });
      await send();
      expect(
        wire.bodies.last['requestId'],
        isNot(wire.bodies.first['requestId']),
      );
    },
  );

  test('invalid station, grade or amount never reaches transport', () async {
    for (final amount in [
      '',
      '0.00',
      '00.02',
      '-1.00',
      '1',
      '0.9',
      '1.009',
      '1000000.00',
      ' 1.00',
      '1e2',
    ]) {
      await expectLater(send(amount: amount), rejected);
    }
    for (final location in ['', 'null', '../a', 'b?x']) {
      await expectLater(send(location: location), rejected);
    }
    await expectLater(send(grade: 'FUEL'), rejected);
    expect(wire.paths, isEmpty);
    for (final grade in ['PREMIUM', 'DIESEL', 'LPG', 'PETROL']) {
      final amount = grade == 'LPG' ? '0.01' : '999999.99';
      wire.answer = () async =>
          _reply(_request({'grade': grade, 'amountGhs': amount}));
      expect((await send(grade: grade, amount: amount)).amountGhs, amount);
    }
  });

  test(
    'lost, invalid and mismatched answers reuse only the exact attempt',
    () async {
      wire.answer = () async => throw TimeoutException('offline');
      await expectLater(send(), unknown);
      await expectLater(send(amount: '20.00'), unknown);
      final original = wire.bodies.first['requestId'];
      expect(wire.bodies.last['requestId'], isNot(original));
      for (final wrong in [
        null,
        _request({'businessProfileId': 'elsewhere'}),
        _request({'locationId': 'loc2'}),
        _request({'grade': 'DIESEL'}),
        _request({'amountGhs': '50.00'}),
      ]) {
        wire.answer = () async => _reply(wrong);
        await expectLater(send(), unknown);
        expect(wire.bodies.last['requestId'], original);
      }
      wire.answer = () async => _reply(_request({'status': 'EXPIRED'}));
      expect((await send()).status, 'EXPIRED');
      expect(wire.bodies.last['requestId'], original);
    },
  );

  test('a definite station refusal is distinct from a server outage', () async {
    wire.answer = () async => throw ApiException(
      statusCode: 409,
      code: 'GRADE_FINISHED',
      message: 'Internal detail',
    );
    await expectLater(
      send(),
      throwsA(
        isA<FuelRequestError>()
            .having((e) => e.code, 'code', 'GRADE_FINISHED')
            .having((e) => e.uncertain, 'uncertain', isFalse)
            .having(
              (e) => e.message,
              'message',
              isNot(contains('Internal detail')),
            ),
      ),
    );
    wire.answer = () async =>
        throw ApiException(statusCode: 503, message: 'Unavailable');
    await expectLater(send(), unknown);
    final retry = wire.bodies.last['requestId'];
    expect(retry, isNot(wire.bodies.first['requestId']));
    wire.answer = () async => _reply(null);
    expect(await api.current(), isNull);
    wire.answer = () async => _reply(_request());
    await send();
    expect(wire.bodies.last['requestId'], retry);
  });

  test(
    'every request field is required and timestamps agree with acknowledgement',
    () {
      for (final field in _request().keys) {
        expect(
          () => FuelRequest.fromStation(_request()..remove(field)),
          throwsFormatException,
        );
      }
      for (final bad in [
        {'id': '../x'},
        {'station': ' '},
        {'reference': 'aBc123'},
        {'reference': '12345'},
        {'grade': 'OTHER'},
        {'amountGhs': 50},
        {'status': 'PAID'},
        {'createdAt': '2026-02-30T09:00:00Z'},
        {'expiresAt': '2026-12-29T09:00:00Z'},
        {'acknowledgedAt': '2026-12-29T09:02:00Z'},
        {'status': 'ACKNOWLEDGED'},
        {'status': 'ACKNOWLEDGED', 'acknowledgedAt': '2026-12-29T09:11:00Z'},
      ]) {
        expect(
          () => FuelRequest.fromStation(_request(bad)),
          throwsFormatException,
        );
      }
      final ack = FuelRequest.fromStation(
        _request({
          'status': 'ACKNOWLEDGED',
          'acknowledgedAt': '2026-12-29T09:02:00Z',
        }),
      );
      expect(ack.acknowledgedAt, DateTime.utc(2026, 12, 29, 9, 2));
      expect(ack.isPending, isFalse);
    },
  );

  test(
    'cancellation requires a matching, confirmed cancelled record',
    () async {
      final request = (await api.current())!;
      await expectLater(
        api.cancel(FuelRequest.fromStation(_request())),
        rejected,
      );
      expect(wire.bodies, isEmpty);
      for (final wrong in [
        {'status': 'PENDING'},
        {'id': 'r2'},
        {'station': 'West'},
        {'reference': 'NEW123'},
        {'amountGhs': '99.00'},
        {'expiresAt': '2026-12-29T09:11:00Z'},
      ]) {
        wire.answer = () async =>
            _reply(_request({'status': 'CANCELLED', ...wrong}));
        await expectLater(api.cancel(request), unknown);
      }
      wire.answer = () async => _reply(_request({'status': 'CANCELLED'}));
      final cancelled = await api.cancel(request);
      expect(cancelled.isActive, isFalse);
      expect(wire.paths.last, '/business/fuel-requests/r1/cancel');
      expect(wire.bodies.last, isEmpty);
      await expectLater(api.cancel(cancelled), rejected);
    },
  );

  test(
    'a session change rejects late answers, old requests and old retry identities',
    () async {
      final member = _Member();
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => member),
          apiClientProvider.overrideWithValue(wire),
        ],
      );
      addTearDown(container.dispose);
      api = container.read(fuelRequestApiProvider);
      final old = (await api.current())!;
      final waiting = Completer<http.Response>();
      wire.answer = () => waiting.future;
      final pending = send();
      member.change('8');
      api = container.read(fuelRequestApiProvider);
      waiting.complete(_reply(_request()));
      await expectLater(pending, rejected);
      await expectLater(api.cancel(old), rejected);
      wire.answer = () async => _reply(_request());
      await send();
      expect(wire.bodies, hasLength(2));
      expect(
        wire.bodies.last['requestId'],
        isNot(wire.bodies.first['requestId']),
      );
      member.change(null);
      await expectLater(
        container.read(fuelRequestApiProvider).current(),
        rejected,
      );
      expect(wire.paths, hasLength(3));
    },
  );
  test(
    'reconfirmation blocks the driver without forgetting an uncertain request',
    () async {
      final member = _Member();
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => member),
          apiClientProvider.overrideWithValue(wire),
        ],
      );
      addTearDown(container.dispose);
      api = container.read(fuelRequestApiProvider);
      final waiting = Completer<http.Response>();
      wire.answer = () => waiting.future;
      final pending = send();
      member.sessionUnconfirmed = true;
      member.change('7');
      waiting.complete(_reply(_request()));
      await expectLater(pending, rejected);
      await expectLater(api.current(), rejected);
      expect(wire.paths, hasLength(1));
      member.sessionUnconfirmed = false;
      member.change('7');
      wire.answer = () async => _reply(_request());
      await send();
      expect(wire.bodies, hasLength(2));
      expect(wire.bodies.last['requestId'], wire.bodies.first['requestId']);
    },
  );
  test(
    'board refresh only accepts an unambiguous active location for the current station',
    () async {
      Future<void> refresh() async {
        await api.stationBoard(
          bizId: 'AZB-1',
          businessProfileId: 'b1',
          locationId: 'loc1',
        );
      }

      final row = _location('loc1', 'AVAILABLE');
      for (final invalid in [
        [_location('other', 'AVAILABLE')],
        [row, row],
        [
          {...row, 'isActive': false},
        ],
        [
          {...row, 'businessProfileId': 'another'},
        ],
        [
          {...row, 'bizId': 'wrong-code'},
        ],
        [
          {
            ...row,
            'fuel': [...row['fuel'], ...row['fuel']],
          },
        ],
      ]) {
        wire.boardAnswer = () async => _locations(invalid);
        await expectLater(refresh(), throwsA(isA<FuelRequestError>()));
      }
      expect(wire.paths.toSet(), {'/business/AZB-1/locations'});
    },
  );

  group('Driver at a station', () {
    final created = DateTime.now().toUtc();
    Map<String, dynamic> order([Map<String, dynamic> changes = const {}]) =>
        _request({
          'createdAt': created.toIso8601String(),
          'expiresAt': created
              .add(const Duration(minutes: 10))
              .toIso8601String(),
          ...changes,
        });
    Future<void> open(
      WidgetTester t, {
      bool small = false,
      String? bizId,
    }) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = small ? const Size(320, 568) : const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        ProviderScope(
          overrides: [fuelRequestApiProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(small ? 2 : 1)),
                child: DriverFuelPage(
                  businessId: 'b1',
                  bizId: bizId,
                  title: 'Station',
                  isTesting: false,
                  station: BusinessLocation.fromJson({
                    'id': 'loc1',
                    'label': 'East',
                  }),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    Future<void> tap(WidgetTester t, Finder target) async {
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    final send = find.byKey(const ValueKey('fuel-driver-send'));
    Future<void> enter(WidgetTester t) async {
      await tap(t, find.byKey(const ValueKey('fuel-grade-PETROL')));
      for (final key in '50.01'.split('')) {
        await tap(
          t,
          find.descendant(
            of: find.byType(AmountKeypad),
            matching: find.text(key),
          ),
        );
      }
    }

    testWidgets('no price or pump needed, send once and wait for the station', (
      t,
    ) async {
      wire.answer = () async => _reply(null);
      await open(t);
      await enter(t);
      expect(wire.bodies, isEmpty);
      final gate = Completer<http.Response>();
      wire.answer = () => gate.future;
      await t.ensureVisible(send);
      await t.pumpAndSettle();
      await t.tap(send);
      await t.tap(send);
      await t.pump();
      expect(wire.bodies, hasLength(1));
      expect(wire.bodies.single['amountGhs'], '50.01');
      expect(wire.bodies.single['grade'], 'PETROL');
      expect(wire.bodies.single.containsKey('pump'), isFalse);
      expect(find.text('AR234K'), findsNothing);
      gate.complete(_reply(order()));
      await t.pumpAndSettle();
      expect(find.text('AR234K'), findsOneWidget);
      expect(find.text('Waiting for attendant'), findsOneWidget);
      wire.answer = () async => _reply(
        order({
          'status': 'ACKNOWLEDGED',
          'acknowledgedAt': created
              .add(const Duration(seconds: 3))
              .toIso8601String(),
        }),
      );
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(find.text('Attendant acknowledged'), findsOneWidget);
      expect(find.textContaining('No money moved'), findsOneWidget);
      expect(find.text('Cancel request'), findsNothing);
      await tap(t, find.text('New request'));
      expect(send, findsOneWidget);
      expect(wire.bodies, hasLength(1));
    });
    testWidgets(
      'a lost response needs a status check and never resends the amount',
      (t) async {
        wire.answer = () async => _reply(null);
        await open(t);
        await enter(t);
        wire.answer = () async => throw TimeoutException('lost reply');
        await tap(t, send);
        expect(find.text('AR234K'), findsNothing);
        expect(wire.bodies, hasLength(1));
        wire.answer = () async => _reply(order());
        await tap(t, find.text('Check status'));
        expect(find.text('Waiting for attendant'), findsOneWidget);
        expect(wire.bodies, hasLength(1));
        wire.answer = () async => _reply(order({'status': 'CANCELLED'}));
        await tap(t, find.text('Cancel request'));
        expect(wire.paths.last, endsWith('/r1/cancel'));
        expect(find.text('Request cancelled.'), findsOneWidget);
        expect(find.text('AR234K'), findsNothing);
      },
    );
    testWidgets(
      'another open station is clearly identified on a small screen',
      (t) async {
        wire.answer = () async =>
            _reply(order({'station': 'West branch', 'locationId': 'other'}));
        await open(t, small: true);
        expect(find.text('West branch'), findsOneWidget);
        expect(find.text('East'), findsNothing);
        expect(find.text('Current request'), findsOneWidget);
        expect(send, findsNothing);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
    void leave(WidgetTester tester) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    }

    void resume(WidgetTester tester) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    final petrol = find.byKey(const ValueKey('fuel-grade-PETROL'));
    final refresh = find.byKey(const ValueKey('fuel-refresh-grades'));

    testWidgets(
      'a sold-out refusal needs fresh confirmation from the selected branch',
      (t) async {
        wire.answer = () async => _reply(null);
        await open(t, bizId: 'AZB-1');
        await enter(t);
        wire.answer = () async => throw ApiException(
          statusCode: 409,
          code: 'GRADE_FINISHED',
          message: 'Sold out',
        );
        await tap(t, send);
        expect(t.widget<TextButton>(petrol).onPressed, isNull);
        expect(find.text('Choose your fuel'), findsOneWidget);
        wire.answer = () async => _reply(null);
        for (final selected in [
          {'id': 'loc1', 'fuel': []},
          _location('loc1', 'NOT_CONFIRMED'),
          _location('loc1', 'AVAILABLE', age: const Duration(hours: 13)),
        ]) {
          wire.boardAnswer = () async =>
              _locations([_location('other', 'AVAILABLE'), selected]);
          await tap(t, refresh);
          expect(t.widget<TextButton>(petrol).onPressed, isNull);
          expect(wire.paths.last, '/business/AZB-1/locations');
        }
        wire.boardAnswer = () async =>
            _locations([_location('loc1', 'AVAILABLE', age: Duration.zero)]);
        await tap(t, refresh);
        expect(t.widget<TextButton>(petrol).onPressed, isNotNull);
        expect(find.text('Choose your fuel'), findsOneWidget);
        expect(wire.bodies, hasLength(1));
        await tap(t, petrol);
        wire.answer = () async => _reply(order());
        await tap(t, send);
        expect(wire.bodies, hasLength(2));
        expect(wire.bodies.last['amountGhs'], '50.01');
        expect(wire.bodies.last['locationId'], 'loc1');
        expect(find.text('Waiting for attendant'), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'a station refusal prevents a second send even after resuming',
      (t) async {
        wire.answer = () async => _reply(null);
        await open(t, bizId: 'AZB-1');
        await enter(t);
        wire.answer = () async => throw ApiException(
          statusCode: 404,
          code: 'STATION_UNAVAILABLE',
          message: 'Unavailable',
        );
        await tap(t, send);
        expect(send, findsNothing);
        expect(find.byType(AmountKeypad), findsNothing);
        wire.answer = () async => _reply(null);
        leave(t);
        resume(t);
        await t.pumpAndSettle();
        expect(send, findsNothing);
        expect(find.textContaining('choose another station'), findsOneWidget);
        expect(wire.paths.where((s) => s.endsWith('/locations')), isEmpty);
        expect(wire.bodies, hasLength(1));
      },
    );

    testWidgets(
      'resume drops the selected grade when the station runs out and requires exact branch',
      (t) async {
        wire.answer = () async => _reply(null);
        await open(t, bizId: 'AZB-1');
        await enter(t);
        wire.boardAnswer = () async => _locations([
          _location('other', 'AVAILABLE'),
          _location('loc1', 'FINISHED'),
        ]);
        leave(t);
        await t.pump();
        expect(send, findsNothing);
        resume(t);
        await t.pumpAndSettle();
        expect(wire.paths, [
          '/business/fuel-requests/current',
          '/business/fuel-requests/current',
          '/business/AZB-1/locations',
        ]);
        expect(t.widget<TextButton>(petrol).onPressed, isNull);
        expect(find.text('Choose your fuel'), findsOneWidget);
        wire.boardAnswer = () async => _locations([
          _location('loc1', 'AVAILABLE', age: const Duration(minutes: 5)),
        ]);
        await tap(t, refresh);
        expect(t.widget<TextButton>(petrol).onPressed, isNull);
        wire.boardAnswer = () async => throw TimeoutException('offline');
        await tap(t, refresh);
        expect(find.textContaining('Could not refresh'), findsOneWidget);
        expect(t.widget<TextButton>(petrol).onPressed, isNull);
        wire.boardAnswer = () async =>
            _locations([_location('other', 'AVAILABLE')]);
        await tap(t, refresh);
        expect(send, findsNothing);
        expect(find.textContaining('choose another station'), findsOneWidget);
        expect(wire.bodies, isEmpty);
      },
    );

    testWidgets(
      'late stock result cannot replace the active request from a new visit',
      (t) async {
        wire.answer = () async => _reply(null);
        await open(t, bizId: 'AZB-1');
        final delayed = Completer<http.Response>();
        wire.boardAnswer = () => delayed.future;
        leave(t);
        resume(t);
        await t.pump();
        expect(wire.paths, [
          '/business/fuel-requests/current',
          '/business/fuel-requests/current',
          '/business/AZB-1/locations',
        ]);
        expect(wire.paths.last, '/business/AZB-1/locations');
        leave(t);
        wire.answer = () async =>
            _reply(order({'station': 'West branch', 'locationId': 'west'}));
        resume(t);
        await t.pumpAndSettle();
        expect(find.text('West branch'), findsOneWidget);
        delayed.complete(_locations([]));
        await t.pumpAndSettle();
        expect(find.text('West branch'), findsOneWidget);
        expect(wire.paths.where((s) => s.endsWith('/locations')), hasLength(1));
        expect(wire.bodies, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'a pending poll from the previous visit cannot restore a different station',
      (t) async {
        wire.answer = () async => _reply(order());
        await open(t);
        expect(find.text('AR234K'), findsOneWidget);
        final old = Completer<http.Response>();
        wire.answer = () => old.future;
        await t.pump(const Duration(seconds: 6));
        expect(wire.paths, hasLength(2));
        leave(t);
        await t.pump();
        expect(find.text('AR234K'), findsNothing);
        expect(find.text('Cancel request'), findsNothing);
        final latest = Completer<http.Response>();
        wire.answer = () => latest.future;
        resume(t);
        await t.pump();
        expect(wire.paths, hasLength(3));
        expect(find.text('AR234K'), findsNothing);
        latest.complete(
          _reply(
            order({
              'id': 'r2',
              'station': 'West branch',
              'locationId': 'west',
              'reference': 'WR2439',
            }),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('West branch'), findsOneWidget);
        expect(find.text('WR2439'), findsOneWidget);
        old.complete(_reply(order()));
        await t.pumpAndSettle();
        expect(find.text('WR2439'), findsOneWidget);
        expect(find.text('AR234K'), findsNothing);
        expect(wire.bodies, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'a delayed send across resume waits for one current read and never resends',
      (t) async {
        wire.answer = () async => _reply(null);
        await open(t);
        await enter(t);
        final sending = Completer<http.Response>();
        wire.answer = () => sending.future;
        await tap(t, send);
        expect(wire.bodies, hasLength(1));
        leave(t);
        final current = Completer<http.Response>();
        wire.answer = () => current.future;
        resume(t);
        await t.pump();
        expect(wire.paths, hasLength(2));
        expect(send, findsNothing);
        sending.complete(_reply(order()));
        await t.pumpAndSettle();
        expect(wire.paths, hasLength(3));
        expect(wire.paths.last, '/business/fuel-requests/current');
        expect(find.text('AR234K'), findsNothing);
        expect(find.text('Cancel request'), findsNothing);
        current.complete(
          _reply(
            order({
              'status': 'ACKNOWLEDGED',
              'acknowledgedAt': created
                  .add(const Duration(minutes: 1))
                  .toIso8601String(),
            }),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Attendant acknowledged'), findsOneWidget);
        expect(find.textContaining('No money moved'), findsOneWidget);
        expect(wire.bodies, hasLength(1));
      },
    );

    testWidgets(
      'offline resume hides the previous reference until the server replies',
      (t) async {
        wire.answer = () async => _reply(order());
        await open(t);
        leave(t);
        wire.answer = () async => throw TimeoutException('offline');
        resume(t);
        await t.pumpAndSettle();
        expect(find.text('AR234K'), findsNothing);
        expect(find.text('Cancel request'), findsNothing);
        expect(send, findsNothing);
        expect(find.text('Check status'), findsOneWidget);
        wire.answer = () async => _reply(null);
        await tap(t, find.text('Check status'));
        expect(find.text('AR234K'), findsNothing);
        expect(find.textContaining('no longer open'), findsOneWidget);
        expect(send, findsOneWidget);
        expect(wire.bodies, isEmpty);
      },
    );

    testWidgets('the keypad still works on a small phone with large type', (
      t,
    ) async {
      wire.answer = () async => _reply(null);
      await open(t, small: true);
      await enter(t);
      await t.ensureVisible(send);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(wire.bodies, isEmpty);
    });
  });
}
