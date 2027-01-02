// =============================================================================
// MARKETPLACE MIX — IN-PLACE MODE widget tests (Marketplace Home).
//
// Pins the in-place cross-store mode contract inside MarketplaceHomeScreen:
//   • the Mix button TOGGLES the mode in place — NO route is pushed
//   • entering Mix defaults to ALL: the gateway receives a NULL category
//     (the param is omitted — no invented server value, no silent Eat)
//   • on a vertical's entrance the Items side of Places | Items is the
//     category-limited feed; a Stay entrance (REAL_ESTATE wire) translates
//     through the ONE boundary to discovery HOSPITALITY
//   • taxonomy BUBBLES render only for a selected category (no rail in Mix)
//   • exiting restores the pre-Mix selection — the marketplace list
//     underneath never changed
//   • the Mix pill eases to its selected state once and settles; reduced
//     motion lands at once
// =============================================================================

import 'dart:async';

import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/marketplace/experiences/transit/ride_board.dart';
import 'package:flutter/material.dart';
import '../../support/money_access_test_support.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/experience/gateways/marketplace_mix_gateway.dart';
import 'package:azaman/marketplace/mix/mix_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/screens/marketplace/marketplace_home_screen.dart';
import 'package:azaman/screens/marketplace/marketplace_mix_screen.dart';
import 'package:azaman/widgets/marketplace/marketplace_status_rail.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart'
    show BusinessStory;
import 'package:azaman/widgets/marketplace/discovery/stay_events.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';

final _hotel = BusinessProfile.fromJson({
  'id': 'h1',
  'bizId': 'BIZ-H',
  'businessName': 'Palm House',
  'category': 'HOSPITALITY',
});

class _Hotel extends HotelMarketplaceService {
  @override
  Future<HotelBusinessDetail> fetchHotel(String bizId) async =>
      HotelBusinessDetail(
        business: _hotel,
        rooms: const [
          HotelRoom(
            id: 'r1',
            businessProfileId: 'h1',
            roomNumber: '10',
            roomType: 'GARDEN_SUITE',
            capacity: 2,
            status: 'AVAILABLE',
            basePriceUsdc: 0,
            priceGhs: '325.00',
            amenities: [],
            imageUrls: [],
          ),
        ],
      );
}

class _FakeGateway implements MarketplaceMixGateway {
  Future<MixDiscoveryPage> Function(
    String? category,
    List<String> taxonomies,
    String? cursor,
  )?
  behavior;

  /// (category, taxonomies, cursor) — category NULL is the All mode.
  final queries = <String?>[];
  final calls = <(String?, List<String>, String?)>[];

  @override
  Set<MixCapability> get supportedCapabilities => const {
    MixCapability.itemStoreInteractions,
  };

  @override
  Future<MixDiscoveryPage> fetchItems({
    String? category,
    String? q,
    List<String> taxonomies = const [],
    String? city,
    String? region,
    int? limit,
    String? cursor,
  }) async {
    queries.add(q);
    calls.add((category, List.of(taxonomies), cursor));
    await Future<void>.delayed(Duration.zero);
    if (behavior == null) return (offers: <MixOffer>[], nextCursor: null);
    return await behavior!(category, taxonomies, cursor);
  }
}

/// Same recording seam the home's existing harness uses (no network).
class _RecordingSearchNotifier extends BusinessSearchNotifier {
  _RecordingSearchNotifier() : super(BusinessService());

  final searchedCategories = <String?>[];

  void showHotels(List<BusinessProfile> hotels) {
    state = BusinessSearchState(results: hotels);
  }

  @override
  Future<void> search(
    String query, {
    String? category,
    bool? verified,
    String? subcategory,
  }) async {
    searchedCategories.add(category);
    if (MixDialCategoryBoundary.dialToMix(category) == 'HOSPITALITY') {
      state = BusinessSearchState(results: [_hotel]);
    }
  }
}

MixOffer _offer(String productId) => MixOffer(
  productId: productId,
  businessId: 'bp-1',
  bizId: 'BIZ-1',
  businessName: 'Adjoa\'s Kitchen',
  businessCategory: 'FOOD_BEVERAGE',
  name: 'Jollof Rice $productId',
  price: const MixOfferPrice.fixedGhs('12.50'),
);

