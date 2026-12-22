// Requires the disposable floor server and a preceding portal claim.
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final network = const bool.fromEnvironment('FLOOR_LAB')
      ? http.Client()
      : null;
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (_) async => null,
      );
  test('read a portal claim, release, and claim from Work', () async {
    addTearDown(network!.close);
    var worker = 2;
    final api = ApiClient(
      client: MockClient((request) async {
        final uri = Uri.parse('http://127.0.0.1:53117${request.url.path}');
        expect(uri.path, startsWith('/api/dine-in/floor'));
        expect(request.headers['x-azaman-business'], 'eat-lab');
        final outgoing = http.Request(request.method, uri)
          ..followRedirects = false
          ..headers.addAll({
            'x-azaman-business': 'eat-lab',
            'x-lab-user': '$worker',
            'Content-Type': 'application/json',
          })
          ..bodyBytes = request.bodyBytes;
        return http.Response.fromStream(await network.send(outgoing));
      }),
    );
    final floor = FloorService(api, workplaceId: 'eat-lab');
    for (worker = 2; worker <= 4; worker++) {
      final table = (await floor.floor()).tables.singleWhere(
        (t) => t.tableLabel == 'Table 5',
      );
      if (!table.mine) continue;
      expect((await floor.release(table.tabId)).mine, isFalse);
      var arrivals = 0;
      for (worker = 2; worker <= 4; worker++) {
        final response = await floor.attention();
        arrivals += response.alerts
            .where(
              (a) => a.tabId == table.tabId && a.kind == FloorAlertKind.arrival,
            )
            .length;
      }
      expect(arrivals, 1);
      worker = 4;
      expect((await floor.claim(table.tabId)).mine, isTrue);
      return;
    }
    fail('No portal claim found');
  }, skip: !const bool.fromEnvironment('FLOOR_LAB'));
}
