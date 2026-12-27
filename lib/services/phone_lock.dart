// The phone's own lock: its fingerprint, its face, and its passcode. The pages
// that ask for it go through [phoneLockProvider], so tests can give their own.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/biometric_service.dart';
import 'package:azaman/services/finger_owner.dart';

export 'package:azaman/services/biometric_service.dart' show PhoneLockFault;

class PhoneLock {
  const PhoneLock({this.account, this.owner = const FingerOwner()});

  /// Whose money it is. Without one no finger opens anything.
  final String? account;
  final FingerOwner owner;

  /// The phone can ask: a finger, a face or its passcode is set up.
  Future<bool> get ready => BiometricService().isDeviceSecure;

  /// A finger or a face is set up on the phone.
  Future<bool> get hasFinger => BiometricService().isAvailable;

  /// The person let the fingers and faces of this phone open their money, with
  /// their own PIN, and none was added since.
  Future<bool> get allowed async =>
      account != null && await owner.holds(account!);

  /// Only after the account's PIN: see services/finger_owner.dart.
  Future<void> allow(bool value) async {
    final who = account;
    if (who == null) {
      throw const PhoneLockFault('Sign in first, then try again.');
    }
    await (value ? owner.bind(who) : owner.release(who));
    await (await SharedPreferences.getInstance()).setBool(_said(who), true);
  }

  /// True once after the phone's fingers or faces changed.
  Future<bool> get changed async {
    final who = account;
    if (who == null || !await owner.tookBack(who)) return false;
    // Theirs may be the new one, so they are asked again after the PIN.
    await (await SharedPreferences.getInstance()).remove(_said(who));
    return true;
  }

  /// Whether to ask, once, if a finger or a face should open their money too.
  Future<bool> get undecided async {
    final who = account;
    if (who == null || await owner.holds(who)) return false;
    return !((await SharedPreferences.getInstance()).getBool(_said(who)) ??
        false);
  }

  Future<void> notNow() async {
    if (account case final who?) {
      await (await SharedPreferences.getInstance()).setBool(_said(who), true);
    }
  }

  /// The account leaves this phone, and what it allowed leaves with it.
  static Future<void> leave(
    String account, {
    FingerOwner owner = const FingerOwner(),
  }) async {
    try {
      await owner.release(account);
      await (await SharedPreferences.getInstance()).remove(_said(account));
    } catch (_) {
      // The phone's storage did not answer. It is tied to this account all the
      // same and opens no other.
    }
  }

  static String _said(String account) => 'az_finger_answered.$account';

  /// The person wants to be asked at every payment.
  Future<bool> get everyPayment => BiometricService().asksEveryPayment(account);

  Future<void> askEveryPayment(bool value) =>
      BiometricService().setAsksEveryPayment(account, value);

  /// True only when the phone says it was them. With [passcode] its own
  /// passcode will do too. Throws a [PhoneLockFault] when it could not ask.
  Future<bool> ask(String reason, {bool passcode = false}) async {
    final who = account;
    return BiometricService().authenticate(
      reason: reason,
      passcode: passcode,
      by: !passcode && who != null && await owner.holds(who)
          ? owner.asker(who, reason)
          : null,
    );
  }
}

final phoneLockProvider = Provider<PhoneLock>(
  (ref) => PhoneLock(
    account: ref.watch(authProvider.select((auth) => auth.user?.id)),
  ),
);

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