Future<(_FakeGateway, _RecordingSearchNotifier)> _pumpHome(
  WidgetTester tester, {
  bool disableAnimations = false,
  bool shell = false,
  String? initialCategory,
  String Function()? announcement,
  List<BusinessProfile> Function()? hubHotels,
  List<BusinessStory> Function(String)? events,
}) async {
  final gateway = _FakeGateway()
    ..behavior = (cat, tax, cursor) async =>
        (offers: [_offer(cat ?? 'all')], nextCursor: null);
  final search = _RecordingSearchNotifier();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (hubHotels != null) ...[
          upcomingEventHotels.overrideWith((ref) async => hubHotels()),
          followingListProvider.overrideWith(
            (ref) => FollowingListNotifier(ApiClient(), signedOut: true),
          ),
        ],
        stayEventStories.overrideWith(
          (ref, id) async =>
              events?.call(id) ??
              [
                for (final (hotel, caption, days) in [
                  ('h1', announcement?.call() ?? '#event Jazz night', 1),
                  ('h1', 'Breakfast', 1),
                  ('h1', '#event Past', -1),
                  ('wrong', '#event Foreign', 1),
                ])
                  BusinessStory(
                    id: caption,
                    userId: 'owner',
                    businessProfileId: hotel,
                    mediaUrl: 'image',
                    caption: caption,
                    createdAt: DateTime.now(),
                    expiresAt: DateTime.now().add(Duration(days: days)),
                  ),
              ],
        ),
        rideDaysProvider.overrideWith((ref, query) async => []),
        rideDeparturesProvider.overrideWith(
          (ref, query) async => [
            RideDeparture.fromJson({
              'id': 'trip1',
              'origin': 'Tamale',
              'destination': 'Kumasi',
              'departureAt': '2030-01-01T08:00:00Z',
              'vehicle': {'make': 'Toyota', 'model': 'HiAce'},
              'operator': {'name': 'City Bus'},
            }),
          ],
        ),
        unlockedMoneyAccess(),
        hotelMarketplaceServiceProvider.overrideWithValue(_Hotel()),
        businessSearchProvider.overrideWith((ref) => search),
        marketplaceMixGatewayProvider.overrideWithValue(gateway),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: MarketplaceHomeScreen(
          initialCategory: initialCategory,
          categoriesInNavigation: shell,
        ),
      ),
    ),
  );
  // initState's post-frame seeding search + one-shot timers elapse here.
  await tester.pump(const Duration(milliseconds: 600));
  return (gateway, search);
}

BusinessStory _scheduled(String id, {int hours = 2, String? location}) =>
    BusinessStory(
      id: 'event-$id',
      userId: 'owner',
      businessProfileId: id,
      mediaUrl: 'image',
      caption: '#event Concert $id',
      eventLocation: location,
      createdAt: DateTime.now(),
      eventStartsAt: DateTime.now().add(Duration(hours: hours)),
      expiresAt: DateTime.now().add(Duration(hours: hours + 3)),
    );

BusinessProfile _venue(int index) => BusinessProfile.fromJson({
  'id': 'hotel$index',
  'bizId': 'BIZ-$index',
  'businessName': 'House $index',
  'category': 'HOSPITALITY',
  'address': index.isEven ? 'Osu' : 'Airport',
});

