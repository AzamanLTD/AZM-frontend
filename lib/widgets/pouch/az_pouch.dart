// =============================================================================
// AZAMAN POUCH  (plan U.1)
//
// The leather pouch, drawn from its three rendered passes (albedo, normal,
// ambient occlusion) with [AzLitImage], so the light on it follows the time of
// day and the tilt of the phone. It carries the real three-tier Azaman mark in
// gold foil; that is part of the albedo pass.
//
//   Full  — the live One Sun light, with tilt
//   Lite  — one fixed, pre-lit angle (no shader, no tilt)
//   Still — the plain picture; reduced motion always lands here
//
// The pouch can be tugged: drag it and it pulls away with growing resistance,
// the leather haptic fires, and on release it springs back and settles. The
// spring comes from the motion tokens ([AzMotionTokens.spring]). Under
// reduced motion the picture does not move at all; the touch still gives its
// haptic.
//
// MONEY LOCK: the pouch is decoration. It draws no text, no figure and no
// currency, it moves nothing that stands for money, and nothing it does can
// change a balance or confirm a payment.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_haptics.dart';
import 'package:azaman/visual/az_light.dart';
import 'package:azaman/visual/az_lit_image.dart';
import 'package:azaman/visual/az_tier.dart';

/// Where the three passes live. Origin: AzamanLTD/AZM-assets, out/proofs/pouch.
const AssetImage azPouchAlbedo = AssetImage(
  'assets/visual/pouch/pouch_albedo.png',
);
const AssetImage azPouchNormal = AssetImage(
  'assets/visual/pouch/pouch_normal.png',
);
const AssetImage azPouchAo = AssetImage('assets/visual/pouch/pouch_ao.png');

/// The fixed light used in Lite and Still: the key light the passes were
/// rendered with (see the asset manifest), neutral white.
const AzLight azPouchFixedLight = AzLight(
  direction: AzVec3(-0.4508, 0.6211, 0.6411),
  color: Color(0xFFFFFFFF),
  intensity: 1,
);

/// How far the pouch can be pulled, as a fraction of its own height.
const double azPouchMaxPullFraction = 0.12;

/// Past this share of the maximum pull a second, firmer haptic marks the
/// "cord is taut" moment.
const double azPouchTautShare = 0.7;

/// Rubber-band resistance. Pure. Maps the finger's travel [raw] (logical
/// pixels, signed) to how far the pouch moves, never beyond [max] and always
/// moving less than the finger does.
double azPouchResist(double raw, double max) {
  if (max <= 0) return 0;
  final a = raw.abs();
  final moved = max * (1 - math.exp(-a / max));
  return raw < 0 ? -moved : moved;
}

class AzPouch extends ConsumerStatefulWidget {
  const AzPouch({
    super.key,
    this.width = 220,
    this.light,
    this.tugEnabled = true,
    this.albedo = azPouchAlbedo,
    this.normal = azPouchNormal,
    this.ao = azPouchAo,
    this.semanticLabel = 'Wallet pouch',
  });

  /// Width in logical pixels; the pouch is square.
  final double width;

  /// Overrides the light (tests, previews). Null follows One Sun.
  final AzLight? light;

  final bool tugEnabled;

  final ImageProvider albedo;
  final ImageProvider normal;
  final ImageProvider ao;

  /// Spoken label. Never carries an amount.
  final String semanticLabel;

  @override
  ConsumerState<AzPouch> createState() => _AzPouchState();
}

class _AzPouchState extends ConsumerState<AzPouch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
  );
  double _raw = 0;
  bool _taut = false;

  double get _max => widget.width * azPouchMaxPullFraction;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  bool get _moves => AzMotion.of(context).travel;

  void _onStart(DragStartDetails d) {
    if (!widget.tugEnabled) return;
    _c.stop();
    _raw = _c.value == 0 ? 0 : _unresist(_c.value);
    _taut = false;
    AzHaptics.play(AzMaterial.leather, AzTouch.press);
  }

  // Inverse of [azPouchResist], so a grab mid-settle carries on from where
  // the pouch is.
  double _unresist(double shown) {
    final m = _max;
    final a = shown.abs().clamp(0.0, m * 0.999);
    final raw = -m * math.log(1 - a / m);
    return shown < 0 ? -raw : raw;
  }

  void _onUpdate(DragUpdateDetails d) {
    if (!widget.tugEnabled) return;
    _raw += d.delta.dy;
    final shown = azPouchResist(_raw, _max);
    if (_moves) _c.value = shown;
    final taut = shown.abs() >= _max * azPouchTautShare;
    if (taut && !_taut) {
      AzHaptics.play(AzMaterial.leather, AzTouch.tap);
    }
    _taut = taut;
  }

  void _onEnd([Object? _]) {
    if (!widget.tugEnabled) return;
    AzHaptics.play(AzMaterial.leather, AzTouch.release);
    _raw = 0;
    _taut = false;
    if (!_moves || _c.value == 0) {
      _c.value = 0;
      return;
    }
    final spring = AzMotionTokens.of(context).spring;
    _c.animateWith(SpringSimulation(spring, _c.value, 0, 0));
  }

  @override
  Widget build(BuildContext context) {
    final tier = azTierOf(context, ref);
    // Full follows the live light (null); Lite and Still use one fixed angle.
    final light =
        widget.light ?? (tier == AzTier.full ? null : azPouchFixedLight);
    final picture = AzLitImage(
      albedo: widget.albedo,
      normal: widget.normal,
      ao: widget.ao,
      light: light,
      width: widget.width,
      height: widget.width,
    );

    return Semantics(
      container: true,
      label: widget.semanticLabel,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: widget.tugEnabled ? _onStart : null,
          onVerticalDragUpdate: widget.tugEnabled ? _onUpdate : null,
          onVerticalDragEnd: widget.tugEnabled ? _onEnd : null,
          onVerticalDragCancel: widget.tugEnabled ? _onEnd : null,
          child: AnimatedBuilder(
            animation: _c,
            child: picture,
            builder: (context, child) {
              final pull = _c.value;
              // A little stretch along the pull, never more than 3 per cent.
              final stretch = 1 + 0.03 * (pull.abs() / _max).clamp(0.0, 1.0);
              return SizedBox(
                width: widget.width,
                height: widget.width,
                child: Transform(
                  key: const ValueKey('az-pouch-tug'),
                  alignment: Alignment.topCenter,
                  transform: Matrix4.identity()
                    ..translateByDouble(0, pull, 0, 1)
                    ..scaleByDouble(1, stretch, 1, 1),
                  child: child,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
