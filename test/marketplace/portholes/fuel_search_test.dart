import 'dart:async';
import 'package:azaman/marketplace/fuel/fuel_request_api.dart';
import 'package:azaman/marketplace/fuel/pump_note_page.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/visual/az_vertical_art.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/router/back_aware_route.dart';
import 'package:azaman/storefront/widgets/store_entry.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/nearby_location_resolver.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class _Driver extends AuthProvider {
  @override
  User get user => User.fromJson({'id': '21'});

  @override
  bool get isAuthenticated => true;
}

class _Requests extends Fake implements FuelRequestApi {
  @override
  String get userId => '21';
  int posts = 0;

  @override
  Future<FuelRequest?> current() async => null;

  @override
  Future<FuelRequest> create({
    required String locationId,
    required String businessProfileId,
    required String grade,
    required String amountGhs,
  }) async {
    posts++;
    throw StateError('Opening a station must not submit a request.');
  }
}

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
  final requests = _Requests();
  String? nearbyCode;

  /// What each station says it has, by its name.
  Map<String, List<Map<String, dynamic>>> boards = {};
  Map<String, String> open = {};
  final slow = Completer<BusinessPage>();
  final terms = <String>[];
  int nearby = 0;
  BusinessPage page(String name) => (
    businesses: [
      BusinessProfile.fromJson({
        'id': 'profile-id',
        'bizId': 'public-code',
        'businessName': name,
        'category': 'FUEL',
        'isVerified': true,
      }),
    ],
    nextCursor: null,
    hasMore: false,
  );

  @override
  Future<List<BusinessLocation>> getPublicLocations(String bizId) async {
    expect(bizId, 'public-code');
    return [
      BusinessLocation.fromJson({'id': 'east', 'label': 'East branch'}),
      BusinessLocation.fromJson({'label': 'Missing id'}),
      BusinessLocation.fromJson({
        'id': 'west',
        'label': 'Other owner',
        'businessProfileId': 'other',
      }),
    ];
  }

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
              'bizId': ?nearbyCode,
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

/// Inspect the destination before mounting it. The profile and its requests
/// run separately in the storefront welcome tests with their own fixtures.
class _Destination extends NavigatorObserver {
  PageRoute<void>? pushed;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null && route is PageRoute<void>) {
      pushed = route;
    }
  }

  BusinessProfileScreen takeProfile() {
    final route = pushed;
    expect(route, isA<AzPageRoute<void>>());
    final entry = (route as AzPageRoute<void>).pageBuilder(
      navigator!.context,
      kAlwaysCompleteAnimation,
      kAlwaysDismissedAnimation,
    );
    navigator!.removeRoute(route);
    expect(entry, isA<StoreEntrySurface>());
    return (entry as StoreEntrySurface).child as BusinessProfileScreen;
  }

  PumpNotePage takeRequest() {
    final route = pushed;
    expect(route, isA<MaterialPageRoute<void>>());
    final request = (route as MaterialPageRoute<void>).builder(
      navigator!.context,
    );
    navigator!.removeRoute(route);
    return request as PumpNotePage;
  }
}

Future<void> _open(
  WidgetTester t,
  _Api api,
  NearbyLocationResolver location, {
  _Destination? destination,
}) async {
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        businessServiceProvider.overrideWithValue(api),
        authProvider.overrideWith((ref) => _Driver()),
        fuelRequestApiProvider.overrideWithValue(api.requests),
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
        navigatorObservers: [?destination],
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
  for (final nearby in [false, true]) {
    final tab = nearby ? 'Near me' : 'All stations';
    testWidgets('$tab merchant taps enter the correct station profile', (
      t,
    ) async {
      final api = _Api()..nearbyCode = 'near-code';
      final destination = _Destination();
      await _open(t, api, _Location(), destination: destination);
      await t.tap(find.text(tab));
      await t.pumpAndSettle();
      final title = find.text(nearby ? 'Station A' : 'First station');
      await t.ensureVisible(title);
      await t.pumpAndSettle();
      await t.tap(title);
      final profile = destination.takeProfile();
      expect(profile.bizId, nearby ? 'near-code' : 'public-code');
      expect(profile.initialStationId, nearby ? 'Central' : null);
      expect(api.requests.posts, 0);
      await t.pumpAndSettle();
    });
  }

  testWidgets(
    'a nearby branch without a public code keeps its request shortcut',
    (t) async {
      final api = _Api();
      final destination = _Destination();
      await _open(t, api, _Location(), destination: destination);
      await t.tap(find.text('Near me'));
      await t.pumpAndSettle();
      expect(find.text('See the station'), findsNothing);
      await t.ensureVisible(find.text('Station A'));
      await t.pumpAndSettle();
      await t.tap(find.text('Station A'));
      final request = destination.takeRequest();
      expect(request.businessId, 'a');
      expect(request.station.id, 'Central');
      expect(api.requests.posts, 0);
      await t.pumpAndSettle();
    },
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
      expect(find.text('Request fuel'), findsOneWidget);
      expect(find.byTooltip('Directions to Central'), findsNothing);
      expect(find.text('Copy address'), findsNothing);
      for (final label in ['Far', 'Closed', 'Wrong', 'Unknown', 'Unverified']) {
        expect(find.text(label), findsNothing);
      }
      await t.ensureVisible(find.text('Request fuel'));
      await t.pumpAndSettle();
      await t.tap(find.text('Request fuel'));
      await t.pumpAndSettle();
      final page = t.widget<PumpNotePage>(find.byType(PumpNotePage));
      expect(page.businessId, 'a');
      expect(page.station.id, 'Central');
      expect(page.title, 'Station A');
      expect(find.byKey(const ValueKey('fuel-driver-amount')), findsOneWidget);
      expect(find.byKey(const ValueKey('fuel-driver-send')), findsOneWidget);
      expect(find.byType(AmountKeypad), findsOneWidget);
      expect(find.text('Send to attendant'), findsOneWidget);
      expect(find.text('Pump number'), findsNothing);
      expect(api.requests.posts, 0);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.text('All stations'));
      await t.pumpAndSettle();
      expect(loc.calls, 1);
      expect(find.text('Central'), findsNothing);
      expect(find.text('First station'), findsOneWidget);
    },
  );
  testWidgets(
    'public branches inherit their verified parent profile and title',
    (t) async {
      final api = _Api();
      await _open(t, api, _Location());
      await t.tap(find.text('All stations'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('View branches'));
      await t.pumpAndSettle();
      await t.tap(find.text('View branches'));
      await t.pumpAndSettle();
      expect(find.text('Missing id'), findsNothing);
      expect(find.text('Other owner'), findsNothing);
      await t.ensureVisible(find.text('Request fuel'));
      await t.pumpAndSettle();
      await t.tap(find.text('Request fuel'));
      await t.pumpAndSettle();
      final page = t.widget<PumpNotePage>(find.byType(PumpNotePage));
      expect(page.businessId, 'profile-id');
      expect(page.title, 'First station');
      expect(page.station.id, 'east');
      expect(api.requests.posts, 0);
    },
  );

  testWidgets('the studio preview still uses the saved ticket layout', (
    t,
  ) async {
    final api = _Api();
    await _open(t, api, _Location());
    final context = t.element(find.byType(FuelEntranceScreen));
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PumpNotePage(
            businessId: 'a',
            station: BusinessLocation.fromJson({
              'id': 'Central',
              'label': 'Central',
              'address': 'Market Road',
            }),
            title: 'Station A',
            asPreview: true,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Quick fill'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(api.requests.posts, 0);
  });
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
