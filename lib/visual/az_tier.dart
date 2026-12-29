// =============================================================================
// AZAMAN VISUAL TIERS  (plan U.4)
//
//   Full  — One Sun with tilt, every shader, Rive everywhere.
//   Lite  — fixed light, pre-lit images, Rive only for signature moments.
//   Still — still frames, crossfades, no parallax. (Reduced motion.)
//
// The tier is a pure function of four inputs, see [resolveAzTier]:
//   1. the user's override (Appearance), stored in SharedPreferences
//   2. the phone's frames. Full is the default from the first frame onward.
//      Only Auto uses the verdict from previous launches.
//   3. reduced motion (OS setting or the Settings override) -> always Still
//   4. low power / battery saver -> Auto can step down to Lite
// =============================================================================

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/visual/az_frame_watch.dart';

enum AzTier { full, lite, still }

/// What the user picked in Appearance. `auto` follows the phone.
enum AzTierOverride {
  auto,
  full,
  lite,
  still;

  /// Unknown wire values fall back to [auto]. The store handles an unset
  /// install separately so a missing preference is distinct from saved Auto.
  static AzTierOverride parse(String? raw) {
    for (final v in AzTierOverride.values) {
      if (v.name == raw) return v;
    }
    return AzTierOverride.auto;
  }
}

/// Resolves the tier. Pure.
///
/// Order of precedence:
///  * reduced motion always wins, except it cannot make an explicit `still`
///    any stiller. An explicit `full`/`lite` does NOT beat reduced motion:
///    accessibility settings are not overridable by a visual preference.
///  * an explicit user override (full / lite / still) is respected, including
///    over low power (the user asked for it).
///  * otherwise: the tier its frames earned ([benchmark]), with low power
///    downgrading Full to Lite. Not judged yet is Full.
AzTier resolveAzTier({
  required AzTierOverride override,
  required AzTier? benchmark,
  required bool reducedMotion,
  required bool lowPower,
}) {
  if (reducedMotion) return AzTier.still;
  switch (override) {
    case AzTierOverride.full:
      return AzTier.full;
    case AzTierOverride.lite:
      return AzTier.lite;
    case AzTierOverride.still:
      return AzTier.still;
    case AzTierOverride.auto:
      final base = benchmark ?? AzTier.full;
      if (lowPower && base == AzTier.full) return AzTier.lite;
      return base;
  }
}

// ── Persistence ─────────────────────────────────────────────────────────────

class AzTierStore {
  const AzTierStore();

  static const overrideKey = 'azaman_visual_tier_override';

  /// New names, 26 Dec 2026: what was stored before came from a guess at the
  /// first launch, and every phone starts at Full now.
  static const benchmarkKey = 'azaman_visual_tier_frames';
  static const slowLaunchesKey = 'azaman_visual_tier_late_launches';

  // AzOpening already awaits this store before runApp. Read the same cache
  // synchronously when a new provider scope starts, including after sign-out.
  static SharedPreferences? _prepared;

  static void prepare(SharedPreferences prefs) {
    _prepared = prefs;
  }

  static AzTierState _read(SharedPreferences prefs) {
    final raw = prefs.get(overrideKey);
    final benchmark = prefs.get(benchmarkKey);
    return AzTierState(
      override: raw is String ? AzTierOverride.parse(raw) : AzTierOverride.full,
      benchmark: AzTier.values.firstWhere(
        (tier) => tier.name == benchmark,
        orElse: () => AzTier.full,
      ),
      loaded: true,
    );
  }

  static AzTierState get initial {
    final prefs = _prepared;
    return prefs == null ? const AzTierState() : _read(prefs);
  }

  Future<AzTierState> read() async =>
      _read(await SharedPreferences.getInstance());

  Future<void> writeOverride(AzTierOverride value) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(overrideKey, value.name);
  }

  Future<void> writeBenchmark(AzTier tier) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(benchmarkKey, tier.name);
  }

  /// How many launches in a row drew their frames late.
  Future<int> readSlowLaunches() async {
    final p = await SharedPreferences.getInstance();
    return p.getInt(slowLaunchesKey) ?? 0;
  }

  Future<void> writeSlowLaunches(int count) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(slowLaunchesKey, count);
  }
}

// ── State and provider ──────────────────────────────────────────────────────

@immutable
class AzTierState {
  const AzTierState({
    this.override = AzTierOverride.full,
    this.benchmark,
    this.loaded = false,
  });

  final AzTierOverride override;

  /// null until read.
  final AzTier? benchmark;

  /// True once the stored values have been read.
  final bool loaded;

