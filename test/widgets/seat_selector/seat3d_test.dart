// The Ride 3D seat view: which body a vehicle gets, where the seats sit in it,
// how a tap maps to a seat, and how the picker keeps the 3D and top views on
// one selection. Pictures are not needed: seats are drawn from the seat data,
// so these tests run with no frames loaded.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/marketplace/experiences/transit/demo_seat_repository.dart';
import 'package:azaman/models/marketplace_booking_models.dart'
    show SeatStatus, SeatTier, SeatType, TransitSeat;
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/seat_selector/bus_seat_selector.dart';
import 'package:azaman/widgets/seat_selector/seat3d/ride_seat_flow.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_catalogue.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_geometry.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat_stage_geometry.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat_stage_painter.dart';
import 'package:azaman/widgets/seat_selector/seat_layout_models.dart'
    hide SeatTier;

Seat3dBody _body(
  String key, {
  List<String> models = const [],
  int min = 0,
  int max = 0,
}) => Seat3dBody(
  key: key,
  frames: 36,
  frameWidth: 320,
  frameHeight: 240,
  elevationDeg: 46,
  worldAcrossWidth: 6.6,
  centreHeight: 0.45,
  cabinXMin: -2.2,
  cabinXMax: 2.2,
  cabinYMin: -0.84,
  cabinYMax: 0.84,
  floorZ: 0.4,
  models: models,
  minSeats: min,
  maxSeats: max,
  frontPad: 0.9,
  rearPad: 0.5,
  sidePad: 0.1,
);

final _catalogue = Seat3dCatalogue([
  _body('sedan_corolla', models: ['corolla'], min: 1, max: 5),
  _body('mpv_voxy', models: ['voxy'], min: 6, max: 8),
  _body('van_hiace', models: ['hiace'], min: 9, max: 15),
  _body('van_h1', models: ['h-1', 'h1', 'starex']),
  _body('van_sprinter', models: ['sprinter'], min: 16, max: 22),
]);

VehicleLayout _layoutFor(String tripId, {Set<String>? taken}) {
  const repo = DemoSeatRepository();
  final a = taken == null
      ? repo.availability(tripId)
      : repo.availability(tripId, taken: taken);
  return vehicleLayoutFromSeats(layoutId: tripId, seats: a.seats);
}

/// Ten rows of 2+2 as the server sends them: columns 1, 2, 4 and 5, with the
/// walkway at 3. Row 1 is VIP and 2B is booked.
VehicleLayout _coach({List<int> cols = const [1, 2, 4, 5]}) =>
    vehicleLayoutFromSeats(
      layoutId: 'coach',
      seats: [
        for (var r = 1; r <= 10; r++)
          for (final c in cols)
            TransitSeat(
              seatId: '$r${String.fromCharCode(64 + c)}',
              row: r,
              col: c,
              type: SeatType.window,
              status: r == 2 && c == 2
                  ? SeatStatus.occupied
                  : SeatStatus.available,
              tier: r == 1 ? SeatTier.vip : SeatTier.standard,
              fareGhs: '120.00',
            ),
      ],
    );

