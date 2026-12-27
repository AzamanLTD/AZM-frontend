// AZAMAN — LOCKING MONEY AGAIN
//
// Money unlocks for as long as the person is here. When they leave the app it
// locks, at once unless they chose a little longer in Security
// (services/money_open_time.dart). Coming back asks nothing: the person taps
// the launcher when they want their money.
//
// The phone's own sheet (fingerprint, passcode) can move the app to the
// background for a moment. That is not leaving.
//
// Signing out, or another person taking over the phone, locks at once: access
// belongs to one person, never to the process.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/biometric_service.dart';
import 'package:azaman/services/money_open_time.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/services/retired_locks.dart';

/// The identity an unlock belongs to. `out` is a signed-out device.
@visibleForTesting
String moneyAccessIdentityKey(AuthProvider auth) =>
    auth.isAuthenticated ? (auth.user?.id ?? 'unknown') : 'out';

/// A changed identity always relocks. Deliberately pure so the rule is testable
/// without a live session.
@visibleForTesting
bool identityChangeRequiresRelock(String? previous, String current) =>
    previous != null && previous != current;

class MoneyLockLifecycleGuard extends ConsumerStatefulWidget {
  const MoneyLockLifecycleGuard({
    super.key,
    required this.child,
    this.now = DateTime.now,
    this.phoneSheetUp = _phoneSheetUp,
  });

  final Widget child;

  /// Test seams.
  final DateTime Function() now;
  final bool Function() phoneSheetUp;

  static bool _phoneSheetUp() => BiometricService.sheetUp;

  @override
  ConsumerState<MoneyLockLifecycleGuard> createState() =>
      _MoneyLockLifecycleGuardState();
}

class _MoneyLockLifecycleGuardState
    extends ConsumerState<MoneyLockLifecycleGuard>
    with WidgetsBindingObserver {
  /// The identity the current unlock belongs to, so a change can be detected.
  String? _identityKey;

  DateTime? _leftAt;

  /// How long this absence may last. Null while the app is in front.
  Duration? _allowed;
  Timer? _locksAt;

  /// The longest the phone's own sheet excuses being away.
  static const _sheetTime = Duration(minutes: 2);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _identityKey = moneyAccessIdentityKey(ref.read(authProvider));
    // Follows the account from the start, so it is known when the app is left.
    ref.listenManual(moneyOpenTimeProvider, (_, _) {});
    unawaited(cleanRetiredLocks());
  }

  @override
  void dispose() {
    _locksAt?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _lock() => ref.read(moneyAccessProvider).lock();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused ||
          AppLifecycleState.hidden ||
          AppLifecycleState.detached:
        // Coming back passes through hidden too.
        _leftAt == null ? _left() : _lookAtTime();
      case AppLifecycleState.inactive:
        // A call banner or the notification shade is not leaving, but on the
        // way back this is the last moment before the page is seen.
        _lookAtTime();
      case AppLifecycleState.resumed:
        _lookAtTime();
        _back();
    }
  }

  void _left() {
    final access = ref.read(moneyAccessProvider);
    // Nothing is open while the unlock page asks.
    if (access.isAuthenticating) return;
    final allowed = widget.phoneSheetUp()
        ? _sheetTime
        : ref.read(moneyOpenTimeProvider);
    if (allowed == Duration.zero) return access.lock();
    _leftAt = widget.now();
    _allowed = allowed;
    // The phone may stop this before it fires, so the time is looked at again
    // on the way back.
    _locksAt = Timer(allowed, _lock);
  }

  void _lookAtTime() {
    final at = _leftAt;
    final allowed = _allowed;
    if (at == null || allowed == null) return;
    final away = widget.now().difference(at);
    // A clock that went backwards cannot say how long it was.
    if (away.isNegative || away >= allowed) _lock();
  }

  void _back() {
    _locksAt?.cancel();
    _locksAt = null;
    _leftAt = null;
    _allowed = null;
  }

  /// Signing out or switching member relocks at once: access is never carried
  /// across an identity boundary.
  void _syncIdentity(AuthProvider auth) {
    final key = moneyAccessIdentityKey(auth);
    final before = _identityKey;
    final relock = identityChangeRequiresRelock(before, key);
    // Not while it is only not known who it is.
    if (relock && key != 'unknown' && before != 'out' && before != 'unknown') {
      unawaited(PhoneLock.leave(before!));
    }
    _identityKey = key;
    if (relock) _lock();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthProvider>(
      authProvider,
      (previous, next) => _syncIdentity(next),
    );
    return widget.child;
  }
}
