// The phone's own lock. A phone that could not ask is never told as somebody
// who said no: that hid, for months, that Android never opened the sheet.

import 'dart:io';

import 'package:azaman/services/biometric_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('plugins.flutter.io/local_auth');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void phone(Future<Object?> Function() answer) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            _channel,
            (call) async => call.method == 'authenticate' ? answer() : null,
          );

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null),
  );

  test('yes is yes and no is no', () async {
    phone(() async => true);
    expect(await BiometricService().authenticate(), isTrue);
    phone(() async => false);
    expect(await BiometricService().authenticate(), isFalse);
  });

  test('a phone that could not ask says why', () async {
    Future<String> said(String code) async {
      phone(() => throw PlatformException(code: code));
      try {
        await BiometricService().authenticate();
      } on PhoneLockFault catch (e) {
        return e.message;
      }
      return 'nothing';
    }

    expect(await said('LockedOut'), contains('Too many tries'));
    expect(await said('NotEnrolled'), contains('No fingerprint or face'));
    expect(await said('no_fragment_activity'), contains('Use your PIN'));
    expect(BiometricService.sheetUp, isTrue, reason: 'closed a moment ago');
  });

  test('Android can open the sheet: a fragment activity, a fitting theme', () {
    final main = Directory('android/app/src/main')
        .listSync(recursive: true)
        .whereType<File>()
        .firstWhere((f) => f.path.endsWith('MainActivity.kt'))
        .readAsStringSync();
    expect(main, contains('class MainActivity : FlutterFragmentActivity()'));
    for (final folder in ['values', 'values-night']) {
      expect(
        File('android/app/src/main/res/$folder/styles.xml').readAsStringSync(),
        matches(RegExp('name="NormalTheme" parent="Theme.AppCompat')),
      );
    }
  });
}
