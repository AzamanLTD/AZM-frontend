// Run on the local mobility fixture with MOBILITY_LAB=true after portal publish.
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _lab = bool.fromEnvironment('MOBILITY_LAB');
const _step = String.fromEnvironment('MOBILITY_STEP');

void main() {
  final network = _lab ? http.Client() : null;
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (_) async => null,
      );
  tearDownAll(() => network?.close());

  final api = ApiClient(
    client: MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, startsWith('/api/marketplace/transit/search'));
      expect(request.headers['x-azaman-business'], isNull);
      final uri = Uri.parse(
        'http://127.0.0.1:53120',
      ).replace(path: request.url.path, query: request.url.query);
      final outgoing = http.Request('GET', uri)
        ..followRedirects = false
        ..headers['x-lab-user'] = '8';
      return http.Response.fromStream(await network!.send(outgoing));
    }),
  );
  final now = DateTime.now().toUtc();
  test(
    'a passenger finds the next departure only with the matching operator',
    () async {
      final service = RideService(api);
      final route = RideQuery(from: 'Accra', to: 'Tamale', day: now);
      final answer = await service.nextDeparture(route);
      expect(answer.departure?.id, 'trip-tamale');
      expect(
        answer.departure?.departureAt.toUtc(),
        DateTime.utc(now.year, now.month, now.day + 1, 16),
      );
      expect(answer.departure?.seats.left, 14);
      final other = await service.nextDeparture(
        RideQuery(
          from: route.from,
          to: route.to,
          day: now,
          businessProfileId: 'ride-lab',
        ),
      );
      expect(other.departure, isNull);
    },
    skip: !_lab || _step != 'published',
  );
}
