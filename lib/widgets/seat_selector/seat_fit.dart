// =============================================================================
// AZAMAN — SEAT FIT  (pure, no widgets)
//
// Fits a drawn vehicle to the width of the phone. The gaps, the walkway and
// the side walls give way first; a seat never goes under 48 dp while the
// vehicle has room for it. The rows then scroll, so no column is ever hidden
// off the side of the screen.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui';

import 'seat_geometry_solver.dart';
import 'seat_layout_models.dart';

/// The smallest seat, and the smallest tap target, in logical pixels.
const double seatMinTarget = 48;

const _roomy = SeatGeometryConfig(
  rowGap: 12,
  cabGap: 24,
  minHitTarget: seatMinTarget,
);
const _tight = SeatGeometryConfig(
  seatWidth: seatMinTarget,
  colGap: 2,
  aisleGap: 12,
  layoutPadding: 18,
  rowGap: 12,
  cabGap: 24,
  minHitTarget: seatMinTarget,
);

/// The width [SeatGeometrySolver] gives one row.
double _rowWidth(List<GridSlot> row, SeatGeometryConfig c) {
  final aisles = row.where((s) => s.type == SlotType.aisle).length;
  final seats = row.length - aisles;
  return 2 * c.layoutPadding +
      seats * (c.seatWidth + c.colGap) -
      c.colGap +
      aisles * c.aisleGap;
}

/// The geometry that makes [layout] as wide as [width] allows.
SeatGeometryConfig seatGeometryForWidth(VehicleLayout layout, double width) {
  // 1 = roomy, 0 = tight. The widest row decides for the whole vehicle, so
  // the columns stay in line.
  var t = 1.0;
  for (final row in layout.decks.expand((d) => d.grid)) {
    if (row.isEmpty) continue;
    final low = _rowWidth(row, _tight);
    final high = _rowWidth(row, _roomy);
    t = math.min(t, ((width - low) / (high - low)).clamp(0.0, 1.0));
  }
  double mix(double a, double b) => a + (b - a) * t;
  return SeatGeometryConfig(
    seatWidth: mix(_tight.seatWidth, _roomy.seatWidth),
    colGap: mix(_tight.colGap, _roomy.colGap),
    aisleGap: mix(_tight.aisleGap, _roomy.aisleGap),
    layoutPadding: mix(_tight.layoutPadding, _roomy.layoutPadding),
    rowGap: _roomy.rowGap,
    cabGap: _roomy.cabGap,
    minHitTarget: seatMinTarget,
  );
}

/// The opening scale. A small vehicle grows to fill the view; a long one keeps
/// at least [minScale] and scrolls. The full width always shows, so a vehicle
/// too wide for 48 dp seats is the one case that goes under [minScale].
double seatFitScale(Size view, Size vehicle, {double minScale = 1}) {
  if (view.isEmpty || vehicle.isEmpty) return 1;
  final across = view.width / vehicle.width;
  final whole = math.min(across, view.height / vehicle.height);
  return math.min(across, whole.clamp(minScale, 1.5));
}

/// "Rows 1–6 of 10": the passenger rows of [deck] whose middle is in view.
/// Null when the deck has no seats.
String? seatRowsInView(
  ComputedGeometry geometry, {
  required int deck,
  required double scale,
  required double offsetY,
  required double viewHeight,
}) {
  final centres = <int, double>{
    for (final r in geometry.deckRects[deck] ?? const <SlotRect>[])
      if (r.slot.isSeat) r.slot.row: r.visualRect.center.dy * scale + offsetY,
  };
  if (centres.isEmpty) return null;
  final rows = centres.keys.toList()..sort();
  final shown = [
    for (var i = 0; i < rows.length; i++)
      if (centres[rows[i]]! >= 0 && centres[rows[i]]! <= viewHeight) i + 1,
  ];
  if (shown.isEmpty) return '${rows.length} rows';
  return shown.first == shown.last
      ? 'Row ${shown.first} of ${rows.length}'
      : 'Rows ${shown.first}–${shown.last} of ${rows.length}';
}

/// The chosen seats in a short line: "1A, 2B", or "5 seats" for a group.
String seatSelectionLabel(Set<String> seats) {
  if (seats.isEmpty) return 'No seat chosen';
  if (seats.length > 3) return '${seats.length} seats';
  return (seats.toList()..sort()).join(', ');
}

/// A seat fare short enough for the seat itself: "120" or "120.50".
String seatFareLabel(double fare) => fare == fare.roundToDouble()
    ? fare.toStringAsFixed(0)
    : fare.toStringAsFixed(2);