void main() {
  testWidgets(
    'personal hub bounds and refreshes upcoming events independently',
    (tester) async {
      var discoveryCalls = 0;
      final reads = <String>[];
      final (gateway, search) = await _pumpHome(
        tester,
        shell: true,
        hubHotels: () {
          discoveryCalls++;
          return discoveryCalls == 1 ? List.generate(8, _venue) : [_hotel];
        },
        events: (id) {
          reads.add(id);
          return [_scheduled(id, hours: 72)];
        },
      );
      await tester.pumpAndSettle();
      final hub = find.byKey(const ValueKey('personal-marketplace'));
      final rail = find.byKey(const ValueKey('marketplace-upcoming-events'));
      expect(find.descendant(of: hub, matching: rail), findsOneWidget);
      expect(reads, ['hotel0', 'hotel1', 'hotel2', 'hotel3']);
      expect(find.text('Concert hotel0'), findsOneWidget);
      final pull = find.ancestor(
        of: hub,
        matching: find.byType(AzPullToRefresh),
      );
      await tester.widget<AzPullToRefresh>(pull).onRefresh();
      await tester.pumpAndSettle();
      expect(discoveryCalls, 2);
      expect(find.text('Concert h1'), findsOneWidget);
      expect(find.text('Concert hotel0'), findsNothing);
      expect(search.searchedCategories, isEmpty);
      expect(gateway.calls, isEmpty);
    },
  );

  testWidgets('unavailable event discovery leaves personal hub usable', (
    tester,
  ) async {
    await _pumpHome(
      tester,
      shell: true,
      hubHotels: () => throw StateError('offline'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(StayEvents), findsNothing);
    expect(find.text('Explore categories'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('main Marketplace has one compact upcoming rail before stores', (
    tester,
  ) async {
    final (_, search) = await _pumpHome(
      tester,
      events: (id) => [_scheduled(id), _scheduled(id)],
    );
    search.showHotels([_hotel]);
    await tester.pumpAndSettle();
    final rail = find.byKey(const ValueKey('marketplace-upcoming-events'));
    expect(rail, findsOneWidget);
    expect(find.text('Concert h1'), findsOneWidget);
    expect(
      find.ancestor(
        of: rail,
        matching: find.byKey(const ValueKey('marketplace_results_list')),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('Open Palm House'), findsOneWidget);
    expect(find.text('Coming up'), findsNothing);
  });

  testWidgets('Stay grid uses hotel areas, survives narrow and large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final search = _RecordingSearchNotifier()
      ..showHotels([_venue(0), _venue(1)]);
    final reads = <String>[];
    var scale = 1.0;
    final overrides = [
      businessSearchProvider.overrideWith((ref) => search),
      stayEventStories.overrideWith((ref, id) async {
        reads.add(id);
        return [_scheduled(id), _scheduled(id)];
      }),
    ];
    Widget page() => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: const StayEvents(query: '', bottomPadding: 0),
          ),
        ),
      ),
    );
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    final first = find.byKey(const ValueKey('stay-event-event-hotel0'));
    final second = find.byKey(const ValueKey('stay-event-event-hotel1'));
    expect(tester.getTopLeft(first).dx, lessThan(tester.getTopLeft(second).dx));
    expect(find.textContaining('GMT'), findsNWidgets(2));
    expect(find.byTooltip('Open House 0'), findsOneWidget);
    expect(reads, ['hotel0', 'hotel1']);
    await tester.tap(find.byTooltip('Filter by hotel area'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Airport'));
    await tester.pumpAndSettle();
    expect(first, findsNothing);
    expect(second, findsOneWidget);
    expect(reads, ['hotel0', 'hotel1']);
    tester.view.physicalSize = const Size(320, 568);
    scale = 2;
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(second).width, greaterThan(250));
  });

  testWidgets(
    'event room is searchable, visible and announced with its hotel',
    (tester) async {
      final search = _RecordingSearchNotifier()
        ..showHotels([_venue(0), _venue(1)]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessSearchProvider.overrideWith((ref) => search),
            stayEventStories.overrideWith(
              (ref, id) async => [
                _scheduled(id, location: id == 'hotel0' ? 'Orchid Hall' : null),
              ],
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: StayEvents(query: 'ORCHID', bottomPadding: 0)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('House 0 · Orchid Hall'), findsOneWidget);
      expect(find.text('Concert hotel1'), findsNothing);
      expect(
        find.bySemanticsLabel(
          RegExp(r'Concert hotel0\nHouse 0 · Orchid Hall\n'),
        ),
        findsOneWidget,
      );
    },
  );

  for (final change in ['withdrawn', 'rescheduled', 'relocated', 'offline']) {
    testWidgets('a $change poster is checked before opening', (tester) async {
      final original = _scheduled('hotel0');
      final updated = Completer<List<BusinessStory>>();
      var reads = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stayEventStories.overrideWith((ref, id) async {
              reads++;
              if (reads == 1) return [original];
              return updated.future;
            }),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ListView(
                children: [
                  StayEvents.rail(hotels: [_venue(0)]),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final poster = find.text('Concert hotel0');
      await tester.tap(poster);
      await tester.tap(poster);
      await tester.pump();
      expect(reads, 2);
      expect(poster, findsOneWidget);
      if (change == 'offline') {
        updated.completeError(StateError('offline'));
      } else {
        updated.complete([
          if (change == 'rescheduled') _scheduled('hotel0', hours: 48),
          if (change == 'relocated')
            BusinessStory(
              id: original.id,
              userId: original.userId,
              businessProfileId: original.businessProfileId,
              mediaUrl: original.mediaUrl,
              caption: original.caption,
              createdAt: original.createdAt,
              expiresAt: original.expiresAt,
              eventStartsAt: original.eventStartsAt,
              eventLocation: 'Garden',
            ),
        ]);
      }
      await tester.pumpAndSettle();
      expect(
        find.text(switch (change) {
          'withdrawn' => 'This event is no longer listed.',
          'rescheduled' ||
          'relocated' => 'This event changed. Check the latest details.',
          _ => 'Could not check this event. Please refresh.',
        }),
        findsOneWidget,
      );
      expect(
        poster,
        change == 'rescheduled' || change == 'relocated'
            ? findsOneWidget
            : findsNothing,
      );
      if (change == 'relocated') {
        expect(find.text('House 0 · Garden'), findsOneWidget);
      }
      expect(reads, 2);
    });
  }

  testWidgets('the hotel itself still shows a public event after it begins', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          stayEventStories.overrideWith(
            (ref, id) async => [_scheduled(id, hours: -1)],
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                StayEvents.rail(hotels: [_venue(0)], atHotel: true),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Events at this hotel'), findsOneWidget);
    expect(find.text('Concert hotel0'), findsOneWidget);
  });

  testWidgets('rail reads four distinct hotels once and skips started events', (
    tester,
  ) async {
    final reads = <String>[];
    final hotels = [_venue(0), ...List.generate(7, _venue)];
    final overrides = [
      stayEventStories.overrideWith((ref, id) async {
        reads.add(id);
        return [_scheduled(id, hours: id == 'hotel0' ? -1 : 2)];
      }),
    ];
    Widget rail() => ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        home: Scaffold(
          body: ListView(children: [StayEvents.rail(hotels: hotels)]),
        ),
      ),
    );
    await tester.pumpWidget(rail());
    await tester.pumpAndSettle();
    await tester.pumpWidget(rail());
    await tester.pumpAndSettle();
    expect(reads, ['hotel0', 'hotel1', 'hotel2', 'hotel3']);
    expect(find.text('Concert hotel0'), findsNothing);
    expect(find.text('Concert hotel1'), findsOneWidget);
    expect(find.text('Concert hotel4'), findsNothing);
  });

  test(
    'scheduled events accept integer API ids and outlive ordinary stories',
    () {
      final story = BusinessStory.fromJson({
        'id': 17,
        'businessProfileId': 'h1',
        'caption': 'Live jazz #event',
        'mediaUrl': 'event.jpg',
        'createdAt': '2027-01-01T10:00:00Z',
        'eventStartsAt': '2027-01-07T18:00:00Z',
        'expiresAt': '2027-01-07T21:00:00Z',
      });
      expect(story.id, '17');
      expect(
        stayEventTitle(story, 'h1', DateTime.utc(2027, 1, 6)),
        'Live jazz',
      );
      expect(
        stayEventGroup(story, 'Live jazz', 'Inn').stories.single.caption,
        'Live jazz\nInn\n7 Jan 2027, 18:00 to 7 Jan 2027, 21:00 GMT',
      );
      expect(
        stayEventDetails(story, 'Inn'),
        'Inn\n7 Jan 2027, 18:00 to 7 Jan 2027, 21:00 GMT',
      );
      expect(stayEventTitle(story, 'h1', DateTime.utc(2027, 1, 7, 21)), isNull);
    },
  );

  test(
    'event location reaches the viewer and malformed values keep the hotel',
    () {
      BusinessStory parse(Object? value) => BusinessStory.fromJson({
        'id': 17,
        'businessProfileId': 'h1',
        'caption': '#event Jazz',
        'mediaUrl': 'event.jpg',
        'createdAt': '2027-01-01T10:00:00Z',
        'expiresAt': '2027-01-07T21:00:00Z',
        'eventLocation': value,
      });
      final story = parse('  Orchid Hall  ');
      expect(story.eventLocation, 'Orchid Hall');
      expect(
        stayEventGroup(story, 'Jazz', 'Inn').stories.single.caption,
        'Jazz\nInn · Orchid Hall',
      );
      for (final bad in [
        null,
        '  ',
        13,
        'Hall\nFloor',
        'a' * 121,
        'Hall\u0090West',
      ]) {
        expect(parse(bad).eventLocation, isNull);
        expect(stayEventDetails(parse(bad), 'Inn'), 'Inn');
      }
    },
  );

  test('Ride labels retain unknown towns and distinguish direction', () {
    expect(
      rideRouteLabels([
        ('Tamale', 'Kumasi Asafo'),
        ('Kumasi', 'Tamale'),
        ('Accra', 'New Town'),
      ]),
      'TL \u2194 KS  \u00b7  AC \u2192 New Town',
    );
  });
  testWidgets('Trips expands in Ride and Back restores operators', (
    tester,
  ) async {
    await _pumpHome(tester, initialCategory: 'LOGISTICS');
    final actions = find.byKey(const ValueKey('marketplace-places-items'));
    final before = tester.getRect(actions);
    await tester.tap(find.byKey(const ValueKey('marketplace-items')));
    await tester.pumpAndSettle();
    expect(tester.getRect(actions), before);
    expect(find.byType(RideRouteTicket), findsOneWidget);
    expect(find.text('Toyota HiAce'), findsOneWidget);
    expect(find.byKey(const Key('ride-my-trips')), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(RideRouteTicket), findsNothing);
    expect(find.text('From'), findsOneWidget);
  });

  for (final wire in ['FOOD_BEVERAGE', 'RETAIL']) {
    testWidgets('Swipe $wire items keeps a single merchant and updates price', (
      tester,
    ) async {
      // The first card has to be on the screen to be swiped.
      await tester.binding.setSurfaceSize(const Size(800, 664));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final (gateway, _) = await _pumpHome(
        tester,
        initialCategory: wire,
        disableAnimations: true,
      );
      gateway.behavior = (cat, tax, cursor) async => (
        offers: [
          _offer('one'),
          MixOffer(
            productId: 'other',
            businessId: 'bp-2',
            bizId: 'BIZ-2',
            businessName: 'Other seller',
            businessCategory: wire,
            name: 'Other product',
            price: const MixOfferPrice.fixedGhs('44.00'),
          ),
          MixOffer(
            productId: 'two',
            businessId: 'bp-1',
            bizId: 'BIZ-1',
            businessName: "Adjoa's Kitchen",
            businessCategory: wire,
            name: 'Pepper',
            price: const MixOfferPrice.fixedGhs('27.00'),
            isAvailable: false,
          ),
          _offer('three'),
        ],
        nextCursor: null,
      );
      await tester.tap(find.byKey(const ValueKey('marketplace-items')));
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('products-bp-1:one'));
      expect(
        find.descendant(of: first, matching: find.text('Jollof Rice one')),
        findsOneWidget,
      );
      await tester.drag(first, const Offset(-85, 0));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: first, matching: find.text('Pepper')),
        findsOneWidget,
      );
      expect(find.textContaining('27.00'), findsOneWidget);
      expect(find.text('Unavailable'), findsOneWidget);
      expect(
        find.descendant(of: first, matching: find.text('Other product')),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Previous product'));
      await tester.pumpAndSettle();
      expect(find.text('Jollof Rice one'), findsOneWidget);
      await tester.drag(
        find.byKey(const ValueKey('mix_feed')),
        const Offset(0, -290),
      );
      await tester.pumpAndSettle();
      expect(find.text('Other product'), findsOneWidget);
    });
  }
  testWidgets(
    'pulling on Events refreshes announcements without querying products',
    (tester) async {
      var caption = '#event Jazz night';
      final (gateway, search) = await _pumpHome(
        tester,
        initialCategory: 'HOSPITALITY',
        announcement: () => caption,
      );
      await tester.tap(find.byKey(const ValueKey('marketplace-items')));
      await tester.pumpAndSettle();
      expect(find.text('Jazz night'), findsOneWidget);
      final previousCalls = gateway.calls.length;
      final searches = search.searchedCategories.length;
      caption = '#event Garden show';
      final pull = find.ancestor(
        of: find.byType(StayEvents),
        matching: find.byType(AzPullToRefresh),
      );
      await tester.widget<AzPullToRefresh>(pull).onRefresh();
      await tester.pumpAndSettle();
      expect(find.text('Jazz night'), findsNothing);
      expect(find.text('Garden show'), findsOneWidget);
      expect(search.searchedCategories, hasLength(searches + 1));
      expect(search.searchedCategories.last, 'HOSPITALITY');
      expect(gateway.calls, hasLength(previousCalls));
    },
  );

  testWidgets(
    'Stay opens hotels then shows only current event announcements from that hotel',
    (tester) async {
      await _pumpHome(tester, initialCategory: 'HOSPITALITY');
      expect(find.byType(StayEvents), findsNothing);
      expect(find.text('Events'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('marketplace-items')),
          matching: find.byIcon(HugeIconsStroke.calendar03),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('marketplace-items')));
      await tester.pumpAndSettle();
      expect(find.text('Jazz night'), findsOneWidget);
      expect(find.text('Breakfast'), findsNothing);
      expect(find.text('Past'), findsNothing);
      expect(find.text('Foreign'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'rock');
      await tester.pumpAndSettle();
      expect(find.text('Jazz night'), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('marketplace-places')));
      await tester.pumpAndSettle();
      expect(find.byType(StayEvents), findsNothing);
    },
  );
  for (final wire in ['FOOD_BEVERAGE', 'RETAIL', 'HOSPITALITY']) {
    testWidgets(
      '$wire opens unboxed product photos and searches within the vertical',
      (tester) async {
        final (gateway, _) = await _pumpHome(tester, initialCategory: wire);
        final actions = find.byKey(const ValueKey('marketplace-places-items'));
        final before = tester.getRect(actions);
        await tester.tap(
          wire == 'HOSPITALITY'
              ? find.text('Browse rooms and events')
              : find.byKey(const ValueKey('marketplace-items')),
        );
        await tester.pumpAndSettle();
        expect(tester.getRect(actions), before);
        expect(gateway.calls.last.$1, wire);
        final stay = wire == 'HOSPITALITY';
        expect(
          find.text(stay ? 'Garden Suite' : 'Jollof Rice $wire'),
          findsOneWidget,
        );
        if (stay) expect(find.textContaining('325.00 / night'), findsOneWidget);
        final caption = find.byKey(const ValueKey('category-product-caption'));
        expect(tester.widget<Container>(caption).decoration, isNull);
        expect(find.byKey(const ValueKey('mix_offer_panel')), findsNothing);
        await tester.enterText(find.byType(TextField).first, 'rice');
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        expect(gateway.queries.last, 'rice');
        if (stay) expect(find.text('Garden Suite'), findsNothing);
        expect(gateway.calls.last.$1, wire);
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('marketplace-places')));
        await tester.pumpAndSettle();
        expect(caption, findsNothing);
      },
    );
  }

  testWidgets(
    'shell opens personal activity without a mixed feed or a catalogue fetch',
    (tester) async {
      final (gateway, search) = await _pumpHome(tester, shell: true);
      expect(
        find.byKey(const ValueKey('personal-marketplace')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('market-presence')), findsOneWidget);
      expect(find.text('Scan a store code'), findsNothing);
      expect(find.byKey(const Key('market-store-scan')), findsNothing);
      expect(find.byKey(const ValueKey('marketplace-mix-entry')), findsNothing);
      expect(
        find.byKey(const ValueKey('marketplace_results_list')),
        findsNothing,
      );
      expect(find.byType(MarketplaceExpandedStories), findsOneWidget);
      expect(search.searchedCategories, isEmpty);
      expect(gateway.calls, isEmpty);
      final input = find.byType(EditableText).first;
      await tester.enterText(input, 'Kofi');
      await tester.pump(const Duration(milliseconds: 450));
      expect(search.searchedCategories, [null]);
      expect(find.byKey(const ValueKey('personal-marketplace')), findsNothing);
      await tester.enterText(input, '');
      await tester.pump(const Duration(milliseconds: 450));
      expect(
        find.byKey(const ValueKey('personal-marketplace')),
        findsOneWidget,
      );
      expect(search.searchedCategories, [null]);
    },
  );

  testWidgets('the Mix button toggles the mode IN PLACE — no route is pushed', (
    tester,
  ) async {
    await _pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    // The mode is active INSIDE the home — the old pushed screen never
    // appears, and the shell's navigator never gained a route.
    expect(find.byType(MarketplaceMixScreen), findsNothing);
    expect(find.byKey(const ValueKey('mix_inplace_feed')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('mix_feed')),
      findsOneWidget,
      reason: 'the shared state-honest feed surface renders',
    );

    // Toggling OFF restores the normal marketplace view in place too.
    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mix_inplace_feed')), findsNothing);
    expect(find.byType(MarketplaceMixScreen), findsNothing);
  });

  testWidgets('entering Mix defaults to ALL: a null category, no invented '
      'server value, and never a silent Eat', (tester) async {
    final (gateway, search) = await _pumpHome(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    // One feed request since entering: category NULL (the gateway omits
    // the param entirely — the server's own default page).
    expect(gateway.calls, hasLength(1));
    expect(gateway.calls.single.$1, isNull);
    expect(gateway.calls.single.$2, isEmpty);

    // Entering Mix must NOT disturb the marketplace search provider.
    expect(search.searchedCategories, hasLength(1));
  });

  testWidgets(
    'on a Stay entrance Events and Browse rooms keep distinct feeds: REAL_ESTATE '
    'translates through the boundary to HOSPITALITY',
    (tester) async {
      final (gateway, _) = await _pumpHome(
        tester,
        initialCategory: 'REAL_ESTATE',
      );

      await tester.tap(find.byKey(const ValueKey('marketplace-items')));
      await tester.pumpAndSettle();

      expect(find.text('Jazz night'), findsOneWidget);
      expect(gateway.calls, isEmpty);
      await tester.tap(find.byKey(const ValueKey('marketplace-places')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browse rooms and events'));
      await tester.pumpAndSettle();

      // The discovery wire is HOSPITALITY — REAL_ESTATE would be a 422 at the
      // canonical endpoint.
      expect(gateway.calls.last.$1, 'HOSPITALITY');

      // The taxonomy bubbles for Stay render (ROOMS is Hospitality-scoped).
      expect(
        find.byKey(const ValueKey('mix_taxonomy_bubble_ROOMS')),
        findsOneWidget,
      );
    },
  );

  testWidgets('taxonomy bubbles appear only for a selected category — '
      'the Mix shuffle across every vertical has NO rail', (tester) async {
    final (gateway, _) = await _pumpHome(
      tester,
      initialCategory: 'FOOD_BEVERAGE',
    );

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    // Mix (every vertical): no bubbles at all.
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_rail')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_MEALS')),
      findsNothing,
    );

    // Items on the Eat entrance: the five food chips (+ Services) appear.
    await tester.tap(find.byKey(const ValueKey('marketplace-items')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_rail')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('mix_taxonomy_bubble_MEALS')),
      findsOneWidget,
    );

    // Toggling a bubble refetches with the canonical taxonomy filter.
    await tester.tap(find.byKey(const ValueKey('mix_taxonomy_bubble_MEALS')));
    await tester.pumpAndSettle();
    expect(gateway.calls.last.$1, 'FOOD_BEVERAGE');
    expect(gateway.calls.last.$2, ['MEALS']);
  });

  testWidgets('exiting Mix restores the pre-Mix selection exactly', (
    tester,
  ) async {
    final (gateway, _) = await _pumpHome(tester, initialCategory: 'RETAIL');

    // Items on the Shop entrance, widen to the Mix shuffle, then leave.
    await tester.tap(find.byKey(const ValueKey('marketplace-items')));
    await tester.pumpAndSettle();
    expect(gateway.calls.last.$1, 'RETAIL');
    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();
    expect(gateway.calls.last.$1, isNull);
    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    // The entrance hero animates for ever, so the page never "settles".
    await tester.pump(const Duration(milliseconds: 500));

    // The normal Shop list is back.
    expect(find.byKey(const ValueKey('mix_inplace_feed')), findsNothing);
    // The mix feed state survives underneath (provider is app-scoped) but
    // no more discovery requests fired after exiting.
    final countAfterExit = gateway.calls.length;
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      gateway.calls.length,
      countAfterExit,
      reason: 'exiting Mix must not fire any request',
    );
  });

  Color pillBorder(WidgetTester tester) {
    final box = tester.widget<AnimatedContainer>(
      find.descendant(
        of: find.byKey(const ValueKey('marketplace-mix-entry')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    return ((box.decoration! as BoxDecoration).border! as Border).top.color;
  }

  testWidgets('the Mix pill eases to its selected state once, then '
      'settles — and never animates while idle', (tester) async {
    await _pumpHome(tester);
    final idle = pillBorder(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpAndSettle();
    expect(pillBorder(tester), isNot(idle));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('reduced motion: the Mix pill lands selected at once', (
    tester,
  ) async {
    await _pumpHome(tester, disableAnimations: true);
    final idle = pillBorder(tester);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pump(const Duration(milliseconds: 1));
    expect(pillBorder(tester), isNot(idle));
    await tester.pumpAndSettle();
  });

  // ── 2026-10-20 discovery refinement ────────────────────────────────────────

  testWidgets('Stories stay in their normal position while Mix is active', (
    tester,
  ) async {
    await _pumpHome(tester);

    // Stories visible in normal (non-Mix) mode.
    expect(find.byType(MarketplaceExpandedStories), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('marketplace-mix-entry')));
    await tester.pumpAndSettle();

    // Mix mode is active IN PLACE (feed surface present)...
    expect(find.byKey(const ValueKey('marketplace-mix-entry')), findsOneWidget);
    // ...and the story rail is STILL there above the selectors/feed.
    expect(find.byType(MarketplaceExpandedStories), findsOneWidget);
  });

  testWidgets('Mix sits in the left cluster and Near you at the far end, '
      'with free row width between them', (tester) async {
    await _pumpHome(tester);

    final mix = tester.getRect(
      find.byKey(const ValueKey('marketplace-mix-entry')),
    );
    final near = tester.getRect(
      find.byKey(const ValueKey('marketplace-near-you')),
    );
    final row = tester.getRect(
      find.byKey(const ValueKey('marketplace-control-row')),
    );
    final viewport = tester.getRect(find.byType(MarketplaceHomeScreen));
    expect(row.center.dx, closeTo(viewport.center.dx, 0.1));
    expect(row.width, viewport.width.clamp(0, 720));
    expect(mix.left - row.left, 16);
    expect(row.right - near.right, 16);
    expect(near.left, greaterThan(mix.right + 8));
  });

  testWidgets(
    'the whole Mix button dips on press and springs back on release',
    (tester) async {
      await _pumpHome(tester);

      final entry = find.byKey(const ValueKey('marketplace-mix-entry'));
      AnimatedScale scaleOf() => tester.widget<AnimatedScale>(
        find.descendant(of: entry, matching: find.byType(AnimatedScale)),
      );

      expect(scaleOf().scale, 1.0);

      // Hold: the whole pill (icon + label) dips.
      final gesture = await tester.startGesture(tester.getCenter(entry));
      await tester.pumpAndSettle();
      expect(scaleOf().scale, lessThan(1.0));

      // Release: springs back; the completed tap still toggles the mode.
      await gesture.up();
      await tester.pumpAndSettle();
      expect(scaleOf().scale, 1.0);
    },
  );
}