  AzTierState copyWith({
    AzTierOverride? override,
    AzTier? benchmark,
    bool? loaded,
  }) => AzTierState(
    override: override ?? this.override,
    benchmark: benchmark ?? this.benchmark,
    loaded: loaded ?? this.loaded,
  );
}

/// Watches this launch's real frames and reports once. Null where frame times
/// say nothing about the phone: a debug build. Tests replace it.
typedef AzFrameWatcher = void Function(void Function(AzFrameVerdict) report);

final azFrameWatcherProvider = Provider<AzFrameWatcher?>((ref) {
  if (kDebugMode) return null;
  return (report) {
    final watch = AzFrameWatch(report)..start();
    ref.onDispose(watch.stop);
  };
});

/// Launches in a row that must be slow before a phone is Lite for good. One
/// may only have been a bad moment: an update installing, a hot phone.
const int azSlowLaunchesForLite = 2;

/// Low power / battery saver signal.
///
/// Plain Flutter cannot read this without native code or a new plugin, and
/// this change adds neither, so it is false until a follow-up wires a real
/// signal in by overriding this provider.
final azLowPowerProvider = Provider<bool>((ref) => false);

class AzTierController extends Notifier<AzTierState> {
  static const _store = AzTierStore();
  bool _chosen = false;
  bool _disposed = false;

  @override
  AzTierState build() {
    ref.onDispose(() => _disposed = true);
    final first = AzTierStore.initial;
    if (first.loaded) {
      AzSensory.stillChosen = first.override == AzTierOverride.still;
    }
    Future<void>.microtask(_init);
    return first;
  }

  Future<void> _init() async {
    if (_disposed) return;
    if (!state.loaded) {
      final saved = await _store.read();
      if (_disposed) return;
      final selected = _chosen ? state.override : saved.override;
      AzSensory.stillChosen = selected == AzTierOverride.still;
      state = saved.copyWith(override: selected);
    }
    _watchFrames();
  }

  /// Measure once for Auto, after the opening. Never change the selection.
  void _watchFrames() {
    if (state.benchmark != AzTier.full) return;
    if (!AzSensory.opening.value) return _startWatching();
    void over() {
      if (AzSensory.opening.value) return;
      AzSensory.opening.removeListener(over);
      _startWatching();
    }

    AzSensory.opening.addListener(over);
    ref.onDispose(() => AzSensory.opening.removeListener(over));
  }

  void _startWatching() =>
      ref.read(azFrameWatcherProvider)?.call((v) => unawaited(_judged(v)));

  Future<void> _judged(AzFrameVerdict verdict) async {
    if (verdict == AzFrameVerdict.smooth) {
      await _store.writeSlowLaunches(0);
      return;
    }
    state = state.copyWith(benchmark: AzTier.lite);
    final slow = await _store.readSlowLaunches() + 1;
    await _store.writeSlowLaunches(slow);
    if (slow >= azSlowLaunchesForLite) {
      await _store.writeBenchmark(AzTier.lite);
    }
  }

  Future<void> setOverride(AzTierOverride value) async {
    _chosen = true;
    AzSensory.stillChosen = value == AzTierOverride.still;
    state = state.copyWith(override: value);
    await _store.writeOverride(value);
  }
}

final azTierControllerProvider =
    NotifierProvider<AzTierController, AzTierState>(AzTierController.new);

/// The tier before the reduced-motion signal (which needs a BuildContext).
/// Widgets should normally use [AzTierBuilder] or [azTierOf].
final azBaseTierProvider = Provider<AzTier>((ref) {
  final s = ref.watch(azTierControllerProvider);
  return resolveAzTier(
    override: s.override,
    benchmark: s.benchmark,
    reducedMotion: false,
    lowPower: ref.watch(azLowPowerProvider),
  );
});

/// Reduced motion as the app already defines it: the Still look or the
/// Settings override if the user set one, else the OS flag.
bool azReducedMotion(BuildContext context) => AzSensory.reducesMotion(
  MediaQuery.maybeDisableAnimationsOf(context) ?? false,
);

/// The final tier for this context (reduced motion applied).
AzTier azTierOf(BuildContext context, WidgetRef ref) {
  final s = ref.watch(azTierControllerProvider);
  return resolveAzTier(
    override: s.override,
    benchmark: s.benchmark,
    reducedMotion: azReducedMotion(context),
    lowPower: ref.watch(azLowPowerProvider),
  );
}

/// Rebuilds [builder] with the effective tier.
class AzTierBuilder extends ConsumerWidget {
  const AzTierBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, AzTier tier) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      builder(context, azTierOf(context, ref));
}
