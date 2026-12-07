// =============================================================================
// AZAMAN — MARKETPLACE GRID CARDS (owner reference, Dec 2026)
//
// Pins the varied grid on the Marketplace screen:
//   • two cards per row at 360 and 390 wide; every 5th business is a
//     full-width banner (no featured flag exists — a steady rhythm)
//   • no coloured status dot; open state is an icon + word, only when the
//     hours are known
//   • the rating shows only for real reviews — never "0.0"
//   • the category is an icon-only mark beside the name (no category chip)
//   • the bookmark rides the durable bookmark gateway and reverts (with a
//     message) when the server rejects it
//   • tapping the card and its "Open" button both open the shop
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
}) => BusinessProfile(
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

/// Real bookmark endpoints (AZM-backend PR #370), with a switch to reject.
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

/// One card or row in isolation.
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
        expect(a.width, lessThan(width / 2));
        expect(a.width, greaterThan(width / 2 - 30));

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
    _testCard('open state is an icon + word, with NO coloured dot', (
      tester,
    ) async {
      await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          height: 320,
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
      expect(
        find.descendant(
          of: open,
          matching: find.byIcon(Icons.schedule_rounded),
        ),
        findsOneWidget,
      );
      final card = find.byType(BusinessGridCard);
      for (final c in tester.widgetList<Container>(
        find.descendant(of: card, matching: find.byType(Container)),
      )) {
        final d = c.decoration;
        if (d is BoxDecoration && d.shape == BoxShape.circle) {
          expect(d.color, isNot(Colors.green));
          expect(d.color, isNot(Colors.orange));
          expect(
            c.constraints?.maxWidth ?? 99,
            greaterThan(10),
            reason: 'no small status dot',
          );
        }
      }
    });

    _testCard('unknown hours: no open state at all', (tester) async {
      await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          height: 320,
          child: BusinessGridCard(business: _biz(1), shopBuilder: _shop),
        ),
      );
      expect(
        find.byKey(const ValueKey('business-grid-open-BIZ-1')),
        findsNothing,
      );
      expect(find.text('Closed'), findsNothing);
    });

    _testCard('rating shows only for real reviews — never 0', (tester) async {
      await _pumpWidget(
        tester,
        Column(
          children: [
            SizedBox(
              width: 170,
              height: 320,
              child: BusinessGridCard(
                business: _biz(1, hours: _allDay),
                shopBuilder: _shop,
              ),
            ),
            SizedBox(
              width: 170,
              height: 320,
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
      expect(find.text('0'), findsNothing);
      final rating = find.byKey(const ValueKey('business-grid-rating-BIZ-2'));
      expect(
        find.descendant(of: rating, matching: find.text('4.7')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: rating, matching: find.text('12 reviews')),
        findsOneWidget,
      );
      // A rating with no reviews behind it is not real either.
      expect(businessGridRating(_biz(3, rating: 4.0)), isNull);
    });

    _testCard('the category is an icon-only mark beside the name — no '
        'category chip or word', (tester) async {
      await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          height: 320,
          child: BusinessGridCard(
            business: _biz(1, category: 'RETAIL'),
            shopBuilder: _shop,
          ),
        ),
      );
      final mark = find.byKey(const ValueKey('business-category-tag-BIZ-1'));
      expect(mark, findsOneWidget);
      expect(
        find.descendant(of: mark, matching: find.byType(Text)),
        findsNothing,
      );
      expect(
        tester.widget<Semantics>(mark).properties.label,
        'Category: Retail',
      );
      expect(find.text('Retail'), findsNothing);
      final name = tester.getRect(find.text('Business 1'));
      final markRect = tester.getRect(mark);
      expect(markRect.left, greaterThanOrEqualTo(name.right));
      expect((markRect.center.dy - name.center.dy).abs(), lessThan(3));
    });

    _testCard('no cover image: a category-colour gradient, never a photo', (
      tester,
    ) async {
      await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          height: 320,
          child: BusinessGridCard(business: _biz(1), shopBuilder: _shop),
        ),
      );
      expect(
        find.byKey(const ValueKey('business-grid-cover-gradient-BIZ-1')),
        findsOneWidget,
      );
    });

    _testCard('squircle logo with no glow or shadow', (tester) async {
      await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          height: 320,
          child: BusinessGridCard(business: _biz(1), shopBuilder: _shop),
        ),
      );
      final logo = tester.widget<Container>(
        find.byKey(const ValueKey('business-grid-logo-BIZ-1')),
      );
      final d = logo.decoration! as BoxDecoration;
      expect(d.boxShadow, isNull);
      expect(d.border, isNull, reason: 'no ring without an active story');
      expect(d.borderRadius, isNotNull);
      expect(
        find.descendant(
          of: find.byType(BusinessGridCard),
          matching: find.byType(ClipOval),
        ),
        findsNothing,
      );
    });
  });

  group('bookmark', () {
    _testCard('toggles through the durable bookmark gateway', (tester) async {
      final client = await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          height: 320,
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

    _testCard('a rejected save reverts and says so', (tester) async {
      final client = await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          height: 320,
          child: BusinessGridCard(business: _biz(1), shopBuilder: _shop),
        ),
      );
      client.rejectSave = true;
      await tester.tap(
        find.byKey(const ValueKey('business-grid-bookmark-BIZ-1')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(client.calls, contains('POST /bookmarks bp-1'));
      expect(find.byIcon(Icons.bookmark_border_rounded), findsOneWidget);
      expect(find.byIcon(Icons.bookmark_rounded), findsNothing);
      expect(find.textContaining('Could not save'), findsOneWidget);
    });
  });

  group('opening the shop', () {
    for (final target in const ['card', 'button']) {
      _testCard('tapping the $target opens the shop', (tester) async {
        await _pumpWidget(
          tester,
          SizedBox(
            width: 170,
            height: 320,
            child: BusinessGridCard(business: _biz(1), shopBuilder: _shop),
          ),
        );
        await tester.tap(
          find.byKey(
            ValueKey(
              target == 'card'
                  ? 'business-grid-card-BIZ-1'
                  : 'business-grid-open-button-BIZ-1',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('shop-BIZ-1'), findsOneWidget);
      });
    }

    _testCard('the banner and its "Open market" button open the shop', (
      tester,
    ) async {
      await _pumpWidget(
        tester,
        BusinessBannerCard(business: _biz(5), shopBuilder: _shop),
      );
      expect(find.text('Open market'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('business-grid-open-button-BIZ-5')),
      );
      await tester.pumpAndSettle();
      expect(find.text('shop-BIZ-5'), findsOneWidget);
    });
  });
}
