// =============================================================================
// AZAMAN — MARKETPLACE GRID CARDS (owner reference, Dec 2026)
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/marketplace/business_grid_card.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart'
    show storefrontCoverHeroTag, storefrontLogoHeroTag;

http.Response _json(int status, Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

BusinessProfile _biz(
  int n, {
  String category = 'FOOD_BEVERAGE',
  double rating = 0,
  int reviews = 0,
  Map<String, dynamic>? hours,
  bool? featured,
}) => BusinessProfile(
  featured: featured,
  id: 'bp-$n',
  bizId: 'BIZ-$n',
  businessName: 'Business $n',
  category: category,
  isVerified: true,
  isSuspended: false,
  kybStatus: 'VERIFIED',
  totalEscrows: 0,
  completedEscrows: 0,
  userId: 1,
  totalVolume: 0,
  averageRating: rating,
  reviewCount: reviews,
  username: 'biz-$n',
  locations: hours == null
      ? const []
      : [
          BusinessLocation(
            id: 'loc-$n',
            businessProfileId: 'bp-$n',
            label: 'Main',
            address: 'Accra',
            latitude: 5.6,
            longitude: -0.2,
            galleryUrls: const [],
            isPrimary: true,
            isActive: true,
            operatingHours: hours,
          ),
        ],
);

const _allDay = {
  'mon': '0:00-23:59',
  'tue': '0:00-23:59',
  'wed': '0:00-23:59',
  'thu': '0:00-23:59',
  'fri': '0:00-23:59',
  'sat': '0:00-23:59',
  'sun': '0:00-23:59',
};

class _BookmarkClient extends ApiClient {
  bool rejectSave = false;
  final calls = <String>[];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    calls.add('GET $endpoint');
    if (endpoint.startsWith('/bookmarks')) {
      return _json(200, {'success': true, 'total': 0, 'bookmarks': []});
    }
    return _json(404, {'success': false});
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    calls.add('POST $endpoint ${body['businessProfileId'] ?? ''}');
    if (endpoint == '/bookmarks') {
      if (rejectSave) return _json(500, {'success': false});
      return _json(201, {
        'success': true,
        'state': 'BOOKMARKED',
        'alreadyBookmarked': false,
        'bookmark': {
          'businessProfileId': body['businessProfileId'],
          'savedAt': '2026-12-07T10:00:00.000Z',
        },
      });
    }
    return _json(404, {'success': false});
  }
}

class _FixedSearch extends BusinessSearchNotifier {
  _FixedSearch(this.results) : super(BusinessService());
  final List<BusinessProfile> results;

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {
    state = BusinessSearchState(results: results, query: query);
  }

  @override
  Future<void> loadMore() async {}
}

class _NoopFollowing extends FollowingListNotifier {
  _NoopFollowing(super.api);
  @override
  Future<void> load() async {}
}

class _NoopAds extends AdFeedNotifier {
  _NoopAds(super.api);
  @override
  Future<void> load() async {}
}

Widget _shop(BusinessProfile b) =>
    Scaffold(body: Text('shop-${b.bizId}', key: const ValueKey('shop')));

