import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:azaman/models/business_models.dart';
import 'package:azaman/utils/business_hours.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/marketplace/nearby_map.dart';
import 'package:azaman/widgets/marketplace/nearby_pins.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _here = LatLng(5.56, -0.19);

BusinessLocation place(
  String id, {
  double north = 0, // metres from the user
  double east = 0,
  String category = 'FOOD_BEVERAGE',
  String? cover,
  String openState = 'open',
  bool presence = false,
}) => BusinessLocation.fromJson({
  'id': id,
  'businessProfileId': 'bp-$id',
  'label': 'Branch',
  'address': 'Accra',
  'latitude': _here.latitude + north / 111320,
  'longitude': _here.longitude + east / 110800,
  'galleryUrls': <String>[],
  'isPrimary': true,
  'isActive': true,
  'distanceKm': 0.35,
  'openState': openState,
  'hasPresence': presence,
  'businessProfile': {
    'id': 'bp-$id',
    'bizId': 'biz-$id',
    'businessName': 'Store $id',
    'category': category,
    if (cover != null) 'coverPhotoUrl': cover,
  },
});

void main() {
  group('which pins are drawn', () {
    test('far places are cards; close ones become a numbered circle', () {
      final pins = layoutPins([
        place('a'),
        place('b', north: 1200),
        place('c', north: 1230, presence: true),
      ], zoom: 14);
      expect(pins.map((p) => p.kind), [PinKind.cluster, PinKind.card]);
      expect(pins.first.places.map((p) => p.id), ['b', 'c']);
      expect(pins.first.hasPresence, isTrue);

      // Closer in, the same two stand apart.
      final near = layoutPins([
        place('b', north: 1200),
        place('c', north: 1230),
      ], zoom: 19);
      expect(near.where((p) => p.kind == PinKind.cluster), isEmpty);
    });

    test('the nearest place keeps its picture; one behind it is a dot', () {
      final pins = layoutPins([
        place('near'),
        place('behind', north: 420),
      ], zoom: 14);
      expect(
        {for (final p in pins) p.id: p.kind},
        {'near': PinKind.card, 'behind': PinKind.dot},
      );
    });

    test('the chosen place leaves its group and stands alone', () {
      final pins = layoutPins(
        [place('a'), place('b', north: 5)],
        zoom: 14,
        selectedId: 'b',
      );
      expect(pins.firstWhere((p) => p.id == 'b').kind, PinKind.card);
      expect(pins.any((p) => p.kind == PinKind.cluster), isFalse);
    });

    test('a place without a position has no pin', () {
      final online = BusinessLocation.fromJson({
        'id': 'web',
        'businessProfileId': 'x',
        'galleryUrls': <String>[],
      });
      expect(layoutPins([online], zoom: 14), isEmpty);
    });
  });

  test('facts leave out what is not known', () {
    expect(placeFacts(place('a', presence: true)), 'Open · 350 m · Presence');
    expect(placeFacts(place('a', openState: 'unknown')), '350 m');
    expect(placeFacts(place('a', openState: 'closed')), 'Closed · 350 m');
  });

  test('an older server gives no open state: the weekly hours answer', () {
    final p = BusinessLocation.fromJson({
      'id': 'a',
      'businessProfileId': 'x',
      'galleryUrls': <String>[],
      'operatingHours': <String, dynamic>{'wed': '8:00-17:00'},
    });
    expect(p.hasPresence, isFalse);
    expect(p.openStateNow(DateTime.utc(2026, 12, 23, 9)), OpenState.open);
    expect(p.openStateNow(DateTime.utc(2026, 12, 23, 18)), OpenState.closed);
    expect(p.openStateNow(DateTime.utc(2026, 12, 24, 9)), OpenState.unknown);
  });

  group('the map', () {
    late Set<Marker> markers;
    late Set<Circle> circles;
    late List<String> opened;

    Future<void> show(
      WidgetTester tester,
      List<BusinessLocation> places, {
      bool loading = false,
      bool failed = false,
      bool hasMore = false,
      VoidCallback? onMore,
      VoidCallback? onRetry,
      ValueChanged<String?>? onCategory,
      AzTierOverride tier = AzTierOverride.still,
      PinPhotoLoader? photos,
    }) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(400, 700),
                disableAnimations: tier == AzTierOverride.still,
              ),
              child: Scaffold(
                body: NearbyMap(
                  places: places,
                  here: _here,
                  loading: loading,
                  failed: failed,
                  hasMore: hasMore,
                  onMore: onMore ?? () {},
                  onRetry: onRetry ?? () {},
                  onOpen: (p) => opened.add(p.id),
                  onCategory: onCategory,
                  photoLoader: photos ?? (_, __) async => null,
                  canvasBuilder: (m, c) {
                    markers = m;
                    circles = c;
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ),
        ),
      );
      // Drawing a pin is real work outside the test clock.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
    }

    Marker marker(String id) =>
        markers.firstWhere((m) => m.markerId.value == id);

    setUp(() => opened = []);

    testWidgets('first tap shows the facts, second opens the store', (
      tester,
    ) async {
      await show(tester, [place('a', presence: true), place('b', east: 1500)]);
      expect(find.text('2 places near you'), findsOneWidget);
      expect(marker('a').icon, isA<BytesMapBitmap>());

      marker('a').onTap!();
      await tester.pump();
      expect(find.text('Store a'), findsOneWidget);
      expect(find.text('Open · 350 m · Presence'), findsOneWidget);
      expect(find.text('View'), findsOneWidget);
      expect(marker('b').alpha, lessThan(1));
      // Still a picture while the larger one is drawn.
      expect(marker('a').icon, isA<BytesMapBitmap>());
      expect(opened, isEmpty);

      marker('a').onTap!();
      expect(opened, ['a']);
    });

    testWidgets('places at one address open as a list', (tester) async {
      await show(tester, [place('a'), place('b', north: 2)]);
      markers.firstWhere((m) => m.markerId.value != 'me').onTap!();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Store b'));
      expect(opened, ['b']);
    });

    testWidgets('pins stay while a new search runs', (tester) async {
      await show(tester, [place('a')]);
      await show(tester, const [], loading: true);
      expect(markers.map((m) => m.markerId.value), contains('a'));
      expect(find.text('Looking for places near you'), findsOneWidget);
      await show(tester, const []);
      expect(markers.map((m) => m.markerId.value), isNot(contains('a')));
      expect(find.text('No places near you yet'), findsOneWidget);
    });

    testWidgets('a failure is not "no places", and can be tried again', (
      tester,
    ) async {
      var retries = 0;
      await show(tester, const [], failed: true, onRetry: () => retries++);
      expect(find.text('Could not load places near you'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(retries, 1);
    });

    testWidgets('more places are fetched, and the count says so', (
      tester,
    ) async {
      var asked = 0;
      await show(tester, [place('a')], hasMore: true, onMore: () => asked++);
      expect(asked, 1);
      expect(find.text('1+ places near you'), findsOneWidget);
    });

    testWidgets('the category row picks a category', (tester) async {
      final picked = <String?>[];
      await show(tester, [place('a')], onCategory: picked.add);
      await tester.tap(find.text('Fuel'));
      expect(picked, ['FUEL']);
      expect(find.text('Ride'), findsNothing);
    });

    testWidgets('only Presence places have rings, and reduced motion holds '
        'them still', (tester) async {
      await show(tester, [place('a'), place('b', east: 1500, presence: true)]);
      expect(circles, hasLength(1));
      final before = circles.single.radius;
      await tester.pump(const Duration(seconds: 1));
      expect(circles.single.radius, before);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('otherwise the rings spread', (tester) async {
      await show(tester, [
        place('b', presence: true),
      ], tier: AzTierOverride.auto);
      final before = circles.first.radius;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 100));
      expect(circles.first.radius, isNot(before));
      await tester.pumpWidget(const SizedBox());
    });
  });

  // Not a comparison: draws every pin so a person can look at them.
  test('every pin draws', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final out = Platform.environment['PIN_SHEET'];
    if (out != null) {
      final fonts =
          json.decode(await rootBundle.loadString('FontManifest.json')) as List;
      for (final f in fonts.cast<Map<String, dynamic>>()) {
        final loader = FontLoader(f['family'] as String);
        for (final a in f['fonts'] as List) {
          loader.addFont(rootBundle.load((a as Map)['asset'] as String));
        }
        await loader.load();
      }
    }
    final bytes = await File('test/fixtures/images/jollof.jpg').readAsBytes();
    final photo = (await (await ui.instantiateImageCodec(
      bytes,
      targetWidth: 320,
    )).getNextFrame()).image;
    for (final dark in [true, false]) {
      final painter = PinPainter(dark: dark, fontFamily: 'Inter');
      final arts = [
        painter.card(place('1'), photo: photo),
        painter.card(place('2', presence: true), photo: photo),
        painter.card(place('3', category: 'FUEL')),
        painter.card(place('4', openState: 'closed'), photo: photo),
        painter.card(
          place('Osu', presence: true),
          photo: photo,
          selected: true,
        ),
        painter.dot(hasPresence: false),
        painter.dot(hasPresence: true),
        painter.cluster(7, hasPresence: false),
        painter.cluster(42, hasPresence: true),
        painter.me(null),
        painter.me(photo),
      ];
      for (final art in arts) {
        expect((await PinPainter.png(art, 2)).length, greaterThan(100));
      }
      if (out == null) continue;
      final width = arts.fold<double>(0, (w, a) => w + a.size.width);
      final sheet = (
        size: Size(width, 200),
        ground: Offset.zero,
        paint: (Canvas c) {
          c.drawPaint(Paint()..color = Color(dark ? 0xFF1F2C41 : 0xFFECE8E0));
          var x = 0.0;
          for (final a in arts) {
            c.save();
            c.translate(x, 142 - a.ground.dy);
            a.paint(c);
            c.restore();
            x += a.size.width;
          }
        },
      );
      await File(
        '$out/pins-${dark ? 'dark' : 'light'}.png',
      ).writeAsBytes(await PinPainter.png(sheet, 2));
    }
  });
}
