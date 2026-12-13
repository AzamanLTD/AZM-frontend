import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/widgets/marketplace/nearby_business_row.dart';
import 'package:azaman/widgets/marketplace/nearby_map_markers.dart';

/// Outlets may have no GPS (online-only shops). A missing coordinate is
/// unknown, never 0: no pin at 0,0, no "0 km", no directions link.

Map<String, dynamic> _row({
  String id = 'loc-1',
  Object? latitude = 5.56,
  Object? longitude = -0.19,
  Object? distanceKm,
  bool includeCoords = true,
}) => {
  'id': id,
  'businessProfileId': 'bp-$id',
  'label': 'Branch $id',
  'address': 'Online only',
  'galleryUrls': <String>[],
  'isPrimary': true,
  'isActive': true,
  if (includeCoords) 'latitude': latitude,
  if (includeCoords) 'longitude': longitude,
  if (distanceKm != null) 'distanceKm': distanceKm,
  'businessProfile': {
    'id': 'bp-$id',
    'category': 'RETAIL',
    'businessName': 'Shop $id',
  },
};

void main() {
  group('BusinessLocation parsing', () {
    test('null coordinates stay null, never 0', () {
      final loc = BusinessLocation.fromJson(
        _row(latitude: null, longitude: null),
      );
      expect(loc.latitude, isNull);
      expect(loc.longitude, isNull);
      expect(loc.hasCoordinates, isFalse);
      expect(loc.directionsUrl, isNull);
    });

    test('absent coordinate keys parse like null', () {
      final loc = BusinessLocation.fromJson(_row(includeCoords: false));
      expect(loc.latitude, isNull);
      expect(loc.longitude, isNull);
      expect(loc.hasCoordinates, isFalse);
    });

    test('one missing coordinate is still no coordinates', () {
      final loc = BusinessLocation.fromJson(_row(longitude: null));
      expect(loc.hasCoordinates, isFalse);
      expect(loc.directionsUrl, isNull);
    });

    test('blank or garbage coordinate text is unknown, not 0', () {
      final loc = BusinessLocation.fromJson(
        _row(latitude: '', longitude: 'abc'),
      );
      expect(loc.latitude, isNull);
      expect(loc.longitude, isNull);
      expect(loc.hasCoordinates, isFalse);
    });

    test('numbers and numeric strings parse', () {
      final loc = BusinessLocation.fromJson(
        _row(latitude: '5.56', longitude: -0.19),
      );
      expect(loc.latitude, 5.56);
      expect(loc.longitude, -0.19);
      expect(loc.hasCoordinates, isTrue);
      expect(
        loc.directionsUrl,
        'https://www.google.com/maps/dir/?api=1&destination=5.56,-0.19',
      );
    });

    test('a genuine 0,0 is a real point and out-of-range is not', () {
      expect(
        BusinessLocation.fromJson(_row(latitude: 0, longitude: 0))
            .hasCoordinates,
        isTrue,
      );
      expect(
        BusinessLocation.fromJson(_row(latitude: 123, longitude: 5))
            .hasCoordinates,
        isFalse,
      );
    });
  });

  group('distance helpers', () {
    test('distance is hidden when the location has no coordinates', () {
      final loc = BusinessLocation.fromJson(
        _row(latitude: null, longitude: null, distanceKm: 3.2),
      );
      expect(loc.distanceKmOrNull, isNull);
    });

    test('distance is kept when coordinates exist, and null stays null', () {
      expect(
        BusinessLocation.fromJson(_row(distanceKm: 3.2)).distanceKmOrNull,
        3.2,
      );
      expect(BusinessLocation.fromJson(_row()).distanceKmOrNull, isNull);
    });

    test('sorting by distance puts unknown last and keeps ties stable', () {
      final a = BusinessLocation.fromJson(
        _row(id: 'no-gps-1', latitude: null, longitude: null),
      );
      final b = BusinessLocation.fromJson(_row(id: 'far', distanceKm: 9.0));
      final c = BusinessLocation.fromJson(
        _row(id: 'no-gps-2', latitude: null, longitude: null),
      );
      final d = BusinessLocation.fromJson(_row(id: 'near', distanceKm: 0.4));
      final e = BusinessLocation.fromJson(_row(id: 'unmeasured'));
      final input = [a, b, c, d, e];

      final sorted = BusinessLocation.sortedByDistance(input);

      expect(sorted.map((l) => l.id), [
        'near',
        'far',
        'no-gps-1',
        'no-gps-2',
        'unmeasured',
      ]);
      expect(input.map((l) => l.id), [
        'no-gps-1',
        'far',
        'no-gps-2',
        'near',
        'unmeasured',
      ], reason: 'the input list is not mutated');
    });
  });

  group('map markers', () {
    test('a location without coordinates gets no pin', () {
      final specs = buildNearbyMarkerSpecs([
        BusinessLocation.fromJson(_row(id: 'a')),
        BusinessLocation.fromJson(
          _row(id: 'online', latitude: null, longitude: null),
        ),
        BusinessLocation.fromJson(_row(id: 'b')),
      ]);
      expect(specs.map((s) => s.id), ['a', 'b']);
      expect(
        specs.any((s) => s.position.latitude == 0 && s.position.longitude == 0),
        isFalse,
      );
    });
  });

  group('Near You row', () {
    Future<void> pump(WidgetTester tester, BusinessLocation loc) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(body: NearbyBusinessRow(location: loc)),
          ),
        ),
      );
    }

    testWidgets('shows no distance for a location without coordinates', (
      tester,
    ) async {
      await pump(
        tester,
        BusinessLocation.fromJson(
          _row(latitude: null, longitude: null, distanceKm: 0),
        ),
      );
      expect(find.textContaining(' km'), findsNothing);
      expect(find.textContaining(' m away'), findsNothing);
      expect(find.text('Shop loc-1'), findsOneWidget);
    });

    testWidgets('still shows a real distance when coordinates exist', (
      tester,
    ) async {
      await pump(tester, BusinessLocation.fromJson(_row(distanceKm: 2.5)));
      expect(find.textContaining('2.5 km away'), findsOneWidget);
    });
  });
}
