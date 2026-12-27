// =============================================================================
// AZAMAN — ASKING FOR MONEY
//
// The launcher opens the financial half of the app. Everything financial or
// important that is reached without it asks here first. There is one page for
// all of them (widgets/security/money_unlock_page.dart):
//
//   askForMoney     money is unlocked already, or the page unlocks it now
//   askIfItIsYou    always asks, whether money is unlocked or not
//   askBeforePaying askForMoney, and once more for people who chose to be asked
//                   at every payment
//
// All three answer true only when the person proved it was them. Nothing social
// calls any of them, and neither does opening the app.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/router/back_aware_route.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/security/money_unlock_page.dart';

/// The gateway the app uses. Tests override this provider; demo builds get a
/// demo gateway that can never appear in production.
final appUnlockGatewayProvider = Provider<AppUnlockGateway>((ref) {
  if (AppConfig.demoMode && !AppConfig.isProduction) {
    // A demo BUILD is not a demo MEMBER. The seeded demo identity is the only
    // one whose PIN 1234 is a stand-in for a real unlock; an ordinary account
    // signed into a demo build must go through the real gateway, or the demo
    // PIN would be a master key for anyone who tested in that build.
    final userId = ref.watch(currentUserProvider).value?.id.toString();
    if (userId == DemoSeedData.demoUserId) return DemoAppUnlockGateway();
  }
  return HttpAppUnlockGateway(ref.watch(apiClientProvider));
});

/// Opens the page over everything, and waits until it has left again so that
/// what follows is seen.
Future<bool> _openPage(
  BuildContext context,
  Widget Function(BuildContext context) page,
) async {
  final still =
      azReducedMotion(context) ||
      ProviderScope.containerOf(
            context,
            listen: false,
          ).read(azTierControllerProvider).override ==
          AzTierOverride.still;
  final route = AzPageRoute<bool>(
    fullscreenDialog: true,
    settings: const RouteSettings(name: 'unlock'),
    transitionDuration: still ? Duration.zero : MotionTokens.standard,
    reverseTransitionDuration: still ? Duration.zero : MotionTokens.standard,
    pageBuilder: (context, _, _) => page(context),
    transitionsBuilder: (_, animation, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).chain(CurveTween(curve: MotionTokens.enter)).animate(animation),
      child: child,
    ),
  );
  final proved = await Navigator.of(context, rootNavigator: true).push(route);
  await route.completed;
  return proved ?? false;
}

/// True when money is unlocked, or was unlocked by the person just now.
Future<bool> askForMoney(BuildContext context) async {
  final access = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(moneyAccessProvider);
  if (access.canViewMoney) return true;
  if (access.isAuthenticating) return false; // one page at a time
  final attempt = access.beginUnlock();
  var proved = false;
  try {
    proved = await _openPage(
      context,
      (context) => MoneyUnlockPage(
        onProved: () => Navigator.of(context).pop(true),
        onClose: () => Navigator.of(context).pop(false),
      ),
    );
  } finally {
    // Settled whatever became of the caller: an attempt left open would keep
    // the launcher from ever asking again.
    proved ? access.finishUnlock(attempt) : access.cancelUnlock(attempt);
  }
  return access.canViewMoney;
}

/// Asks even when money is unlocked, for a change that must not be made by
/// somebody who was handed an open phone. With [pinOnly] no finger will do: it
/// is what a finger is vouched for with.
Future<bool> askIfItIsYou(
  BuildContext context, {
  required String title,
  required String reason,
  bool pinOnly = false,
}) => _openPage(
  context,
  (context) => MoneyUnlockPage(
    title: title,
    reason: reason,
    pinOnly: pinOnly,
    onProved: () => Navigator.of(context).pop(true),
    onClose: () => Navigator.of(context).pop(false),
  ),
);

/// Before money moves, or before saying that it arrived.
Future<bool> askBeforePaying(BuildContext context, {String? reason}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (!container.read(moneyAccessProvider).canViewMoney) {
    return askForMoney(context);
  }
  var everyTime = false;
  try {
    everyTime = await container.read(phoneLockProvider).everyPayment;
  } catch (_) {
    // Storage did not answer. Money is unlocked, which is what is required.
  }
  if (!everyTime) return true;
  if (!context.mounted) return false;
  return askIfItIsYou(
    context,
    title: 'Confirm it is you',
    reason: reason ?? 'Confirm this payment',
  );
}

/// Demo builds only (never production): one known PIN so the flow is walkable
/// without a backend. The page labels it as a demo PIN.
///
/// The demo member has the published PIN unless Developer options starts the
/// session as a brand-new member with none ([DemoState.unlockPin] is null); the
/// unlock page then walks the PIN creation and the PIN lives in the session.
class DemoAppUnlockGateway implements AppUnlockGateway, PinCreationGateway {
  DemoAppUnlockGateway({String? demoPin}) : _fixedPin = demoPin;

  /// A PIN fixed by a test; null means "the session's PIN".
  final String? _fixedPin;

  String? get _pin => _fixedPin ?? DemoState.instance.unlockPin;

  @override
  Future<void> createPin(String pin) async {
    if (_pin != null) throw const AppUnlockRefusal('PIN_CURRENT_REQUIRED');
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      throw const AppUnlockRefusal('PIN_FORMAT_INVALID');
    }
    DemoState.instance.unlockPin = pin;
  }

  @override
  Future<AppUnlockCapabilities> capabilities() async => AppUnlockCapabilities(
    pinConfigured: _pin != null,
    authenticatorConfigured: false,
    phoneVerified: false,
  );

  @override
  Future<void> verifyPin(String pin) async {
    final current = _pin;
    if (current == null) throw const AppUnlockRefusal('PIN_NOT_CONFIGURED');
    if (pin == current) return;
    throw const AppUnlockRefusal('PIN_INVALID', attemptsLeft: 4);
  }

  @override
  Future<void> verifyTotp(String token) async =>
      throw const AppUnlockRefusal('TOTP_NOT_CONFIGURED');
}
