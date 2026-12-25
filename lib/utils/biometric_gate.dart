// =============================================================================
// AzamanBiometricGate: the last question before money moves
// =============================================================================
//
// Wraps the callback of a slide or a button (send, withdraw, release, confirm
// received). Money that is locked opens the unlock page first, and a person who
// chose "Ask at every payment" in Security is asked once more even while it is
// unlocked. See askBeforePaying in services/money_unlock_flow.dart.
//
// Not proved means [action] never runs. A slide has already reached its end by
// then, so pass an [onCancelled] that resets it.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/services/money_unlock_flow.dart';

class AzamanBiometricGate {
  AzamanBiometricGate._();

  /// True if [action] ran. [reason] is what the phone's own sheet says is being
  /// allowed.
  static Future<bool> run(
    BuildContext context,
    Future<void> Function() action, {
    String? reason,
    VoidCallback? onCancelled,
  }) async {
    if (!await askBeforePaying(context, reason: reason)) {
      onCancelled?.call();
      return false;
    }
    await action();
    return true;
  }

  /// For a callback that cannot wait.
  static void runSync(
    BuildContext context,
    VoidCallback action, {
    String? reason,
    VoidCallback? onCancelled,
  }) {
    run(
      context,
      () async => action(),
      reason: reason,
      onCancelled: onCancelled,
    );
  }
}
