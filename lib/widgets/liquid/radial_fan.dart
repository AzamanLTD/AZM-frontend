// =============================================================================
// RADIAL FAN GEOMETRY (shared by the plus launcher and the profile joystick)
//
// The Marketplace category dial that used to live here is gone (the portholes
// replaced it); only the measurements and the fan solver that other widgets
// use remain.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'dial_goo_painter.dart';
import 'liquid_placement.dart';

// The satellite launch timing lives with the shared DialGooPainter now;
// re-exported so existing imports of this library keep working.
export 'dial_goo_painter.dart' show satelliteScale, satelliteTravel;

/// PR #142 FINAL PASS §2 — the dial blob is DELIBERATELY a neutral gray,
/// independent of the theme surface. A fixed slate reads as its own
/// material in BOTH modes: distinct from #F2F3F5 light canvas and from
/// the true-black dark canvas, so the expanding fan is immediately
/// obvious in either theme.
const Color kDialGooBody = Color(0xFF6B7280);
const Color kDialGooRim = Color(0xFF878E9B);

// Satellites render a bit smaller than the main/selected pill so the one in
// focus reads as bigger while every satellite label still fits on one line.
const double _satPillHeight = 38;
const double _satPillHPad = 13;
const double _satPillRadius = 19;
const double _satIconSize = 15;
const double _satLabelFS = 12;

/// Real measurement of a satellite pill: no character counting, honours the
/// user's text scale.
Size measureSatellitePill(
  String label,
  TextStyle style,
  TextScaler scaler,
  TextDirection dir,
) {
  final tp = TextPainter(
    text: TextSpan(text: label, style: style),
    textDirection: dir,
    textScaler: scaler,
  )..layout();
  return Size(_satPillHPad * 2 + _satIconSize + 8 + tp.width, _satPillHeight);
}

