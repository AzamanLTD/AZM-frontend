// A finger belongs to the account that vouched for it with its own PIN, and to
// no other account on the same phone (owner, 27 Dec 2026: "the biometric on the
// phone can unlock any account").

import 'dart:io';

import 'package:azaman/services/biometric_service.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('azaman/phone');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The fingers the phone knows. The system's mark changes with them.
  var fingers = 'thumb';
  var strong = true;
  var answers = true;
  var turned = true;
  final marks = <String, String>{};

  setUp(() {
    fingers = 'thumb';
    strong = answers = turned = true;
    marks.clear();
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          if (!answers) throw PlatformException(code: 'finger_mark');
          switch (call.method) {
            case 'fingerMark':
              if (!strong) throw PlatformException(code: 'finger_mark');
              return marks[call.arguments as String] = fingers;
            case 'fingerMarkHolds':
              final asked = call.arguments as Map;
              return marks[asked['name']] == fingers &&
                  asked['mark'] == fingers;
            case 'askFinger':
              return turned;
            case 'forgetFingerMark':
              marks.remove(call.arguments);
          }
          return null;
        });
  });

  const ama = PhoneLock(account: 'ama');
  const kofi = PhoneLock(account: 'kofi');

  test('a finger opens nothing until the account allowed it', () async {
    expect(await ama.allowed, isFalse);
    expect(await ama.undecided, isTrue);
    await ama.allow(true);
    expect(await ama.allowed, isTrue);
    expect(await ama.undecided, isFalse);
  });

  test('the finger of one account does not open another', () async {
    await kofi.allow(true); // his own phone
    expect(await ama.allowed, isFalse, reason: 'she signs in on his phone');
    expect(await kofi.allowed, isTrue);
  });

  test('what the old app kept for the whole phone opens nothing', () async {
    SharedPreferences.setMockInitialValues({'az_money_biometrics': true});
    expect(await ama.allowed, isFalse);
  });

  test('on Android the finger has to turn the key', () async {
    await ama.allow(true);
    expect(await ama.ask('Unlock'), isTrue);
    turned = false;
    expect(await ama.ask('Unlock'), isFalse);
  });

  test('a finger added later ends it, and that is said once', () async {
    await ama.allow(true);
    fingers = 'thumb and a stranger';
    expect(await ama.allowed, isFalse);
    expect(await ama.changed, isTrue);
    expect(await ama.changed, isFalse);
    fingers = 'thumb';
    expect(await ama.allowed, isFalse, reason: 'it does not come back');
  });

  test('signing out gives it up', () async {
    await ama.allow(true);
    await PhoneLock.leave('ama');
    expect(await ama.allowed, isFalse);
    expect(marks, isEmpty);
    expect(await ama.undecided, isTrue, reason: 'asked again next time');
  });

  test(
    'a phone that cannot keep it safely says so and opens nothing',
    () async {
      strong = false;
      await expectLater(ama.allow(true), throwsA(isA<PhoneLockFault>()));
      expect(await ama.allowed, isFalse);
    },
  );

  test('no answer from the phone is no, and gives nothing up', () async {
    await ama.allow(true);
    answers = false;
    expect(await ama.allowed, isFalse);
    expect(await ama.changed, isFalse);
    answers = true;
    expect(await ama.allowed, isTrue);
  });

  test('nobody signed in: nothing opens and nothing is kept', () async {
    const nobody = PhoneLock();
    expect(await nobody.allowed, isFalse);
    expect(await nobody.undecided, isFalse);
    await expectLater(nobody.allow(true), throwsA(isA<PhoneLockFault>()));
  });

  test('asking at every payment is chosen by each account', () async {
    await kofi.askEveryPayment(true);
    expect(await ama.everyPayment, isFalse);
    expect(await kofi.everyPayment, isTrue);
  });

  test('both phones end it when a finger is added', () {
    final android = File(
      'android/app/src/main/kotlin/com/azaman/app/FingerMark.kt',
    ).readAsStringSync();
    expect(android, contains('setUserAuthenticationRequired(true)'));
    expect(android, contains('setInvalidatedByBiometricEnrollment(true)'));
    // A weak face must not do: the key has to turn as well.
    expect(android, contains('BiometricPrompt.CryptoObject(cipher)'));
    expect(android, contains('setAllowedAuthenticators(BIOMETRIC_STRONG)'));
    final apple = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(apple, contains('evaluatedPolicyDomainState'));
  });
}
