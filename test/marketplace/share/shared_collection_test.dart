import 'package:azaman/marketplace/share/shared_collection.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fixed_tier_support.dart';

const _date = '2026-12-30T12:00:00.000Z';

class _Businesses extends BusinessService {
  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async =>
      BusinessProfile.fromJson({
        'id': 'shop1',
        'bizId': 'BIZ-1',
        'businessName': 'West shop',
        'category': 'RETAIL',
      });
}

Map<String, dynamic> _item(String id, String name) => {
  'id': id,
  'name': name,
  'priceGhs': '30.00',
  'isAvailable': true,
};

class _Shop extends StorefrontService {
  String code = 'BIZ-1';
  String tile = 'tile_7';
  int copies = 1;
  int reads = 0;
  List<String> picks = ['extra', 'sold', 'missing'];
  final extra = _item('extra', 'Satchel');
  final business = <String, dynamic>{
    'id': 'shop1',
    'isPausedByOwner': false,
    'storefrontDisabled': false,
    'isPubliclyDiscoverable': true,
  };
  String? published = _date;
  bool publishedStore = true;

  @override
  Future<StorefrontRenderResponse?> renderStorefront(
    String businessProfileId,
  ) async {
    expect(businessProfileId, 'shop1');
    reads++;
    return StorefrontRenderResponse.fromJson({
      'business': {'bizId': code, 'name': 'West shop', 'category': 'RETAIL'},
      'publishedAt': _date,
      'layout': {
        'tiles': [
          for (var i = 0; i < copies; i++)
            {
              'id': tile,
              'widgetType': 'product_grid',
              'props': {
                'productIds': picks,
                'title': 'Back to school',
                'items': [_item('fake', 'Old preview')],
              },
            },
        ],
      },
    });
  }

  @override
  Future<Map<String, dynamic>> getStorefrontProducts(
    String businessProfileId,
  ) async {
    expect(businessProfileId, 'shop1');
    return {
      'business': business,
      'publishedAt': published,
      'hasStorefront': publishedStore,
      'products': [
        _item('other', 'Unrelated'),
        {..._item('sold', 'Notebook'), 'soldOut': true},
      ],
      'collectionProducts': [extra],
    };
  }
}

Future<void> _open(WidgetTester t, _Shop shop) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) =>
            const SharedCollection(bizId: 'BIZ-1', collectionId: 'tile_7'),
      ),
      GoRoute(
        path: '/business/:bizId',
        builder: (_, state) => Scaffold(body: Text(state.uri.toString())),
      ),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        fixedTier(AzTier.still),
        businessServiceProvider.overrideWithValue(_Businesses()),
        storefrontServiceProvider.overrideWithValue(shop),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'only current public picks open the exact product and return to the collection',
    (t) async {
      final shop = _Shop();
      await _open(t, shop);
      expect(find.text('Back to school'), findsOneWidget);
      expect(find.text('Satchel'), findsOneWidget);
      expect(find.text('Notebook'), findsOneWidget);
      expect(find.text('2 items are unavailable.'), findsOneWidget);
      expect(find.text('Unrelated'), findsNothing);
      expect(find.text('Old preview'), findsNothing);
      expect(find.byTooltip('Share collection'), findsOneWidget);
      await t.tap(find.text('Notebook'));
      await t.pumpAndSettle();
      expect(shop.reads, 1);
      await t.tap(find.text('Satchel'));
      await t.pumpAndSettle();
      expect(shop.reads, 2);
      expect(find.text('/business/BIZ-1?product=extra'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Back to school'), findsOneWidget);
    },
  );

  testWidgets('a price change requires the customer to review the item again', (
    t,
  ) async {
    final shop = _Shop();
    await _open(t, shop);
    shop.extra['priceGhs'] = '31.00';
    await t.tap(find.text('Satchel'));
    await t.pumpAndSettle();
    expect(find.text('/business/BIZ-1?product=extra'), findsNothing);
    expect(
      find.text('This collection changed. Review the latest items.'),
      findsOneWidget,
    );
  });

  testWidgets('an empty live selection never falls back to the shelf', (
    t,
  ) async {
    await _open(t, _Shop()..picks = ['gone']);
    expect(find.text('1 item is unavailable.'), findsOneWidget);
    expect(find.text('Unrelated'), findsNothing);
    expect(find.text('Old preview'), findsNothing);
    expect(find.byTooltip('Share collection'), findsNothing);
  });

  final invalid = <String, void Function(_Shop)>{
    'different public code': (s) => s.code = 'BIZ-2',
    'other merchant': (s) => s.business['id'] = 'shop2',
    'paused': (s) => s.business['isPausedByOwner'] = true,
    'disabled': (s) => s.business['storefrontDisabled'] = true,
    'private': (s) => s.business['isPubliclyDiscoverable'] = false,
    'unpublished': (s) => s.publishedStore = false,
    'older host': (s) => s.published = null,
    'republished': (s) => s.published = '2026-12-31T12:00:00Z',
    'different tile': (s) => s.tile = 'tile_8',
    'ambiguous tile': (s) => s.copies = 2,
    'default shelf': (s) => s.picks = [],
  };
  for (final entry in invalid.entries) {
    testWidgets('${entry.key} has no stale action or substitute', (t) async {
      final shop = _Shop();
      entry.value(shop);
      await _open(t, shop);
      expect(find.text('This collection is unavailable.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Satchel'), findsNothing);
      expect(find.text('Unrelated'), findsNothing);
      expect(find.byTooltip('Share collection'), findsNothing);
    });
  }
}
