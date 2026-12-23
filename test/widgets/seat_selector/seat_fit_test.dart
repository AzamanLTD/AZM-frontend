// The generic seat plan on a phone: every column on screen from the first
// frame, seats of at least 48 dp, and rows that scroll and stay where the
// passenger left them.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/marketplace_booking_models.dart' as booking;
import 'package:azaman/widgets/seat_selector/bus_seat_selector.dart';
import 'package:azaman/widgets/seat_selector/seat_fit.dart';
import 'package:azaman/widgets/seat_selector/seat_geometry_solver.dart';
import 'package:azaman/widgets/seat_selector/seat_layout_models.dart';

String _id(int r, int c) => '$r${String.fromCharCode(64 + c)}';

/// A coach with the walkway at [aisle]. [bench] fills it in the last row.
VehicleLayout _coach({
  int rows = 10,
  int cols = 5,
  int aisle = 3,
  bool bench = true,
  Set<String> taken = const {},
}) => vehicleLayoutFromSeats(
  layoutId: 'coach',
  vehicleType: 'Coach',
  seats: [
    for (var r = 1; r <= rows; r++)
      for (var c = 1; c <= cols; c++)
        booking.TransitSeat(
          seatId: _id(r, c),
          row: r,
          col: c,
          type: c == aisle && !(bench && r == rows)
              ? booking.SeatType.none
              : booking.SeatType.window,
          status: taken.contains(_id(r, c))
              ? booking.SeatStatus.occupied
              : booking.SeatStatus.available,
          fareGhs: '120.00',
        ),
  ],
);

Widget _host(
  VehicleLayout layout,
  SeatSelectorController controller, {
  bool stillMotion = true,
}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: stillMotion),
      child: Scaffold(
        body: BusSeatSelector(
          layout: layout,
          controller: controller,
          accentColor: const Color(0xFF7A3B2E),
          surfaceColor: const Color(0xFFF4F0EF),
          cardColor: Colors.white,
          dividerColor: const Color(0xFFD9D4D6),
          textPrimary: const Color(0xFF111827),
          textSecondary: const Color(0xFF4B5563),
          textTertiary: const Color(0xFF6B7280),
          successColor: const Color(0xFF22C55E),
          dangerColor: const Color(0xFFEF4444),
          backgroundColor: const Color(0xFFE8E4E6),
          showCheckoutDock: false,
        ),
      ),
    ),
  ),
);

