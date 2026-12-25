// =============================================================================
// AZAMAN — MARKETPLACE GRID CARDS (owner reference, Dec 2026)
//
// Pins the varied grid on the Marketplace screen:
//   • two cards per row at 360 and 390 wide; admin-featured businesses
//     (`featured: true`, AZM-backend #448) are full-width banners; a payload
//     without the flag (an older server) keeps the steady rhythm (every 5th)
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
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/marketplace/business_grid_card.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart'
    show storefrontCoverHeroTag, storefrontLogoHeroTag;
import 'package:hugeicons_pro/hugeicons.dart';

http.Response _json(int status, Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

BusinessProfile _biz(
  int n, {
  String category = 'FOOD_BEVERAGE',
  String? accent,
  double rating = 0,
  int reviews = 0,
  Map<String, dynamic>? hours,
  bool? featured,
  BusinessStoryState? story,
  BusinessCardFacts? facts,
  String? phone,
  String? description,
  String? address,
}) => BusinessProfile(
  storyState: story,
  cardFacts: facts,
  phoneNumber: phone,
  description: description,
  address: address,
  brandAccentColor: accent,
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

  _testCard('Ride shows upcoming routes and the public phone at 320dp', (
    tester,
  ) async {
    final operator = _biz(
      1,
      category: 'LOGISTICS',
      phone: '+233 20 555 0199',
      description: 'Old detail',
      address: 'Single station',
      facts: BusinessCardFacts.fromJson({
        'routes': [
          {'origin': 'Tamale', 'destination': 'Kumasi'},
          {'origin': 'Accra', 'destination': 'Ho'},
          null,
          {'origin': '', 'destination': 'Ho'},
        ],
      }),
    );
    await _pumpWidget(
      tester,
      MarketplaceGridRowView(
        row: marketplaceGridRows([operator]).first,
        vertical: PortholeVertical.ride,
        shopBuilder: _shop,
      ),
      width: 320,
    );
    expect(find.text('TL \u2192 KS  \u00b7  AC \u2192 HO'), findsOneWidget);
    expect(find.text('Old detail'), findsNothing);
    expect(find.textContaining('SINGLE STATION'), findsNothing);
    final call = find.widgetWithText(TextButton, '+233 20 555 0199');
    expect(tester.getSize(call).height, greaterThanOrEqualTo(48));
    await tester.tap(find.text('Business 1'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shop')), findsOneWidget);
  });

  group('rhythm', () {
    test('pairs, every 5th business a banner, order kept (the view stacks '
        'each card full width)', () {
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

    test('a banner reached mid-pair comes right after that pair', () {
      final rows = marketplaceGridRows([
        _biz(1, featured: false),
        _biz(2, featured: true),
        _biz(3, featured: false),
        _biz(4, featured: false),
      ]);
      expect(shape(rows), ['BIZ-1+BIZ-3', 'BBIZ-2', 'BIZ-4']);
    });

    test('flag present but nobody featured → no banners at all', () {
      final rows = marketplaceGridRows([
        for (var i = 1; i <= 6; i++) _biz(i, featured: false),
      ]);
      expect(rows.where((r) => r.isBanner), isEmpty);
    });

    test('flag missing (older server) → the rhythm, as before', () {
      final rows = marketplaceGridRows([for (var i = 1; i <= 6; i++) _biz(i)]);
      expect(shape(rows), ['BIZ-1+BIZ-2', 'BIZ-3+BIZ-4', 'BBIZ-5', 'BIZ-6']);
    });

    test('featured parses true / false; missing or not a bool is null', () {
      BusinessProfile parse(Map<String, dynamic> extra) =>
          BusinessProfile.fromJson({'id': 'bp-1', 'bizId': 'BIZ-1', ...extra});
      expect(parse({'featured': true}).featured, isTrue);
      expect(parse({'featured': false}).featured, isFalse);
      expect(parse({}).featured, isNull);
      expect(parse({'featured': null}).featured, isNull);
      expect(parse({'featured': 'true'}).featured, isNull);
      expect(parse({'featured': true}).withProducts(const []).featured, isTrue);
    });

    _testCard(
      'category merchants scroll under pinned actions and restore the hero',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final client = _BookmarkClient();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiClientProvider.overrideWithValue(client),
              businessSearchProvider.overrideWith(
                (ref) => _FixedSearch([
                  for (var i = 1; i <= 6; i++)
                    _biz(i, category: 'RETAIL', featured: i == 3),
                ]),
              ),
              followingListProvider.overrideWith(
                (ref) => _NoopFollowing(client),
              ),
              adFeedProvider.overrideWith((ref) => _NoopAds(client)),
            ],
            child: const MaterialApp(
              home: MarketplaceHomeScreen(initialCategory: 'RETAIL'),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 600));

        final actions = find.byKey(const ValueKey('marketplace-places-items'));
        final start = tester.getTopLeft(actions).dy;
        final first = find.byKey(const ValueKey('business-grid-card-BIZ-1'));
        expect(first, findsOneWidget);
        await tester.drag(first, const Offset(0, -260));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(actions).dy, lessThan(start - 90));
        for (final key in ['marketplace-places', 'marketplace-items']) {
          expect(find.byKey(ValueKey(key)).hitTestable(), findsOneWidget);
        }
        await tester.drag(
          find.byKey(const ValueKey('marketplace_results_list')),
          const Offset(0, 500),
        );
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(actions).dy, closeTo(start, 1));
      },
    );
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
      _testCard('${width.toInt()} wide: one place card per row, full width, '
          'stacked', (tester) async {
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
        expect(a.left, closeTo(b.left, 0.5), reason: 'one column');
        expect(b.top, greaterThan(a.bottom), reason: 'stacked');
        expect(a.width, greaterThan(width - 40), reason: 'full width');
        expect(a.width / a.height, greaterThan(1.0));
      });
    }
  });

  group('card content', () {
    _testCard('open state is plain words, with NO coloured dot', (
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
      // The facts line says it in words: "Open · Until 23:59".
      expect(tester.widget<Text>(open).data, startsWith('Open'));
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
              width: 358,
              height: 320,
              child: BusinessGridCard(
                business: _biz(1, hours: _allDay),
                shopBuilder: _shop,
              ),
            ),
            SizedBox(
              width: 358,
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
      expect(tester.widget<Text>(rating).data, '4.7');
      expect(find.text(' (12)'), findsOneWidget);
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

    _testCard(
      'a portrait with a live story opens that story instead of the shop',
      (tester) async {
        String? opened;
        await _pumpWidget(
          tester,
          SizedBox(
            width: 320,
            height: 360,
            child: BusinessGridCard(
              business: _biz(
                1,
                story: const BusinessStoryState(hasActiveStory: true),
              ),
              shopBuilder: _shop,
              onStory: (id) => opened = id,
            ),
          ),
        );
        await tester.tap(
          find.byKey(const ValueKey('business-grid-logo-BIZ-1')),
        );
        await tester.pump();
        expect(opened, 'BIZ-1');
        expect(find.text('shop-BIZ-1'), findsNothing);
      },
    );

    _testCard('uses saved paint and readable ink for missing logos', (
      tester,
    ) async {
      await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          height: 320,
          child: BusinessGridCard(
            business: _biz(1, accent: '#ffcc00'),
            shopBuilder: _shop,
          ),
        ),
      );
      final logo = find.byKey(const ValueKey('business-grid-logo-BIZ-1'));
      final box = tester.widget<Container>(logo).decoration! as BoxDecoration;
      expect((box.border! as Border).top.color, const Color(0xffffcc00));
      expect(
        tester
            .widget<Text>(find.descendant(of: logo, matching: find.text('B1')))
            .style!
            .color,
        Colors.black,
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
      expect(logo.padding, isNull, reason: 'no band around the logo');
      final edge = (d.border! as Border).top;
      expect(edge.width, lessThanOrEqualTo(1.5), reason: 'a hairline only');
      expect(
        edge.color,
        d.color,
        reason: 'the hairline is the card colour without an active story',
      );
      final rect = tester.getRect(
        find.byKey(const ValueKey('business-grid-logo-BIZ-1')),
      );
      expect(
        rect.width,
        lessThanOrEqualTo(BusinessGridCard.logoSize + 3),
        reason: 'the logo is not wrapped in a thick page-coloured band',
      );
      final cover = tester.getRect(
        find.byWidgetPredicate((w) => w is Hero && w.tag == 'biz-cover-bp-1'),
      );
      expect(rect.left - cover.left, closeTo(1, .5));
      expect(rect.top - cover.top, closeTo(1, .5));
      expect(d.borderRadius, isNotNull);
      expect(
        find.descendant(
          of: find.byType(BusinessGridCard),
          matching: find.byType(ClipOval),
        ),
        findsNothing,
      );
    });

    test('open stat: real times only, from the business hours', () {
      final now = DateTime(2026, 12, 7, 15, 0);
      final keys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
      final today = keys[now.weekday - 1];
      final tomorrow = keys[now.weekday % 7];
      BusinessGridOpenStat? stat(Map<String, dynamic> hours, DateTime at) =>
          businessGridOpenStat(_biz(1, hours: hours), now: at);

      final open = stat({today: '08:00-22:00'}, now)!;
      expect(open.value, 'Open');
      expect(open.caption, 'Until 22:00');

      final soon = stat({today: '08:00-15:45'}, now)!;
      expect(soon.value, 'Open');
      expect(soon.caption, 'Closes soon');

      final notYet = stat({today: '16:30-22:00'}, now)!;
      expect(notYet.value, 'Closed');
      expect(notYet.caption, 'Opens 16:30');

      final after = stat({today: '08:00-14:00', tomorrow: '09:00-17:00'}, now)!;
      expect(after.value, 'Closed');
      expect(after.caption, 'Opens 09:00 tomorrow');

      final afterUnknown = stat({today: '08:00-14:00'}, now)!;
      expect(afterUnknown.value, 'Closed');
      expect(afterUnknown.caption, 'Today', reason: 'never an invented time');

      final pm = stat({today: '8:00 AM-10:00 PM'}, now)!;
      expect(pm.caption, 'Until 22:00');

      expect(stat({tomorrow: '08:00-22:00'}, now), isNull);
      expect(stat({today: 'all day'}, now), isNull);
      expect(businessGridOpenStat(_biz(1), now: now), isNull);
    });

    test('subtitle is the shortest true line', () {
      expect(businessGridSubtitle(_biz(1), follows: true), 'Following');
      expect(businessGridSubtitle(_biz(1), follows: false), 'See the menu');
      expect(
        businessGridSubtitle(_biz(1, category: 'RETAIL'), follows: false),
        'No products yet',
      );
      for (final s in [
        businessGridSubtitle(_biz(1), follows: true),
        businessGridSubtitle(_biz(1, category: 'HOSPITALITY'), follows: false),
        businessGridSubtitle(_biz(1, category: 'LOGISTICS'), follows: false),
      ]) {
        expect(s.length, lessThanOrEqualTo(16), reason: s);
      }
    });

    _testCard('no rating and no hours: just the name and what it is, no '
        'facts line and no stats box', (tester) async {
      await _pumpWidget(
        tester,
        SizedBox(
          width: 358,
          height: 320,
          child: BusinessGridCard(
            business: _biz(1, category: 'RETAIL'),
            shopBuilder: _shop,
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('business-grid-stats-BIZ-1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('business-grid-open-BIZ-1')),
        findsNothing,
      );
      expect(find.text('No products yet'), findsOneWidget);
      // The logo sits on the picture, so the name block starts right under it.
      final cover = tester.getRect(
        find.byKey(const ValueKey('business-grid-cover-gradient-BIZ-1')),
      );
      final name = tester.getRect(find.text('Business 1'));
      expect(name.top - cover.bottom, lessThan(16));
    });

    _testCard('hours alone: the open stat shows by itself', (tester) async {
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
      expect(
        find.byKey(const ValueKey('business-grid-rating-BIZ-1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('business-grid-open-BIZ-1')),
        findsOneWidget,
      );
      expect(find.text('Now'), findsNothing);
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
      expect(find.byIcon(HugeIconsSolid.bookmark01), findsOneWidget);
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
      expect(find.byIcon(HugeIconsStroke.bookmark01), findsOneWidget);
      expect(find.byIcon(HugeIconsSolid.bookmark01), findsNothing);
      expect(find.textContaining('Could not save'), findsOneWidget);
    });
  });

  group('opening the shop', () {
    for (final target in const ['card']) {
      _testCard('tapping the $target opens the shop (the whole card is the '
          'tap: there is no separate Open button)', (tester) async {
        await _pumpWidget(
          tester,
          SizedBox(
            width: 170,
            height: 320,
            child: BusinessGridCard(business: _biz(1), shopBuilder: _shop),
          ),
        );
        expect(
          find.byKey(const ValueKey('business-grid-open-button-BIZ-1')),
          findsNothing,
        );
        await tester.tap(
          find.byKey(const ValueKey('business-grid-card-BIZ-1')),
        );
        await tester.pumpAndSettle();
        expect(find.text('shop-BIZ-1'), findsOneWidget);
      });
    }

    _testCard('tapping the featured banner opens the shop', (tester) async {
      await _pumpWidget(
        tester,
        BusinessBannerCard(business: _biz(5), shopBuilder: _shop),
      );
      expect(find.text('Open market'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('business-grid-banner-BIZ-5')),
      );
      await tester.pumpAndSettle();
      expect(find.text('shop-BIZ-5'), findsOneWidget);
    });
  });

  group('hero into the storefront', () {
    List<String> heroTags(WidgetTester tester) => [
      for (final h in tester.widgetList<Hero>(find.byType(Hero)))
        h.tag as String,
    ];

    _testCard('card and banner carry the storefront tags, keyed by the '
        'BusinessProfile id (not the bizId)', (tester) async {
      await _pumpWidget(
        tester,
        Column(
          children: [
            SizedBox(
              width: 170,
              height: 320,
              child: BusinessGridCard(business: _biz(1), shopBuilder: _shop),
            ),
            BusinessBannerCard(business: _biz(5), shopBuilder: _shop),
          ],
        ),
      );
      expect(gridCoverHeroTag('bp-1'), 'biz-cover-bp-1');
      expect(gridLogoHeroTag('bp-1'), 'biz-logo-bp-1');
      // The card and the storefront header share one tag, or nothing flies.
      expect(gridCoverHeroTag('bp-1'), storefrontCoverHeroTag('bp-1'));
      expect(gridLogoHeroTag('bp-1'), storefrontLogoHeroTag('bp-1'));
      expect(heroTags(tester).toSet(), {
        'biz-cover-bp-1',
        'biz-logo-bp-1',
        'biz-cover-bp-5',
        'biz-logo-bp-5',
      });
      final cover = find.byWidgetPredicate(
        (w) => w is Hero && w.tag == 'biz-cover-bp-1',
      );
      expect(
        find.descendant(
          of: cover,
          matching: find.byKey(
            const ValueKey('business-grid-cover-gradient-BIZ-1'),
          ),
        ),
        findsOneWidget,
      );
      final logo = find.byWidgetPredicate(
        (w) => w is Hero && w.tag == 'biz-logo-bp-1',
      );
      expect(
        find.descendant(
          of: logo,
          matching: find.byKey(const ValueKey('business-grid-logo-BIZ-1')),
        ),
        findsOneWidget,
      );
    });

    _testCard('a business listed twice (banner + grid) gets the Heroes '
        'once: every tag on the page is unique', (tester) async {
      final list = [
        _biz(1),
        _biz(2),
        _biz(3),
        _biz(4),
        _biz(1), // the 5th slot is a banner: a repeat of business 1
        _biz(2), // and a repeat in a later pair
        _biz(6),
      ];
      final rows = marketplaceGridRows(list);
      expect(rows[2].isBanner, isTrue);
      expect(rows[2].heroFor(rows[2].banner!), isFalse);
      await _pumpWidget(
        tester,
        Column(
          children: [
            for (final row in rows)
              MarketplaceGridRowView(row: row, shopBuilder: _shop),
          ],
        ),
      );
      final tags = heroTags(tester);
      expect(tags.length, tags.toSet().length, reason: 'no duplicate tags');
      for (final id in ['bp-1', 'bp-2', 'bp-3', 'bp-4', 'bp-6']) {
        expect(tags.where((t) => t == 'biz-cover-$id').length, 1, reason: id);
        expect(tags.where((t) => t == 'biz-logo-$id').length, 1, reason: id);
      }
      // The repeat still renders as a working card, just without Heroes.
      expect(
        find.byKey(const ValueKey('business-grid-banner-BIZ-1')),
        findsOneWidget,
      );
    });

    _testCard('opening pushes a PageRoute, so the Heroes can fly', (
      tester,
    ) async {
      ModalRoute<dynamic>? shopRoute;
      await _pumpWidget(
        tester,
        SizedBox(
          width: 170,
          height: 320,
          child: BusinessGridCard(
            business: _biz(1),
            shopBuilder: (b) => Builder(
              builder: (context) {
                shopRoute = ModalRoute.of(context);
                return Scaffold(
                  body: Hero(
                    tag: storefrontTagForTest(b.id),
                    child: const SizedBox(width: 300, height: 200),
                  ),
                );
              },
            ),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey('business-grid-cover-gradient-BIZ-1')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('business-grid-card-BIZ-1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(shopRoute, isA<PageRoute<dynamic>>());
      // Mid-transition the cover is in flight: Flutter hides the source
      // Hero's own child (offstage) while the shuttle flies on the overlay.
      expect(
        find.byKey(const ValueKey('business-grid-cover-gradient-BIZ-1')),
        findsNothing,
      );
      expect(
        find.byKey(
          const ValueKey('business-grid-cover-gradient-BIZ-1'),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
    });
  });
}

/// The storefront header's cover tag format (PR #238).
String storefrontTagForTest(String id) => 'biz-cover-$id';
