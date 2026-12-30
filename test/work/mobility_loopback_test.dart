// Requires the disposable mobility server and the preceding portal step.
// MOBILITY_STEP is published or finished.
import 'dart:convert';

import 'package:azaman/marketplace/fuel/fuel_request_api.dart';
import 'package:azaman/models/employee_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import 'package:azaman/work/ride/my_journeys.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _lab = bool.fromEnvironment('MOBILITY_LAB');
const _step = String.fromEnvironment('MOBILITY_STEP');
const _origin = 'http://127.0.0.1:53120';
const _fuel = bool.fromEnvironment('FUEL_HANDOFF');
const _motorist = 8;
const _driver = 3;
const _colleague = 4;
const _stationOwner = 5;
const _attendant = 6;

void main() {
  // Before the test binding replaces the HTTP client.
  final network = _lab ? http.Client() : null;
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (_) async => null,
      );
  tearDownAll(() => network?.close());

  var user = _driver;
  final submittedIds = <String>[];
  String? acceptedId;
  final api = ApiClient(
    client: MockClient((request) async {
      final uri = Uri.parse(_origin).replace(
        path: request.url.path,
        query: request.url.hasQuery ? request.url.query : null,
      );
      final workplace = request.headers['x-azaman-business'];
      final createFuel =
          _fuel &&
          uri.path == '/api/business/fuel-requests' &&
          request.method == 'POST';
      final currentFuel =
          _fuel &&
          uri.path == '/api/business/fuel-requests/current' &&
          request.method == 'GET';
      final outgoing = http.Request(request.method, uri)
        ..followRedirects = false
        ..headers.addAll({
          'Content-Type': 'application/json',
          // The published stations are read without signing in.
          if (createFuel || currentFuel) 'x-lab-user': '$_motorist',
          if (workplace != null) ...{
            'x-azaman-business': workplace,
            'x-lab-user': '$user',
          },
        })
        ..bodyBytes = request.bodyBytes;
      final response = await http.Response.fromStream(
        await network!.send(outgoing),
      );
      if (createFuel) {
        submittedIds.add(
          (jsonDecode(request.body) as Map)['requestId'] as String,
        );
        if (submittedIds.length == 1 && response.statusCode ~/ 100 == 2) {
          // Discard the reply only after the write actually succeeded.
          acceptedId = jsonDecode(response.body)['request']['id'] as String;
          return http.Response('', 504);
        }
      }
      return response;
    }),
  );

  Future<BusinessEmployee> employee(String workplace) async {
    final response = await api.get(
      '/business-os/employees/me',
      headers: workplaceHeaders(workplace),
    );
    return BusinessEmployee.fromJson(
      (jsonDecode(response.body) as Map<String, dynamic>)['employee']
          as Map<String, dynamic>,
    );
  }

  /// What the Work dashboard loads for this person at this workplace.
  Future<List<DriverJourney>> journeys(int who, String workplace) async {
    user = who;
    final me = await employee(workplace);
    expect(drivesAt(me, workplace), isTrue);
    final container = ProviderContainer(
      overrides: [apiClientProvider.overrideWithValue(api)],
    );
    addTearDown(container.dispose);
    final job = (businessId: workplace, employeeId: me.id);
    final kept = container.listen(driverJourneysProvider(job), (_, _) {});
    addTearDown(kept.close);
    return container.read(driverJourneysProvider(job).future);
  }

  Future<List<StationDetails>> stations(int who, {required bool manage}) {
    user = who;
    return StationReader(
      api,
    ).read((businessId: 'fuel-lab', bizId: 'BIZ-FUEL-LAB', manage: manage));
  }

  final fuelApi = FuelRequestApi(api, userId: '$_motorist');
  tearDownAll(fuelApi.close);

  test(
    'fuel handoff retries one confirmed request after losing the response',
    () async {
      expect(await fuelApi.current(), isNull);
      Future<FuelRequest> submit() => fuelApi.create(
        businessProfileId: 'fuel-lab',
        locationId: 'station-tema',
        grade: 'PETROL',
        amountGhs: '85.50',
      );
      await expectLater(
        submit(),
        throwsA(
          isA<FuelRequestError>().having(
            (error) => error.uncertain,
            'uncertain',
            isTrue,
          ),
        ),
      );
      expect(acceptedId, isNotNull);
      final result = await submit();
      expect(submittedIds, hasLength(2));
      expect(submittedIds.last, submittedIds.first);
      expect(result.id, acceptedId);
      expect(result.isPending, isTrue);
      final current = await fuelApi.current();
      expect(current?.id, acceptedId);
      expect(current?.reference, result.reference);
      expect(current?.amountGhs, '85.50');
      expect(current?.status, 'PENDING');
      expect(current?.acknowledgedAt, isNull);
      debugPrint('Fuel handoff verified');
    },
    skip: !_lab || !_fuel || _step != 'published',
  );

  test('fuel handoff drops an expired request on the next read', () async {
    expect(await fuelApi.current(), isNull);
    debugPrint('Fuel handoff verified');
  }, skip: !_lab || !_fuel || _step != 'finished');

  final now = DateTime.now().toUtc();
  final noon = DateTime.utc(now.year, now.month, now.day, 12);
  final weekday = kStationDays[now.weekday - 1];

  test('an overnight opening survives a fresh read after midnight', () async {
    for (final manage in [false, true]) {
      final station = (await stations(
        manage ? _stationOwner : _attendant,
        manage: manage,
      )).first;
      expect(station.specialDays, isEmpty);
      expect(
        station.statusAt(DateTime.utc(now.year, now.month, now.day, 1)).open,
        true,
      );
      expect(
        station.statusAt(DateTime.utc(now.year, now.month, now.day, 2)).open,
        false,
      );
    }
  }, skip: !_lab || _step != 'overnight');

  test('the driver sees the journey the portal assigned', () async {
    final journey = (await journeys(_driver, 'ride-lab')).single;
    expect(journey.route, 'Accra - Kumasi');
    expect(journey.plate, 'GR 100-26');
    expect(journey.status, 'Scheduled');
    expect(journey.datedOnly, isFalse);
    expect(journey.departure.isUtc, isTrue);
    expect(journey.departure.hour, 23);
    expect(
      journey.arrival!.difference(journey.departure),
      const Duration(hours: 4),
    );
    final elsewhere = await journeys(_driver, 'ride-other');
    expect(elsewhere.single.route, 'Accra - Tamale');
    expect(await journeys(_colleague, 'ride-lab'), isEmpty);
  }, skip: !_lab || _step != 'published');

  test('the attendant sees the station closed today', () async {
    final station = (await stations(_attendant, manage: false)).single;
    expect(station.place.label, 'Tema Road');
    expect(station.usual(weekday).text, '05:30 to 21:15');
    expect(station.specialDays!.single.hours.closed, isTrue);
    expect(station.statusAt(noon), (open: false, text: 'Closed today'));
    await expectLater(
      stations(_attendant, manage: true),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'statusCode', 403),
      ),
    );
    final all = await stations(_stationOwner, manage: true);
    expect(all.map((s) => s.place.label), ['Tema Road', 'Old depot']);
    expect(all.first.statusAt(noon), (open: false, text: 'Closed today'));
    expect(all.last.place.isActive, isFalse);
    expect(all.last.specialDays, isNull);
  }, skip: !_lab || _step != 'published');

  test('a completed journey leaves the driver', () async {
    expect(await journeys(_driver, 'ride-lab'), isEmpty);
    final elsewhere = await journeys(_driver, 'ride-other');
    expect(elsewhere.single.route, 'Accra - Tamale');
  }, skip: !_lab || _step != 'finished');

  test('the saved hours return when the holiday is removed', () async {
    final station = (await stations(_attendant, manage: false)).single;
    expect(station.specialDays, isEmpty);
    expect(station.statusAt(noon), (
      open: true,
      text: 'Open now, closes 21:15',
    ));
  }, skip: !_lab || _step != 'finished');
}
