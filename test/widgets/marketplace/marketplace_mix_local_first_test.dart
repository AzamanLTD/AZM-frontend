import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/nearby_location_resolver.dart';

class _RecordingSearchNotifier extends BusinessSearchNotifier {
  _RecordingSearchNotifier() : super(BusinessService());

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {}
}

class _FakeNearbyNotifier extends NearbySearchNotifier {
  _FakeNearbyNotifier() : super(BusinessService());

  int searchNearbyCalls = 0;
  double? lastLat;
  double? lastLng;
  String? lastCategory;

  @override
  Future<void> searchNearby({
    required double lat,
    required double lng,
    double radiusKm = 10,
    String? category,
    String? q,
    bool? verified,
  }) async {
    searchNearbyCalls++;
    lastLat = lat;
    lastLng = lng;
    lastCategory = category;
  }

  @override
  Future<void> loadMore() async {}

  void injectLocations(List<BusinessLocation> locations) {
    state = NearbySearchState(
      locations: locations,
      lat: 5.6,
      lng: -0.19,
      hasMore: true,
      nextPage: 1,
    );
  }
}

class _SilentRecordingResolver extends NearbyLocationResolver {
  const _SilentRecordingResolver(this.prompted);

  final _PromptLedger prompted;

  @override
  Future<Position> resolve() async {
    prompted.explicitResolveCalls++;
    return _position(5.603, -0.187);
  }

  @override
  Future<Position> resolveSilently() async => _position(5.603, -0.187);
}

class _SilentFailingResolver extends NearbyLocationResolver {
  const _SilentFailingResolver(this.prompted);

  final _PromptLedger prompted;

  @override
  Future<Position> resolve() async {
    prompted.explicitResolveCalls++;
    throw 'Location permission denied.';
  }

  @override
  Future<Position> resolveSilently() async {
    prompted.silentResolveCalls++;
    throw 'Location permission denied.';
  }
}

class _PromptLedger {
  int explicitResolveCalls = 0;
  int silentResolveCalls = 0;
}

Position _position(double lat, double lng) => Position(
  longitude: lng,
  latitude: lat,
  timestamp: DateTime.now(),
  accuracy: 10,
  altitude: 10,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

BusinessLocation _nearbyRow(String id, String name, {double? distanceKm}) =>
    BusinessLocation.fromJson({
      'id': id,
      'businessProfileId': 'bp-$id',
      'label': name,
      'address': 'Osu, Accra',
      'latitude': 5.56,
      'longitude': -0.19,
      'galleryUrls': <String>[],
      'isPrimary': true,
      'isActive': true,
      if (distanceKm != null) 'distanceKm': distanceKm,
      'businessProfile': {
        'bizId': 'BIZ-$id',
        'businessName': name,
        'category': 'RETAIL',
        'logoUrl': null,
        'isVerified': true,
        'averageRating': 4.5,
        'totalEscrows': 10,
      },
    });

Future<_FakeNearbyNotifier> _pumpHome(
  WidgetTester tester, {
  required NearbyLocationResolver resolver,
}) async {
  final nearby = _FakeNearbyNotifier();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        businessSearchProvider.overrideWith(
          (ref) => _RecordingSearchNotifier(),
        ),
        nearbySearchProvider.overrideWith((ref) => nearby),
      ],
      child: MaterialApp(
        home: MarketplaceHomeScreen(locationResolver: resolver),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
  return nearby;
}

Future<void> _enterMix(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  testWidgets('H1 — pressing Mix NEVER touches the prompting resolver', (
    tester,
  ) async {
    final ledger = _PromptLedger();
    final nearby = await _pumpHome(
      tester,
      resolver: _SilentRecordingResolver(ledger),
    );

    await _enterMix(tester);

    expect(ledger.explicitResolveCalls, 0);
    expect(nearby.searchNearbyCalls, 1);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('H2 — a valid position co-activates the proximity feed once', (
    tester,
  ) async {
    final ledger = _PromptLedger();
    final nearby = await _pumpHome(
      tester,
      resolver: _SilentRecordingResolver(ledger),
    );

    await _enterMix(tester);

    expect(nearby.searchNearbyCalls, 1);
    expect(nearby.lastLat, 5.603);
    expect(nearby.lastLng, -0.187);
    expect(
      find.byKey(const ValueKey('mix_proximity_strip')),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('H3 — no location: the honest OFF state, no prompt', (
    tester,
  ) async {
    final ledger = _PromptLedger();
    final nearby = await _pumpHome(
      tester,
      resolver: _SilentFailingResolver(ledger),
    );

    await _enterMix(tester);

    expect(ledger.silentResolveCalls, 1);
    expect(nearby.searchNearbyCalls, 0);
    expect(find.byKey(const ValueKey('mix_proximity_strip')), findsNothing);
    expect(find.byKey(const ValueKey('mix_local_first_rails')), findsNothing);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('H4 — tapping a category pill re-fires the nearby feed in Mix', (
    tester,
  ) async {
    final ledger = _PromptLedger();
    final nearby = await _pumpHome(
      tester,
      resolver: _SilentRecordingResolver(ledger),
    );

    await _enterMix(tester);
    expect(nearby.searchNearbyCalls, 1);

    await tester.tap(find.byKey(const ValueKey('marketplace-category-Eat')));
    await tester.pump(const Duration(milliseconds: 600));

    expect(nearby.searchNearbyCalls, 2);
    expect(nearby.lastCategory, 'FOOD_BEVERAGE');
  });

  testWidgets('H5 — exiting Mix restores the pre-Mix state exactly', (
    tester,
  ) async {
    final ledger = _PromptLedger();
    final nearby = await _pumpHome(
      tester,
      resolver: _SilentRecordingResolver(ledger),
    );

    await _enterMix(tester);
    expect(nearby.searchNearbyCalls, 1);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byKey(const ValueKey('mix_proximity_strip')), findsNothing);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('H6 — after a silent failure the explicit pill still recovers', (
    tester,
  ) async {
    final ledger = _PromptLedger();
    final nearby = await _pumpHome(
      tester,
      resolver: _SilentFailingResolver(ledger),
    );

    await _enterMix(tester);
    expect(nearby.searchNearbyCalls, 0);

    await tester.tap(find.byKey(const ValueKey('marketplace-near-you')));
    await tester.pump(const Duration(milliseconds: 600));

    expect(ledger.explicitResolveCalls, 1);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('H7 — rails render only real data; coordinates never render', (
    tester,
  ) async {
    final ledger = _PromptLedger();
    final nearby = await _pumpHome(
      tester,
      resolver: _SilentRecordingResolver(ledger),
    );

    await _enterMix(tester);

    nearby.injectLocations([
      _nearbyRow('near-1', 'Corner Kiosk', distanceKm: 0.2),
      _nearbyRow('near-2', 'Osu Mini Mart', distanceKm: 1.4),
    ]);
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.byKey(const ValueKey('mix_local_first_rails')),
      findsOneWidget,
    );
    expect(find.text('Corner Kiosk'), findsWidgets);
    expect(find.text('Osu Mini Mart'), findsWidgets);
    expect(find.textContaining('5.56'), findsNothing);
    expect(find.textContaining('-0.19'), findsNothing);

    nearby.injectLocations([]);
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.byKey(const ValueKey('mix_local_first_rails_empty')),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 600));
  });
}
