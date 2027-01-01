// Work mode, Fuel, against the routes the server really has: a real workplace
// sees its stations (hours, address, phone, directions) and no pump controls.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/fuel/fuel_requests.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import 'package:azaman/work/fuel/fuel_station_section.dart';
import 'package:azaman/work/fuel/work_fuel_tab.dart';
import 'package:azaman/work/work_ui.dart';

const _week = {
  'mon': '06:00-22:00',
  'tue': '06:00-22:00',
  'wed': '06:00-22:00',
  'thu': '06:00-22:00',
  'fri': '06:00-22:00',
  'sat': '20:00-02:00',
  'sun': 'closed',
};

// Tuesday, 10:00 in Accra.
final _tuesday = DateTime.utc(2026, 12, 22, 10);

Map<String, dynamic> _row({
  String id = 's1',
  String business = 'b1',
  Map<String, dynamic> extra = const {},
}) => {
  'id': id,
  'businessProfileId': business,
  'label': 'Tema Road',
  'address': '12 Harbour Road',
  'city': 'Tema',
  'region': 'Greater Accra',
  'country': 'GH',
  // Prisma sends a Decimal as text.
  'latitude': '5.6698',
  'longitude': '-0.0166',
  'phoneNumber': '+233 24 400 0111',
  'operatingHours': _week,
  'isPrimary': true,
  'isActive': true,
  ...extra,
};

/// The public route's row: no business id or active flag, but holiday hours.
Map<String, dynamic> _publicRow({
  String id = 's1',
  Object? special = const <Object>[],
  Map<String, dynamic> extra = const {},
}) => _row(id: id, extra: extra)
  ..remove('businessProfileId')
  ..remove('isActive')
  ..['upcomingHoursExceptions'] = special;

http.Response _ok(List<Map<String, dynamic>> rows) =>
    http.Response(jsonEncode({'success': true, 'locations': rows}), 200);

http.Response _no(int status, [String message = 'No.']) =>
    http.Response(jsonEncode({'success': false, 'message': message}), status);

StaffAccess _access(Set<String> rights, {String id = 'b1', String? bizId}) =>
    StaffAccess(
      business: BusinessProfile.fromJson({
        'id': id,
        'bizId': bizId ?? 'AZB-$id',
        'businessName': 'Tema Fuel Stop',
        'category': 'FUEL',
      }),
      permissions: rights,
    );

class _Server {
  _Server(this.answer);
  FutureOr<http.Response> Function(http.Request) answer;
  final requests = <http.Request>[];
  late final api = ApiClient(
    client: MockClient((r) async {
      requests.add(r);
      return answer(r);
    }),
  );

  List<String> get paths => [
    for (final r in requests) r.url.path.replaceFirst(RegExp(r'^.*/api'), ''),
  ];
}

bool _private(http.Request r) => r.url.path.endsWith('/business/locations');

bool _detail(http.Request r) =>
    r.method == 'GET' &&
    r.url.path.endsWith('/fuel/stations/s1/requests/request1');

class _Incoming {
  Map<String, dynamic> request = {
    'id': 'request1',
    'businessProfileId': 'b1',
    'acknowledgedAt': null,
    'locationId': 's1',
    'station': 'Tema Road',
    'reference': 'K7M4RT',
    'grade': 'DIESEL',
    'amountGhs': '150.01',
    'createdAt': '2026-12-22T09:59:00.000Z',
    'expiresAt': '2026-12-22T10:05:00.000Z',
    'status': 'PENDING',
  };
  bool visible = true, refused = false;
  Map<String, dynamic>? reply;
  final writes = <http.Request>[];
  int reads = 0;
  Map<String, dynamic> get acknowledged => {
    ...request,
    'status': 'ACKNOWLEDGED',
    'acknowledgedAt': _tuesday.toIso8601String(),
  };

  http.Response answer(http.Request r) {
    http.Response ok(Map<String, dynamic> body) =>
        http.Response(jsonEncode({'success': true, ...body}), 200);
    if (_detail(r)) {
      reads++;
      if (refused) return _no(403, 'Station access removed.');
      if (!visible && writes.isEmpty) return _no(404);
      return ok({'request': visible ? request : reply ?? acknowledged});
    }
    if (r.url.path.endsWith('/fuel/requests')) {
      reads++;
      if (refused) return _no(403, 'Station access removed.');
      return ok({
        'requests': [if (visible) request],
      });
    }
    if (r.method == 'POST') {
      writes.add(r);
      visible = false;
      return ok({'request': reply ?? acknowledged});
    }
    if (r.url.path.endsWith('/fuel/stations')) {
      return ok({
        'everyStation': false,
        'grades': [],
        'stations': [
          {'id': 's1', 'label': 'Tema Road', 'board': []},
        ],
      });
    }
    return _ok([_publicRow()]);
  }
}

