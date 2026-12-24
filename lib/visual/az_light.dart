// =============================================================================
// AZAMAN ONE SUN  (plan U.1)
//
// One light for the whole app, driven by Accra local time. Ghana is on GMT all
// year (UTC+0, no daylight saving), so Accra local time IS UTC.
//
//   morning  — low, from the east (screen right), warm
//   noon     — overhead, near white
//   16:30 on — low and warm, from the west, deepening to amber
//   night    — soft cool blue, a fixed "moon" direction
//
// Optionally the phone's tilt nudges the direction by at most +-8 degrees,
// low-pass filtered so it never jitters. Tilt only runs in the Full tier and
// never under reduced motion (see [AzLightBuilder]).
//
// Coordinates: x = screen right (east), y = screen up, z = towards the viewer.
// [AzLight.direction] points FROM the surface TOWARDS the light.
// =============================================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'package:azaman/visual/az_tier.dart';

@immutable
class AzVec3 {
  const AzVec3(this.x, this.y, this.z);
  final double x;
  final double y;
  final double z;

  double get length => math.sqrt(x * x + y * y + z * z);

  AzVec3 normalized() {
    final l = length;
    if (l == 0) return const AzVec3(0, 0, 1);
    return AzVec3(x / l, y / l, z / l);
  }

  AzVec3 operator +(AzVec3 o) => AzVec3(x + o.x, y + o.y, z + o.z);
  AzVec3 scaled(double k) => AzVec3(x * k, y * k, z * k);

  @override
  bool operator ==(Object other) =>
      other is AzVec3 && other.x == x && other.y == y && other.z == z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'AzVec3($x, $y, $z)';
}

@immutable
class AzLight {
  const AzLight({
    required this.direction,
    required this.color,
    required this.intensity,
    this.softness = 0,
  });

  /// Unit vector from the surface towards the light.
  final AzVec3 direction;
  final Color color;

  /// 0..1, how bright the light is (night is dim).
  final double intensity;

  /// 0..1, how diffuse the light is. Harmattan haze raises it.
  final double softness;

  /// Overhead white light, used when nothing else is known.
  static const AzLight neutral = AzLight(
    direction: AzVec3(0, 0, 1),
    color: Color(0xFFFFFFFF),
    intensity: 1,
  );

