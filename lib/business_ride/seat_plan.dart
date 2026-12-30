import 'dart:math' as math;

import 'package:flutter/foundation.dart';

typedef SeatCell = Map<String, dynamic>;

/// Row and column are coordinates. A seat ID is a booking reference and must
/// survive resizing even on older vehicles with custom labels.
@immutable
class SeatPlan {
  const SeatPlan._(
    this.rows,
    this.cols,
    this.slots,
    this.version, [
    this._offset = 0,
  ]);

  // Keep the original coordinate convention on the wire. Both conventions
  // use the same one-based positions for the manager's visible grid.
  final int _offset;

  final int rows;
  final int cols;
  final Map<(int, int), SeatCell> slots;
  final String? version;

  static bool fits(int rows, int cols) =>
      rows >= 1 && rows <= 40 && cols >= 1 && cols <= 12 && rows * cols <= 400;

  static String label(int r, int c) => '$r${String.fromCharCode(64 + c)}';
  static bool blocked(SeatCell cell) =>
      cell['status']?.toString().toUpperCase() == 'BLOCKED';
  static String kind(SeatCell cell) =>
      switch (cell['type']?.toString().toUpperCase()) {
        'EMPTY' || 'NONE' => 'NONE',
        'WINDOW' => 'WINDOW',
        _ => 'AISLE',
      };
  static bool sells(SeatCell cell) => !blocked(cell) && kind(cell) != 'NONE';
  static SeatCell _new(int r, int c, String type) => {
    'row': r,
    'col': c,
    'seatId': label(r, c),
    'type': type,
    'status': 'AVAILABLE',
    'tier': 'ECONOMY',
  };

  static SeatPlan? start(int? capacity) {
    if (capacity == null || capacity < 1 || capacity > 400) return null;
    final cols = math.max((capacity / 40).ceil(), math.min(4, capacity));
    final rows = (capacity / cols).ceil();
    final plan = SeatPlan._(rows, cols, const {}, null);
    return SeatPlan._(rows, cols, {
      for (final (r, c) in plan.positions)
        (r, c): _new(
          r,
          c,
          (r - 1) * cols + c > capacity
              ? 'NONE'
              : c == 1 || c == cols
              ? 'WINDOW'
              : 'AISLE',
        ),
    }, null);
  }

  static SeatPlan? parse(Object? value) {
    if (value is! Map) return null;
    final r = value['rows'],
        c = value['cols'],
        cells = value['layout'],
        stamp = value['updatedAt'];
    if (r is! int ||
        c is! int ||
        !fits(r, c) ||
        cells is! List ||
        cells.isEmpty ||
        cells.length > r * c ||
        stamp is! String ||
        DateTime.tryParse(stamp)?.toUtc().toIso8601String() != stamp) {
      return null;
    }
    final zeroRow = cells.any((e) => e is Map && e['row'] == 0);
    final zeroCol = cells.any((e) => e is Map && e['col'] == 0);
    if (zeroRow != zeroCol) return null;
    final offset = zeroRow ? 1 : 0;
    final slots = <(int, int), SeatCell>{};
    final ids = <String>{};
    for (final cell in cells) {
      if (cell is! Map) return null;
      final row = cell['row'], col = cell['col'], id = cell['seatId'];
      if (row is! int || col is! int) return null;
      final y = row + offset, x = col + offset;
      if (y < 1 ||
          y > r ||
          x < 1 ||
          x > c ||
          id is! String ||
          id.trim().isEmpty ||
          !ids.add(id) ||
          slots.containsKey((y, x))) {
        return null;
      }
      slots[(y, x)] = Map<String, dynamic>.unmodifiable(cell);
    }
    return SeatPlan._(r, c, slots, stamp, offset).resize(r, c);
  }

  Iterable<(int, int)> get positions sync* {
    for (var r = 1; r <= rows; r++) {
      for (var c = 1; c <= cols; c++) {
        yield (r, c);
      }
    }
  }

  SeatCell at(int r, int c) =>
      slots[(r, c)] ??
      {..._new(r, c, 'NONE'), 'row': r - _offset, 'col': c - _offset};
  List<SeatCell> get layout => [for (final (r, c) in positions) at(r, c)];
  int get count => layout.where(sells).length;

  // New places start empty. Hidden rows retain their IDs until confirmation.
  SeatPlan? resize(int r, int c) {
    if (!fits(r, c)) return null;
    final candidate = SeatPlan._(r, c, slots, version, _offset);
    final cells = candidate.layout;
    if (cells.map((e) => e['seatId']).toSet().length != cells.length ||
        slots.entries.any(
          (e) => blocked(e.value) && (e.key.$1 > r || e.key.$2 > c),
        )) {
      return null;
    }
    return candidate;
  }

  SeatPlan cycle(int r, int c) {
    final cell = at(r, c);
    if (blocked(cell)) return this;
    final type = switch (kind(cell)) {
      'WINDOW' => 'AISLE',
      'AISLE' => 'NONE',
      _ => 'WINDOW',
    };
    return SeatPlan._(
      rows,
      cols,
      {
        ...slots,
        (r, c): {...cell, 'type': type},
      },
      version,
      _offset,
    );
  }

  Map<String, dynamic> get request => {
    'rows': rows,
    'cols': cols,
    'layout': layout,
    'expectedUpdatedAt': version,
  };
}