StationStatus _statusOf(
  Map<String, dynamic> row,
  DateTime now, {
  List<StationSpecialDay>? special = const [],
}) => StationDetails(BusinessLocation.fromJson(row), special).statusAt(now);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
  });

  group('rights', () {
    test('the work tab names what is actually available', () {
      const station = Workplace(
        id: 'fuel',
        businessName: 'Station',
        vertical: 'Fuel',
        roleLabel: 'Attendant',
      );
      expect(
        workTabLabel(station, access: _access({'shifts.view'})),
        'Station',
      );
      expect(workTabLabel(station, access: _access({'*'})), 'Station');
      expect(
        workTabLabel(station, access: _access({'fuel.pumps.attend'})),
        'Pumps',
      );
    });
    test('a real manager gets the station, never pump work', () {
      expect(fuelViewsFor(_access({'locations.manage', 'orders.manage'})), [
        FuelView.station,
      ]);
      expect(fuelViewsFor(_access({'*'})), [FuelView.station]);
    });

    test('a fuel right granted by name still opens pump work', () {
      expect(fuelViewsFor(_access({'fuel.pumps.attend', 'locations.manage'})), [
        FuelView.pumps,
        FuelView.walkin,
      ]);
    });
  });

  group('hours', () {
    test('the saved text, and what cannot be read, is unknown', () {
      expect(StationHours.parse('8:00-22:00').text, '08:00 to 22:00');
      expect(StationHours.parse('closed').text, 'Closed');
      expect(StationHours.parse('00:00-24:00').text, '24 hours');
      for (final bad in [
        null,
        '',
        'all day',
        '25:00-26:00',
        '24:00-08:00',
        '08:00-08:00',
        '08:00',
        7,
      ]) {
        expect(StationHours.parse(bad).known, isFalse, reason: '$bad');
        expect(StationHours.parse(bad).text, '—');
      }
    });

    test('open, before opening, after closing and closed today', () {
      expect(_statusOf(_row(), _tuesday), (
        open: true,
        text: 'Open now, closes 22:00',
      ));
      expect(_statusOf(_row(), DateTime.utc(2026, 12, 22, 5)), (
        open: false,
        text: 'Closed now, opens 06:00',
      ));
      expect(_statusOf(_row(), DateTime.utc(2026, 12, 22, 22)).open, isFalse);
      expect(_statusOf(_row(), DateTime.utc(2026, 12, 20, 10)), (
        open: false,
        text: 'Closed today',
      ));
    });

    test('a night opening runs past midnight, but is only the usual one', () {
      expect(_statusOf(_row(), DateTime.utc(2026, 12, 26, 23)).open, isTrue);
      expect(_statusOf(_row(), DateTime.utc(2026, 12, 27, 1)), (
        open: null,
        text: 'Usually open until 02:00',
      ));
      expect(_statusOf(_row(), DateTime.utc(2026, 12, 27, 3)).open, isFalse);
    });

    test('a holiday replaces the usual hours', () {
      const shut = StationSpecialDay('2026-12-22', StationHours.shut);
      expect(_statusOf(_row(), _tuesday, special: [shut]).open, isFalse);
    });

    test('after midnight, last night follows its own holiday hours', () {
      final sunday = DateTime.utc(2026, 12, 27, 1);
      StationSpecialDay saturday(StationHours hours) =>
          StationSpecialDay('2026-12-26', hours);
      expect(
        _statusOf(_row(), sunday, special: [saturday(StationHours.shut)]),
        (open: false, text: 'Closed today'),
      );
      final late = saturday(StationHours.parse('18:00-03:00'));
      expect(_statusOf(_row(), sunday, special: [late]), (
        open: true,
        text: 'Open now, closes 03:00',
      ));
      expect(
        _statusOf(_row(), DateTime.utc(2026, 12, 27, 3), special: [late]).open,
        isFalse,
      );
    });

    test('unknown holidays do not hide last night\'s opening', () {
      expect(_statusOf(_row(), DateTime.utc(2026, 12, 27, 1), special: null), (
        open: null,
        text: 'Usually open until 02:00',
      ));
    });

    test('the day is Ghana\'s, whatever zone the time is given in', () {
      for (final utc in [
        DateTime.utc(2026, 12, 26, 23, 59),
        DateTime.utc(2026, 12, 27),
        DateTime.utc(2026, 12, 27, 2),
      ]) {
        expect(_statusOf(_row(), utc.toLocal()), _statusOf(_row(), utc));
      }
    });

    test('a station abroad is given no "today"', () {
      final abroad = _statusOf(_row(extra: {'country': 'NG'}), _tuesday);
      expect(abroad.open, isNull);
      expect(abroad.text, isNot(contains('today')));
    });

    test('details that failed to refresh claim nothing', () {
      final station = StationDetails(
        BusinessLocation.fromJson(_row()),
        const [],
      );
      expect(station.statusAt(_tuesday, current: false), (
        open: null,
        text: 'Hours today: 06:00 to 22:00',
      ));
    });

    test('no claim when hours, holidays or the time zone are not known', () {
      expect(_statusOf(_row(), _tuesday, special: null).open, isNull);
      expect(
        _statusOf(_row(extra: {'operatingHours': null}), _tuesday).open,
        isNull,
      );
      expect(_statusOf(_row(extra: {'country': 'NG'}), _tuesday).open, isNull);
      expect(
        _statusOf(
          _row(
            extra: {
              'operatingHours': {'tue': '00:00-00:00'},
            },
          ),
          _tuesday,
        ).open,
        isNull,
      );
    });
  });

  group('reading', () {
    for (final manage in [false, true]) {
      test(
        'fresh overnight read includes yesterday separately, manage=$manage',
        () async {
          final server = _Server((r) {
            if (_private(r)) return _ok([_row()]);
            expect(r.url.queryParameters['includePreviousDay'], '1');
            return _ok([
              _publicRow(
                extra: {
                  'previousHoursException': {
                    'date': '2026-12-31',
                    'isClosed': false,
                    'openTime': '21:00',
                    'closeTime': '02:00',
                  },
                },
              ),
            ]);
          });
          final station = (await StationReader(
            server.api,
          ).read((businessId: 'b1', bizId: 'AZB-b1', manage: manage))).single;
          expect(station.specialDays, isEmpty);
          expect(station.statusAt(DateTime.utc(2027, 1, 1, 1)).open, true);
          expect(station.statusAt(DateTime.utc(2027, 1, 1, 2)).open, false);
          expect(station.statusAt(DateTime.utc(2027, 1, 2, 1)).open, false);
        },
      );
    }
    test('a member without the right reads the public list only', () async {
      final server = _Server((_) => _ok([_publicRow()]));
      final got = await StationReader(
        server.api,
      ).read((businessId: 'b1', bizId: 'AZB-b1', manage: false));
      expect(server.paths, ['/business/AZB-b1/locations']);
      expect(got.single.place.isActive, isTrue);
      expect(got.single.specialDays, isEmpty);
    });

    test('a manager reads the workplace they picked, holidays added', () async {
      final server = _Server(
        (r) => _private(r)
            ? _ok([
                _row(),
                _row(id: 's2', extra: {'isActive': false}),
              ])
            : _ok([
                _publicRow(
                  special: [
                    {'date': '2026-12-25', 'isClosed': true},
                  ],
                ),
              ]),
      );
      final got = await StationReader(
        server.api,
      ).read((businessId: 'b1', bizId: 'AZB-b1', manage: true));
      expect(server.requests.first.headers['x-azaman-business'], 'b1');
      expect(got.first.specialDays!.single.label, 'Fri 25 Dec');
      expect(got.last.place.isActive, isFalse);
      expect(got.last.specialDays, isNull);
    });

    test('a failed holiday read leaves holidays unknown, not empty', () async {
      final server = _Server((r) => _private(r) ? _ok([_row()]) : _no(500));
      final got = await StationReader(
        server.api,
      ).read((businessId: 'b1', bizId: 'AZB-b1', manage: true));
      expect(got.single.specialDays, isNull);
    });

    test(
      'invalid dates and overlapping exceptions cannot confirm hours',
      () async {
        for (final dates in [
          ['2026-02-30'],
          ['2026-12-22', '2026-12-22'],
        ]) {
          final server = _Server(
            (_) => _ok([
              _publicRow(
                special: [
                  for (final date in dates) {'date': date, 'isClosed': true},
                ],
              ),
            ]),
          );
          final got = await StationReader(
            server.api,
          ).read((businessId: 'b1', bizId: 'AZB-b1', manage: false));
          expect(got.single.specialDays, isNull);
        }
      },
    );

    test('one unreadable holiday makes the holidays unknown', () async {
      final server = _Server(
        (_) => _ok([
          _publicRow(
            special: [
              {'date': '2026-12-25', 'isClosed': true},
              {'date': 'soon'},
            ],
          ),
        ]),
      );
      final got = await StationReader(
        server.api,
      ).read((businessId: 'b1', bizId: 'AZB-b1', manage: false));
      expect(got.single.specialDays, isNull);
    });

    test('another workplace\'s stations and broken lists are refused', () {
      for (final answer in [
        _ok([_row(business: 'b2')]),
        _ok([_row(), _row()]),
        _ok([_row()..['id'] = ' ']),
        http.Response('{"success":true}', 200),
        http.Response('{"success":true,"locations":[{}]}', 200),
      ]) {
        expect(
          StationReader(
            _Server((_) => answer).api,
          ).read((businessId: 'b1', bizId: 'AZB-b1', manage: true)),
          throwsFormatException,
        );
      }
    });
  });

  group('station queue pages', () {
    final incoming = _Incoming();
    http.Response page(List<Map<String, dynamic>> rows, [Object? next]) =>
        http.Response(
          jsonEncode({
            'success': true,
            'requests': rows,
            if (next != null) 'nextCursor': next,
          }),
          200,
        );
    ProviderContainer scope(_Server server) {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(server.api)],
      );
      addTearDown(container.dispose);
      return container;
    }

    test(
      'expired rows can leave an empty page before the next station',
      () async {
        final server = _Server((r) {
          if (r.url.query.isEmpty) return page([], 'next');
          expect(r.url.queryParameters, {'cursor': 'next'});
          return page([incoming.request]);
        });
        final result = await scope(
          server,
        ).read(fuelRequestsProvider('b1').future);
        expect(result.single.id, incoming.request['id']);
        expect(server.requests, hasLength(2));
      },
    );

    test('the 101st request from a second station keeps its outlet', () async {
      final server = _Server((r) {
        expect(r.headers['x-azaman-business'], 'b1');
        expect(r.method, 'GET');
        expect(r.url.path, endsWith('/business-os/fuel/requests'));
        if (r.url.query.isEmpty) {
          return page([
            for (var i = 0; i < 100; i++) {...incoming.request, 'id': 'item$i'},
          ], 'ab_C-D');
        }
        expect(r.url.queryParameters, {'cursor': 'ab_C-D'});
        return page([
          {...incoming.request, 'locationId': 's2', 'station': 'Harbour'},
        ]);
      });
      final result = await scope(
        server,
      ).read(fuelRequestsProvider('b1').future);
      expect(result, hasLength(101));
      expect(result.last.locationId, 's2');
      expect(result.last.station, 'Harbour');
      expect(server.requests, hasLength(2));
    });

    for (final problem in [
      'duplicate',
      'repeated cursor',
      'wrong employer',
      'denied',
    ]) {
      test(
        'a $problem on a later page never returns a partial queue',
        () async {
          final server = _Server((r) {
            if (r.url.query.isEmpty) return page([incoming.request], 'next');
            if (problem == 'denied') return _no(403);
            return page([
              {
                ...incoming.request,
                if (problem != 'duplicate') 'id': 'another',
                if (problem == 'wrong employer') 'businessProfileId': 'b2',
              },
            ], problem == 'repeated cursor' ? 'next' : null);
          });
          await expectLater(
            scope(server).read(fuelRequestsProvider('b1').future),
            problem == 'denied'
                ? throwsA(isA<ApiException>())
                : throwsFormatException,
          );
          expect(server.requests, hasLength(2));
        },
      );
    }
  });

  group('screen', () {
    late List<Uri> launched;
    late bool launches;

    Widget app(_Server server, Widget child) => ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => ThemeProvider()),
        apiClientProvider.overrideWithValue(server.api),
        stationLaunchProvider.overrideWithValue((uri) async {
          launched.add(uri);
          return launches;
        }),
      ],
      child: MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> show(WidgetTester tester, _Server server, Widget child) async {
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      launched = [];
      launches = true;
      await tester.pumpWidget(app(server, child));
      await settle(tester);
    }

    Future<void> tap(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await settle(tester);
    }

    String textOf(WidgetTester tester, String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).data!;

    Widget station(Set<String> rights) => FuelStationSection(
      access: _access(rights),
      tone: WorkTone.of(null),
      clock: () => _tuesday,
    );

    testWidgets('a real workplace shows its station and no pump controls', (
      tester,
    ) async {
      final server = _Server((_) => _ok([_publicRow()]));
      await show(
        tester,
        server,
        WorkFuelSection(
          access: _access({'shifts.view'}),
          tone: WorkTone.of(null),
        ),
      );
      expect(find.text('Tema Road'), findsOneWidget);
      expect(
        textOf(tester, 'station-address-s1'),
        '12 Harbour Road, Tema, Greater Accra',
      );
      expect(textOf(tester, 'station-phone-s1'), '+233 24 400 0111');
      expect(find.byKey(const ValueKey('stations-scope')), findsOneWidget);
      expect(find.byKey(const ValueKey('fuel-view-walkin')), findsNothing);
      expect(find.byKey(const ValueKey('price-PETROL')), findsNothing);
      expect(server.paths.where((p) => p.contains('/fuel/')), isEmpty);
    });

    testWidgets(
      'proposed pump permissions never open simulated work in a real session',
      (tester) async {
        final server = _Server((_) => _ok([_publicRow()]));
        await show(
          tester,
          server,
          WorkFuelSection(
            access: _access({'fuel.pumps.attend', 'fuel.shifts.manage'}),
            tone: WorkTone.of(null),
          ),
        );
        expect(find.byKey(const Key('station-s1')), findsOneWidget);
        expect(find.byKey(const Key('fuel-view-pumps')), findsNothing);
        expect(find.byKey(const Key('fuel-view-walkin')), findsNothing);
        expect(find.byKey(const Key('fuel-view-shift')), findsNothing);
        expect(server.paths.where((path) => path.contains('/fuel/')), isEmpty);
      },
    );

    testWidgets(
      'an amount can be acknowledged without prices after checking the reference',
      (tester) async {
        final incoming = _Incoming();
        final server = _Server(incoming.answer);
        await show(tester, server, station({'fuel.board.manage'}));
        expect(find.text('Station requests'), findsOneWidget);
        expect(find.text('K7M 4RT'), findsOneWidget);
        expect(find.textContaining('150.01'), findsOneWidget);
        expect(find.textContaining('Not paid'), findsOneWidget);
        expect(find.byKey(const Key('fuel-view-pumps')), findsNothing);
        await tap(tester, 'fuel-check-request1');
        expect(
          find.textContaining('Check the reference and amount'),
          findsOneWidget,
        );
        expect(incoming.writes, isEmpty);
        await tap(tester, 'fuel-ack-confirm');
        final saved = incoming.writes.single;
        expect(
          saved.url.path,
          endsWith(
            '/business-os/fuel/stations/s1/requests/request1/acknowledge',
          ),
        );
        expect(jsonDecode(saved.body), isEmpty);
        expect(saved.headers['x-azaman-business'], 'b1');
        expect(
          server.requests.where(_detail).single.headers['x-azaman-business'],
          'b1',
        );
        expect(
          find.textContaining('K7M 4RT acknowledged at 10:00. Not paid.'),
          findsOneWidget,
        );
        expect(find.textContaining('Tema Road · Diesel'), findsOneWidget);
        expect(find.textContaining('150.01'), findsOneWidget);
        expect(find.byKey(const Key('fuel-check-request1')), findsNothing);
        expect(incoming.reads, greaterThanOrEqualTo(3));
      },
    );

    testWidgets(
      'a lost reply is checked for this attendant without a second write',
      (tester) async {
        final incoming = _Incoming();
        final server = _Server((r) {
          final response = incoming.answer(r);
          return r.method == 'POST' ? _no(502) : response;
        });
        await show(tester, server, station({'fuel.board.manage'}));
        await tap(tester, 'fuel-check-request1');
        await tap(tester, 'fuel-ack-confirm');
        expect(incoming.writes, hasLength(1));
        expect(server.requests.where(_detail), hasLength(2));
        expect(
          server.requests.where(_detail).last.headers['x-azaman-business'],
          'b1',
        );
        expect(
          find.textContaining('K7M 4RT acknowledged at 10:00. Not paid.'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Acknowledgement not confirmed'),
          findsNothing,
        );
      },
    );

    for (final outcome in ['another attendant', 'still pending']) {
      testWidgets('a lost reply and $outcome cannot confirm the request', (
        tester,
      ) async {
        final incoming = _Incoming();
        final server = _Server((r) {
          if (_detail(r) && incoming.writes.isNotEmpty && !incoming.visible) {
            return _no(404);
          }
          final response = incoming.answer(r);
          if (r.method == 'POST') {
            incoming.visible = outcome == 'still pending';
            return _no(502);
          }
          return response;
        });
        await show(tester, server, station({'fuel.board.manage'}));
        await tap(tester, 'fuel-check-request1');
        await tap(tester, 'fuel-ack-confirm');
        expect(incoming.writes, hasLength(1));
        expect(server.requests.where(_detail), hasLength(2));
        expect(find.byKey(const Key('fuel-last-ack')), findsNothing);
        expect(
          find.textContaining('Acknowledgement not confirmed'),
          findsOneWidget,
        );
      });
    }

    testWidgets(
      'an already acknowledged request is read without replaying it',
      (tester) async {
        final incoming = _Incoming();
        final server = _Server((r) {
          if (!_detail(r)) return incoming.answer(r);
          incoming.visible = false;
          return http.Response(
            jsonEncode({'success': true, 'request': incoming.acknowledged}),
            200,
          );
        });
        await show(tester, server, station({'fuel.board.manage'}));
        await tap(tester, 'fuel-check-request1');
        await tap(tester, 'fuel-ack-confirm');
        expect(incoming.writes, isEmpty);
        expect(find.byKey(const Key('fuel-last-ack')), findsOneWidget);
        expect(find.byKey(const Key('fuel-check-request1')), findsNothing);
      },
    );

    testWidgets(
      'a cancelled review or a lost station assignment sends nothing',
      (tester) async {
        final incoming = _Incoming();
        await show(
          tester,
          _Server(incoming.answer),
          station({'fuel.board.manage'}),
        );
        await tap(tester, 'fuel-check-request1');
        await tester.tap(find.text('Cancel'));
        await settle(tester);
        expect(incoming.writes, isEmpty);
        await tap(tester, 'fuel-check-request1');
        incoming.refused = true;
        await tap(tester, 'fuel-ack-confirm');
        expect(incoming.writes, isEmpty);
        expect(find.byKey(const Key('fuel-last-ack')), findsNothing);
        expect(find.text('K7M 4RT'), findsNothing);
      },
    );

    testWidgets(
      'a different workplace and a rounded amount never open a review',
      (tester) async {
        final incoming = _Incoming();
        incoming.request['businessProfileId'] = 'b2';
        await show(
          tester,
          _Server(incoming.answer),
          station({'fuel.board.manage'}),
        );
        expect(find.text('K7M 4RT'), findsNothing);
        incoming.request['businessProfileId'] = 'b1';
        incoming.request['amountGhs'] = '150.015';
        await tap(tester, 'fuel-requests-refresh');
        expect(find.byKey(const Key('fuel-check-request1')), findsNothing);
        expect(incoming.writes, isEmpty);
      },
    );

    testWidgets(
      'only current sold-out stock for this outlet blocks a request before review',
      (tester) async {
        final incoming = _Incoming();
        var stationId = 's2';
        var stamp = _tuesday;
        final server = _Server((r) {
          if (r.url.path.endsWith('/fuel/stations')) {
            return http.Response(
              jsonEncode({
                'success': true,
                'everyStation': false,
                'grades': [],
                'stations': [
                  {
                    'id': stationId,
                    'label': 'Tema Road',
                    'board': [
                      {
                        'grade': 'DIESEL',
                        'label': 'Diesel',
                        'isAvailable': false,
                        'state': 'FINISHED',
                        'saidAt': stamp.toIso8601String(),
                      },
                    ],
                  },
                ],
              }),
              200,
            );
          }
          return incoming.answer(r);
        });
        await show(tester, server, station({'fuel.board.manage'}));
        final check = find.byKey(const Key('fuel-check-request1'));
        expect(tester.widget<FilledButton>(check).onPressed, isNotNull);
        stationId = 's1';
        await tap(tester, 'fuel-requests-refresh');
        expect(tester.widget<FilledButton>(check).onPressed, isNull);
        expect(find.textContaining('Sold out at this station'), findsOneWidget);
        stamp = _tuesday.subtract(const Duration(days: 3));
        await tap(tester, 'fuel-requests-refresh');
        expect(tester.widget<FilledButton>(check).onPressed, isNotNull);
        expect(incoming.writes, isEmpty);
      },
    );

    testWidgets('a fresh matching board is required after a sold-out refusal', (
      tester,
    ) async {
      final incoming = _Incoming();
      var stationId = 's2';
      var stamp = _tuesday;
      var attempts = 0;
      final server = _Server((r) {
        if (r.method == 'POST' && r.url.path.endsWith('/acknowledge')) {
          attempts++;
          return http.Response(
            jsonEncode({
              'success': false,
              'code': 'GRADE_FINISHED',
              'message': 'Sold out.',
            }),
            409,
          );
        }
        if (r.url.path.endsWith('/fuel/stations')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'everyStation': false,
              'grades': [],
              'stations': [
                {
                  'id': stationId,
                  'label': 'Tema Road',
                  'board': [
                    {
                      'grade': 'DIESEL',
                      'label': 'Diesel',
                      'isAvailable': true,
                      'state': 'AVAILABLE',
                      'saidAt': stamp.toIso8601String(),
                    },
                  ],
                },
              ],
            }),
            200,
          );
        }
        return incoming.answer(r);
      });
      await show(tester, server, station({'fuel.board.manage'}));
      await tap(tester, 'fuel-check-request1');
      await tap(tester, 'fuel-ack-confirm');
      final check = find.byKey(const Key('fuel-check-request1'));
      expect(find.textContaining('Sold out at this station'), findsOneWidget);
      expect(tester.widget<FilledButton>(check).onPressed, isNull);
      stationId = 's1';
      stamp = _tuesday.subtract(const Duration(days: 3));
      await tap(tester, 'fuel-requests-refresh');
      expect(tester.widget<FilledButton>(check).onPressed, isNull);
      stamp = _tuesday;
      await tap(tester, 'fuel-requests-refresh');
      expect(tester.widget<FilledButton>(check).onPressed, isNotNull);
      expect(find.textContaining('Sold out at this station'), findsNothing);
      expect(attempts, 1);
    });

    testWidgets('a request changed during review is never acknowledged', (
      tester,
    ) async {
      final incoming = _Incoming();
      await show(
        tester,
        _Server(incoming.answer),
        station({'fuel.board.manage'}),
      );
      await tap(tester, 'fuel-check-request1');
      incoming.request['amountGhs'] = '151.02';
      await tap(tester, 'fuel-ack-confirm');
      expect(incoming.writes, isEmpty);
      expect(find.textContaining('request changed or expired'), findsOneWidget);
      expect(find.textContaining('151.02'), findsOneWidget);
    });

    testWidgets('an unrelated response cannot confirm the driver’s request', (
      tester,
    ) async {
      final incoming = _Incoming();
      incoming.reply = {
        ...incoming.request,
        'locationId': 'other',
        'status': 'ACKNOWLEDGED',
        'acknowledgedAt': _tuesday.toIso8601String(),
      };
      await show(
        tester,
        _Server(incoming.answer),
        station({'fuel.board.manage'}),
      );
      await tap(tester, 'fuel-check-request1');
      await tap(tester, 'fuel-ack-confirm');
      expect(
        find.textContaining('Acknowledgement not confirmed'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('fuel-last-ack')), findsNothing);
      expect(incoming.writes, hasLength(1));
    });

    void resume(WidgetTester tester) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    testWidgets(
      'leaving the app ends a review and requires a fresh station check',
      (tester) async {
        final incoming = _Incoming();
        final read = Completer<http.Response>();
        final server = _Server((r) {
          if (r.url.path.endsWith('/fuel/requests') && incoming.reads > 0) {
            return read.future;
          }
          return incoming.answer(r);
        });
        await show(tester, server, station({'fuel.board.manage'}));
        await tap(tester, 'fuel-check-request1');
        expect(find.byKey(const Key('fuel-ack-confirm')), findsOneWidget);
        resume(tester);
        await settle(tester);
        await settle(tester);
        expect(find.byKey(const Key('fuel-ack-confirm')), findsNothing);
        expect(find.text('K7M 4RT'), findsNothing);
        read.complete(_no(403, 'Station access removed.'));
        await settle(tester);
        expect(find.text('Station access removed.'), findsOneWidget);
        expect(incoming.writes, isEmpty);
      },
    );

    testWidgets(
      'a delayed review read cannot acknowledge after a quick resume',
      (tester) async {
        final incoming = _Incoming();
        final pending = Completer<http.Response>();
        late http.Response before;
        final server = _Server((r) {
          final response = incoming.answer(r);
          if (_detail(r) && incoming.reads == 2) {
            before = response;
            return pending.future;
          }
          return response;
        });
        await show(tester, server, station({'fuel.board.manage'}));
        await tap(tester, 'fuel-check-request1');
        await tap(tester, 'fuel-ack-confirm');
        expect(incoming.reads, 2);
        resume(tester);
        await settle(tester);
        expect(incoming.reads, greaterThan(2));
        pending.complete(before);
        await settle(tester);
        expect(incoming.writes, isEmpty);
        expect(find.byKey(const Key('fuel-last-ack')), findsNothing);
        // The same reference is still waiting. Only another review can send it.
        await tap(tester, 'fuel-check-request1');
        await tap(tester, 'fuel-ack-confirm');
        expect(incoming.writes, hasLength(1));
        expect(find.byKey(const Key('fuel-last-ack')), findsOneWidget);
      },
    );

    testWidgets('a late station acknowledgement cannot reappear after resume', (
      tester,
    ) async {
      final incoming = _Incoming();
      final pending = Completer<http.Response>();
      late http.Response before;
      final server = _Server((r) {
        final response = incoming.answer(r);
        if (r.method == 'POST') {
          before = response;
          return pending.future;
        }
        return response;
      });
      await show(tester, server, station({'fuel.board.manage'}));
      await tap(tester, 'fuel-check-request1');
      await tap(tester, 'fuel-ack-confirm');
      expect(incoming.writes, hasLength(1));
      resume(tester);
      await settle(tester);
      pending.complete(before);
      await settle(tester);
      expect(find.byKey(const Key('fuel-last-ack')), findsNothing);
      expect(find.text('Ready for requests'), findsOneWidget);
      expect(incoming.writes, hasLength(1));
    });

    testWidgets(
      'polling and resuming hide expired and newly forbidden requests',
      (tester) async {
        final incoming = _Incoming()..visible = false;
        await show(
          tester,
          _Server(incoming.answer),
          station({'fuel.board.manage'}),
        );
        expect(find.text('Ready for requests'), findsOneWidget);
        incoming.visible = true;
        await tester.pump(const Duration(seconds: 12));
        await settle(tester);
        expect(find.text('K7M 4RT'), findsOneWidget);
        incoming.request['expiresAt'] = _tuesday.toIso8601String();
        await tap(tester, 'fuel-requests-refresh');
        expect(find.text('K7M 4RT'), findsNothing);
        incoming.refused = true;
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await settle(tester);
        expect(find.text('Station access removed.'), findsOneWidget);
        expect(find.byKey(const Key('fuel-check-request1')), findsNothing);
        expect(incoming.writes, isEmpty);
      },
    );

    testWidgets('who may say what there is says it on top, in one tap', (
      tester,
    ) async {
      final server = _Server(
        (r) => r.url.path.contains('/fuel/')
            ? http.Response(
                jsonEncode({
                  'success': true,
                  'everyStation': false,
                  'grades': <Object>[],
                  'stations': [
                    {
                      'id': 's1',
                      'label': 'Tema Road',
                      'address': '12 Harbour Road',
                      'board': [
                        {
                          'grade': 'PETROL',
                          'label': 'Petrol',
                          'unit': 'litre',
                          'state': 'AVAILABLE',
                          'isAvailable': true,
                          'saidAt': '2026-12-22T09:55:00.000Z',
                        },
                      ],
                    },
                  ],
                }),
                200,
              )
            : _ok([_publicRow()]),
      );
      await show(tester, server, station({'fuel.board.manage'}));
      expect(textOf(tester, 'fuel-words-s1-PETROL'), 'Available, 5 min ago');
      expect(
        find.byKey(const ValueKey('fuel-s1-PETROL-finished')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('station-s1')), findsOneWidget);
    });

    testWidgets('status, the week, holidays, directions, call and copy', (
      tester,
    ) async {
      final copied = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') copied.add(call.arguments);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final server = _Server(
        (_) => _ok([
          _publicRow(
            special: [
              {
                'date': '2026-12-24',
                'isClosed': false,
                'openTime': '08:00',
                'closeTime': '14:00',
              },
            ],
          ),
        ]),
      );
      await show(tester, server, station({'shifts.view'}));
      expect(find.text('Open now, closes 22:00'), findsOneWidget);
      expect(textOf(tester, 'station-2026-12-24-s1'), '08:00 to 14:00');

      expect(find.byKey(const ValueKey('station-sun-s1')), findsNothing);
      await tap(tester, 'station-week-s1');
      expect(textOf(tester, 'station-sun-s1'), 'Closed');

      await tap(tester, 'station-directions-s1');
      await tap(tester, 'station-call-s1');
      expect(launched.map((u) => '$u'), [
        'https://www.google.com/maps/dir/?api=1&destination=5.6698,-0.0166',
        'tel:+233244000111',
      ]);
      expect(find.byKey(const ValueKey('station-outcome-s1')), findsNothing);

      await tap(tester, 'station-copy-s1');
      expect(find.text('Address copied.'), findsOneWidget);
      expect(copied, [
        {'text': '12 Harbour Road, Tema, Greater Accra'},
      ]);

      launches = false;
      await tap(tester, 'station-directions-s1');
      expect(
        find.text('No app on this phone could open directions.'),
        findsOneWidget,
      );
    });

    testWidgets('missing facts read as missing, with nothing to tap', (
      tester,
    ) async {
      final server = _Server(
        (_) => _ok([
          _publicRow(
            extra: {
              'latitude': null,
              'longitude': null,
              'phoneNumber': null,
              'operatingHours': null,
            },
          ),
        ]),
      );
      await show(tester, server, station({'shifts.view'}));
      expect(textOf(tester, 'station-phone-s1'), '—');
      expect(find.byKey(const ValueKey('station-no-pin-s1')), findsOneWidget);
      expect(find.byKey(const ValueKey('station-no-hours-s1')), findsOneWidget);
      for (final key in ['status', 'directions', 'call']) {
        expect(find.byKey(ValueKey('station-$key-s1')), findsNothing);
      }
    });

    testWidgets('a manager can start adding the first station from Work', (
      tester,
    ) async {
      final server = _Server((_) => _ok([]));
      await show(tester, server, station({'locations.manage'}));
      await tap(tester, 'stations-add');
      expect(find.byKey(const ValueKey('where-address')), findsOneWidget);
      expect(find.byKey(const ValueKey('where-name')), findsNothing);
    });

    testWidgets('a manager sees a deactivated station marked as such', (
      tester,
    ) async {
      final server = _Server(
        (r) => _ok([
          if (_private(r)) _row(extra: {'isActive': false}),
        ]),
      );
      await show(tester, server, station({'locations.manage'}));
      expect(find.byKey(const ValueKey('station-hidden-s1')), findsOneWidget);
      expect(find.byKey(const ValueKey('station-status-s1')), findsNothing);
      expect(find.byKey(const ValueKey('station-special-s1')), findsNothing);
    });

    testWidgets('loading, then none; the words follow the right', (
      tester,
    ) async {
      final gate = Completer<http.Response>();
      final server = _Server((_) => gate.future);
      await show(tester, server, station({'shifts.view'}));
      expect(find.byKey(const ValueKey('stations-loading')), findsOneWidget);
      expect(find.byKey(const ValueKey('stations-empty')), findsNothing);
      gate.complete(_ok([]));
      await settle(tester);
      expect(find.byKey(const ValueKey('stations-loading')), findsNothing);
      expect(find.textContaining('Your manager can add one'), findsOneWidget);
      expect(find.byKey(const ValueKey('stations-add')), findsNothing);
    });

    testWidgets('a failure says why and can be tried again', (tester) async {
      final server = _Server((_) => _no(503));
      await show(tester, server, station({'shifts.view'}));
      expect(find.byKey(const ValueKey('stations-problem')), findsOneWidget);
      expect(find.textContaining('The server had a problem'), findsOneWidget);
      expect(find.byKey(const ValueKey('stations-empty')), findsNothing);
      server.answer = (_) => _ok([_publicRow()]);
      await tap(tester, 'stations-retry');
      expect(find.text('Tema Road'), findsOneWidget);
      expect(find.byKey(const ValueKey('stations-problem')), findsNothing);
    });

    testWidgets('a refused manager is told it is their role', (tester) async {
      final server = _Server((_) => _no(403));
      await show(tester, server, station({'locations.manage'}));
      expect(find.textContaining('Your role cannot open'), findsOneWidget);
    });

    for (final code in [401, 403, 404, 410]) {
      testWidgets(
        'manager refresh ($code) clears hidden stations through offline retry',
        (tester) async {
          final server = _Server(
            (_) => _ok([
              _row(extra: {'isActive': false}),
            ]),
          );
          await show(tester, server, station({'locations.manage'}));
          expect(
            find.byKey(const ValueKey('station-hidden-s1')),
            findsOneWidget,
          );
          server.answer = (_) => _no(code);
          await tap(tester, 'stations-refresh');
          expect(
            find.byKey(const ValueKey('stations-problem')),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('stations-add')), findsNothing);
          expect(find.byKey(const ValueKey('station-s1')), findsNothing);
          expect(find.text('Tema Road'), findsNothing);
          expect(find.byKey(const ValueKey('stations-stale')), findsNothing);

          server.answer = (_) => throw http.ClientException('offline');
          await tap(tester, 'stations-retry');
          expect(
            find.byKey(const ValueKey('stations-problem')),
            findsOneWidget,
          );
          expect(find.byKey(const ValueKey('station-s1')), findsNothing);
          expect(find.byKey(const ValueKey('stations-add')), findsNothing);

          server.answer = (r) => _ok([
            if (_private(r)) _row(id: 's2', extra: {'label': 'Kasoa'}),
          ]);
          await tap(tester, 'stations-retry');
          expect(find.byKey(const ValueKey('station-s2')), findsOneWidget);
          expect(find.byKey(const ValueKey('station-s1')), findsNothing);
          expect(find.byKey(const ValueKey('stations-add')), findsOneWidget);
        },
      );
    }

    testWidgets('a mismatched workplace clears old manager details', (
      tester,
    ) async {
      final server = _Server(
        (_) => _ok([
          _row(extra: {'isActive': false}),
        ]),
      );
      await show(tester, server, station({'locations.manage'}));
      server.answer = (_) => _ok([_row(business: 'b2', id: 's2')]);
      await tap(tester, 'stations-refresh');
      expect(find.byKey(const ValueKey('station-s1')), findsNothing);
      expect(find.byKey(const ValueKey('station-s2')), findsNothing);
      expect(find.byKey(const ValueKey('stations-problem')), findsOneWidget);
    });

    testWidgets('a removed public station list clears contact actions', (
      tester,
    ) async {
      final server = _Server((_) => _ok([_publicRow()]));
      await show(tester, server, station({'shifts.view'}));
      expect(find.byKey(const ValueKey('station-call-s1')), findsOneWidget);
      server.answer = (_) => _no(404);
      await tap(tester, 'stations-refresh');
      expect(find.byKey(const ValueKey('station-call-s1')), findsNothing);
      expect(find.byKey(const ValueKey('station-directions-s1')), findsNothing);
      expect(find.byKey(const ValueKey('stations-problem')), findsOneWidget);
    });

    testWidgets('a failed refresh keeps the last details and says so', (
      tester,
    ) async {
      final server = _Server((_) => _ok([_publicRow()]));
      await show(tester, server, station({'shifts.view'}));
      server.answer = (_) => throw http.ClientException('offline');
      await tap(tester, 'stations-refresh');
      expect(find.text('Tema Road'), findsOneWidget);
      expect(find.byKey(const ValueKey('stations-stale')), findsOneWidget);
      expect(find.textContaining('Open now'), findsNothing);
      expect(find.text('Hours today: 06:00 to 22:00'), findsOneWidget);

      server.answer = (_) => _ok([_publicRow()]);
      await tap(tester, 'stations-refresh');
      expect(find.text('Open now, closes 22:00'), findsOneWidget);
    });

    testWidgets('open turns to closed while the screen stays up', (
      tester,
    ) async {
      var now = DateTime.utc(2026, 12, 22, 21, 59);
      await show(
        tester,
        _Server((_) => _ok([_publicRow()])),
        FuelStationSection(
          access: _access({'shifts.view'}),
          tone: WorkTone.of(null),
          clock: () => now,
        ),
      );
      expect(find.text('Open now, closes 22:00'), findsOneWidget);
      now = DateTime.utc(2026, 12, 22, 22);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('Closed now'), findsOneWidget);
    });

    testWidgets('a new Ghana day refreshes the holiday calendar once', (
      tester,
    ) async {
      var now = DateTime.utc(2026, 12, 22, 23, 59);
      final server = _Server((_) => _ok([_publicRow()]));
      await show(
        tester,
        server,
        FuelStationSection(
          access: _access({'shifts.view'}),
          tone: WorkTone.of(null),
          clock: () => now,
        ),
      );
      server.answer = (_) => _ok([
        _publicRow(
          special: [
            {'date': '2026-12-23', 'isClosed': true},
          ],
        ),
      ]);
      now = DateTime.utc(2026, 12, 23);
      await tester.pump(const Duration(seconds: 30));
      await settle(tester);
      expect(find.text('Closed today'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      expect(server.requests, hasLength(2));
    });

    testWidgets(
      'station actions and expanded details stay with the workplace',
      (tester) async {
        final server = _Server((_) => _ok([_publicRow()]));
        Widget at(String id) => FuelStationSection(
          access: _access({'shifts.view'}, id: id),
          tone: WorkTone.of(null),
          clock: () => _tuesday,
        );
        await show(tester, server, at('b1'));
        launches = false;
        await tap(tester, 'station-week-s1');
        await tap(tester, 'station-call-s1');
        expect(find.byKey(const ValueKey('station-sun-s1')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('station-outcome-s1')),
          findsOneWidget,
        );
        await tester.pumpWidget(app(server, at('b2')));
        await settle(tester);
        expect(find.text('Tema Road'), findsOneWidget);
        expect(find.byKey(const ValueKey('station-sun-s1')), findsNothing);
        expect(find.byKey(const ValueKey('station-outcome-s1')), findsNothing);
      },
    );

    testWidgets('coming back to the app reads the hours again', (tester) async {
      final server = _Server((_) => _ok([_publicRow()]));
      await show(tester, server, station({'shifts.view'}));
      expect(find.text('Open now, closes 22:00'), findsOneWidget);
      server.answer = (_) => _ok([
        _publicRow(
          special: [
            {'date': '2026-12-22', 'isClosed': true},
          ],
        ),
      ]);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await settle(tester);
      expect(server.requests, hasLength(2));
      expect(find.text('Closed today'), findsOneWidget);
    });

    testWidgets('a new workplace never shows the old one\'s station', (
      tester,
    ) async {
      final second = Completer<http.Response>();
      final server = _Server(
        (r) =>
            r.url.path.contains('AZB-b2') ? second.future : _ok([_publicRow()]),
      );
      Widget at(String id) => WorkFuelSection(
        access: _access({'shifts.view'}, id: id),
        tone: WorkTone.of(null),
      );
      await show(tester, server, at('b1'));
      expect(find.text('Tema Road'), findsOneWidget);

      await tester.pumpWidget(app(server, at('b2')));
      await settle(tester);
      expect(find.text('Tema Road'), findsNothing);
      expect(find.byKey(const ValueKey('stations-loading')), findsOneWidget);

      second.complete(
        _ok([
          _publicRow(id: 's9', extra: {'label': 'Kasoa'}),
        ]),
      );
      await settle(tester);
      expect(find.text('Kasoa'), findsOneWidget);
    });
  });
}
