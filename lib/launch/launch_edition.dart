// =============================================================================
// AZAMAN — THE LAUNCH EDITION SWITCH
//
// Plan part C.3: at launch Azaman does not hold customers' money, so the
// features that need a licence wait. This file is the ONE place that decides
// whether the app is in that edition, and which screens it covers.
//
// Resolution order, first match wins:
//   1. the server value, from GET /api/config/launch-edition (see
//      launch_edition_sync.dart): the last good answer is kept on the phone, so
//      it still applies offline. It says whether the edition is on and WHICH
//      features are locked; [featureLockedProvider] answers per feature. With
//      no answer yet and nothing cached the value is null and 2 and 3 decide;
//   2. the tester override in Labs ("Full edition preview"), honoured only in
//      builds that are NOT production, so a customer can never switch it off;
//   3. the build default, [LaunchEdition.buildDefault]: true unless the app
//      was compiled with `--dart-define=LAUNCH_EDITION=false`.
//
// The feature code is untouched and stays in the app. While a feature waits it
// does not APPEAR anywhere: no button, pill, tile, row or card is built for it
// ([LaunchGate], [featureLockedProvider]). The only trace is its early-access
// screen, reached by a link or Developer options. Switching the edition off brings
// every screen back exactly as it was.
//
// The switch only decides what the PHONE shows. It never opens a money action:
// the server and the existing capability checks still decide that.
// =============================================================================

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/config.dart';
import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/launch/money_phase.dart';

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

  /// The name the server uses (`wallet_tools`, with an underscore).
  String get wire => id.replaceAll('-', '_');

  static LaunchFeature? byWire(String? wire) {
    if (wire == null) return null;
    final key = wire.trim().toLowerCase().replaceAll('-', '_');
    for (final f in values) {
      if (f.wire == key) return f;
    }
    return null;
  }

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
  static bool active = buildDefault && !AppConfig.demoMode;

  /// Send, Request and Records are records of payments made elsewhere, and
  /// the wallet pages lead to them, until Azaman holds money ([MoneyPhase]).
  ///
  /// The local preview keeps catalogue data but uses the same money routes
  /// as launch. Legacy wallet demos require an explicit non-launch build.
  static bool get externalRecords =>
      !MoneyPhase.current.holdsMoney &&
      (!AppConfig.demoMode || buildDefault || active);

  /// Mirror of [lockedFeaturesServerProvider] for the router: null when the
  /// server has said nothing (every waiting feature is covered).
  static Set<LaunchFeature>? serverLocked;

  /// Whether [feature] is covered right now, for code outside Riverpod.
  static bool isLocked(LaunchFeature feature) =>
      active && (serverLocked == null || serverLocked!.contains(feature));
}

/// The server's launch-edition setting: true, false, or null while there is no
/// answer and nothing cached. Written by the sync in launch_edition_sync.dart.
/// True means at least one feature is locked.
final launchEditionServerProvider = StateProvider<bool?>((ref) => null);

/// Which features the server locks, or null while it has said nothing (then
/// every waiting feature is covered when the edition is on).
final lockedFeaturesServerProvider = StateProvider<Set<LaunchFeature>?>(
  (ref) => null,
);

/// True while the app is in the launch edition: the waiting features do not
/// appear anywhere.
final launchEditionProvider = Provider<bool>((ref) {
  final server = ref.watch(launchEditionServerProvider);
  if (server != null) return server;
  // Demo mode starts with everything visible (owner, 16 Dec 2026); the demo
  // menu switch turns the launch edition on to preview the hidden variant.
  if (AppConfig.demoMode) return false;
  final previewFull =
      !AppConfig.isProduction &&
      ref.watch(labEnabledProvider(LabIds.fullEditionPreview));
  if (previewFull) return false;
  return LaunchEdition.buildDefault;
});

/// True when [feature] specifically waits: the edition is on and the server
/// (when it has spoken) lists the feature as locked.
final featureLockedProvider = Provider.family<bool, LaunchFeature>((
  ref,
  feature,
) {
  if (!ref.watch(launchEditionProvider)) return false;
  final locked = ref.watch(lockedFeaturesServerProvider);
  return locked == null || locked.contains(feature);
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

/// Per-feature twin of [launchEditionOn]: whether [feature] waits, for code
/// that has no `ref`.
bool launchFeatureLockedOn(BuildContext context, LaunchFeature feature) {
  try {
    return ProviderScope.containerOf(
      context,
      listen: false,
    ).read(featureLockedProvider(feature));
  } catch (_) {
    return LaunchEdition.buildDefault;
  }
}

/// True when the app address [path] belongs to a feature that waits (the same
/// mapping the router uses, see [launchFeatureForPath]). Entry points that
/// know only a destination use this to decide whether to exist.
final pathWaitsProvider = Provider.family<bool, String>((ref, path) {
  final feature = launchFeatureForPath(path);
  return feature != null && ref.watch(featureLockedProvider(feature));
});

/// Builds [child] only while [feature] is released. While it waits nothing is
/// built and nothing is painted: the widget has zero size, so a row or a flex
/// parent closes the gap on its own (put separators inside [child] or use a
/// filtered list when a gap would otherwise remain).
class LaunchGate extends ConsumerWidget {
  const LaunchGate({super.key, required this.feature, required this.child});

  final LaunchFeature feature;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(featureLockedProvider(feature))
      ? const SizedBox.shrink()
      : child;
}

/// True when the Accounts page would be empty: it holds only the wallet rows
/// (deposit accounts, payout destinations) and the saved-bills row, so it is
/// left out of Settings and the drawer while both waiting features are locked.
final accountsPageWaitsProvider = Provider<bool>(
  (ref) =>
      ref.watch(featureLockedProvider(LaunchFeature.walletTools)) &&
      ref.watch(featureLockedProvider(LaunchFeature.bills)),
);
