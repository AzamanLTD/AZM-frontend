import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/client_telemetry.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const enabled = bool.fromEnvironment('OPERATIONS_LAB');
  final network = enabled ? http.Client() : null;
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDownAll(() => network?.close());

  testWidgets('send a real counter batch to the local operations lab', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'lab-device'});
    int? status;
    final api = ApiClient(
      client: MockClient((request) async {
        final url = Uri.parse(
          'http://127.0.0.1:53135',
        ).replace(path: request.url.path);
        final response = await network!.post(
          url,
          headers: request.headers,
          body: request.bodyBytes,
        );
        status = response.statusCode;
        return response;
      }),
    );
    Map<String, dynamic>? batch;
    final telemetry = ClientTelemetry(
      session: () => 'device',
      send: (body, current) async {
        if (current()) batch = body;
      },
    );
    addTearDown(telemetry.dispose);
    telemetry.record(TelemetryCount.frames, 240);
    telemetry.record(TelemetryCount.slowFrames, 7);
    telemetry.record(TelemetryCount.assistantOpened, 3);
    telemetry.record(TelemetryCount.assistantSuggested, 2);
    telemetry.record(TelemetryCount.assistantAccepted);
    telemetry.record(TelemetryCount.assistantFailed);
    await tester.pump(ClientTelemetry.interval);
    expect(batch, isNotNull);
    await tester.runAsync(
      () => api.postOnce('/telemetry/client', batch!, stillWanted: () => true),
    );
    expect(status, 204);
  }, skip: !enabled);
}
