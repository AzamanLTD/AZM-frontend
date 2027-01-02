// =============================================================================
// STAY HOTEL PAGE — the hotel as a guest decides on it.
//
//   • the inline summary carries the lowest confirmed cedi rate (else "Price unavailable") and opens the booking flow;
//   • the rating breakdown is counted from real reviews, never invented;
//   • unknown facts show "—" or are left out ("since 1970" is not a fact);
//   • a room-type card opens booking on that type.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/hotel/stay_hotel_page.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart'
    show StoreWaterline;
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart'
    show storefrontExperienceProvider;

HotelRoom _room(
  String id,
  String type, {
  String? ghs,
  double usdc = 0,
  String status = 'AVAILABLE',
  List<String> amenities = const ['Wi-Fi'],
}) => HotelRoom(
  id: id,
  businessProfileId: 'biz-1',
  roomNumber: id,
  roomType: type,
  floor: 1,
  capacity: 2,
  status: status,
  basePriceUsdc: usdc,
  priceGhs: ghs,
  amenities: amenities,
  imageUrls: const [],
);

BusinessReview _review(String id, int rating) => BusinessReview(
  id: id,
  businessProfileId: 'biz-1',
  reviewerId: 1,
  rating: rating,
  sourceType: 'ORDER',
  createdAt: DateTime(2026, 12, 1),
  reviewerUsername: 'ama_k',
  comment: 'Lovely stay',
);

BusinessProfile _business([Object? venue]) => BusinessProfile.fromJson({
  'businessMeta': {'stayVenue': venue},
  'id': 'biz-1',
  'bizId': 'BIZ-STAY01',
  'businessName': 'The Gallery',
  'category': 'HOSPITALITY',
  'isVerified': true,
  'isSuspended': false,
  'kybStatus': 'VERIFIED',
  'averageRating': 4.8,
  'reviewCount': 3,
  'address': 'East Legon',
  'amenities': ['Pool', 'Gym', 'WiFi'],
  'createdAt': '1970-01-01T00:00:00.000Z',
});

