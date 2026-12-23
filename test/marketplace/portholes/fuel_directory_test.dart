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

void main() {
  testWidgets(
    'directory verifies the business and opens active pumps even without map coordinates',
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
      await tester.tap(find.text('North'));
      await tester.pumpAndSettle();
      expect(stations.requests.last, 'BIZ-North');
      expect(find.text('Choose pump'), findsNWidgets(2));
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
}
