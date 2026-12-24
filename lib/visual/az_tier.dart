// =============================================================================
// AZAMAN VISUAL TIERS  (plan U.4)
//
//   Full  — One Sun with tilt, every shader, Rive everywhere.
//   Lite  — fixed light, pre-lit images, Rive only for signature moments.
//   Still — still frames, crossfades, no parallax. (Reduced motion.)
//
// The tier is a pure function of four inputs, see [resolveAzTier]:
//   1. the user's override (Appearance), stored in SharedPreferences
//   2. a one-off first-launch benchmark, stored so it runs once. It is only a
//      first guess: each launch then watches its own frames, and a phone that
//      draws them late on two launches is Lite from then on
//   3. reduced motion (OS setting or the Settings override) -> always Still
//   4. low power / battery saver -> Full becomes Lite
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/visual/az_frame_watch.dart';

enum AzTier { full, lite, still }

/// What the user picked in Appearance. `auto` follows the benchmark.
enum AzTierOverride {
  auto,
  full,
  lite,
  still;

  /// Unknown or missing values fall back to [auto].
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
///  * otherwise: the benchmark tier, with low power downgrading Full to Lite.
///  * a benchmark that has not finished yet is treated as Lite (safe default).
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
      final base = benchmark ?? AzTier.lite;
      if (lowPower && base == AzTier.full) return AzTier.lite;
      return base;
  }
}

// ── Benchmark ───────────────────────────────────────────────────────────────

/// Runs a fixed amount of work and reports how long it took.
typedef AzBenchmark = Future<Duration> Function();

/// Initial thresholds. NOT yet calibrated on real devices (follow-up): a
/// fixed pure-Dart workload at or under [azBenchmarkFullMax] means Full.
/// The benchmark never returns Still; Still is reduced motion or a user choice.
const Duration azBenchmarkFullMax = Duration(milliseconds: 80);

/// The most the benchmark may spend before giving up and reporting the cap.
const Duration azBenchmarkBudget = Duration(seconds: 2);

/// Maps a benchmark time to a tier. Pure.
AzTier azTierFromBenchmark(Duration elapsed) =>
    elapsed <= azBenchmarkFullMax ? AzTier.full : AzTier.lite;

/// Fixed pure-Dart workload (no frames, no plugins, no heavy work). Debug
/// builds are unoptimised, so timing there says nothing about the device: it
/// reports an instant result (Full) instead of misclassifying every dev run.
Future<Duration> azDefaultBenchmark() async {
  if (kDebugMode) return Duration.zero;
  // Away from the thread that builds the page: it is the first launch, and the
  // Welcome page is moving.
  return Duration(microseconds: await compute(_timeWorkload, null));
}

int _timeWorkload(void _) {
  const chunk = 50000;
  const chunks = 30; // 1.5M iterations in total
  final sw = Stopwatch()..start();
  var acc = 0.0;
  for (var c = 0; c < chunks; c++) {
    for (var i = 1; i <= chunk; i++) {
      acc += math.sin(i * 0.001) * math.sqrt(i.toDouble());
    }
    if (sw.elapsed >= azBenchmarkBudget) break;
  }
  sw.stop();
  // Keep the loop from being optimised away.
  if (acc.isNaN) return azBenchmarkBudget.inMicroseconds;
  return sw.elapsedMicroseconds;
}

// ── Persistence ─────────────────────────────────────────────────────────────

class AzTierStore {
  const AzTierStore();

  static const overrideKey = 'azaman_visual_tier_override';
  static const benchmarkKey = 'azaman_visual_tier_benchmark';
  static const slowLaunchesKey = 'azaman_visual_tier_slow_launches';

  Future<AzTierOverride> readOverride() async {
    final p = await SharedPreferences.getInstance();
    return AzTierOverride.parse(p.getString(overrideKey));
  }

  Future<void> writeOverride(AzTierOverride value) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(overrideKey, value.name);
  }

  /// null = the benchmark has never completed on this install.
  Future<AzTier?> readBenchmark() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(benchmarkKey);
    for (final t in AzTier.values) {
      if (t.name == raw) return t;
    }
    return null;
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
    this.override = AzTierOverride.auto,
    this.benchmark,
    this.loaded = false,
  });

  final AzTierOverride override;

  /// null until stored or measured.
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

/// Injectable benchmark function (tests replace it).
final azBenchmarkProvider = Provider<AzBenchmark>((ref) => azDefaultBenchmark);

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

  @override
  AzTierState build() {
    Future<void>.microtask(_init);
    return const AzTierState();
  }

  Future<void> _init() async {
    final override = await _store.readOverride();
    var bench = await _store.readBenchmark();
    AzSensory.stillChosen = override == AzTierOverride.still;
    state = state.copyWith(override: override, benchmark: bench, loaded: true);
    if (bench != null) {
      _watchFrames();
      return; // runs once per install
    }
    try {
      final elapsed = await ref.read(azBenchmarkProvider)();
      bench = azTierFromBenchmark(elapsed);
    } catch (_) {
      bench = AzTier.lite; // a failed benchmark must not stay unresolved
    }
    await _store.writeBenchmark(bench);
    state = state.copyWith(benchmark: bench);
    _watchFrames();
  }

  /// A phone may count quickly and still draw slowly, so the frames decide
  /// whether Full stays. A look picked by hand is never changed.
  void _watchFrames() {
    if (state.benchmark != AzTier.full) return;
    ref.read(azFrameWatcherProvider)?.call((v) => unawaited(_judged(v)));
  }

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
