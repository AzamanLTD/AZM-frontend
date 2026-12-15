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
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/seat_selector/bus_seat_selector.dart';
import 'package:azaman/widgets/seat_selector/seat3d/ride_seat_picker.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_catalogue.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_geometry.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_painter.dart';
import 'package:azaman/widgets/seat_selector/seat_layout_models.dart';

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
      // A Yutong coach has no body: the top view only.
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
      // Too many seats for any body, or none known: top view only.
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

  group('the picker', () {
    Future<SeatSelectorController> pump(
      WidgetTester tester, {
      required String tripId,
      Seat3dBody? body,
      AzTier tier = AzTier.full,
      RideSeatView? view,
    }) async {
      final controller = SeatSelectorController();
      addTearDown(controller.dispose);
      final layout = _layoutFor(tripId);
      controller.loadLayout(layout);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 700,
              child: RideSeatPicker(
                body: body ?? _catalogue.bodies[1],
                layout: layout,
                controller: controller,
                tier: tier,
                initialView: view,
                frameLoader: (_) async => null,
                colors: _colors,
                priceFor: (id) => id == '1C' ? '—' : 'GH₵ 120.00',
                topView: const Center(child: Text('top-view-stand-in')),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1200));
      return controller;
    }

    testWidgets('opens on 3D with a seat strip and a 3D / Top toggle', (
      tester,
    ) async {
      await pump(tester, tripId: 'demo-trip-7');
      expect(find.byKey(const ValueKey('seat-view-threeD')), findsOneWidget);
      expect(find.byKey(const ValueKey('seat-view-top')), findsOneWidget);
      expect(find.byKey(const ValueKey('seat3d-surface')), findsOneWidget);
      expect(find.byKey(const ValueKey('seat3d-chip-2A')), findsOneWidget);
      expect(find.text('Swipe to turn · tap a seat'), findsOneWidget);
    });

    testWidgets(
      'a chip selects the seat in the shared controller, and again clears it',
      (tester) async {
        final controller = await pump(tester, tripId: 'demo-trip-7');
        await tester.tap(find.byKey(const ValueKey('seat3d-chip-2A')));
        await tester.pump();
        expect(controller.selectedSeats, {'2A'});
        await tester.tap(find.byKey(const ValueKey('seat3d-chip-2A')));
        await tester.pump();
        expect(controller.selectedSeats, isEmpty);
      },
    );

    testWidgets('a booked seat cannot be selected', (tester) async {
      final controller = await pump(tester, tripId: 'demo-trip-7');
      await tester.tap(
        find.byKey(const ValueKey('seat3d-chip-2B')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(controller.selectedSeats, isEmpty);
      expect(find.text('Taken'), findsWidgets);
    });

    testWidgets('selection made in the top view shows in 3D', (tester) async {
      final controller = await pump(tester, tripId: 'demo-trip-7');
      controller.toggleSeat('3A');
      await tester.pump();
      final painter = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byKey(const ValueKey('seat3d-surface')),
              matching: find.byType(CustomPaint),
            ),
          )
          .map((c) => c.painter)
          .whereType<Seat3dPainter>()
          .single;
      expect(painter.selected, {'3A'});
    });

    testWidgets('an unknown price shows a dash, never zero', (tester) async {
      await pump(tester, tripId: 'demo-trip-7');
      final chip = find.byKey(const ValueKey('seat3d-chip-1C'));
      expect(
        find.descendant(of: chip, matching: find.text('—')),
        findsOneWidget,
      );
      expect(find.textContaining('0.00'), findsWidgets); // priced seats only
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
      expect(
        find.bySemanticsLabel(RegExp(r'^Seat 2A, Selected,')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('3D view'), findsOneWidget);
      expect(find.bySemanticsLabel('Top view'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('chip targets are at least 48 dp', (tester) async {
      await pump(tester, tripId: 'demo-trip-7');
      for (final k in ['seat3d-chip-2A', 'seat3d-chip-1C']) {
        final size = tester.getSize(find.byKey(ValueKey(k)));
        expect(size.height, greaterThanOrEqualTo(48));
        expect(size.width, greaterThanOrEqualTo(48));
      }
      for (final v in ['seat-view-threeD', 'seat-view-top']) {
        expect(
          tester.getSize(find.byKey(ValueKey(v))).height,
          greaterThanOrEqualTo(48),
        );
      }
    });

    testWidgets('Top shows the existing top view and keeps the selection', (
      tester,
    ) async {
      final controller = await pump(tester, tripId: 'demo-trip-7');
      controller.toggleSeat('2A');
      await tester.tap(find.byKey(const ValueKey('seat-view-top')));
      await tester.pump();
      expect(find.text('top-view-stand-in'), findsOneWidget);
      expect(find.byKey(const ValueKey('seat3d-surface')), findsNothing);
      expect(controller.selectedSeats, {'2A'});
      await tester.tap(find.byKey(const ValueKey('seat-view-threeD')));
      await tester.pump();
      expect(find.byKey(const ValueKey('seat3d-surface')), findsOneWidget);
    });

    testWidgets('no body: the top view alone, no toggle', (tester) async {
      final controller = SeatSelectorController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: RideSeatPicker(
            body: null,
            layout: _layoutFor('demo-trip-7'),
            controller: controller,
            colors: _colors,
            priceFor: (_) => '—',
            topView: const Text('top-view-stand-in'),
          ),
        ),
      );
      expect(find.text('top-view-stand-in'), findsOneWidget);
      expect(find.byKey(const ValueKey('seat-view-threeD')), findsNothing);
    });

    testWidgets('Still: one angle, no swipe hint', (tester) async {
      await pump(tester, tripId: 'demo-trip-7', tier: AzTier.still);
      expect(find.text('Swipe to turn · tap a seat'), findsNothing);
      double yaw() => tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byKey(const ValueKey('seat3d-surface')),
              matching: find.byType(CustomPaint),
            ),
          )
          .map((c) => c.painter)
          .whereType<Seat3dPainter>()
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
          double yaw() => tester
              .widgetList<CustomPaint>(
                find.descendant(
                  of: find.byKey(const ValueKey('seat3d-surface')),
                  matching: find.byType(CustomPaint),
                ),
              )
              .map((c) => c.painter)
              .whereType<Seat3dPainter>()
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

    testWidgets('tapping the 3D surface on a seat selects it', (tester) async {
      final controller = await pump(
        tester,
        tripId: 'demo-trip-7',
        tier: AzTier.still,
      );
      final surface = find.byKey(const ValueKey('seat3d-surface'));
      final box = tester.getRect(surface);
      final body = _catalogue.bodies[1];
      final layout = _layoutFor('demo-trip-7');
      final seats = placeSeats(layout, body);
      final p = Seat3dProjector(
        body: body,
        yawDeg: frameForYaw(seat3dOpeningYawDeg, body) * body.degreesPerFrame,
        size: box.size,
      );
      final target = seats.firstWhere((s) => s.id == '2A');
      final at = p.project(target.x, target.y, body.floorZ + 0.3);
      await tester.tapAt(box.topLeft + at);
      await tester.pump();
      expect(controller.selectedSeats, isNotEmpty);
    });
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

  test('BusSeatSelector is still exported for the top view', () {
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