void _phone(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Finder _seat(String id) => find.bySemanticsLabel(RegExp('^Seat $id,'));

void main() {
  group('fitting the width', () {
    final coaches = {
      '2+2 with a back bench': _coach(),
      '2+2 with a clear walkway': _coach(bench: false),
      '3+2 with a clear walkway': _coach(cols: 6, aisle: 4, bench: false),
    };
    for (final MapEntry(key: name, value: layout) in coaches.entries) {
      for (final width in [304.0, 320.0, 344.0, 374.0]) {
        test('$name fits $width dp with seats of 48 dp or more', () {
          final g = SeatGeometrySolver(
            seatGeometryForWidth(layout, width),
          ).compute(layout);
          expect(g.totalBounds.width, lessThanOrEqualTo(width + 0.01));
          final seats = g.seatRects;
          for (final s in seats) {
            expect(s.visualRect.width, greaterThanOrEqualTo(48));
            expect(s.hitRect.height, greaterThanOrEqualTo(48));
            expect(s.visualRect.right, lessThan(g.totalBounds.right));
          }
          // No tap area reaches into another seat.
          for (var i = 0; i < seats.length; i++) {
            for (var j = i + 1; j < seats.length; j++) {
              expect(
                seats[i].hitRect.deflate(0.01).overlaps(seats[j].hitRect),
                isFalse,
              );
            }
          }
          expect(
            seatFitScale(Size(width, 400), g.totalBounds.size),
            closeTo(1, 0.001),
          );
        });
      }
    }

    test('the seats and the walkway stay where the operator put them', () {
      final layout = _coach();
      final g = SeatGeometrySolver(
        seatGeometryForWidth(layout, 304),
      ).compute(layout);
      double x(String id) => g.rectForSeat(id)!.visualRect.left;
      expect(x('1B'), x('10B'));
      expect(x('1D'), x('10D'));
      expect(x('10C'), inExclusiveRange(x('1B'), x('1D')));
      expect(g.layout, same(layout));
    });

    test('a row too wide for 48 dp shrinks rather than losing a column', () {
      final layout = _coach(cols: 9, aisle: 5);
      final g = SeatGeometrySolver(
        seatGeometryForWidth(layout, 304),
      ).compute(layout);
      final scale = seatFitScale(const Size(304, 500), g.totalBounds.size);
      expect(scale, lessThan(1));
      expect(g.totalBounds.width * scale, closeTo(304, 0.01));
    });
  });

  test('a short selection is named and a group is counted', () {
    expect(seatSelectionLabel({'2B', '1A'}), '1A, 2B');
    expect(seatSelectionLabel({'1A', '1B', '2A', '2B'}), '4 seats');
    expect(seatFareLabel(120), '120');
    expect(seatFareLabel(120.5), '120.50');
  });

  for (final size in const [Size(320, 640), Size(360, 780)]) {
    testWidgets(
      'every column shows on the first frame at ${size.width.toInt()} dp',
      (tester) async {
        _phone(tester, size);
        final controller = SeatSelectorController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(_host(_coach(), controller));
        for (final id in ['1A', '1B', '1D', '1E']) {
          final r = tester.getRect(_seat(id));
          expect(r.left, greaterThanOrEqualTo(0), reason: id);
          expect(r.right, lessThanOrEqualTo(size.width), reason: id);
          expect(r.width, greaterThanOrEqualTo(47.99), reason: id);
          expect(r.height, greaterThanOrEqualTo(47.99), reason: id);
        }
        expect(find.bySemanticsLabel('Driver'), findsOneWidget);
        expect(find.textContaining('Rows 1–'), findsOneWidget);
        expect(find.textContaining('of 10'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('the back row scrolls into view and new availability keeps it', (
    tester,
  ) async {
    _phone(tester, const Size(320, 640));
    final controller = SeatSelectorController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(_coach(), controller));
    final viewer = find.byType(InteractiveViewer);
    final left = tester.getRect(_seat('1A')).left;

    for (var i = 0; i < 4; i++) {
      await tester.drag(viewer, const Offset(0, -300));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.textContaining('–10 of 10'), findsOneWidget);
    expect(
      tester.getRect(viewer).contains(tester.getCenter(_seat('10C'))),
      isTrue,
    );
    await tester.tap(_seat('10C'));
    await tester.pump(const Duration(seconds: 1));
    expect(controller.selectedSeats, {'10C'});

    final before = tester.getRect(_seat('10C'));
    await tester.pumpWidget(_host(_coach(taken: {'9A'}), controller));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(_seat('10C')), before);
    expect(controller.selectedSeats, {'10C'});

    // Dragging sideways does not lose a column off the edge.
    await tester.drag(viewer, const Offset(-150, 0));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(_seat('10A')).left, closeTo(left, 0.5));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a plan whose view shrinks keeps the chosen seat in view', (
    tester,
  ) async {
    _phone(tester, const Size(360, 780));
    final controller = SeatSelectorController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(_coach(), controller, stillMotion: false));
    await tester.tap(_seat('6B'));
    await tester.pump();
    tester.view.physicalSize = const Size(360, 460);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final view = tester.getRect(find.byType(InteractiveViewer));
    final seat = tester.getRect(_seat('6B'));
    expect(seat.top, greaterThanOrEqualTo(view.top));
    expect(seat.bottom, lessThanOrEqualTo(view.bottom));
    await tester.pumpWidget(const SizedBox());
  });
}
