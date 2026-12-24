import 'package:flutter/widgets.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/theme/motion_tokens.dart';

/// Shared decision for spatial travel versus a still, informational state.
class AzMotion {
  final bool travel;
  const AzMotion._travel(this.travel);

  static AzMotion of(BuildContext context) {
    // The static sink supplies the answer; the optional scope subscribes mounted
    // consumers to the existing notifier, including persisted preference loads.
    context.dependOnInheritedWidgetOfExactType<AzMotionScope>();
    final osOff = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return AzSensory.reducesMotion(osOff)
        ? const AzMotion._travel(false)
        : const AzMotion._travel(true);
  }

  static Duration duration(BuildContext context, Duration normal) =>
      of(context).travel ? normal : Duration.zero;

  /// Information remains perceivable, even if a caller supplied zero tempo.
  static Duration informational(BuildContext context, Duration normal) =>
      of(context).travel && normal > Duration.zero
      ? normal
      : MotionTokens.control;

  static Duration stagger(BuildContext context, int index) =>
      of(context).travel ? MotionTokens.staggerDelay(index) : Duration.zero;

  static double scale(BuildContext context, double amount) =>
      of(context).travel ? amount : 0.0;

  /// The motion tokens in force here: a screen's [AzMotionTokensScope]
  /// override when one is above [context], otherwise [AzMotionTokens.defaults].
  static AzMotionTokens tokens(BuildContext context) =>
      AzMotionTokens.of(context);

  static T pick<T>(
    BuildContext context, {
    required T moving,
    required T still,
  }) => of(context).travel ? moving : still;
}

/// A loop that holds still when less motion is asked for.
///
/// Every endless loop in the app starts here (or checks its [AzMotion] or
/// tier itself). Call it from `didChangeDependencies`, so the loop stops and
/// starts again when the setting changes while the page is open.
extension AzLoop on AnimationController {
  /// Loops while [when] is true and motion is welcome. Otherwise the loop
  /// stops, and rests at [rest], the value that makes the best still picture.
  void loopInMotion(
    BuildContext context, {
    bool reverse = false,
    double rest = 0,
    bool when = true,
  }) {
    if (when && AzMotion.of(context).travel) {
      if (!isAnimating) repeat(reverse: reverse);
    } else {
      if (isAnimating) stop();
      if (value != rest) value = rest;
    }
  }
}

/// Notification bridge only. It owns no preferences and performs no resolution.
/// Root installation lets unchanged Stateful/Stateless consumers observe the
/// TASK-026 notifier without adding Riverpod dependencies to their public APIs.
class AzMotionScope extends InheritedNotifier<SensoryProvider> {
  const AzMotionScope({
    super.key,
    required SensoryProvider super.notifier,
    required super.child,
  });
}

/// Named tempo, curves and spring for app motion.
///
/// The curves reuse [MotionTokens] so the older constants and these tokens
/// cannot drift apart; the durations are the newer, coarser scale that
/// physical pieces (the crate picker, settle moments) are tuned against.
/// A screen overrides any of them for its subtree with [AzMotionTokensScope].
/// Reduced motion is not decided here: pass durations through
/// [AzMotion.duration] (or check [AzMotion.of]) at the point of use.
@immutable
class AzMotionTokens {
  const AzMotionTokens({
    this.fast = const Duration(milliseconds: 150),
    this.base = const Duration(milliseconds: 250),
    this.slow = const Duration(milliseconds: 400),
    this.page = const Duration(milliseconds: 550),
    this.stagger = const Duration(milliseconds: 60),
    this.standard = MotionTokens.symmetric,
    this.decelerate = MotionTokens.enter,
    this.accelerate = MotionTokens.exit,
    this.overshoot = MotionTokens.spring,
    this.spring = defaultSpring,
  });

  static const defaults = AzMotionTokens();

  /// Slightly under-damped: one small overshoot, then rest.
  static const defaultSpring = SpringDescription(
    mass: 1,
    stiffness: 380,
    damping: 30,
  );

  final Duration fast;
  final Duration base;
  final Duration slow;
  final Duration page;
  final Duration stagger;
  final Curve standard;
  final Curve decelerate;
  final Curve accelerate;
  final Curve overshoot;
  final SpringDescription spring;

  static AzMotionTokens of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AzMotionTokensScope>()
          ?.tokens ??
      defaults;

  /// Delay for the [index]th item of a staggered group, capped at [cap] steps.
  Duration staggerAt(int index, {int cap = 8}) => stagger * index.clamp(0, cap);

  AzMotionTokens copyWith({
    Duration? fast,
    Duration? base,
    Duration? slow,
    Duration? page,
    Duration? stagger,
    Curve? standard,
    Curve? decelerate,
    Curve? accelerate,
    Curve? overshoot,
    SpringDescription? spring,
  }) => AzMotionTokens(
    fast: fast ?? this.fast,
    base: base ?? this.base,
    slow: slow ?? this.slow,
    page: page ?? this.page,
    stagger: stagger ?? this.stagger,
    standard: standard ?? this.standard,
    decelerate: decelerate ?? this.decelerate,
    accelerate: accelerate ?? this.accelerate,
    overshoot: overshoot ?? this.overshoot,
    spring: spring ?? this.spring,
  );
}

/// Overrides [AzMotionTokens] for a subtree, e.g. a screen that wants a
/// heavier spring or a slower page tempo.
class AzMotionTokensScope extends InheritedWidget {
  const AzMotionTokensScope({
    super.key,
    required this.tokens,
    required super.child,
  });

  final AzMotionTokens tokens;

  @override
  bool updateShouldNotify(AzMotionTokensScope oldWidget) =>
      tokens != oldWidget.tokens;
}
