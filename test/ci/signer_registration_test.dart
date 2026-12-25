// Each Android build says whether Firebase knows its certificate, because a
// certificate it does not know makes Google sign-in fail without a word.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _script = 'tool/ci/report_signer_registration.py';
const _sha1 = '00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33';

bool _hasPython() {
  try {
    return Process.runSync('python3', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('signer'));
  tearDown(() => tmp.deleteSync(recursive: true));

  ProcessResult report({
    String package = 'com.azaman.app',
    String hash = '00112233445566778899aabbccddeeff00112233',
  }) {
    final file = File('${tmp.path}/google-services.json')
      ..writeAsStringSync(
        jsonEncode({
          'client': [
            {
              'oauth_client': [
                {
                  'client_type': 1,
                  'android_info': {
                    'package_name': package,
                    'certificate_hash': hash,
                  },
                },
                {'client_type': 3, 'client_id': 'web-1'},
              ],
              'api_key': [
                {'current_key': 'AIzaFAKEKEYFORCONTRACTTESTONLY0000000000'},
              ],
            },
          ],
        }),
      );
    return Process.runSync('python3', [
      _script,
      '--file',
      file.path,
      '--sha1',
      _sha1,
    ]);
  }

  group('the report', () {
    test('knows a registered certificate, however it is written', () {
      final result = report();
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('is registered in Firebase'));
    });

    test('says so when it is missing or belongs to another app', () {
      for (final result in [
        report(hash: 'ffff'),
        report(package: 'com.example.azaman'),
      ]) {
        expect(result.exitCode, 0, reason: 'it reports, it does not fail');
        expect(result.stdout, contains('will probably not work'));
        expect(result.stdout, contains(_sha1));
        expect(result.stdout, isNot(contains('AIza')));
      }
    });
  }, skip: _hasPython() ? false : 'python3 is unavailable in this environment');

  test('every APK that is handed out is checked', () {
    int uses(String workflow) =>
        _script.allMatches(File(workflow).readAsStringSync()).length;
    expect(uses('.github/workflows/android-integration.yml'), 2);
    expect(uses('.github/workflows/android-prod-smoke.yml'), 1);
  });
}