  /// The direction nudged by [tilt] (degrees, already limited to +-8).
  AzLight withTilt(AzTilt tilt) {
    if (tilt.xDeg == 0 && tilt.yDeg == 0) return this;
    final d = AzVec3(
      direction.x + math.sin(tilt.xDeg * math.pi / 180),
      direction.y + math.sin(tilt.yDeg * math.pi / 180),
      direction.z,
    ).normalized();
    return AzLight(
      direction: d,
      color: color,
      intensity: intensity,
      softness: softness,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AzLight &&
      other.direction == direction &&
      other.color == color &&
      other.intensity == intensity &&
      other.softness == softness;

  @override
  int get hashCode => Object.hash(direction, color, intensity, softness);
}

// ── Time of day ─────────────────────────────────────────────────────────────

class _Key {
  const _Key(this.minute, this.color, this.intensity);
  final double minute;
  final Color color;
  final double intensity;
}

const _night = Color(0xFF7F9BD6);

const List<_Key> _keys = <_Key>[
  _Key(0, _night, 0.30),
  _Key(330, _night, 0.30), // 05:30
  _Key(390, Color(0xFFFFC08A), 0.65), // 06:30 dawn
  _Key(540, Color(0xFFFFE9CC), 0.90), // 09:00
  _Key(720, Color(0xFFFFFBF2), 1.00), // 12:00 noon
  _Key(900, Color(0xFFFFF0DC), 0.95), // 15:00
  _Key(990, Color(0xFFFFD6A0), 0.85), // 16:30 low and warm begins
  _Key(1080, Color(0xFFFFA862), 0.65), // 18:00 amber
  _Key(1140, Color(0xFF9AA6D8), 0.40), // 19:00 dusk
  _Key(1200, _night, 0.30), // 20:00
  _Key(1440, _night, 0.30),
];

double _smoothstep(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

AzVec3 _lerpVec(AzVec3 a, AzVec3 b, double t) =>
    AzVec3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t);

/// The light for a moment in time. [utcNow] is read as Accra local time.
///
/// [harmattan] (dry dusty season haze) warms and softens the light; it is a
/// plain input here and is meant to be server-driven later.
AzLight lightForTime(DateTime utcNow, {bool harmattan = false}) {
  final u = utcNow.toUtc();
  final minute = u.hour * 60 + u.minute + u.second / 60.0;

  // Sun: rises in the east at 06:00, overhead at 12:00, sets in the west at
  // 18:00. Outside daylight it rests on the horizon (elevation 0).
  final t = ((minute - 360) / 720).clamp(0.0, 1.0);
  final hx = math.cos(math.pi * t);
  final elev = (80 * math.pi / 180) * math.sin(math.pi * t);
  final sun = AzVec3(
    hx * math.cos(elev),
    0.5 * math.cos(elev),
    math.sin(elev),
  ).normalized();
  const moon = AzVec3(-0.4, 0.5, 0.6);
  final w =
      _smoothstep(330, 390, minute) * (1 - _smoothstep(1065, 1125, minute));
  final dir = _lerpVec(moon.normalized(), sun, w).normalized();

  // Colour and intensity from the keyframes.
  var k0 = _keys.first;
  var k1 = _keys.last;
  for (var i = 0; i < _keys.length - 1; i++) {
    if (minute >= _keys[i].minute && minute <= _keys[i + 1].minute) {
      k0 = _keys[i];
      k1 = _keys[i + 1];
      break;
    }
  }
  final span = k1.minute - k0.minute;
  final f = span == 0 ? 0.0 : (minute - k0.minute) / span;
  var color = Color.lerp(k0.color, k1.color, f)!;
  var intensity = k0.intensity + (k1.intensity - k0.intensity) * f;
  var softness = 0.0;

  if (harmattan) {
    color = Color.lerp(color, const Color(0xFFE8C9A0), 0.35)!;
    intensity *= 0.85;
    softness = 0.5;
  }
  return AzLight(
    direction: dir,
    color: color,
    intensity: intensity,
    softness: softness,
  );
}

// ── Tilt ────────────────────────────────────────────────────────────────────

/// The most tilt may move the light, in degrees, on either axis.
const double azMaxTiltDeg = 8;

@immutable
class AzTilt {
  /// Clamps to +-[azMaxTiltDeg].
  AzTilt(double xDeg, double yDeg)
    : xDeg = xDeg.clamp(-azMaxTiltDeg, azMaxTiltDeg).toDouble(),
      yDeg = yDeg.clamp(-azMaxTiltDeg, azMaxTiltDeg).toDouble();

  const AzTilt._zero() : xDeg = 0, yDeg = 0;
  static const AzTilt zero = AzTilt._zero();

  final double xDeg;
  final double yDeg;

  @override
  bool operator ==(Object other) =>
      other is AzTilt && other.xDeg == xDeg && other.yDeg == yDeg;

  @override
  int get hashCode => Object.hash(xDeg, yDeg);

  @override
  String toString() => 'AzTilt($xDeg, $yDeg)';
}

/// One step of an exponential low-pass filter. [alpha] 0..1 (1 = no smoothing).
double azLowPass(double previous, double next, double alpha) =>
    previous + (next - previous) * alpha.clamp(0.0, 1.0);

/// Frame-rate independent alpha for a filter with time constant [tau].
double azAlphaFor(Duration dt, Duration tau) {
  if (tau <= Duration.zero) return 1;
  final r = dt.inMicroseconds / tau.inMicroseconds;
  return 1 - math.exp(-r);
}

/// Smooths raw tilt samples so the light glides rather than jitters.
class AzTiltSmoother {
  AzTiltSmoother({this.tau = const Duration(milliseconds: 250)});

  final Duration tau;
  double _x = 0;
  double _y = 0;

  AzTilt get value => AzTilt(_x, _y);

  AzTilt step(AzTilt raw, Duration dt) {
    final a = azAlphaFor(dt, tau);
    _x = azLowPass(_x, raw.xDeg, a);
    _y = azLowPass(_y, raw.yDeg, a);
    return value;
  }
}

/// Turns accelerometer samples (m/s^2) into a tilt away from the way the phone
/// is usually held. The "usual" posture is a slow moving baseline, so holding
/// the phone at any comfortable angle reads as zero tilt.
class AzTiltMapper {
  AzTiltMapper({this.baselineTau = const Duration(seconds: 3)});

  final Duration baselineTau;
  double? _baseRoll;
  double? _basePitch;

  AzTilt map(double ax, double ay, double az, Duration dt) {
    const g = 9.80665;
    final roll = math.asin((ax / g).clamp(-1.0, 1.0)) * 180 / math.pi;
    final pitch = math.atan2(ay, az) * 180 / math.pi;
    final b = azAlphaFor(dt, baselineTau);
    _baseRoll = _baseRoll == null ? roll : azLowPass(_baseRoll!, roll, b);
    _basePitch = _basePitch == null ? pitch : azLowPass(_basePitch!, pitch, b);
    return AzTilt(roll - _baseRoll!, pitch - _basePitch!);
  }
}

/// Where tilt comes from. Replaceable so tests need no sensors.
abstract class AzTiltSource {
  /// Raw (unsmoothed) tilt, already limited to +-[azMaxTiltDeg].
  Stream<AzTilt> get stream;
}

/// Real tilt from the accelerometer via `sensors_plus` (BSD-3-Clause).
class SensorsTiltSource implements AzTiltSource {
  const SensorsTiltSource();

  @override
  Stream<AzTilt> get stream {
    final mapper = AzTiltMapper();
    final clock = Stopwatch()..start();
    var last = Duration.zero;
    return accelerometerEventStream(
      samplingPeriod: SensorInterval.uiInterval,
    ).map((e) {
      final now = clock.elapsed;
      final dt = now - last;
      last = now;
      return mapper.map(e.x, e.y, e.z, dt);
    });
  }
}

/// A source that never emits (no sensors, or tilt unwanted).
class NoTiltSource implements AzTiltSource {
  const NoTiltSource();
  @override
  Stream<AzTilt> get stream => const Stream<AzTilt>.empty();
}

// ── Providers ───────────────────────────────────────────────────────────────

/// The clock, in UTC. Tests replace it.
final azClockProvider = Provider<DateTime Function()>(
  (ref) =>
      () => DateTime.now().toUtc(),
);

/// Harmattan season flag. Server-driven later; false until then.
final azHarmattanProvider = StateProvider<bool>((ref) => false);

/// How often the time-of-day light is recomputed.
const Duration azLightTick = Duration(seconds: 60);

class AzLightController extends Notifier<AzLight> {
  Timer? _timer;

  @override
  AzLight build() {
    final clock = ref.watch(azClockProvider);
    final harmattan = ref.watch(azHarmattanProvider);
    _timer?.cancel();
    _timer = Timer.periodic(azLightTick, (_) {
      state = lightForTime(clock(), harmattan: harmattan);
    });
    ref.onDispose(() => _timer?.cancel());
    return lightForTime(clock(), harmattan: harmattan);
  }
}

/// The time-of-day light (no tilt). Ticks every [azLightTick].
final azBaseLightProvider = NotifierProvider<AzLightController, AzLight>(
  AzLightController.new,
);

final azTiltSourceProvider = Provider<AzTiltSource>(
  (ref) => const SensorsTiltSource(),
);

/// The smallest turn worth drawing, in degrees. A hand is never quite still,
/// so without this the light "moves" on every sensor sample and the page under
/// it is drawn again fifteen times a second, for a shift no eye can see.
const double azTiltStepDeg = 0.25;

/// Whether [next] is far enough from [shown] to draw. Pure.
bool azTiltMoved(AzTilt shown, AzTilt next) =>
    (next.xDeg - shown.xDeg).abs() >= azTiltStepDeg ||
    (next.yDeg - shown.yDeg).abs() >= azTiltStepDeg;

/// False while the app is in the background.
final azAppShownProvider = NotifierProvider.autoDispose<AzAppShown, bool>(
  AzAppShown.new,
);

class AzAppShown extends AutoDisposeNotifier<bool> {
  @override
  bool build() {
    final listener = AppLifecycleListener(
      onShow: () => state = true,
      onHide: () => state = false,
    );
    ref.onDispose(listener.dispose);
    final now = WidgetsBinding.instance.lifecycleState;
    return now != AppLifecycleState.hidden && now != AppLifecycleState.paused;
  }
}

/// Smoothed tilt. Only listens to the sensor while something watches it and
/// the app is on screen, and only speaks when the light would visibly move.
///
/// It holds the sensor itself. An `async*` stream only notices it was
/// cancelled the next time it speaks, so a phone lying still would keep its
/// sensor on after the page had gone.
final azTiltProvider = StreamProvider.autoDispose<AzTilt>((ref) {
  if (!ref.watch(azAppShownProvider)) return const Stream.empty();
  final smoother = AzTiltSmoother();
  var shown = AzTilt.zero;
  final clock = Stopwatch()..start();
  // The first sample has no earlier one to be measured from: it counts as one
  // ordinary step of the sensor.
  var last = -SensorInterval.uiInterval;
  final light = StreamController<AzTilt>(sync: true);
  final sensor = ref.watch(azTiltSourceProvider).stream.listen(
    (raw) {
      final now = clock.elapsed;
      final next = smoother.step(raw, now - last);
      last = now;
      if (!azTiltMoved(shown, next)) return;
      shown = next;
      light.add(next);
    },
    // No usable sensor: the light simply stays where it is.
    onError: (_) {},
  );
  ref.onDispose(() {
    sensor.cancel();
    light.close();
  });
  return light.stream;
});

/// Tilt is Full-tier only. Lite and Still (which includes reduced motion) get
/// a fixed light.
bool azTiltAllowed(AzTier tier) => tier == AzTier.full;

/// The light a widget should use for [tier]. Pure.
AzLight azLightForTier(AzLight base, AzTilt tilt, AzTier tier) =>
    azTiltAllowed(tier) ? base.withTilt(tilt) : base;

/// Supplies the current light and tier. The accelerometer is only listened to
/// while a Full-tier builder is mounted.
class AzLightBuilder extends ConsumerWidget {
  const AzLightBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, AzLight light, AzTier tier)
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tier = azTierOf(context, ref);
    final base = ref.watch(azBaseLightProvider);
    var tilt = AzTilt.zero;
    if (azTiltAllowed(tier)) {
      tilt = ref.watch(azTiltProvider).valueOrNull ?? AzTilt.zero;
    }
    return builder(context, azLightForTier(base, tilt, tier), tier);
  }
}
