// =============================================================================
// LETTING GO
//
// While a finger is down, the thing under it follows it exactly. When the
// finger lifts, the thing goes on with the finger's speed and comes to rest
// where it was heading. A curve with a fixed time cannot do that: it always
// starts from standing still, which is felt as a small jerk.
//
//   azLanding   where something let go of would have come to rest by itself;
//               decide the outcome from this, not from where the finger was
//   release     springs there from wherever it is now, keeping the speed; a
//               finger can catch it on the way (stop the controller)
//
// Only for what a finger caused. Pages, fades and colours keep their curves.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// [response] is about how long it takes, in seconds. [damping] 1 stops dead,
/// .85 has a hint of life, .5 is a toy.
SpringDescription azSpring({double response = .42, double damping = .88}) {
  final speed = 2 * math.pi / response;
  return SpringDescription(
    mass: 1,
    stiffness: speed * speed,
    damping: 2 * damping * speed,
  );
}

/// Where something at [at] with [velocity] per second would glide to.
double azLanding(double at, double velocity) => at + velocity * .12;

extension AzRelease on AnimationController {
  /// Springs to [target] from where it is, keeping [velocity] (in this
  /// controller's own units per second). [point] is what one point on the
  /// screen is worth in those units: 1 for a controller in points, 1 / width
  /// for one that runs from 0 to 1 across a width. A hard flick is held in, so
  /// it lands a little past the target and never far off it.
  TickerFuture release(
    double target, {
    double velocity = 0,
    double response = .42,
    double damping = .88,
    double point = 1,
  }) {
    final way = target - value;
    final most = velocity * way > 0
        ? way.abs() * 2 * math.pi / response * 1.3
        : 900 * point;
    final spring = SpringSimulation(
      azSpring(response: response, damping: damping),
      value,
      target,
      velocity.clamp(-most, most),
      snapToEnd: true,
      tolerance: Tolerance(distance: point * .3, velocity: point * 8),
    );
    // Going down ends "dismissed", as `reverse` would.
    return target <= lowerBound ? animateBackWith(spring) : animateWith(spring);
  }
}
