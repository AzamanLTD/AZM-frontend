import 'package:azaman/marketplace/portholes/fuel_entrance_screen.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Stations extends BusinessService {
  final requests = <String>[];
  @override
  Future<BusinessPage> searchBusinesses({
    String? q,
    String? category,
    bool? verified,
    String? subcategory,
    int limit = 20,
    String? cursor,
  }) async {
    requests.add('$category/$verified/$q');
    return (
      businesses: [
        for (final id in ['North', 'Wrong', 'Unverified', 'Closed'])
          BusinessProfile.fromJson({
            'id': id,
            'bizId': 'BIZ-$id',
            'businessName': id,
            'category': id == 'Wrong' ? 'RETAIL' : 'FUEL',
            'isSuspended': id == 'Closed',
            'isVerified': id != 'Unverified',
          }),
      ],
      hasMore: false,
      nextCursor: null,
    );
  }

  @override
  Future<List<BusinessLocation>> getPublicLocations(String bizId) async {
    requests.add(bizId);
    return [
      for (final name in ['East', 'West', 'Inactive', 'Other'])
        BusinessLocation.fromJson({
          'id': name,
          'label': name,
          'businessProfileId': name == 'Other' ? 'Other' : 'North',
          'isActive': name != 'Inactive',
          if (name == 'East') ...{'latitude': 5.56, 'longitude': -.18},
        }),
    ];
  }
}

class _TestingStation extends BusinessService {
  @override
  Future<BusinessPage> searchBusinesses({
    String? q,
    String? category,
    bool? verified,
    String? subcategory,
    int limit = 20,
    String? cursor,
  }) async => (
    businesses: [
      for (final name in ['Real station', 'Azaman Fuel'])
        BusinessProfile.fromJson({
          'id': name,
          'bizId': name,
          'businessName': name,
          'category': 'FUEL',
          'isVerified': name == 'Real station',
          if (name == 'Azaman Fuel') 'isTesting': true,
        }),
    ],
    hasMore: false,
    nextCursor: null,
  );
}

void main() {
  testWidgets(
    'Azaman’s testing station is listed with its tag, not as verified',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessServiceProvider.overrideWithValue(_TestingStation()),
          ],
          child: const MaterialApp(
            home: FuelEntranceScreen(isDark: false, tier: AzTier.still),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(find.text('Azaman Fuel', skipOffstage: false), findsOneWidget);
      expect(find.text('Testing', skipOffstage: false), findsOneWidget);
      expect(find.text('VERIFIED', skipOffstage: false), findsOneWidget);
    },
  );

  testWidgets(
    'directory verifies the business and opens active stations even without map coordinates',
    (tester) async {
      final stations = _Stations();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [businessServiceProvider.overrideWithValue(stations)],
          child: const MaterialApp(
            home: FuelEntranceScreen(isDark: false, tier: AzTier.still),
          ),
        ),
      );
      expect(stations.requests, isEmpty);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      expect(stations.requests, ['FUEL/true/']);
      for (final name in ['Wrong', 'Unverified', 'Closed']) {
        expect(find.text(name), findsNothing);
      }
      await tester.ensureVisible(find.text('North'));
      await tester.pumpAndSettle();
      // The title now enters the business. Expanding the branch list
      // is a separate action and must still verify the outlet owner.
      expect(find.text('North'), findsOneWidget);
      await tester.ensureVisible(find.text('View branches').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('View branches').first);
      await tester.pumpAndSettle();
      expect(stations.requests.last, 'BIZ-North');
      expect(find.text('Request fuel'), findsNWidgets(2));
      expect(find.byTooltip('Directions to East'), findsNothing);
      expect(find.text('West'), findsOneWidget);
      expect(find.byTooltip('Directions to West'), findsNothing);
      expect(find.text('Inactive'), findsNothing);
      expect(find.text('Other'), findsNothing);
      await tester.enterText(find.byType(TextField), ' north ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(stations.requests.last, 'FUEL/true/north');
    },
  );

  testWidgets('a station card opens and closes its branches', (tester) async {
    final stations = _Stations();
    await _phone(tester, stations);
    await tester.tap(find.text('All stations'));
    await tester.pumpAndSettle();
    expect(find.text('North'), findsOneWidget);
    expect(find.text('Request fuel'), findsNothing);
    for (final label in ['View branches', 'Hide branches', 'View branches']) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(
        find.text('Request fuel'),
        label == 'View branches' ? findsNWidgets(2) : findsNothing,
      );
    }
    // Reopening keeps the branches that were already loaded.
    expect(stations.requests.where((r) => r == 'BIZ-North'), hasLength(1));
  });

  testWidgets('scrolling folds the golden header but keeps back and pills', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _phone(tester, _Stations());
    final hero = find.byKey(const ValueKey('entrance-hero-fuel'));
    final all = find.ancestor(
      of: find.text('All stations'),
      matching: find.byType(InkWell),
    );
    final near = find.ancestor(
      of: find.text('Near me'),
      matching: find.byType(InkWell),
    );
    expect(tester.widget<ColoredBox>(hero).color, const Color(0xffffd36a));
    expect(tester.getSize(all), tester.getSize(near));
    expect(tester.getSize(all).height, greaterThanOrEqualTo(48));
    // Nothing has been looked up yet, so neither filter claims to be on.
    expect(_selected(tester, 'All stations'), isFalse);
    expect(_selected(tester, 'Near me'), isFalse);

    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(_selected(tester, 'All stations'), isTrue);
    expect(_selected(tester, 'Near me'), isFalse);
    await tester.ensureVisible(find.text('View branches'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View branches'));
    await tester.pumpAndSettle();
    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    final expanded = tester.getSize(hero).height;

    await tester.dragFrom(const Offset(180, 500), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(hero), Offset.zero);
    expect(tester.getSize(hero).height, expanded - 150);
    expect(find.text('Station finder'), findsNothing);
    expect(find.text('Fuel').hitTestable(), findsOneWidget);
    expect(all.hitTestable(), findsOneWidget);
    expect(near.hitTestable(), findsOneWidget);
    expect(
      find.bySemanticsLabel('Back to the marketplace').hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    handle.dispose();
  });
}

bool _selected(WidgetTester tester, String label) => tester
    .widget<Semantics>(
      find
          .ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate(
              (w) => w is Semantics && w.properties.selected != null,
            ),
          )
          .first,
    )
    .properties
    .selected!;

Future<void> _phone(WidgetTester tester, _Stations stations) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [businessServiceProvider.overrideWithValue(stations)],
      child: const MaterialApp(
        home: FuelEntranceScreen(isDark: false, tier: AzTier.still),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
