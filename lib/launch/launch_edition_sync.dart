// =============================================================================
// AZAMAN — THE LAUNCH EDITION, FROM THE SERVER
//
// Reads GET /api/config/launch-edition (public, read before sign-in):
//
//   { success, launchEdition: bool, lockedFeatures: [save|susu|bills|send|wallet_tools],
//     moneyPhase: 1|2|3 }
//
// and feeds [launchEditionServerProvider] and [lockedFeaturesServerProvider]
// in launch_edition.dart, so an admin's change decides which screens sit
// hidden, and [moneyPhaseProvider] in money_phase.dart, how money is paid.
//
//   * The last good answer is kept on the phone and applied at start, so the
//     edition is right before the network answers and when it never does.
//   * Any error (offline, 5xx, a body that is not the contract) keeps what the
//     phone already has; with nothing cached the build default decides.
//   * A feature the app does not know is ignored, never guessed at.
//
// The setting only decides what the phone shows. It never opens a money
// action; the server and the capability checks still decide that.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/demo/demo_guard_lite.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/services/api_client.dart';

/// Preference key for the last answer the server gave.
const String kLaunchEditionCacheKey = 'az_launch_edition_cache_v1';

/// What the server said.
class LaunchEditionConfig {
  const LaunchEditionConfig({
    required this.launchEdition,
    required this.locked,
    this.moneyPhase = MoneyPhase.records,
  });

  final bool launchEdition;

  /// The features hidden. Empty when [launchEdition] is false.
  final Set<LaunchFeature> locked;

  /// How money is paid. An answer without it is the first phase.
  final MoneyPhase moneyPhase;

  /// True when at least one feature waits.
  bool get anyLocked => launchEdition && locked.isNotEmpty;

  /// Reads the contract. Null when the body is not it: the caller keeps what
  /// it has rather than act on something half-understood.
  static LaunchEditionConfig? fromJson(Object? json) {
    if (json is! Map) return null;
    final on = json['launchEdition'];
    final list = json['lockedFeatures'];
    if (on is! bool || list is! List) return null;
    return LaunchEditionConfig(
      launchEdition: on,
      locked: on
          ? {
              for (final v in list)
                if (v is String && LaunchFeature.byWire(v) != null)
                  LaunchFeature.byWire(v)!,
            }
          : const <LaunchFeature>{},
      moneyPhase: MoneyPhase.fromWire(json['moneyPhase']),
    );
  }

  Map<String, Object> toJson() => {
    'launchEdition': launchEdition,
    'lockedFeatures': [for (final f in locked) f.wire]..sort(),
    'moneyPhase': moneyPhase.wire,
  };
}

abstract class LaunchEditionRepository {
  /// The server's setting. Throws on any failure.
  Future<LaunchEditionConfig> fetch();
}

class ApiLaunchEditionRepository implements LaunchEditionRepository {
  const ApiLaunchEditionRepository(this._api);

  final ApiClient _api;

  @override
  Future<LaunchEditionConfig> fetch() async {
    final res = await _api.get('/config/launch-edition', requireAuth: false);
    Object? json;
    try {
      json = jsonDecode(res.body);
    } catch (_) {
      json = null;
    }
    final ok = json is Map && json['success'] == true;
    final config = ok ? LaunchEditionConfig.fromJson(json) : null;
    if (config == null) {
      throw StateError('launch-edition answered ${res.statusCode}');
    }
    return config;
  }
}

final launchEditionRepositoryProvider = Provider<LaunchEditionRepository>(
  (ref) => ApiLaunchEditionRepository(ref.watch(apiClientProvider)),
);

/// Starts the sync when first watched (the app root watches it once) and lets
/// anything ask for a fresh read with [LaunchEditionSync.refresh].
class LaunchEditionSync extends Notifier<LaunchEditionConfig?> {
  bool _disposed = false;

  @override
  LaunchEditionConfig? build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    Future<void>(() async {
      await _applyCache();
      await refresh();
    });
    return null;
  }

  Future<void> _applyCache() async {
    // Demo answers are never read back from, or written to, the phone.
    if (demoSessionActive) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kLaunchEditionCacheKey);
      if (raw == null) return;
      final cached = LaunchEditionConfig.fromJson(jsonDecode(raw));
      // A live answer that arrived first is newer than the cache.
      if (cached != null && !_disposed && state == null) _apply(cached);
    } catch (_) {
      // Unreadable cache: the build default decides.
    }
  }

  void _apply(LaunchEditionConfig config) {
    state = config;
    ref.read(launchEditionServerProvider.notifier).state = config.anyLocked;
    ref.read(lockedFeaturesServerProvider.notifier).state = config.locked;
    ref.read(moneyPhaseProvider.notifier).state = config.moneyPhase;
  }

  /// Asks the server now. On any error the phone keeps what it has.
  Future<void> refresh() async {
    final LaunchEditionConfig config;
    try {
      config = await ref.read(launchEditionRepositoryProvider).fetch();
    } catch (_) {
      return;
    }
    if (_disposed) return;
    _apply(config);
    if (demoSessionActive) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        kLaunchEditionCacheKey,
        jsonEncode(config.toJson()),
      );
    } catch (_) {
      // Only the offline memory is lost.
    }
  }
}

final launchEditionSyncProvider =
    NotifierProvider<LaunchEditionSync, LaunchEditionConfig?>(
      LaunchEditionSync.new,
    );