/// Two geometries:
///
/// - DEFAULT (burst): one shared radius, semicircle opening to the right of
///   the anchor. Used by the plus launcher, where satellites fly far out on
///   purpose. Overlap is structurally impossible (worst-case radius).
/// - RIGHT-FAN (PR #142 FINAL PASS §1): the compact side-oriented grammar
///   the marketplace category dial is specified to use. The anchor sits
///   toward the left of the phone, so the fan must NOT be a centered
///   symmetric fan, a wide semicircle, a diagonal cascade or a grid: the
///   FIRST TWO satellites establish a straight horizontal line through the
///   selected category, reaching into the wider side of the screen; the
///   remaining satellites step from that baseline in 45° increments
///   (45°, 90°, …), opening toward whichever vertical side has room. The
///   side and radii are solved from the actual anchor and safe-area box —
///   nothing is hard-coded to one device.
List<ArcSlot> solveRadialFan({
  required Rect anchor,
  required List<Size> sizes,
  required LiquidSafeArea safe,
  double gap = 10,
  double sweepDeg = 176,
  bool rightFan = false,
}) {
  final n = sizes.length;
  if (n == 0) return const [];

  final halfDiags = sizes
      .map((s) => math.sqrt(s.width * s.width + s.height * s.height) / 2)
      .toList();

  if (!rightFan) {
    final startDeg = -sweepDeg / 2;
    final stepDeg = n > 1 ? sweepDeg / (n - 1) : 0.0;
    final stepRad = stepDeg * math.pi / 180;
    double angleAt(int i) =>
        n == 1 ? 0.0 : (startDeg + stepDeg * i) * math.pi / 180;

    double anchorClearance(int i, double rad) {
      final pw = sizes[i].width / 2, ph = sizes[i].height / 2;
      return (anchor.width / 2 + pw) * math.cos(rad).abs() +
          (anchor.height / 2 + ph) * math.sin(rad).abs() +
          gap;
    }

    // One shared radius for every satellite. Growing it to cover the worst
    // case anchor-clearance AND the worst case neighbour-to-neighbour chord
    // is what makes overlap structurally impossible instead of hoping the
    // angles happen to work out.
    var r = 0.0;
    for (var i = 0; i < n; i++) {
      r = math.max(r, anchorClearance(i, angleAt(i)));
    }
    if (n > 1) {
      for (var i = 0; i < n - 1; i++) {
        final chord = halfDiags[i] + halfDiags[i + 1] + gap;
        r = math.max(r, chord / (2 * math.sin(stepRad / 2)));
      }
    }

    final slots = <ArcSlot>[];
    for (var i = 0; i < n; i++) {
      final rad = angleAt(i);
      var rect = Rect.fromCenter(
        center: anchor.center.translate(math.cos(rad) * r, -math.sin(rad) * r),
        width: sizes[i].width,
        height: sizes[i].height,
      );
      if (rect.left < safe.left) {
        rect = rect.shift(Offset(safe.left - rect.left, 0));
      }
      if (rect.right > safe.right) {
        rect = rect.shift(Offset(safe.right - rect.right, 0));
      }
      if (rect.top < safe.top) {
        rect = rect.shift(Offset(0, safe.top - rect.top));
      }
      if (rect.bottom > safe.bottom) {
        rect = rect.shift(Offset(0, safe.bottom - rect.bottom));
      }
      slots.add(ArcSlot(index: i, rect: rect, angle: rad));
    }
    return slots;
  }

  // ---- RIGHT-FAN (PR #142 FINAL PASS §1) ----
  // The fan opens toward the side of the anchor with more horizontal room
  // (the phone dial anchors left, so it opens right) and toward whichever
  // vertical side has room (the control row sits high, so it opens down).
  final spaceRight = safe.right - anchor.right;
  final spaceLeft = anchor.left - safe.left;
  final xSign = spaceLeft > spaceRight ? -1.0 : 1.0;
  final spaceUp = anchor.top - safe.top;
  final spaceDown = safe.bottom - anchor.bottom;
  final vSign = spaceUp > spaceDown && spaceUp > 160 ? -1.0 : 1.0;

  // Angular grammar (2026-10-06 correction): the first two satellites sit
  // at 0° — a straight horizontal line through the selected category
  // reaching into the available side space; the remaining positions open
  // AWAY from that baseline in equal 45° angular steps, mirrored above and
  // below the line (+45°, −45°, then +90°, −90°, …). The earlier 0/0/45/90
  // cascade funneled every extra satellite to the SAME side, which is the
  // structure the spec explicitly rejects; the mirrored steps reproduce the
  // intended diagram — two on the baseline, one up-diagonal, one
  // down-diagonal. Angles are measured from the outward horizontal, screen
  // y-down, so a positive angle is on the vSign side and its mirror sits
  // opposite.
  double angleAt(int i) {
    if (i < 2) return 0.0;
    final k = i - 2; // 0,1,2,3… → +45,−45,+90,−90…
    final magDeg = (k ~/ 2 + 1) * 45.0;
    final sign = k % 2 == 0 ? 1.0 : -1.0;
    return sign * magDeg * math.pi / 180;
  }

  final angles = [for (var i = 0; i < n; i++) angleAt(i)];

  // Per-satellite radius: just past its own anchor clearance — the fan
  // stays tight; only real shortfalls grow it.
  final radii = List<double>.filled(n, 0.0);
  for (var i = 0; i < n; i++) {
    final pw = sizes[i].width / 2, ph = sizes[i].height / 2;
    radii[i] =
        (anchor.width / 2 + pw) * math.cos(angles[i]).abs() +
        (anchor.height / 2 + ph) * math.sin(angles[i]).abs() +
        gap +
        6;
  }

  Offset centreAt(int i) => anchor.center.translate(
    math.cos(angles[i]) * xSign * radii[i],
    math.sin(angles[i]) * vSign * radii[i],
  );

  // Separation need per pair: two satellites on the SAME ray are vertically
  // aligned, so pill WIDTHS are the real bound (the conservative
  // half-diagonal bound would shove the far pill offscreen for no reason);
  // different rays keep the diagonal bound. A FULL pairwise pass (not just
  // adjacent slots) because the 45° steps can bring non-adjacent slots
  // near each other. Converges: every grow strictly increases pair
  // distances.
  double needed(int i, int j) => angles[i] == angles[j]
      ? (sizes[i].width + sizes[j].width) / 2 + gap
      : halfDiags[i] + halfDiags[j] + gap;

  for (var pass = 0; pass < 16; pass++) {
    var touched = false;
    for (var i = 0; i < n - 1; i++) {
      for (var j = i + 1; j < n; j++) {
        final d = (centreAt(i) - centreAt(j)).distance;
        final need = needed(i, j);
        if (d < need) {
          if (angles[i] == angles[j]) {
            // Same-ray pair: grow only the FARTHER pill — the line's near
            // pill stays tight at its anchor clearance instead of both
            // sliding outward.
            final far = radii[i] <= radii[j] ? j : i;
            radii[far] += (need - d) + 1;
          } else {
            final grow = (need - d) / 2 + 1;
            radii[i] += grow;
            radii[j] += grow;
          }
          touched = true;
        }
      }
    }
    if (!touched) break;
  }

  final slots = <ArcSlot>[];
  for (var i = 0; i < n; i++) {
    var rect = Rect.fromCenter(
      center: centreAt(i),
      width: sizes[i].width,
      height: sizes[i].height,
    );
    if (rect.left < safe.left) {
      rect = rect.shift(Offset(safe.left - rect.left, 0));
    }
    if (rect.right > safe.right) {
      rect = rect.shift(Offset(safe.right - rect.right, 0));
    }
    if (rect.top < safe.top) {
      rect = rect.shift(Offset(0, safe.top - rect.top));
    }
    if (rect.bottom > safe.bottom) {
      rect = rect.shift(Offset(0, safe.bottom - rect.bottom));
    }
    slots.add(ArcSlot(index: i, rect: rect, angle: angles[i]));
  }
  return slots;
}
