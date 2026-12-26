// The phone's own lock: its fingerprint, its face, and its passcode. The pages
// that ask for it go through [phoneLockProvider], so tests can give their own.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/biometric_service.dart';

export 'package:azaman/services/biometric_service.dart' show PhoneLockFault;

class PhoneLock {
  const PhoneLock();

  /// The phone can ask: a finger, a face or its passcode is set up.
  Future<bool> get ready => BiometricService().isDeviceSecure;

  /// A finger or a face is set up on the phone.
  Future<bool> get hasFinger => BiometricService().isAvailable;

  /// The person lets a finger or a face open their money.
  Future<bool> get allowed => BiometricService().opensMoney;

  Future<void> allow(bool value) => BiometricService().setOpensMoney(value);

  /// The person wants to be asked at every payment.
  Future<bool> get everyPayment => BiometricService().asksEveryPayment;

  Future<void> askEveryPayment(bool value) =>
      BiometricService().setAsksEveryPayment(value);

  /// True only when the phone says it was them. With [passcode] its own
  /// passcode will do too. Throws a [PhoneLockFault] when it could not ask.
  Future<bool> ask(String reason, {bool passcode = false}) =>
      BiometricService().authenticate(reason: reason, passcode: passcode);
}

final phoneLockProvider = Provider<PhoneLock>((ref) => const PhoneLock());

/// Whether a finger or a face can be used here, whether it opens money, and
/// whether every payment asks again.
final phoneLockChoiceProvider =
    FutureProvider.autoDispose<
      ({bool possible, bool allowed, bool everyPayment})
    >((ref) async {
      final phone = ref.watch(phoneLockProvider);
      return (
        possible: await phone.hasFinger,
        allowed: await phone.allowed,
        everyPayment: await phone.everyPayment,
      );
    });