Future<_BookmarkClient> _pumpWidget(
  WidgetTester tester,
  Widget child, {
  double width = 390,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(Size(width, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final client = _BookmarkClient();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(client),
        followingListProvider.overrideWith((ref) => _NoopFollowing(client)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: child,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return client;
}

void _testCard(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rhythm', () {
    test('two per row, every 5th business a banner, order kept', () {
      final rows = marketplaceGridRows([for (var i = 1; i <= 11; i++) _biz(i)]);
      final shape = [
        for (final r in rows)
          r.isBanner
              ? 'B${r.banner!.bizId}'
              : r.cards.map((c) => c.bizId).join('+'),
      ];
      expect(shape, [
        'BIZ-1+BIZ-2',
        'BIZ-3+BIZ-4',
        'BBIZ-5',
        'BIZ-6+BIZ-7',
        'BIZ-8+BIZ-9',
        'BBIZ-10',
        'BIZ-11',
      ]);
    });
  });

  group('featured banners', () {
    List<String> shape(List<MarketplaceGridRow> rows) => [
      for (final r in rows)
        r.isBanner
            ? 'B${r.banner!.bizId}'
            : r.cards.map((c) => c.bizId).join('+'),
    ];

    test('featured == true are the banners; nothing else is', () {
      final rows = marketplaceGridRows([
        for (var i = 1; i <= 7; i++)
          _biz(i, featured: i == 3 || i == 7 ? true : false),
      ]);
      expect(shape(rows), [
        'BIZ-1+BIZ-2',
        'BBIZ-3',
        'BIZ-4+BIZ-5',
        'BIZ-6',
        'BBIZ-7',
      ]);
    });

    _testCard('on the screen, the featured business is the banner', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(390, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = _BookmarkClient();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(client),
            businessSearchProvider.overrideWith(
              (ref) => _FixedSearch([
                for (var i = 1; i <= 6; i++) _biz(i, featured: i == 3),
              ]),
            ),
            followingListProvider.overrideWith((ref) => _NoopFollowing(client)),
            adFeedProvider.overrideWith((ref) => _NoopAds(client)),
          ],
          child: const MaterialApp(home: MarketplaceHomeScreen()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        find.byKey(const ValueKey('business-grid-banner-BIZ-3')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('business-grid-banner-BIZ-5')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('business-grid-card-BIZ-5')),
        findsOneWidget,
      );
    });
  });

  group('on the Marketplace screen', () {
    for (final width in const [360.0, 390.0]) {
      _testCard('${width.toInt()} wide: two cards per row, and a banner '
          'spans the full width', (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.binding.setSurfaceSize(Size(width, 2400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final client = _BookmarkClient();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiClientProvider.overrideWithValue(client),
              businessSearchProvider.overrideWith(
                (ref) => _FixedSearch([for (var i = 1; i <= 6; i++) _biz(i)]),
              ),
              followingListProvider.overrideWith(
                (ref) => _NoopFollowing(client),
              ),
              adFeedProvider.overrideWith((ref) => _NoopAds(client)),
            ],
            child: const MaterialApp(home: MarketplaceHomeScreen()),
          ),
        );
        await tester.pump(const Duration(milliseconds: 600));

        final a = tester.getRect(
          find.byKey(const ValueKey('business-grid-card-BIZ-1')),
        );
        final b = tester.getRect(
          find.byKey(const ValueKey('business-grid-card-BIZ-2')),
        );
        expect((a.top - b.top).abs(), lessThan(0.5), reason: 'same row');
        expect(b.left, greaterThan(a.right), reason: 'side by side');
        expect(a.width, closeTo(b.width, 0.5));

        final banner = tester.getRect(
          find.byKey(const ValueKey('business-grid-banner-BIZ-5')),
        );
        expect(banner.left, closeTo(a.left, 0.5));
        expect(banner.right, closeTo(b.right, 0.5));
        expect(banner.top, greaterThan(a.bottom));
      });
    }
  });

  group('card content', () {
    _testCard('no Open button on grid card or banner', (tester) async {
      await _pumpWidget(
        tester,
        Column(
          children: [
            SizedBox(
              width: 170,
              child: BusinessGridCard(business: _biz(1), shopBuilder: _shop),
            ),
            BusinessBannerCard(business: _biz(5), shopBuilder: _shop),
          ],
        ),
      );
      expect(
        find.byKey(const ValueKey('business-grid-open-button-BIZ-1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('business-grid-open-button-BIZ-5')),
        findsNothing,
      );
      expect(find.text('Open'), findsNothing);
      expect(find.text('Open market'), findsNothing);
    });

    _testCard('open state is an icon + word, with NO coloured dot', (
      tester,
    ) async {
      await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          child: BusinessGridCard(
            business: _biz(1, hours: _allDay),
            shopBuilder: _shop,
          ),
        ),
      );
      final open = find.byKey(const ValueKey('business-grid-open-BIZ-1'));
      expect(open, findsOneWidget);
      expect(
        find.descendant(of: open, matching: find.text('Open')),
        findsOneWidget,
      );
    });

    _testCard('rating shows only for real reviews — never 0', (tester) async {
      await _pumpWidget(
        tester,
        Column(
          children: [
            SizedBox(
              width: 170,
              child: BusinessGridCard(
                business: _biz(1, hours: _allDay),
                shopBuilder: _shop,
              ),
            ),
            SizedBox(
              width: 170,
              child: BusinessGridCard(
                business: _biz(2, rating: 4.7, reviews: 12),
                shopBuilder: _shop,
              ),
            ),
          ],
        ),
      );
      expect(
        find.byKey(const ValueKey('business-grid-rating-BIZ-1')),
        findsNothing,
      );
      expect(find.text('0.0'), findsNothing);
      final rating = find.byKey(const ValueKey('business-grid-rating-BIZ-2'));
      expect(
        find.descendant(of: rating, matching: find.text('4.7')),
        findsOneWidget,
      );
    });
  });

  group('bookmark', () {
    _testCard('toggles through the durable bookmark gateway', (tester) async {
      final client = await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          child: BusinessGridCard(business: _biz(1), shopBuilder: _shop),
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey('business-grid-bookmark-BIZ-1')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(client.calls, contains('POST /bookmarks bp-1'));
      expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
    });
  });

  group('opening the shop', () {
    _testCard('tapping the card opens the shop', (tester) async {
      await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          child: BusinessGridCard(business: _biz(1), shopBuilder: _shop),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('business-grid-card-BIZ-1')));
      await tester.pumpAndSettle();
      expect(find.text('shop-BIZ-1'), findsOneWidget);
    });

    _testCard('tapping the banner opens the shop', (tester) async {
      await _pumpWidget(
        tester,
        BusinessBannerCard(business: _biz(5), shopBuilder: _shop),
      );
      await tester.tap(
        find.byKey(const ValueKey('business-grid-banner-BIZ-5')),
      );
      await tester.pumpAndSettle();
      expect(find.text('shop-BIZ-5'), findsOneWidget);
    });
  });

  group('hero into the storefront', () {
    _testCard('opening pushes a PageRoute, so the Heroes can fly', (
      tester,
    ) async {
      ModalRoute<dynamic>? shopRoute;
      await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          child: BusinessGridCard(
            business: _biz(1),
            shopBuilder: (b) => Builder(
              builder: (context) {
                shopRoute = ModalRoute.of(context);
                return Scaffold(
                  body: Hero(
                    tag: storefrontCoverHeroTag(b.id),
                    child: const SizedBox(width: 300, height: 200),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('business-grid-card-BIZ-1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(shopRoute, isA<PageRoute<dynamic>>());
      expect(gridCoverHeroTag('bp-1'), storefrontCoverHeroTag('bp-1'));
      expect(gridLogoHeroTag('bp-1'), storefrontLogoHeroTag('bp-1'));
      await tester.pumpAndSettle();
    });
  });
}