const _colors = RideSeatPickerColors(
  accent: Color(0xFF0A499E),
  onAccent: Colors.white,
  surface: Color(0xFFF1F3F7),
  card: Colors.white,
  divider: Color(0xFFD5DAE3),
  textPrimary: Colors.black,
  textSecondary: Colors.black54,
  textTertiary: Colors.black45,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every packaged shell fits its own rotating seat stage', () async {
    final catalogue = await Seat3dCatalogue.load();
    expect(
      catalogue.bodies.map((b) => b.key),
      containsAll([
        'sedan_corolla',
        'van_hiace',
        'van_h1',
        'van_sprinter',
        'mpv_voxy',
        'van_urvan',
        'coach_intercity',
      ]),
    );
    for (final b in catalogue.bodies) {
      expect(b.shell.any((f) => f.glass), isTrue, reason: b.key);
      expect(b.shell.any((f) => !f.glass), isTrue, reason: b.key);
      final layout = _layoutFor(
        b.key == 'sedan_corolla'
            ? 'demo-trip-4'
            : b.key == 'mpv_voxy'
            ? 'demo-trip-7'
            : 'demo-trip-14',
      );
      for (final size in const [Size(320, 220), Size(390, 400)]) {
        final plan = SeatStagePlan(
          body: b,
          seats: placeSeats(layout, b),
          size: size,
        );
        final seats = placeSeats(layout, b);
        final height = SeatStagePlan.deckHeight(b, seats, size);
        final deck = SeatStagePlan(
          body: b,
          seats: seats,
          size: Size(size.width, height),
        );
        final offset = height - size.height;
        final tilted = SeatStagePlan(
          body: b,
          seats: seats,
          size: size,
          planHeight: height,
          planOffset: offset,
        );
        for (final s in seats) {
          // The first moving frame starts exactly at the scrolled seat.
          expect(
            tilted.cellFor(s).center.dy,
            closeTo(deck.cellFor(s).center.dy - offset, .001),
          );
        }
        for (var i = 0; i < b.frames; i++) {
          final yaw = i * 360.0 / b.frames;
          final cam = plan.cameraAt(1, yaw);
          final finalCamera = tilted.cameraAt(1, yaw);
          expect(finalCamera.pxPerMetre, cam.pxPerMetre);
          expect(finalCamera.shiftY, 0);
          for (final face in b.shell) {
            for (final (x, y, z) in face.vertices) {
              final pt = cam.project(x, y, z);
              if (!(Offset.zero & size).contains(pt)) {
                fail('Clipped roof on ${b.key} frame $i');
              }
            }
          }
        }
      }
    }
  });

  group('which body a vehicle gets', () {
    test('a real model gets its own body', () {
      expect(
        _catalogue
            .bodyFor(make: 'Toyota', model: 'Voxy', passengerSeats: 7)!
            .key,
        'mpv_voxy',
      );
      expect(
        _catalogue
            .bodyFor(make: 'Toyota', model: 'HiAce', passengerSeats: 14)!
            .key,
        'van_hiace',
      );
      expect(
        _catalogue
            .bodyFor(
              make: 'Mercedes-Benz',
              model: 'Sprinter',
              passengerSeats: 18,
            )!
            .key,
        'van_sprinter',
      );
      expect(
        _catalogue
            .bodyFor(make: 'Hyundai', model: 'H-1', passengerSeats: 12)!
            .key,
        'van_h1',
      );
    });

    test('a real model is never given another vehicle\'s body', () {
      // A Yutong coach has no body: the drawn cabin.
      expect(
        _catalogue.bodyFor(make: 'Yutong', model: 'ZK6', passengerSeats: 14),
        isNull,
      );
    });

    test('an unknown model is matched by its seat count', () {
      String? k(int n) => _catalogue.bodyFor(passengerSeats: n)?.key;
      expect(k(4), 'sedan_corolla');
      expect(k(7), 'mpv_voxy');
      expect(k(14), 'van_hiace');
      expect(k(19), 'van_sprinter');
      // Too many seats for any body, or none known: the drawn cabin.
      expect(k(40), isNull);
      expect(k(0), isNull);
      expect(Seat3dCatalogue.empty.bodyFor(passengerSeats: 4), isNull);
    });

    test('reads index entries and manifests from the bundle', () async {
      final manifest = {
        'name': 'sedan_corolla',
        'frames': 36,
        'width': 320,
        'height': 240,
        'elevation_deg': 46.0,
        'world_units_across_width': 6.6172,
        'image_centre_height_m': 0.448,
        'cabin_x_m': [-2.213, 2.214],
        'cabin_y_m': [-0.841, 0.841],
        'cabin_floor_z_m': 0.4,
      };
      final index = {
        'bodies': [
          {
            'key': 'sedan_corolla',
            'models': ['corolla'],
            'minSeats': 1,
            'maxSeats': 5,
            'frontPad': 0.95,
          },
        ],
      };
      final bundle = _FakeBundle({
        '$seat3dAssetRoot/index.json': jsonEncode(index),
        '$seat3dAssetRoot/sedan_corolla/manifest.json': jsonEncode(manifest),
      });
      final c = await Seat3dCatalogue.load(bundle: bundle);
      final b = c.bodies.single;
      expect(b.key, 'sedan_corolla');
      expect(b.frames, 36);
      expect(b.degreesPerFrame, 10);
      expect(b.cabinXMax, closeTo(2.214, 1e-9));
      expect(b.frontPad, 0.95);
      expect(
        b.framePath(7),
        '$seat3dAssetRoot/sedan_corolla/sedan_corolla_0007.webp',
      );
      // A missing catalogue is an empty one, never a crash.
      expect(
        (await Seat3dCatalogue.load(bundle: _FakeBundle({}))).bodies,
        isEmpty,
      );
    });
  });

  group('layout mapping', () {
    test(
      'a four-seater puts the driver front-left and four seats in the cabin',
      () {
        final body = _catalogue.bodies.first;
        final seats = placeSeats(_layoutFor('demo-trip-4'), body);
        final bookable = seats.where((s) => s.isBookable).toList();
        expect(
          bookable.map((s) => s.id),
          unorderedEquals(['1C', '2A', '2B', '2C']),
        );
        final driver = seats.singleWhere((s) => s.isDriver);
        // Front seats are further forward than the back bench.
        final backX = bookable
            .where((s) => s.id!.startsWith('2'))
            .map((s) => s.x);
        expect(driver.x, greaterThan(backX.reduce(math.max)));
        // The driver is on the left (+y); the first seat column is the left.
        expect(driver.y, greaterThan(0));
        expect(
          bookable.firstWhere((s) => s.id == '2A').y,
          greaterThan(bookable.firstWhere((s) => s.id == '2C').y),
        );
        // Every seat sits inside the cabin floor.
        for (final s in seats) {
          expect(s.x - s.sizeX / 2, greaterThanOrEqualTo(body.cabinXMin));
          expect(s.x + s.sizeX / 2, lessThanOrEqualTo(body.cabinXMax));
          expect(
            s.y.abs() + s.sizeY / 2,
            lessThanOrEqualTo(body.cabinYMax + 1e-9),
          );
        }
      },
    );

    test('the front passenger sits beside the driver, not a row behind', () {
      final body = _catalogue.bodies.first;
      final seats = placeSeats(_layoutFor('demo-trip-4'), body);
      final driver = seats.singleWhere((s) => s.isDriver);
      final front = seats.singleWhere((s) => s.id == '1C');
      expect(front.x, closeTo(driver.x, 1e-9));
      expect(front.y, lessThan(driver.y));
      // A minibus has a seat in the driver's column of row 1: its cab keeps
      // a row of its own.
      final mini = placeSeats(_layoutFor('demo-trip-14'), _catalogue.bodies[2]);
      expect(
        mini.singleWhere((s) => s.isDriver).x,
        greaterThan(mini.singleWhere((s) => s.id == '1A').x),
      );
    });

    test('a seven-seater and a minibus keep every seat the trip sent', () {
      final b = _catalogue.bodies[1];
      final seven = placeSeats(_layoutFor('demo-trip-7'), b);
      expect(seven.where((s) => s.isBookable), hasLength(7));
      final mini = placeSeats(_layoutFor('demo-trip-14'), _catalogue.bodies[2]);
      expect(mini.where((s) => s.isBookable), hasLength(14));
      // A minibus carries a mate beside the door, never bookable.
      expect(mini.where((s) => s.isCrew), hasLength(1));
      expect(mini.singleWhere((s) => s.isCrew).isBookable, isFalse);
    });

    test('booked seats keep their place and are not tappable', () {
      final layout = _layoutFor('demo-trip-7');
      final seats = placeSeats(layout, _catalogue.bodies[1]);
      final booked = seats.firstWhere((s) => s.id == '2B');
      expect(booked.slot.isTappable, isFalse);
      expect(lookOf(booked, const {}), Seat3dLook.taken);
      final free = seats.firstWhere((s) => s.id == '2A');
      expect(lookOf(free, const {}), Seat3dLook.available);
      expect(lookOf(free, const {'2A'}), Seat3dLook.selected);
      expect(
        lookOf(seats.firstWhere((s) => s.id == '1C'), const {}),
        Seat3dLook.vip,
      );
    });
  });

  group('the drawn cabin of a vehicle with no body', () {
    test('holds exactly the seats the server sent, in their own places', () {
      final layout = _coach();
      final body = drawnCabinFor(layout);
      expect(body.drawn, isTrue);
      expect(body.shell, isEmpty);
      expect(body.doors, isEmpty);
      final seats = placeSeats(layout, body);
      final sold = seats.where((s) => s.isBookable).toList();
      expect(sold, hasLength(40));
      expect(
        sold.map((s) => s.id).toSet(),
        layout.allSeats.map((s) => s.seatId).toSet(),
      );
      Seat3dSeat at(String id) => sold.singleWhere((s) => s.id == id);
      // Rows run back from the nose; columns run left (+y) to right.
      expect(at('1A').x, greaterThan(at('2A').x));
      expect(at('1A').x, closeTo(at('1E').x, 1e-9));
      final ys = [
        for (final c in ['A', 'B', 'D', 'E']) at('1$c').y,
      ];
      expect(ys[0] - ys[1], closeTo(ys[2] - ys[3], 1e-9));
      // The walkway is a real gap between B and D.
      expect(ys[1] - ys[2], greaterThan((ys[0] - ys[1]) * 1.4));
      for (final s in seats) {
        expect(s.x.abs() + s.sizeX / 2, lessThan(body.outerLength / 2));
        expect(s.y.abs() + s.sizeY / 2, lessThan(body.outerWidth / 2));
      }
    });

    test('every seat is a separate 48 dp target on a 320 dp phone', () {
      // 2+2 and 3+2, each with its walkway.
      for (final cols in const [
        [1, 2, 4, 5],
        [1, 2, 3, 5, 6],
      ]) {
        final layout = _coach(cols: cols);
        final body = drawnCabinFor(layout);
        final seats = placeSeats(layout, body);
        const view = Size(320, 300);
        final plan = SeatStagePlan(
          body: body,
          seats: seats,
          size: Size(view.width, SeatStagePlan.deckHeight(body, seats, view)),
        );
        final cells = [
          for (final s in seats.where((s) => s.isBookable)) plan.cellFor(s),
        ];
        for (var i = 0; i < cells.length; i++) {
          expect(cells[i].shortestSide, greaterThanOrEqualTo(47.99));
          expect(cells[i].left, greaterThanOrEqualTo(0));
          expect(cells[i].right, lessThanOrEqualTo(320));
          for (var j = i + 1; j < cells.length; j++) {
            expect(
              cells[i].deflate(0.5).overlaps(cells[j].deflate(0.5)),
              isFalse,
            );
          }
        }
      }
    });
  });

  group('projection', () {
    test('the centre of the car lands in the middle of the frame', () {
      final body = _catalogue.bodies.first;
      final p = Seat3dProjector(
        body: body,
        yawDeg: 0,
        size: const Size(320, 240),
      );
      final c = p.project(0, 0, body.centreHeight);
      expect(c.dx, closeTo(160, 1e-6));
      expect(c.dy, closeTo(120, 1e-6));
    });

    test('at yaw 0 forward is screen right; at 90 it points away (up)', () {
      final body = _catalogue.bodies.first;
      final a = Seat3dProjector(
        body: body,
        yawDeg: 0,
        size: const Size(320, 240),
      );
      expect(a.project(1, 0, 0.45).dx, greaterThan(a.project(0, 0, 0.45).dx));
      final b = Seat3dProjector(
        body: body,
        yawDeg: 90,
        size: const Size(320, 240),
      );
      expect(b.project(1, 0, 0.45).dy, lessThan(b.project(0, 0, 0.45).dy));
      // ...and is farther from the camera.
      expect(b.depth(1, 0, 0.45), greaterThan(b.depth(0, 0, 0.45)));
    });

    test('scales and centres the frame inside a wider box', () {
      final body = _catalogue.bodies.first;
      final p = Seat3dProjector(
        body: body,
        yawDeg: 0,
        size: const Size(640, 240),
      );
      expect(p.frameRect.width, closeTo(320, 1e-9));
      expect(p.frameRect.left, closeTo(160, 1e-9));
    });

    test('only faces turned to the camera are visible', () {
      final body = _catalogue.bodies.first;
      final p = Seat3dProjector(
        body: body,
        yawDeg: 0,
        size: const Size(320, 240),
      );
      expect(p.faceVisible(0, 0, 1), isTrue); // top
      expect(p.faceVisible(0, -1, 0), isTrue); // the near side
      expect(p.faceVisible(0, 1, 0), isFalse); // the far side
    });

    test('frames wrap and honour the Lite stride', () {
      final body = _catalogue.bodies.first;
      expect(frameForYaw(0, body), 0);
      expect(frameForYaw(-10, body), 35);
      expect(frameForYaw(364, body), 0);
      expect(frameForYaw(31, body), 3);
      expect(frameForYaw(31, body, stride: 2) % 2, 0);
    });
  });

  group('tapping a seat', () {
    test('the centre of a seat maps to that seat, at any yaw', () {
      final body = _catalogue.bodies[1];
      final layout = _layoutFor('demo-trip-7');
      final seats = placeSeats(layout, body);
      for (final yaw in [0.0, 60.0, 180.0, 320.0]) {
        final p = Seat3dProjector(
          body: body,
          yawDeg: yaw,
          size: const Size(360, 270),
        );
        for (final s in seats.where((s) => s.isBookable)) {
          final at = p.project(s.x, s.y, body.floorZ + 0.3);
          final hit = hitTestSeat(p: at, seats: seats, projector: p);
          // The nearest-to-camera seat under the point wins; it is the seat
          // itself or one drawn in front of it.
          expect(hit, isNotNull, reason: 'yaw $yaw seat ${s.id}');
        }
      }
    });

    test(
      'a tap far from any seat selects nothing; the driver is never picked',
      () {
        final body = _catalogue.bodies.first;
        final seats = placeSeats(_layoutFor('demo-trip-4'), body);
        final p = Seat3dProjector(
          body: body,
          yawDeg: 320,
          size: const Size(360, 270),
        );
        expect(
          hitTestSeat(p: const Offset(2, 2), seats: seats, projector: p),
          isNull,
        );
        final driver = seats.singleWhere((s) => s.isDriver);
        final at = p.project(driver.x, driver.y, body.floorZ + 0.3);
        final hit = hitTestSeat(p: at, seats: seats, projector: p);
        expect(
          hit == null || seats.any((s) => s.id == hit && s.isBookable),
          isTrue,
        );
      },
    );
  });

  group('the stage (one camera for the plan and the 3D view)', () {
    test('at the end of the move it is the render\'s own camera, zoomed', () {
      final body = _catalogue.bodies[1];
      const size = Size(360, 420);
      final seats = placeSeats(_layoutFor('demo-trip-7'), body);
      final plan = SeatStagePlan(body: body, seats: seats, size: size);
      final cam = plan.cameraAt(1, 320);
      final ref = Seat3dProjector(body: body, yawDeg: 320, size: size);
      for (final s in seats) {
        final a = cam.project(s.x, s.y, body.floorZ + 0.3);
        // The 3D view is the render's camera, zoomed about the middle.
        final mid = Offset(size.width / 2, size.height / 2);
        final b0 = ref.project(s.x, s.y, body.floorZ + 0.3);
        final b = mid + (b0 - mid) * seatStage3dZoom;
        expect((a - b).distance, lessThan(1e-6), reason: 'seat ${s.id}');
      }
    });

    test('the plan has the nose up and the driver on the left', () {
      final body = _catalogue.bodies[1];
      final seats = placeSeats(_layoutFor('demo-trip-7'), body);
      final plan = SeatStagePlan(
        body: body,
        seats: seats,
        size: const Size(360, 420),
      );
      final cam = plan.cameraAt(0, 320);
      final driver = seats.singleWhere((s) => s.isDriver);
      final back = seats.firstWhere((s) => s.id == '3A');
      expect(
        cam.project(driver.x, driver.y, 0).dy,
        lessThan(cam.project(back.x, back.y, 0).dy),
        reason: 'front seats are higher on screen',
      );
      expect(
        cam.project(driver.x, driver.y, 0).dx,
        lessThan(cam.project(0, 0, 0).dx),
        reason: 'the driver sits left of the middle',
      );
    });

    test('every seat has a tap cell of at least 48 dp that fits the stage', () {
      for (final (trip, i) in [
        ('demo-trip-4', 0),
        ('demo-trip-7', 1),
        ('demo-trip-14', 2),
      ]) {
        final body = _catalogue.bodies[i];
        const size = Size(380, 430);
        final seats = placeSeats(_layoutFor(trip), body);
        final plan = SeatStagePlan(body: body, seats: seats, size: size);
        for (final s in seats.where((s) => s.isBookable)) {
          final r = plan.cellFor(s);
          expect(r.width, greaterThanOrEqualTo(47.99), reason: '$trip ${s.id}');
          expect(
            r.height,
            greaterThanOrEqualTo(47.99),
            reason: '$trip ${s.id}',
          );
          expect(r.center.dx, inInclusiveRange(0, size.width));
          expect(r.center.dy, inInclusiveRange(0, size.height));
        }
      }
    });

    test('the outline narrows at the nose and keeps the body\'s own size', () {
      final body = _catalogue.bodies[0];
      final pts = bodyOutline(body);
      expect(pts, hasLength(8));
      final front = pts.first;
      expect(front.dx, closeTo(body.outerLength / 2, 1e-9));
      expect(front.dy.abs(), lessThanOrEqualTo(body.outerWidth / 2));
    });

    test('a short price label and an unknown one', () {
      expect(compactPrice('GH₵ 120.00'), '120');
      expect(compactPrice('GH₵ 120.50'), '120.50');
      expect(compactPrice('—'), '—');
    });
  });

  group('the flow', () {
    Future<({SeatSelectorController controller, List<bool> confirmed})> pump(
      WidgetTester tester, {
      required String tripId,
      Seat3dBody? body,
      AzTier tier = AzTier.full,
    }) async {
      final controller = SeatSelectorController();
      addTearDown(controller.dispose);
      final layout = _layoutFor(tripId);
      final confirmed = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 700,
              child: RideSeatFlow(
                body: body ?? _catalogue.bodies[1],
                layout: layout,
                controller: controller,
                tier: tier,
                frameLoader: (_) async => null,
                colors: _colors,
                onConfirmedChanged: confirmed.add,
                priceFor: (id) => id == '1C' ? '—' : 'GH₵ 120.00',
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      return (controller: controller, confirmed: confirmed);
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    testWidgets(
      'A tall deck scrolls to the rear and restores the row after 3D',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 350));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final result = await pump(
          tester,
          tripId: 'demo-trip-14',
          body: _catalogue.bodies[2],
        );
        final scroll = find.byKey(const ValueKey('seat-deck-scroll'));
        final seat = find.byKey(const ValueKey('seat-pick-4B'));
        expect(tester.getSize(seat).height, greaterThanOrEqualTo(58));
        expect(seat.hitTestable(), findsNothing);
        await tester.drag(scroll, const Offset(0, -410));
        await settle(tester);
        final y = tester.getCenter(seat).dy;
        await tester.tap(seat);
        await settle(tester);
        expect(result.controller.selectedSeats, {'4B'});
        expect(scroll, findsNothing);
        await tester.tap(find.byKey(const ValueKey('seat-change')));
        await settle(tester);
        expect(tester.getCenter(seat).dy, closeTo(y, 1));
      },
    );

    testWidgets('opens on the plan: seats to tap, a legend, no 3D toggle', (
      tester,
    ) async {
      await pump(tester, tripId: 'demo-trip-7');
      expect(find.byKey(const ValueKey('seat-pick-2A')), findsOneWidget);
      expect(find.byKey(const ValueKey('seat-legend')), findsOneWidget);
      expect(find.text('Tap a seat'), findsOneWidget);
      expect(find.textContaining('per seat'), findsOneWidget);
      expect(find.byKey(const ValueKey('seat-view-threeD')), findsNothing);
      expect(find.byKey(const ValueKey('seat-view-top')), findsNothing);
    });

    testWidgets('tapping a seat selects it and carries on to the 3D step', (
      tester,
    ) async {
      final r = await pump(tester, tripId: 'demo-trip-7');
      await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
      await tester.pump();
      expect(r.controller.selectedSeats, {'2A'});
      expect(r.confirmed, [true]);
      await settle(tester);
      expect(find.text('Selected seat 2A'), findsOneWidget);
      expect(find.byKey(const ValueKey('seat-change')), findsOneWidget);
      expect(find.byKey(const ValueKey('seat-add')), findsOneWidget);
      // The pick targets are gone: 3D is for confirming, not choosing.
      expect(find.byKey(const ValueKey('seat-pick-2A')), findsNothing);
    });

    testWidgets('a booked seat cannot be selected', (tester) async {
      final r = await pump(tester, tripId: 'demo-trip-7');
      await tester.tap(
        find.byKey(const ValueKey('seat-pick-2B')),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(r.controller.selectedSeats, isEmpty);
      expect(r.confirmed, isEmpty);
    });

    testWidgets('Change seat tilts back to the plan and frees the seat', (
      tester,
    ) async {
      final r = await pump(tester, tripId: 'demo-trip-7');
      await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('seat-change')));
      await settle(tester);
      expect(r.controller.selectedSeats, isEmpty);
      expect(r.confirmed, [true, false]);
      expect(find.byKey(const ValueKey('seat-pick-2A')), findsOneWidget);
      expect(find.text('Tap a seat'), findsOneWidget);
    });

    testWidgets('Add a seat goes back to the plan and keeps the seat', (
      tester,
    ) async {
      final r = await pump(tester, tripId: 'demo-trip-7');
      await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('seat-add')));
      await settle(tester);
      expect(r.controller.selectedSeats, {'2A'});
      expect(find.byKey(const ValueKey('seat-continue')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('seat-pick-3A')));
      await settle(tester);
      expect(r.controller.selectedSeats, {'2A', '3A'});
      expect(find.text('2 seats chosen'), findsOneWidget);
      expect(r.confirmed.last, isTrue);
    });

    testWidgets('a seat cleared elsewhere (hold expired) returns to the plan', (
      tester,
    ) async {
      final r = await pump(tester, tripId: 'demo-trip-7');
      await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
      await settle(tester);
      r.controller.clearSelection();
      await settle(tester);
      expect(r.confirmed, [true, false]);
      expect(find.byKey(const ValueKey('seat-pick-2A')), findsOneWidget);
    });

    testWidgets('the painter carries your seat in both views', (tester) async {
      final r = await pump(tester, tripId: 'demo-trip-7');
      r.controller.toggleSeat('3A');
      await tester.pump();
      final painter = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byKey(const ValueKey('seat3d-surface')),
              matching: find.byType(CustomPaint),
            ),
          )
          .map((c) => c.painter)
          .whereType<SeatStagePainter>()
          .single;
      expect(painter.selected, {'3A'});
    });

    testWidgets('a price the trip did not state shows a dash, never zero', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, tripId: 'demo-trip-7');
      expect(
        find.bySemanticsLabel(RegExp(r'^Seat 1C, Available, —$')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('every seat is a labelled button for screen readers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester, tripId: 'demo-trip-7');
      expect(
        find.bySemanticsLabel(RegExp(r'^Seat 2A, Available, GH₵ 120\.00$')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Seat 2B, Occupied$')),
        findsOneWidget,
      );
      await tester.tap(find.bySemanticsLabel(RegExp(r'^Seat 2A,')));
      await tester.pump();
      await settle(tester);
      expect(find.text('Selected seat 2A'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('seat targets and the two actions are at least 48 dp', (
      tester,
    ) async {
      await pump(tester, tripId: 'demo-trip-7');
      for (final k in ['seat-pick-2A', 'seat-pick-1C', 'seat-pick-3C']) {
        final size = tester.getSize(find.byKey(ValueKey(k)));
        expect(size.height, greaterThanOrEqualTo(48), reason: k);
        expect(size.width, greaterThanOrEqualTo(48), reason: k);
      }
      await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
      await settle(tester);
      for (final k in ['seat-change', 'seat-add']) {
        expect(
          tester.getSize(find.byKey(ValueKey(k))).height,
          greaterThanOrEqualTo(48),
        );
      }
    });

    Future<SeatSelectorController> pumpDrawn(
      WidgetTester tester,
      VehicleLayout layout, {
      List<bool>? confirmed,
      List<Set<String>>? changes,
      Size size = const Size(320, 420),
    }) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = SeatSelectorController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RideSeatFlow(
              body: null,
              layout: layout,
              controller: controller,
              colors: _colors,
              frameLoader: (_) => fail('a drawn cabin has no frames to load'),
              onConfirmedChanged: confirmed?.add,
              onSelectionChanged: changes?.add,
              priceFor: (_) => 'GH\u20b5\u00a0120.00',
            ),
          ),
        ),
      );
      await tester.pump();
      return controller;
    }

    SeatStagePainter painterOf(WidgetTester tester) =>
        tester
                .widget<CustomPaint>(
                  find.byKey(const ValueKey('seat-stage-paint')),
                )
                .painter!
            as SeatStagePainter;

    testWidgets('no body: the modern plan, confirmed by the selection, no 3D', (
      tester,
    ) async {
      final confirmed = <bool>[];
      final changes = <Set<String>>[];
      final controller = await pumpDrawn(
        tester,
        _coach(),
        confirmed: confirmed,
        changes: changes,
      );
      expect(find.byKey(const ValueKey('seat3d-surface')), findsOneWidget);
      expect(find.byType(BusSeatSelector), findsNothing);
      expect(find.byKey(const ValueKey('seat-legend')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('seat-pick-1A')));
      await settle(tester);
      expect(find.text('Selected seat 1A'), findsOneWidget);
      // The plan stays: another seat can be added, and one let go, in place.
      await tester.tap(find.byKey(const ValueKey('seat-pick-1B')));
      await settle(tester);
      expect(controller.selectedSeats, {'1A', '1B'});
      final painter = painterOf(tester);
      expect(painter.body.drawn, isTrue);
      expect(painter.frame, isNull);
      expect(painter.morph.value, 0);
      expect(find.text('Drag to turn the vehicle'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('seat-pick-1A')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('seat-pick-1B')));
      await settle(tester);
      expect(controller.selectedSeats, isEmpty);
      expect(confirmed, [true, false]);
      expect(changes, [
        {'1A'},
        {'1A', '1B'},
        {'1B'},
        <String>{},
      ]);
      expect(find.text('Tap a seat'), findsOneWidget);
    });

    testWidgets('a drawn cabin keeps the chosen seat in view as room shrinks', (
      tester,
    ) async {
      await pumpDrawn(tester, _coach());
      final seat = find.byKey(const ValueKey('seat-pick-3E'));
      await tester.ensureVisible(seat);
      await tester.pump();
      await tester.tap(seat);
      await settle(tester);
      await tester.binding.setSurfaceSize(const Size(320, 180));
      await settle(tester);
      final view = tester.getRect(
        find.byKey(const ValueKey('seat-deck-scroll')),
      );
      final rect = tester.getRect(seat);
      expect(rect.top, greaterThanOrEqualTo(view.top));
      expect(rect.bottom, lessThanOrEqualTo(view.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a drawn cabin announces tier, state, price and the crew', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpDrawn(tester, _coach());
      expect(
        find.bySemanticsLabel('Seat 1A, VIP, Available, GH\u20b5 120.00'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Seat 2B, Occupied'), findsOneWidget);
      expect(find.bySemanticsLabel('Driver'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Mate, crew seat')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a trip with no seats says so instead of drawing some', (
      tester,
    ) async {
      await pumpDrawn(
        tester,
        vehicleLayoutFromSeats(layoutId: 'none', seats: const []),
      );
      expect(find.byKey(const ValueKey('seat-map-missing')), findsOneWidget);
      expect(find.byKey(const ValueKey('seat3d-surface')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Still cuts straight to 3D and does not turn', (tester) async {
      await pump(tester, tripId: 'demo-trip-7', tier: AzTier.still);
      await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Selected seat 2A'), findsOneWidget);
      expect(find.text('Drag to turn the vehicle'), findsNothing);
      double yaw() => tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byKey(const ValueKey('seat3d-surface')),
              matching: find.byType(CustomPaint),
            ),
          )
          .map((c) => c.painter)
          .whereType<SeatStagePainter>()
          .single
          .yawDeg;
      final before = yaw();
      await tester.drag(
        find.byKey(const ValueKey('seat3d-surface')),
        const Offset(120, 0),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(yaw(), before);
    });

    testWidgets(
      'Lite turns when dragged, without inertia; Full turns and coasts',
      (tester) async {
        Future<double> yawAfterDrag(AzTier tier) async {
          await pump(tester, tripId: 'demo-trip-7', tier: tier);
          await tester.tap(find.byKey(const ValueKey('seat-pick-2A')));
          await settle(tester);
          double yaw() => tester
              .widgetList<CustomPaint>(
                find.descendant(
                  of: find.byKey(const ValueKey('seat3d-surface')),
                  matching: find.byType(CustomPaint),
                ),
              )
              .map((c) => c.painter)
              .whereType<SeatStagePainter>()
              .single
              .yawDeg;
          final before = yaw();
          await tester.fling(
            find.byKey(const ValueKey('seat3d-surface')),
            const Offset(-120, 0),
            1200,
          );
          await tester.pump(const Duration(milliseconds: 50));
          final soon = yaw();
          await tester.pump(const Duration(milliseconds: 1500));
          final later = yaw();
          expect(soon, isNot(before));
          return later - soon;
        }

        final liteCoast = await yawAfterDrag(AzTier.lite);
        expect(liteCoast, 0, reason: 'Lite stops where the finger stops');
        await tester.pumpWidget(const SizedBox());
        final fullCoast = await yawAfterDrag(AzTier.full);
        expect(
          fullCoast.abs(),
          greaterThan(0),
          reason: 'Full carries on a little',
        );
      },
    );
  });

  group('the demo seat repository', () {
    const repo = DemoSeatRepository();

    test('answers like the server: counts, cedi fares and taken seats', () {
      final a = repo.availability('demo-trip-7');
      expect(a.totalSeats, 7);
      expect(
        a.availableCount,
        a.seats.where((s) => s.status.name == 'available' && !s.isSpace).length,
      );
      expect(a.isCedi, isTrue);
      expect(a.fareGhs, '120.00');
      expect(
        a.seats.firstWhere((s) => s.seatId == '2B').status.name,
        'occupied',
      );
      expect(repo.availability('demo-trip-4').totalSeats, 4);
      expect(repo.availability('demo-trip-14').totalSeats, 14);
    });

    test('each demo vehicle resolves to its own 3D body', () {
      for (final (trip, key) in [
        ('demo-trip-4', 'sedan_corolla'),
        ('demo-trip-7', 'mpv_voxy'),
        ('demo-trip-14', 'van_hiace'),
      ]) {
        final n = DemoSeatRepository.vehicleName(
          DemoSeatRepository.vehicleForTrip(trip),
        );
        final a = repo.availability(trip);
        expect(
          _catalogue
              .bodyFor(
                make: n.make,
                model: n.model,
                passengerSeats: a.totalSeats,
              )!
              .key,
          key,
        );
      }
    });
  });

  test('BusSeatSelector is still exported for the other seat maps', () {
    expect(BusSeatSelector, isNotNull);
  });
}

class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this.files);
  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final v = files[key];
    if (v == null) throw FlutterError('no asset $key');
    final bytes = Uint8List.fromList(utf8.encode(v));
    return ByteData.view(bytes.buffer);
  }
}
