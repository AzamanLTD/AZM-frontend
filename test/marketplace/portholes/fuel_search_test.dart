import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'dart:async';
import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/visual/az_vertical_art.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/nearby_location_resolver.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class _Location extends NearbyLocationResolver {
  int calls = 0;
  @override
  Future<Position> resolve() async {
    calls++;
    return Position(
      longitude: -.18,
      latitude: 5.5,
      timestamp: DateTime.now(),
      accuracy: 10,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }

  @override
  Future<Position> resolveSilently() =>
      throw StateError('No passive location access');
}

class _Api extends BusinessService {
  /// What each station says it has, by its name.
  Map<String, List<Map<String, dynamic>>> boards = {};
  Map<String, String> open = {};
  final slow = Completer<BusinessPage>();
  final terms = <String>[];
  int nearby = 0;
  BusinessPage page(String name) => (
    businesses: [
      BusinessProfile.fromJson({
        'id': name,
        'bizId': name,
        'businessName': name,
        'category': 'FUEL',
        'isVerified': true,
      }),
    ],
    nextCursor: null,
    hasMore: false,
  );
  @override
  Future<BusinessPage> searchBusinesses({
    String? q,
    String? category,
    bool? verified,
    String? subcategory,
    int limit = 20,
    String? cursor,
  }) async {
    terms.add(q!);
    if (q == 'slow') return slow.future;
    return page(q.isEmpty ? 'First station' : q);
  }

  @override
  Future<NearbyPage> searchNearby({
    required double lat,
    required double lng,
    double radiusKm = 10,
    String? category,
    String? q,
    bool? verified,
    int limit = 20,
    int page = 0,
  }) async {
    nearby++;
    expect(
      [lat, lng, category, verified, radiusKm],
      [5.5, -.18, 'FUEL', true, 10],
    );
    return (
      locations: [
        for (final label in [
          'Central',
          'Far',
          'Closed',
          'Unverified',
          'Wrong',
          'Unknown',
          ...boards.keys.where((k) => k != 'Central'),
        ])
          BusinessLocation.fromJson({
            'id': label,
            'businessProfileId': 'a',
            'label': label,
            'address': 'Market Road',
            'isActive': label != 'Closed',
            'openState': ?open[label],
            'fuel': ?boards[label],
            'latitude': 5.52,
            'longitude': -.19,
            if (label != 'Unknown') 'distanceKm': label == 'Far' ? 12.0 : 2.1,
            'businessProfile': {
              'isVerified': label != 'Unverified',
              'businessName': 'Station A',
              'category': label == 'Wrong' ? 'RETAIL' : 'FUEL',
            },
          }),
      ],
      hasMore: false,
      nextPage: null,
    );
  }
}

Future<void> _open(
  WidgetTester t,
  _Api api,
  NearbyLocationResolver location,
) async {
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        businessServiceProvider.overrideWithValue(api),
        storefrontExperienceProvider('a').overrideWith(
          (ref) async => {
            'presentation': {
              'version': 1,
              'template': 'pump_ticket',
              'palette': 'forest',
              'heading': 'Quick fill',
              'selection': [],
              'media': 'square',
              'density': 'airy',
              'showDescription': true,
            },
          },
        ),
      ],
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: FuelEntranceScreen(
          isDark: true,
          tier: AzTier.full,
          resolver: location,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  test(
    'Fuel retains its own artwork',
    () => expect(portholeVerticalForWire('FUEL'), PortholeVertical.fuel),
  );
  testWidgets(
    'One explicit fix returns only mapped, verified Fuel branches inside the radius',
    (t) async {
      final api = _Api();
      final loc = _Location();
      await _open(t, api, loc);
      expect(loc.calls, 0);
      await t.tap(find.text('Near me'));
      await t.pumpAndSettle();
      expect(loc.calls, 1);
      expect(api.nearby, 1);
      expect(find.text('Central'), findsOneWidget);
      expect(find.text('2.1 km away'), findsOneWidget);
      expect(find.text('Choose pump'), findsOneWidget);
      expect(find.byTooltip('Directions to Central'), findsNothing);
      expect(find.text('Copy address'), findsNothing);
      for (final label in ['Far', 'Closed', 'Wrong', 'Unknown', 'Unverified']) {
        expect(find.text(label), findsNothing);
      }
      await t.ensureVisible(find.text('Choose pump'));
      await t.pumpAndSettle();
      await t.tap(find.text('Choose pump'));
      await t.pumpAndSettle();
      await t.tap(find.text('Central · Market Road'));
      await t.pumpAndSettle();
      expect(find.text('Quick fill'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('All stations'));
      await t.pumpAndSettle();
      expect(loc.calls, 1);
      expect(find.text('Central'), findsNothing);
      expect(find.text('First station'), findsOneWidget);
    },
  );
  testWidgets('a driver picks a fuel and sees only who has it now', (t) async {
    Map<String, dynamic> line(
      String grade,
      String label,
      bool has,
      int hours,
    ) => {
      'grade': grade,
      'label': label,
      'unit': 'litre',
      'state': has ? 'AVAILABLE' : 'FINISHED',
      'saidAt': DateTime.now()
          .subtract(Duration(hours: hours))
          .toIso8601String(),
      'priceGhs': has ? '15.50' : null,
      'pricedAt': has ? DateTime.now().toIso8601String() : null,
    };
    final api = _Api()
      ..open = {'Central': 'open', 'Kasoa': 'closed'}
      ..boards = {
        'Central': [
          line('PETROL', 'Petrol', true, 1),
          line('DIESEL', 'Diesel', false, 1),
        ],
        // Yesterday's word is no answer for a driver.
        'Kasoa': [line('DIESEL', 'Diesel', true, 26)],
        'Tema': <Map<String, dynamic>>[],
      };
    await _open(t, api, _Location());
    await t.tap(find.text('Near me'));
    await t.pumpAndSettle();
    Future<void> pick(String need) async {
      final chip = find.byKey(ValueKey('fuel-need-$need'));
      await t.ensureVisible(chip);
      await t.pumpAndSettle();
      await t.tap(chip);
      await t.pumpAndSettle();
    }

    expect(find.textContaining('15.50'), findsOneWidget);
    expect(find.text('Diesel finished'), findsOneWidget);
    expect(find.text('Fuel not confirmed'), findsOneWidget);

    await pick('Petrol');
    expect(find.text('Central'), findsOneWidget);
    expect(find.text('Kasoa'), findsNothing);
    expect(find.text('Tema'), findsNothing);

    await pick('Diesel');
    expect(find.text('Central'), findsNothing);
    expect(find.byKey(const ValueKey('fuel-need-none')), findsOneWidget);
    expect(find.textContaining('Call one before you go'), findsOneWidget);

    await pick('Diesel');
    await pick('Open now');
    expect(find.text('Central'), findsOneWidget);
    expect(find.text('Kasoa'), findsNothing);
    // One search. Choosing asks the server nothing more.
    expect(api.nearby, 1);
  });
  testWidgets('Location refusal still allows searching by name', (t) async {
    final api = _Api();
    await _open(t, api, const FailingNearbyLocationResolver());
    await t.tap(find.text('Near me'));
    await t.pumpAndSettle();
    expect(api.nearby, 0);
    expect(find.textContaining('Location unavailable'), findsOneWidget);
    await t.tap(find.byType(TextField));
    await t.pumpAndSettle();
    expect(find.text('First station'), findsOneWidget);
  });
  testWidgets('A late station response cannot replace newer results', (
    t,
  ) async {
    final api = _Api();
    await _open(t, api, _Location());
    await t.tap(find.byType(TextField));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'slow');
    await t.pump();
    await t.pump(const Duration(milliseconds: 310));
    await t.enterText(find.byType(TextField), 'new');
    await t.pump();
    await t.pump(const Duration(milliseconds: 310));
    api.slow.complete(api.page('Late result'));
    await t.pumpAndSettle();
    expect(api.terms, ['', 'slow', 'new']);
    expect(find.text('Late result'), findsNothing);
    expect(find.text('View branches'), findsOneWidget);
    await t.tap(find.byTooltip('Clear search'));
    await t.pumpAndSettle();
    expect(find.text('First station'), findsOneWidget);
  });
  testWidgets(
    'Small screens retain search with large text and reduced motion',
    (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        ProviderScope(
          overrides: [businessServiceProvider.overrideWithValue(_Api())],
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 568),
                disableAnimations: true,
                textScaler: TextScaler.linear(1.6),
              ),
              child: FuelEntranceScreen(
                isDark: false,
                tier: AzTier.full,
                resolver: _Location(),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.tap(find.byType(TextField));
      await t.pumpAndSettle();
      expect(find.text('First station'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
