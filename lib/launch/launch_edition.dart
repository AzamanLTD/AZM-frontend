// =============================================================================
// AZAMAN — THE LAUNCH EDITION SWITCH
//
// Plan part C.3: at launch Azaman does not hold customers' money, so the
// features that need a licence wait. This file is the ONE place that decides
// whether the app is in that edition, and which screens it covers.
//
// Resolution order, first match wins:
//   1. a server value, when the backend serves one. It does not today (the
//      launch-edition setting is still to be built, see
//      AZM-Planning/design-notes/2026-12-14_waitlist-backend-needs.md), so
//      [launchEditionServerProvider] is null and the hook is ready for it;
//   2. the tester override in Labs ("Full edition preview"), honoured only in
//      builds that are NOT production, so a customer can never switch it off;
//   3. the build default, [LaunchEdition.buildDefault]: true unless the app
//      was compiled with `--dart-define=LAUNCH_EDITION=false`.
//
// The feature code is untouched and stays in the app. Switching the edition
// off brings every screen back exactly as it was.
//
// The switch only decides what the PHONE shows. It never opens a money action:
// the server and the existing capability checks still decide that.
// =============================================================================

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';

/// A feature that waits at launch.
enum LaunchFeature {
  save('save', 'Save'),
  susu('susu', 'Susu'),
  bills('bills', 'Bills'),
  send('send', 'Send and request in chat'),
  walletTools('wallet-tools', 'Wallet tools');

  const LaunchFeature(this.id, this.title);

  /// Stable id used in the `/coming-soon/:feature` address and in the
  /// early-access sign-up.
  final String id;

  /// The plain name shown on the locked screen and in the early-access sheet.
  final String title;

  static LaunchFeature? byId(String? id) {
    for (final f in values) {
      if (f.id == id) return f;
    }
    return null;
  }
}

/// Which waiting feature an app address belongs to, or null when it is not one.
///
/// Matches on the path only (never the query), so a link such as
/// `/deposit?amount=10` is covered. Comparing whole segments means `/savings`
/// does not swallow an unrelated `/savings-tips`.
LaunchFeature? launchFeatureForPath(String path) {
  final segments = Uri.parse(path).pathSegments;
  if (segments.isEmpty) return null;
  switch (segments.first) {
    case 'savings':
    case 'round-up':
    case 'vault':
      return LaunchFeature.save;
    case 'susu':
    case 'proof-of-residency':
      return LaunchFeature.susu;
    case 'bills':
      return LaunchFeature.bills;
    case 'send':
    case 'payment-requests':
    case 'request':
      return LaunchFeature.send;
    case 'deposit':
    case 'withdraw':
    case 'convert':
    case 'receive':
    case 'card-transfer':
      return LaunchFeature.walletTools;
  }
  return null;
}

/// Static facts and the mirror the GoRouter redirect reads.
///
/// The router lives outside Riverpod, so (like `AuthGuard`) it reads a plain
/// flag. The app root keeps it in step with [launchEditionProvider].
abstract final class LaunchEdition {
  /// What the build says when nothing else does.
  static const bool buildDefault = bool.fromEnvironment(
    'LAUNCH_EDITION',
    defaultValue: true,
  );

  /// Mirror of [launchEditionProvider] for the router. Starts at the build
  /// default so a link opened during start-up is already covered.
  static bool active = buildDefault;
}

/// The server's launch-edition setting: true, false, or null while the server
/// does not serve one. Nothing writes it yet.
final launchEditionServerProvider = StateProvider<bool?>((ref) => null);

/// True while the app is in the launch edition: the waiting features show
/// the breakable glass instead of opening.
final launchEditionProvider = Provider<bool>((ref) {
  final server = ref.watch(launchEditionServerProvider);
  if (server != null) return server;
  final previewFull =
      !AppConfig.isProduction &&
      ref.watch(labEnabledProvider(LabIds.fullEditionPreview));
  if (previewFull) return false;
  return LaunchEdition.buildDefault;
});

/// Reads the switch from a widget that has no `ref` (a launcher callback, a
/// plain function). Falls back to the build default outside a provider scope.
bool launchEditionOn(BuildContext context) {
  try {
    return ProviderScope.containerOf(
      context,
      listen: false,
    ).read(launchEditionProvider);
  } catch (_) {
    return LaunchEdition.buildDefault;
  }
}
