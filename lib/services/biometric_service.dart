import 'package:flutter/services.dart';
import 'package:local_auth/error_codes.dart' as codes;
import 'package:local_auth/local_auth.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The phone could not ask. Not the same as somebody who said no, and [message]
/// tells the person what to do.
class PhoneLockFault implements Exception {
  const PhoneLockFault(this.message);

  final String message;

  @override
  String toString() => message;
}

class BiometricService {
  static final BiometricService _instance = BiometricService._internal();
  factory BiometricService() => _instance;
  BiometricService._internal();

  final LocalAuthentication _auth = LocalAuthentication();

  /// True if the device supports biometric checks.
  ///
  /// Phase H3 review-pass tightening: previously this returned
  /// `canCheckBiometrics || isDeviceSupported()`, which admits passcode-only
  /// devices (no enrolled fingerprint or face). The settings card titled
  /// "Biometric on financial actions" was therefore enabled on devices that
  /// had no biometrics at all, which is misleading. We now require
  /// a finger or a face to be enrolled. `canCheckBiometrics` is not enough: on
  /// Android it only says that the phone has a sensor.
  Future<bool> get isAvailable async {
    try {
      return await _auth.canCheckBiometrics &&
          (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (e) {
      return false;
    }
  }

  /// The phone has a lock of its own: a finger, a face or a passcode.
  Future<bool> get isDeviceSecure async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  static int _open = 0;
  static DateTime? _closedAt;

  /// The phone's own sheet is up, or closed a moment ago. It moves the app to
  /// the background, and that is not the person leaving.
  static bool get sheetUp {
    if (_open > 0) return true;
    final closed = _closedAt;
    if (closed == null) return false;
    return DateTime.now().difference(closed).abs() <
        const Duration(milliseconds: 600);
  }

  static const _everyPaymentKey = 'biometric_lock_enabled';

  /// The person wants to be asked again at each payment, even while money is
  /// unlocked. Off until they turn it on, for each account of its own. What was
  /// chosen for the whole phone before that counts until they choose again.
  Future<bool> asksEveryPayment(String? account) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('$_everyPaymentKey.$account') ??
        prefs.getBool(_everyPaymentKey) ??
        false;
  }

  Future<void> setAsksEveryPayment(String? account, bool on) async =>
      (await SharedPreferences.getInstance()).setBool(
        '$_everyPaymentKey.$account',
        on,
      );

  /// Show the system biometric prompt with an action-specific reason.
  ///
  /// [reason] is shown to the user inside the system dialog. It should
  /// answer "what am I authorising?" — e.g. "Authenticate to release crypto"
  /// or "Authenticate to send mobile money". Defaults to a generic app-unlock
  /// string when no reason is supplied.
  ///
  /// Phase H3: previously this hard-coded the reason. Every callsite was
  /// passing tailored copy that never reached `local_auth`, defeating the
  /// purpose of the per-action prompt as a security signal ("don't approve,
  /// you didn't ask to send money").
  ///
  /// Options notes:
  ///  - [passcode] — whether the phone's own passcode will do as well as a
  ///    finger or a face.
  ///  - `stickyAuth: true` — high-stakes financial confirms shouldn't
  ///    silently cancel if a notification briefly backgrounds the app.
  ///    With sticky auth the prompt resumes when the user returns instead
  ///    of throwing them back to the slide-to-confirm with no feedback.
  ///  - `sensorOnly` was removed in `local_auth` 2.3+; the `useErrorDialogs`
  ///    default (true) gives the same UX the legacy flag was meant to gate.
  ///
  /// False means the person said no or was not known. A phone that could not
  /// ask at all throws a [PhoneLockFault]: said as a no, a fault of ours would
  /// never be found.
  ///
  /// [by] asks in another way than `local_auth`, with the same answers.
  Future<bool> authenticate({
    String? reason,
    bool passcode = true,
    Future<bool> Function()? by,
  }) async {
    _open++;
    try {
      if (by != null) return await by();
      return await _auth.authenticate(
        localizedReason: reason ?? 'Authenticate to access Azaman',
        options: AuthenticationOptions(
          biometricOnly: !passcode,
          stickyAuth: true,
        ),
      );
    } on PlatformException catch (e, stack) {
      throw switch (e.code) {
        codes.lockedOut || codes.permanentlyLockedOut => const PhoneLockFault(
          'Too many tries. Lock your phone, open it with its own code, then '
          'try here again.',
        ),
        codes.notEnrolled ||
        codes.passcodeNotSet ||
        codes.notAvailable => const PhoneLockFault(
          'No fingerprint or face is set up on this phone. Add one in the '
          'phone\'s settings first.',
        ),
        _ => await _ours(e, stack),
      };
    } finally {
      _open--;
      _closedAt = DateTime.now();
    }
  }

  /// Something is wrong with the app itself: told to us, and said plainly.
  Future<PhoneLockFault> _ours(PlatformException e, StackTrace stack) async {
    try {
      await Sentry.captureException(e, stackTrace: stack);
    } catch (_) {
      // Reporting never stands in the way.
    }
    return const PhoneLockFault(
      'Your phone\'s fingerprint did not answer. Use your PIN for now.',
    );
  }
}