void main() {
  group('helpers', () {
    test('amenity icons follow the words', () {
      expect(stayAmenityIcon('Free WiFi'), stayAmenityIcon('wi-fi'));
      expect(stayAmenityIcon('Pool'), isNot(stayAmenityIcon('Gym')));
    });

    test('rating counts only real stars', () {
      final c = stayRatingCounts([
        _review('a', 5),
        _review('b', 5),
        _review('c', 3),
      ]);
      expect(c, [0, 0, 1, 0, 2]);
      expect(stayRatingCounts(const []), [0, 0, 0, 0, 0]);
    });

    test(
      'from price requires cedis and never converts an unsupported rate',
      () {
        expect(stayFromPriceLabel(const []), isNull);
        expect(
          stayFromPriceLabel([
            _room('1', 'Std', ghs: '450.00'),
            _room('2', 'Dlx', ghs: '900.00'),
          ]),
          contains('450.00'),
        );
        expect(stayFromPriceLabel([_room('1', 'Std', usdc: 60)]), isNull);
        expect(stayFromPriceLabel([_room('1', 'Std')]), isNull);
      },
    );
  });

  Future<void> pump(
    WidgetTester tester, {
    required List<HotelRoom> rooms,
    Size size = const Size(390, 844),
    double scale = 1,
    bool logoLeft = false,
    Object? venue,
    bool venueFirst = false,
    bool reduceMotion = false,
    GlobalKey? landingKey,
    ValueNotifier<bool>? hideMark,
    Widget? beforeRooms,
    StorePresentation? design,
    VoidCallback? onFollow,
    VoidCallback? onBook,
    void Function(HotelRoomTypeSummary)? onType,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storefrontHotelRoomsProvider(
            'BIZ-STAY01',
          ).overrideWith((ref) async => rooms),
          storefrontExperienceProvider(
            'biz-1',
          ).overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: reduceMotion,
            ),
            child: child!,
          ),
          home: StayHotelPage(
            business: _business(venue),
            venueFirst: venueFirst,
            publishedDesign: design,
            logoLeft: logoLeft,
            landingKey: landingKey,
            hideMark: hideMark,
            beforeRooms: beforeRooms,
            onToggleFollow: onFollow,
            photos: const [],
            locations: const [],
            isBookmarked: false,
            onBack: () {},
            onShare: () {},
            onToggleBookmark: () {},
            onBook: onBook ?? () {},
            onBookRoomType: onType ?? (_) {},
            onOpenReviews: () {},
            onLaunch: (_) {},
            loadReviews: () async => [
              _review('a', 5),
              _review('b', 5),
              _review('c', 3),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }

  test('only advertised event types and valid capacity are shown', () {
    expect(_business().stayVenue, isNull);
    expect(
      _business({
        'enabled': false,
        'types': ['WEDDING'],
      }).stayVenue,
      isNull,
    );
    expect(
      _business({
        'enabled': true,
        'types': ['UNKNOWN'],
      }).stayVenue,
      isNull,
    );
    expect(
      _business({
        'enabled': true,
        'types': ['WEDDING', 'UNKNOWN', 'WEDDING'],
        'capacity': -1,
      }).stayVenue?.description,
      'Weddings',
    );
  });

  for (final lead in [false, true]) {
    testWidgets('advertised venue facts are present once, venue first: $lead', (
      tester,
    ) async {
      await pump(
        tester,
        rooms: [],
        venueFirst: lead,
        venue: {
          'enabled': true,
          'types': ['WEDDING', 'POOL_PARTY', 'MEETING'],
          'capacity': 125,
        },
      );
      final details = find.text(
        'Weddings, Pool parties, Meetings · Up to 125 guests',
      );
      expect(details, findsOneWidget);
      expect(find.text('Host an event'), findsOneWidget);
      expect(
        tester.getTopLeft(details).dy <
            tester.getTopLeft(find.byKey(const Key('stay-title'))).dy,
        lead,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'one centred mark lands above the waves and shrinks into the name pill',
    (tester) async {
      final landing = GlobalKey();
      final hidden = ValueNotifier(true);
      addTearDown(hidden.dispose);
      await pump(
        tester,
        rooms: [_room('1', 'Standard', ghs: '450.00')],
        landingKey: landing,
        hideMark: hidden,
        onFollow: () {},
      );
      final face = find.byKey(landing);
      final opacity = find.descendant(of: face, matching: find.byType(Opacity));
      final initial = tester.getRect(face);
      expect(tester.widget(face), isA<RepaintBoundary>());
      expect(initial.center.dx, closeTo(195, .1));
      expect(initial.width, 78);
      expect(tester.widget<Opacity>(opacity).opacity, 0);
      final seam = find.byKey(const Key('stay-waterline'));
      expect(tester.widget<CustomPaint>(seam).painter, isA<StoreWaterline>());
      final facts = find.byKey(const Key('stay-facts-sheet'));
      expect(tester.getBottomLeft(seam), tester.getTopLeft(facts));
      expect(
        (tester.widget<CustomPaint>(seam).painter! as StoreWaterline).front,
        tester.widget<Container>(facts).color,
      );
      expect(initial.bottom, lessThan(tester.getTopLeft(seam).dy));
      hidden.value = false;
      await tester.pump();
      expect(tester.getRect(face), initial);
      expect(tester.widget<Opacity>(opacity).opacity, 1);
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView).first)
          .controller!;
      scroll.jumpTo(106);
      await tester.pump();
      expect(tester.getSize(face).width, allOf(greaterThan(36), lessThan(78)));
      scroll.jumpTo(250);
      await tester.pump();
      final target = tester.getRect(
        find.byKey(const Key('store-return-to-top')),
      );
      final pinned = tester.getRect(face);
      expect(pinned.size, const Size.square(36));
      expect(pinned.left, closeTo(target.left + 7, .1));
      expect(pinned.center.dy, closeTo(target.center.dy, .1));
      expect(find.byKey(const Key('business-header-mark')), findsOneWidget);
      await tester.tapAt(pinned.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(tester.getRect(face), initial);
    },
  );

  testWidgets('a designed Stay joins the full room sheet even without photos', (
    tester,
  ) async {
    final design = StorePresentation.fromExperience({
      'presentation': {
        'version': 1,
        'template': 'tower',
        'palette': 'brand',
        'heading': 'Choose a room',
        'selection': [],
        'media': 'square',
        'density': 'compact',
        'showDescription': true,
      },
    }, 'HOSPITALITY')!;
    await pump(tester, rooms: [], design: design, reduceMotion: true);
    final seam = find.byKey(const Key('stay-waterline'));
    final rooms = find.byKey(const Key('stay-designed-sheet'));
    final wave = tester.widget<CustomPaint>(seam).painter! as StoreWaterline;
    expect(tester.getSize(seam), const Size(390, 14));
    expect(tester.getBottomLeft(seam), tester.getTopLeft(rooms));
    expect(wave.front, tester.widget<ColoredBox>(rooms).color);
    expect(wave.swell, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'left placement keeps events usable and reduced motion skips travel',
    (tester) async {
      final landing = GlobalKey();
      var opened = false;
      await pump(
        tester,
        size: const Size(320, 640),
        rooms: [_room('1', 'Standard', ghs: '450.00')],
        logoLeft: true,
        landingKey: landing,
        reduceMotion: true,
        onFollow: () {},
        beforeRooms: TextButton(
          onPressed: () => opened = true,
          child: const Text('Hotel events'),
        ),
      );
      final face = find.byKey(landing);
      expect(tester.getTopLeft(face).dx, 24);
      expect(
        tester.getBottomLeft(face).dy,
        lessThan(tester.getTopLeft(find.text('Hotel events')).dy),
      );
      await tester.tap(find.text('Hotel events'));
      expect(opened, isTrue);
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView).first)
          .controller!;
      scroll.jumpTo(30);
      await tester.pump();
      expect(tester.getSize(face).width, 78);
      scroll.jumpTo(160);
      await tester.pump();
      expect(tester.getSize(face).width, 36);
      await tester.tap(find.byKey(const Key('store-return-to-top')));
      await tester.pump();
      expect(scroll.offset, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hotel and room Wi-Fi have a single label without a room caveat',
    (tester) async {
      await pump(tester, rooms: [_room('1', 'Standard', ghs: '450.00')]);
      final features = find.byKey(const Key('stay-amenities'));
      expect(
        find.descendant(of: features, matching: find.text('WiFi')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: features, matching: find.text('Wi-Fi')),
        findsNothing,
      );
      expect(find.textContaining('Some features depend'), findsNothing);
    },
  );

  testWidgets(
    'room features keep their qualification and long details on narrow screens',
    (tester) async {
      const detail = 'Breakfast included for children under six';
      await pump(
        tester,
        size: const Size(320, 640),
        scale: 2,
        rooms: [
          _room(
            '1',
            'Standard',
            ghs: '450.00',
            amenities: const [
              'Wi-Fi',
              'Desk',
              'Balcony',
              'Safe',
              'Towels',
              'Iron',
              detail,
            ],
          ),
        ],
      );
      final hint = find.textContaining('Some features depend on your room');
      await tester.scrollUntilVisible(
        hint,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(hint, findsOneWidget);
      final show = find.byKey(const Key('stay-amenities-all'));
      await Scrollable.ensureVisible(tester.element(show), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(show);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(detail),
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(find.text(detail), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the inline summary shows the lowest cedi rate and opens booking',
    (tester) async {
      var booked = 0;
      await pump(
        tester,
        rooms: [
          _room('1', 'Standard', ghs: '450.00'),
          _room('2', 'Suite', ghs: '900.00'),
        ],
        onBook: () => booked++,
      );
      expect(find.byKey(const Key('stay-sticky-bar')), findsOneWidget);
      expect(find.textContaining('450.00'), findsWidgets);
      final bar = tester.getRect(find.byKey(const Key('stay-sticky-bar')));
      final scroll = find.byType(CustomScrollView).first;
      expect(tester.getRect(scroll).bottom, closeTo(844, 1));
      expect(bar.bottom, lessThanOrEqualTo(tester.getRect(scroll).bottom));
      final position = tester.widget<CustomScrollView>(scroll).controller!;
      position.jumpTo(100);
      await tester.pump();
      expect(
        tester.getRect(find.byKey(const Key('stay-sticky-bar'))).top,
        closeTo(bar.top - 100, 1),
      );
      final button = tester.widget<FilledButton>(
        find.byKey(const Key('stay-choose-dates')),
      );
      final foreground = button.style!.foregroundColor!
          .resolve({})!
          .computeLuminance();
      final background = button.style!.backgroundColor!
          .resolve({})!
          .computeLuminance();
      expect(
        (foreground > background
            ? (foreground + .05) / (background + .05)
            : (background + .05) / (foreground + .05)),
        greaterThanOrEqualTo(4.5),
      );
      await tester.tap(find.byKey(const Key('stay-choose-dates')));
      expect(booked, 1);
    },
  );

  for (final (rate, scale) in [
    ('380.00', 1.0),
    ('12850.75', 1.0),
    ('12850.75', 2.0),
  ]) {
    testWidgets('the full $rate stays on one line at 320px and x$scale', (
      tester,
    ) async {
      var booked = false;
      final rooms = [_room('1', 'Standard', ghs: rate)];
      await pump(
        tester,
        rooms: rooms,
        size: const Size(320, 568),
        scale: scale,
        onBook: () => booked = true,
      );
      final price = find.byKey(const Key('stay-bar-price'));
      final amount = stayFromPriceLabel(rooms)!;
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: price, matching: find.byType(RichText)),
      );
      expect(paragraph.text.toPlainText(), '$amount / night');
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: amount.length),
      );
      expect(boxes, isNotEmpty);
      expect(boxes.last.top, closeTo(boxes.first.top, 0.1));
      final bar = tester.getRect(find.byKey(const Key('stay-sticky-bar')));
      final button = find.byKey(const Key('stay-choose-dates'));
      final displayed = tester.getRect(price);
      expect(displayed.left, greaterThanOrEqualTo(bar.left));
      expect(displayed.right, lessThanOrEqualTo(bar.right));
      expect(displayed.overlaps(tester.getRect(button)), isFalse);
      if (rate == '380.00') expect(bar.height, lessThan(110));
      await Scrollable.ensureVisible(tester.element(button), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(button);
      expect(booked, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no known price says so and does not invent one', (tester) async {
    await pump(tester, rooms: [_room('1', 'Standard')]);
    expect(find.text('Price unavailable'), findsWidgets);
  });

  testWidgets('an epoch creation date is not shown as "since 1970"', (
    tester,
  ) async {
    await pump(tester, rooms: [_room('1', 'Standard', ghs: '450.00')]);
    // Bring the host card into the viewport before checking its copy.
    await tester.scrollUntilVisible(
      find.textContaining('Hosted by The Gallery'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1970'), findsNothing);
    expect(find.textContaining('Hosted by The Gallery'), findsOneWidget);
  });

  testWidgets('a room-type card opens its room page; Reserve books that type', (
    tester,
  ) async {
    HotelRoomTypeSummary? opened;
    await pump(
      tester,
      rooms: [_room('1', 'Standard', ghs: '450.00')],
      onType: (t) => opened = t,
    );
    final card = find.byKey(const Key('stay-room-Standard'));
    await tester.scrollUntilVisible(
      card,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    tester.widget<GestureDetector>(card).onTap!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // The card no longer books by itself: the room page opens first.
    expect(opened, isNull);
    expect(find.byKey(const Key('stay-room-page')), findsOneWidget);
    await tester.tap(find.byKey(const Key('stay-room-reserve')));
    await tester.pump();
    expect(opened?.type, 'Standard');
  });
}
