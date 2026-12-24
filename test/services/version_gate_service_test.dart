import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:azaman/config.dart';
import 'package:azaman/services/version_gate_service.dart';

/// A server that answers only where the real one does (src/routes/health.js):
/// GET /health at the root. Anything under /api is a 404.
VersionGateService _service(String? minVersion) => VersionGateService(
  client: MockClient((request) async {
    if (request.method != 'GET' || request.url.path != '/health') {
      return http.Response('{"message":"Not found"}', 404);
    }
    return http.Response(
      jsonEncode({
        'status': 'healthy',
        'versionGate': {
          'minVersion': minVersion,
          'updateUrl': 'https://azaman.tech/app',
          'message': 'Please update.',
        },
      }),
      200,
    );
  }),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('asks the server root', () {
    expect(
      VersionGateService.healthUri.toString(),
      '${AppConfig.baseUrl}/health',
    );
    expect(VersionGateService.healthUri.path, isNot(contains('/api')));
  });

  test('an old version is stopped, with the server\'s words', () async {
    final result = await _service('2.0.0').check('1.9.9');
    expect(result.updateRequired, isTrue);
    expect(result.minVersion, '2.0.0');
    expect(result.updateUrl, 'https://azaman.tech/app');
    expect(result.message, 'Please update.');
  });

  test('the current version and an unset minimum pass', () async {
    expect((await _service('2.0.0').check('2.0.0')).updateRequired, isFalse);
    expect((await _service(null).check('1.0.0')).updateRequired, isFalse);
  });

  test('a server that cannot answer never locks anyone out', () async {
    final down = VersionGateService(
      client: MockClient((_) async => throw http.ClientException('off')),
    );
    expect((await down.check('0.0.1')).updateRequired, isFalse);
  });

  test('compares the version the store installed', () async {
    PackageInfo.setMockInitialValues(
      appName: 'Azaman',
      packageName: 'app',
      version: '1.2.3',
      buildNumber: '7',
      buildSignature: '',
    );
    expect(await VersionGateService.installedVersion(), '1.2.3');
    expect((await _service('1.2.4').check()).updateRequired, isTrue);
    expect((await _service('1.2.3').check()).updateRequired, isFalse);
  });
}
