// The Stay storefront designs a property can publish:
//
//   * by floor, independent stays and a retreat each work in their own way;
//   * the published colour, heading, order, picture shape, spacing and
//     description switch all show;
//   * optional styling moves the rate, labels the names and softens or hides
//     the picture, and the rate always keeps what it is for;
//   * an absent or invalid design keeps the page as it was;
//   * rates are the live cedi ones, a total is the quote's own, and nothing is
//     called free until the server says so;
//   * Continue books the room that was opened;
//   * the booking bar carries the stay a retreat shows, and From elsewhere;
//   * everything is spoken, has a 48 dp target and fits a narrow phone at
//     double text size.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/hotel/stay_decision.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_hotel_page.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_room_explorer.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_room_render.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';

const _biz = 'BIZ-STAY01';

HotelRoom _room(
  String number, {
  int? floor = 1,
  String type = 'DELUXE',
  String? ghs = '450.00',
  double usdc = 0,
  int capacity = 2,
  String status = 'AVAILABLE',
}) => HotelRoom(
  id: "r${number.replaceAll(' ', '-')}",
  businessProfileId: 'biz-1',
  roomNumber: number,
  roomType: type,
  floor: floor,
  capacity: capacity,
  bedConfig: 'King bed',
  status: status,
  basePriceUsdc: usdc,
  priceGhs: ghs,
  amenities: const ['Wi-Fi'],
  imageUrls: const [],
);

final _building = [
  _room('101'),
  _room('102'),
  _room('201', floor: 2, ghs: '900.00'),
  _room('202', floor: 2, ghs: null, usdc: 60),
];

BusinessProfile _business({String? accent}) => BusinessProfile.fromJson({
  'id': 'biz-1',
  'bizId': _biz,
  'businessName': 'Palm House',
  'category': 'HOSPITALITY',
  'brandAccentColor': ?accent,
});

Map<String, dynamic> _design(
  String template, {
  String palette = 'forest',
  String heading = '',
  List<String> selection = const [],
  String media = 'square',
  String density = 'airy',
  bool showDescription = true,
  int version = 1,
  Map<String, Object>? styling,
}) => {
  'styling': ?styling,
  'presentation': {
    'version': version,
    'template': template,
    'palette': palette,
    'heading': heading,
    'selection': selection,
    'media': media,
    'density': density,
    'showDescription': showDescription,
  },
};

Map<String, Object> _style({
  String price = 'aligned',
  String heading = 'clean',
  String label = 'plain',
  String photo = 'original',
}) => {
  'version': 1,
  'price': price,
  'heading': heading,
  'label': label,
  'photo': photo,
};

class _Hotel extends HotelMarketplaceService {
  _Hotel(this.rooms, {this.answer});
  List<HotelRoom> rooms;
  Future<StayQuote> Function()? answer;

  @override
  Future<HotelBusinessDetail> fetchHotel(String bizId) async =>
      HotelBusinessDetail(business: _business(), rooms: rooms);

  @override
  Future<StayQuote> stayQuote({
    required String bizId,
    required DateTime checkIn,
    required DateTime checkOut,
    required int guests,
    String? roomType,
  }) => answer!();
}

StayQuote _quote({required String free, String? total, String? taken}) =>
    StayQuote(
      nights: 2,
      guests: 1,
      rooms: {
        free: RoomQuote(
          roomId: free,
          bookable: true,
          totalUsdc: 0,
          totalGhs: total,
        ),
        if (taken != null)
          taken: RoomQuote(
            roomId: taken,
            bookable: false,
            reason: 'BOOKED',
            totalUsdc: 0,
          ),
      },
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<ProviderContainer> pump(
    WidgetTester t,
    _Hotel hotel,
    Map<String, dynamic>? experience, {
    VoidCallback? onBook,
    VoidCallback? onFollow,
    String? initialRoomId,
    String? accent,
    String tier = 'still',
    double width = 390,
    double textScale = 1,
    bool dark = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      'azaman_visual_tier_override': tier,
      // Dark is what a new guest gets.
      'azaman_theme': dark ? 1 : 0,
    });
    // Tall enough that the whole page is laid out without scrolling.
    await t.binding.setSurfaceSize(Size(width, 6000));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          hotelMarketplaceServiceProvider.overrideWithValue(hotel),
          storefrontExperienceProvider(
            'biz-1',
          ).overrideWith((ref) async => experience),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: StayHotelPage(
            initialRoomId: initialRoomId,
            business: _business(accent: accent),
            photos: const [],
            locations: const [],
            isBookmarked: false,
            onBack: () {},
            onShare: () {},
            onToggleFollow: onFollow,
            onToggleBookmark: () {},
            onBook: onBook ?? () {},
            onBookRoomType: (_) {},
            onOpenReviews: () {},
            onLaunch: (_) {},
            loadReviews: () async => const [],
          ),
        ),
      ),
    );
    await settle(t);
    return ProviderScope.containerOf(
      t.element(find.byType(StayHotelPage, skipOffstage: false)),
      listen: false,
    );
  }

  /// The storefront alone, on a narrow phone with large text.
  Future<void> pumpNarrow(
    WidgetTester t,
    List<HotelRoom> rooms,
    Map<String, dynamic> experience,
  ) async {
    SharedPreferences.setMockInitialValues({
      'azaman_visual_tier_override': 'still',
    });
    await t.binding.setSurfaceSize(const Size(320, 6000));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          hotelMarketplaceServiceProvider.overrideWithValue(_Hotel(rooms)),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Consumer(
                builder: (_, ref, _) => StayStorefront(
                  presentation: StorePresentation.fromExperience(
                    experience,
                    'HOSPITALITY',
                  )!,
                  business: _business(),
                  rooms: rooms,
                  colors: ref.watch(themeProvider).colors,
                  onContinue: (_) {},
                  onAboutType: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(t);
  }

  void chooseDates(ProviderContainer c) {
    final from = DateUtils.dateOnly(
      DateTime.now(),
    ).add(const Duration(days: 3));
    final n = c.read(stayDecisionProvider(_biz).notifier);
    n.state = n.state.copyWith(
      checkIn: from,
      checkOut: DateTime(from.year, from.month, from.day + 2),
    );
  }

  // The app's own keys are Key('…') and ValueKey('…'), which are equal.
  Finder key(String k) => find.byKey(ValueKey(k));
  Finder tile(String id) => key("stay-design-room-r${id.replaceAll(' ', '-')}");
  Finder inTile(String id, String text) =>
      find.descendant(of: tile(id), matching: find.textContaining(text));

  Future<void> tap(WidgetTester t, String k) async {
    await t.ensureVisible(key(k));
    await t.pump();
    await t.tap(key(k));
    await settle(t);
  }

  String textOf(WidgetTester t, String k) => t.widget<Text>(key(k)).data!;

  Color ground(WidgetTester t) => switch (t.widget(key('stay-design-ground'))) {
    final Material m => m.color!,
    final ColoredBox b => b.color,
    final other => throw StateError('$other'),
  };

  testWidgets('Stay shares the storefront cover height and follow action', (
    t,
  ) async {
    var taps = 0;
    await pump(t, _Hotel(_building), null, onFollow: () => taps++);
    expect(t.getSize(key('stay-gallery')).height, 252);
    await t.tap(key('storefront-follow'));
    expect(taps, 1);
  });

  group('which page is shown', () {
    testWidgets('no design, or one that is not valid, keeps the page', (
      t,
    ) async {
      for (final experience in <Map<String, dynamic>?>[
        null,
        {},
        _design('lookbook'),
        _design('tower', version: 2),
        _design('tower', palette: 'neon'),
      ]) {
        await t.pumpWidget(const SizedBox());
        await pump(t, _Hotel(_building), experience);
        expect(find.byType(StayStorefront), findsNothing);
        expect(find.byType(StayRoomExplorer), findsOneWidget);
        expect(key('stay-gallery'), findsOneWidget);
        expect(key('stay-rooms'), findsOneWidget);
      }
    });

    testWidgets('a design takes the place of the explorer, once', (t) async {
      for (final template in ['tower', 'villas', 'retreat']) {
        await t.pumpWidget(const SizedBox());
        await pump(t, _Hotel(_building), _design(template));
        expect(key('stay-design-$template'), findsOneWidget);
        expect(find.byType(StayRoomExplorer), findsNothing);
        expect(key('stay-rooms'), findsNothing);
        // The rest of the page is still there.
        expect(key('stay-host'), findsOneWidget);
        expect(key('stay-where'), findsOneWidget);
        expect(key('stay-sticky-bar'), findsOneWidget);
      }
    });

    testWidgets('a design with no rooms says so', (t) async {
      await pump(t, _Hotel([]), _design('retreat'));
      expect(find.byType(StayStorefront), findsNothing);
      expect(find.textContaining('hasn\'t put its rooms'), findsOneWidget);
    });
  });

  group('by floor', () {
    testWidgets('a floor lists its own rooms with their own rates', (t) async {
      await pump(t, _Hotel(_building), _design('tower'));
      expect(textOf(t, 'stay-design-heading'), 'Find your floor');
      expect(textOf(t, 'stay-design-floor-name'), 'Floor 1');
      expect(inTile('101', '450.00'), findsOneWidget);
      expect(tile('201'), findsNothing);

      await tap(t, 'stay-design-floor-2');
      expect(textOf(t, 'stay-design-floor-name'), 'Floor 2');
      expect(tile('101'), findsNothing);
      expect(inTile('201', '900.00'), findsOneWidget);
      // No cedi rate: never a USDC one, never a conversion.
      expect(inTile('202', 'Price unavailable'), findsOneWidget);
      expect(find.textContaining('USDC'), findsNothing);
    });

    testWidgets('the lead room chooses the floor and comes first', (t) async {
      await pump(
        t,
        _Hotel(_building),
        _design('tower', selection: ['gone', 'r202']),
      );
      expect(textOf(t, 'stay-design-floor-name'), 'Floor 2');
      expect(
        t.getTopLeft(tile('202')).dy,
        lessThan(t.getTopLeft(tile('201')).dy),
      );
    });

    testWidgets('a tall building has a lift and opens on the lead floor', (
      t,
    ) async {
      await pump(
        t,
        _Hotel([for (var f = 1; f <= 9; f++) _room('${f}01', floor: f)]),
        _design('tower', selection: ['r101']),
      );
      expect(key('stay-design-floor-1'), findsOneWidget);
      expect(key('stay-design-floor-9'), findsNothing);
      await tap(t, 'stay-design-lift-up');
      expect(key('stay-design-floor-9'), findsOneWidget);
      // Riding the lift does not change the floor being read.
      expect(textOf(t, 'stay-design-floor-name'), 'Floor 1');
    });

    testWidgets('a long floor can show every room', (t) async {
      await pump(
        t,
        _Hotel([for (var i = 1; i <= 15; i++) _room('${100 + i}')]),
        _design('tower'),
      );
      expect(tile('115'), findsNothing);
      await tap(t, 'stay-design-all');
      expect(tile('115'), findsOneWidget);
    });

    testWidgets('previous and next stay on the floor', (t) async {
      await pump(t, _Hotel(_building), _design('tower'));
      await tap(t, 'stay-design-room-r101');
      expect(key('stay-place-page'), findsOneWidget);
      expect(textOf(t, 'stay-look-title'), 'Room 101');
      expect(textOf(t, 'stay-look-position'), '1 of 2 on this floor');
      await tap(t, 'stay-look-next');
      expect(textOf(t, 'stay-look-title'), 'Room 102');
      expect(
        t
            .widget<IconButton>(
              find.descendant(
                of: key('stay-look-next'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
      await tap(t, 'stay-place-back');
      expect(key('stay-place-page'), findsNothing);
      expect(key('stay-design-tower'), findsOneWidget);
    });
  });

  final villas = [
    _room('Pool villa', floor: null, type: 'VILLA', ghs: '980.00'),
    _room('Garden flat', floor: null, type: 'FLAT', ghs: '480.00'),
    _room('Hill house', floor: null, type: 'HOUSE', ghs: '850.50'),
  ];

  group('independent stays', () {
    testWidgets('stays sit side by side, each with its own rate', (t) async {
      await pump(t, _Hotel(villas), _design('villas'));
      expect(textOf(t, 'stay-design-heading'), 'Pick your stay');
      final a = t.getTopLeft(tile('Pool villa'));
      final b = t.getTopLeft(tile('Garden flat'));
      expect(a.dy, b.dy);
      expect(a.dx, lessThan(b.dx));
      expect(inTile('Pool villa', '980.00'), findsOneWidget);
      expect(inTile('Hill house', '850.50'), findsOneWidget);
      // Nothing is called free without dates.
      expect(find.text('Free'), findsNothing);
    });

    testWidgets('dates bring the quote\'s own total, then booking on it', (
      t,
    ) async {
      var booked = 0;
      final gate = Completer<StayQuote>();
      final hotel = _Hotel(villas, answer: () => gate.future);
      final c = await pump(t, hotel, _design('villas'), onBook: () => booked++);
      chooseDates(c);
      await settle(t);
      expect(inTile('Pool villa', 'Checking'), findsOneWidget);
      expect(find.text('Free'), findsNothing);

      gate.complete(
        _quote(free: 'rPool-villa', total: '2100.00', taken: 'rGarden-flat'),
      );
      await settle(t);
      // Not two nights at 980.
      expect(inTile('Pool villa', '2,100.00'), findsOneWidget);
      expect(inTile('Pool villa', 'Total for 2 nights'), findsOneWidget);
      expect(inTile('Garden flat', 'Taken'), findsOneWidget);
      // The server left this one out.
      expect(inTile('Hill house', 'Not confirmed'), findsOneWidget);

      await tap(t, 'stay-design-room-rGarden-flat');
      expect(t.widget<FilledButton>(key('stay-look-action')).onPressed, isNull);
      await tap(t, 'stay-place-back');
      await tap(t, 'stay-design-room-rPool-villa');
      expect(textOf(t, 'stay-look-price'), contains('2,100.00'));
      await tap(t, 'stay-look-action');
      expect(booked, 1);
      expect(c.read(stayDecisionProvider(_biz)).roomId, 'rPool-villa');
    });

    testWidgets('a free stay with no cedi total shows a dash, not a sum', (
      t,
    ) async {
      final c = await pump(
        t,
        _Hotel(villas, answer: () async => _quote(free: 'rPool-villa')),
        _design('villas'),
      );
      chooseDates(c);
      await settle(t);
      expect(inTile('Pool villa', '—'), findsOneWidget);
      expect(inTile('Pool villa', 'No cedi price'), findsOneWidget);
      expect(inTile('Pool villa', '980'), findsNothing);
    });

    testWidgets('a failed check calls nothing free and can be retried', (
      t,
    ) async {
      final hotel = _Hotel(villas, answer: () async => throw Exception('off'));
      final c = await pump(t, hotel, _design('villas'));
      chooseDates(c);
      await settle(t);
      expect(textOf(t, 'stay-explorer-status'), contains('Could not check'));
      expect(find.text('Free'), findsNothing);
      hotel.answer = () async => _quote(free: 'rPool-villa', total: '2100.00');
      await tap(t, 'stay-explorer-retry');
      expect(inTile('Pool villa', 'Free'), findsOneWidget);
    });

    testWidgets('a stay taken off the list while open says so', (t) async {
      final hotel = _Hotel(villas);
      final c = await pump(t, hotel, _design('villas'));
      await tap(t, 'stay-design-room-rGarden-flat');
      hotel.rooms = [villas.first];
      c.invalidate(storefrontHotelRoomsProvider(_biz));
      await settle(t);
      expect(key('stay-place-gone'), findsOneWidget);
      expect(key('stay-look-action'), findsNothing);
    });
  });

  group('retreat', () {
    testWidgets('one stay at a time, changed with buttons or a swipe', (
      t,
    ) async {
      await pump(
        t,
        _Hotel(villas),
        _design('retreat', selection: ['rHill-house']),
      );
      expect(textOf(t, 'stay-design-heading'), 'A quieter place');
      expect(textOf(t, 'stay-design-lead'), 'Hill house');
      expect(textOf(t, 'stay-design-price'), contains('850.50'));
      expect(textOf(t, 'stay-design-position'), '1 of 3');

      await tap(t, 'stay-design-next');
      expect(textOf(t, 'stay-design-lead'), 'Pool villa');
      expect(textOf(t, 'stay-design-price'), contains('980.00'));
      await t.fling(key('stay-design-hero'), const Offset(-250, 0), 1200);
      await settle(t);
      expect(textOf(t, 'stay-design-lead'), 'Garden flat');
      expect(key('stay-place-page'), findsNothing);
      await tap(t, 'stay-design-previous');
      expect(textOf(t, 'stay-design-lead'), 'Pool villa');

      await tap(t, 'stay-design-explore');
      expect(textOf(t, 'stay-look-title'), 'Pool villa');
    });

    testWidgets('a single stay has nothing to step through', (t) async {
      await pump(t, _Hotel([villas.first]), _design('retreat'));
      expect(key('stay-design-next'), findsNothing);
      expect(key('stay-design-position'), findsNothing);
      expect(key('stay-design-explore'), findsOneWidget);
    });
  });

  group('booking bar', () {
    String price(WidgetTester t) =>
        t.widget<Text>(key('stay-bar-price')).textSpan!.toPlainText();
    String? carried(ProviderContainer c) =>
        c.read(stayDecisionProvider(_biz)).roomId;

    testWidgets('a retreat\'s bar speaks for the stay on show and books it', (
      t,
    ) async {
      var booked = 0;
      final c = await pump(
        t,
        _Hotel(villas),
        _design('retreat'),
        onBook: () => booked++,
      );
      expect(textOf(t, 'stay-bar-label'), 'Pool villa');
      expect(price(t), contains('980.00 a night'));
      await tap(t, 'stay-choose-dates');
      expect(carried(c), 'rPool-villa');

      await tap(t, 'stay-design-next');
      expect(textOf(t, 'stay-bar-label'), 'Garden flat');
      expect(price(t), contains('480.00 a night'));
      await t.fling(key('stay-design-hero'), const Offset(-250, 0), 1200);
      await settle(t);
      expect(textOf(t, 'stay-bar-label'), 'Hill house');
      await tap(t, 'stay-choose-dates');
      expect(carried(c), 'rHill-house');
      expect(booked, 2);
    });

    testWidgets('dates and guests are kept, and the total is the quote\'s', (
      t,
    ) async {
      final c = await pump(
        t,
        _Hotel(
          villas,
          answer: () async => _quote(
            free: 'rPool-villa',
            total: '2100.00',
            taken: 'rGarden-flat',
          ),
        ),
        _design('retreat'),
      );
      chooseDates(c);
      final n = c.read(stayDecisionProvider(_biz).notifier);
      n.state = n.state.copyWith(guests: 2);
      await settle(t);
      // Not two nights at 980.
      expect(price(t), contains('2,100.00 Total for 2 nights'));

      final before = c.read(stayDecisionProvider(_biz));
      await tap(t, 'stay-choose-dates');
      expect(
        c.read(stayDecisionProvider(_biz)),
        before.copyWith(roomId: 'rPool-villa'),
      );

      // Taken for these dates: no total, and it is still the stay carried, so
      // other dates can be tried on it.
      await tap(t, 'stay-design-next');
      expect(price(t), contains('480.00 a night'));
      await tap(t, 'stay-choose-dates');
      expect(carried(c), 'rGarden-flat');
    });

    testWidgets('a free stay with no cedi total shows a dash in the bar', (
      t,
    ) async {
      final c = await pump(
        t,
        _Hotel(villas, answer: () async => _quote(free: 'rPool-villa')),
        _design('retreat'),
      );
      chooseDates(c);
      await settle(t);
      expect(price(t), startsWith('—'));
      expect(price(t), isNot(contains('980')));
    });

    testWidgets('a stay taken off the list is never carried', (t) async {
      final hotel = _Hotel(villas);
      final c = await pump(t, hotel, _design('retreat'));
      await tap(t, 'stay-design-next');
      await tap(t, 'stay-choose-dates');
      expect(carried(c), 'rGarden-flat');

      hotel.rooms = [villas.first, villas.last];
      c.invalidate(storefrontHotelRoomsProvider(_biz));
      await settle(t);
      expect(textOf(t, 'stay-design-lead'), 'Pool villa');
      expect(textOf(t, 'stay-bar-label'), 'Pool villa');
      await tap(t, 'stay-choose-dates');
      expect(carried(c), 'rPool-villa');
    });

    testWidgets('a stay kept through an empty list matches the bar', (t) async {
      final hotel = _Hotel(villas);
      final c = await pump(t, hotel, _design('retreat'));
      await tap(t, 'stay-design-next');
      for (final rooms in [<HotelRoom>[], villas]) {
        hotel.rooms = rooms;
        c.invalidate(storefrontHotelRoomsProvider(_biz));
        await settle(t);
      }
      expect(textOf(t, 'stay-design-lead'), 'Garden flat');
      expect(textOf(t, 'stay-bar-label'), 'Garden flat');
    });

    testWidgets('a closed stay is not carried and the bar says From', (
      t,
    ) async {
      final c = await pump(
        t,
        _Hotel([
          _room('Pool villa', type: 'VILLA', ghs: '980.00', status: 'CLOSED'),
          villas[1],
        ]),
        _design('retreat'),
      );
      final n = c.read(stayDecisionProvider(_biz).notifier);
      n.state = n.state.copyWith(roomId: 'rPool-villa');
      await settle(t);
      expect(textOf(t, 'stay-design-lead'), 'Pool villa');
      expect(textOf(t, 'stay-bar-label'), 'From');
      expect(price(t), contains('480.00 / night'));
      await tap(t, 'stay-choose-dates');
      expect(carried(c), isNull);
    });

    for (final template in ['tower', 'villas']) {
      testWidgets('$template keeps From and books every room', (t) async {
        final c = await pump(t, _Hotel(villas), _design(template));
        final n = c.read(stayDecisionProvider(_biz).notifier);
        n.state = n.state.copyWith(roomId: 'rPool-villa');
        await settle(t);
        expect(textOf(t, 'stay-bar-label'), 'From');
        expect(price(t), contains('480.00 / night'));
        await tap(t, 'stay-choose-dates');
        expect(carried(c), isNull);
      });
    }

    for (final (width, scale) in [
      (320.0, 1.0),
      (360.0, 1.0),
      // Large enough that the button goes under the price.
      (360.0, 1.4),
      (390.0, 1.3),
    ]) {
      testWidgets('Next then Choose dates at $width wide, text x$scale', (
        t,
      ) async {
        final c = await pump(
          t,
          _Hotel(villas),
          _design('retreat'),
          width: width,
          textScale: scale,
        );
        await tap(t, 'stay-design-next');
        expect(t.takeException(), isNull);

        final bar = t.getRect(key('stay-sticky-bar'));
        final button = t.getRect(key('stay-choose-dates'));
        final amount = t.getRect(key('stay-bar-price'));
        // The button keeps its margin on the bar and never touches the price.
        expect(bar.right - button.right, closeTo(12, .1));
        expect(bar.bottom - button.bottom, greaterThanOrEqualTo(11.9));
        expect(button.height, greaterThanOrEqualTo(48));
        expect(
          button.left - amount.right >= 11.9 ||
              button.top - amount.bottom >= 7.9,
          isTrue,
          reason: '$amount $button',
        );

        await tap(t, 'stay-choose-dates');
        expect(carried(c), 'rGarden-flat');
      });
    }
  });

  testWidgets('the property\'s initials read on both badges, light and dark', (
    t,
  ) async {
    for (final dark in [false, true]) {
      await t.pumpWidget(const SizedBox());
      final c = await pump(t, _Hotel(villas), _design('retreat'), dark: dark);
      final colors = c.read(themeProvider).colors;
      expect(colors.isDark, dark);
      expect(
        find.descendant(
          of: key('stay-design-head'),
          matching: find.text('Palm House'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: key('stay-design-hero'),
          matching: find.text('PALM HOUSE'),
        ),
        findsOneWidget,
      );
      for (final place in ['stay-design-head', 'stay-host']) {
        final ink = t
            .widget<Text>(
              find.descendant(of: key(place), matching: find.text('PH')),
            )
            .style!
            .color!
            .computeLuminance();
        final ground = colors.accent.computeLuminance();
        final ratio = ink > ground
            ? (ink + .05) / (ground + .05)
            : (ground + .05) / (ink + .05);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: '$place dark: $dark');
      }
    }
  });

  testWidgets('guests can be changed on a stay\'s page', (t) async {
    await pump(
      t,
      _Hotel([...villas, _room('Lodge', capacity: 6)]),
      _design('villas'),
    );
    await tap(t, 'stay-design-room-rPool-villa');
    await tap(t, 'stay-explorer-more');
    await tap(t, 'stay-explorer-more');
    expect(textOf(t, 'stay-look-status'), 'Too small for your group');
  });

  testWidgets('a shared room opens on its own page without booking', (t) async {
    var booked = 0;
    await pump(
      t,
      _Hotel(_building),
      _design('tower'),
      initialRoomId: 'r201',
      onBook: () => booked++,
    );
    expect(textOf(t, 'stay-look-title'), 'Room 201');
    expect(booked, 0);
  });

  group('design controls', () {
    testWidgets('heading and description', (t) async {
      await pump(
        t,
        _Hotel(villas),
        _design('villas', heading: 'Homes by the sea', showDescription: false),
      );
      expect(textOf(t, 'stay-design-heading'), 'Homes by the sea');
      expect(inTile('Pool villa', 'Sleeps'), findsNothing);
      // The rate is never part of the description.
      expect(inTile('Pool villa', '980.00'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      await pump(t, _Hotel(villas), _design('villas'));
      expect(inTile('Pool villa', 'Sleeps 2'), findsOneWidget);
    });

    testWidgets('colour', (t) async {
      await pump(t, _Hotel(_building), _design('tower', palette: 'plum'));
      expect(ground(t), const Color(0xFF64234D));
    });

    testWidgets('a pale brand colour is darkened to carry white words', (
      t,
    ) async {
      await pump(
        t,
        _Hotel(_building),
        _design('tower', palette: 'brand'),
        accent: '#FFE27A',
      );
      final l = ground(t).computeLuminance();
      expect(1.05 / (l + 0.05), greaterThanOrEqualTo(4.5));
    });

    testWidgets('picture shape and spacing', (t) async {
      final heights = <String, double>{};
      for (final media in ['portrait', 'square', 'landscape']) {
        await t.pumpWidget(const SizedBox());
        await pump(t, _Hotel(villas), _design('villas', media: media));
        heights[media] = t.getSize(tile('Pool villa')).height;
      }
      expect(heights['portrait'], greaterThan(heights['square']!));
      expect(heights['square'], greaterThan(heights['landscape']!));

      double gap() =>
          t.getTopLeft(tile('Garden flat')).dx -
          t.getTopRight(tile('Pool villa')).dx;
      final airy = gap();
      await t.pumpWidget(const SizedBox());
      await pump(t, _Hotel(villas), _design('villas', density: 'compact'));
      expect(gap(), lessThan(airy));
    });
  });

  group('styling', () {
    Finder pictures(String k) =>
        find.descendant(of: key(k), matching: find.byType(StayRoomThumb));

    for (final template in ['tower', 'villas']) {
      testWidgets('$template: the rate moves and keeps its basis', (t) async {
        final rooms = template == 'tower' ? _building : villas;
        final id = template == 'tower' ? '101' : 'Pool villa';
        final rate = template == 'tower' ? '450.00' : '980.00';
        for (final price in ['aligned', 'below']) {
          await t.pumpWidget(const SizedBox());
          await pump(
            t,
            _Hotel(rooms),
            _design(template, styling: _style(price: price)),
          );
          final amount = t.getTopLeft(inTile(id, rate));
          final per = t.getTopLeft(inTile(id, 'a night'));
          final facts = t.getTopLeft(inTile(id, 'Sleeps'));
          expect(per.dx, amount.dx, reason: price);
          expect(per.dy, greaterThan(amount.dy), reason: price);
          expect(amount.dy < facts.dy, price == 'aligned', reason: price);
        }
      });
    }

    testWidgets('an aligned total is still the quote\'s own', (t) async {
      final c = await pump(
        t,
        _Hotel(
          villas,
          answer: () async => _quote(free: 'rPool-villa', total: '2100.00'),
        ),
        _design('villas', styling: _style()),
      );
      chooseDates(c);
      await settle(t);
      expect(inTile('Pool villa', '2,100.00'), findsOneWidget);
      expect(inTile('Pool villa', 'Total for 2 nights'), findsOneWidget);
    });

    testWidgets('labels are the room type or its place in the list', (t) async {
      Finder label(String id, String text) =>
          find.descendant(of: tile(id), matching: find.text(text));
      await pump(
        t,
        _Hotel(villas),
        _design('villas', styling: _style(label: 'category')),
      );
      expect(label('Pool villa', 'Villa'), findsOneWidget);
      expect(label('Garden flat', 'Flat'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      await pump(
        t,
        _Hotel(villas),
        _design('villas', styling: _style(label: 'numbered')),
      );
      expect(label('Pool villa', '01'), findsOneWidget);
      expect(label('Garden flat', '02'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      await pump(
        t,
        _Hotel(villas),
        _design('retreat', styling: _style(label: 'numbered')),
      );
      expect(find.text('01'), findsOneWidget);
      await tap(t, 'stay-design-next');
      expect(find.text('02'), findsOneWidget);
    });

    testWidgets('an editorial heading changes its face only', (t) async {
      await pump(
        t,
        _Hotel(villas),
        _design('villas', styling: _style(heading: 'editorial')),
      );
      final heading = t.widget<Text>(key('stay-design-heading'));
      expect(heading.data, 'Pick your stay');
      expect(heading.style!.fontFamily, 'Georgia');
    });

    testWidgets('a hidden picture leaves no gap and still opens', (t) async {
      for (final (template, id) in [
        ('tower', 'r101'),
        ('villas', 'rPool-villa'),
      ]) {
        final rooms = template == 'tower' ? _building : villas;
        await t.pumpWidget(const SizedBox());
        await pump(t, _Hotel(rooms), _design(template, styling: _style()));
        final tall = t.getSize(key('stay-design-room-$id')).height;
        expect(pictures('stay-design-$template'), findsWidgets);

        await t.pumpWidget(const SizedBox());
        await pump(
          t,
          _Hotel(rooms),
          _design(template, styling: _style(photo: 'hidden')),
        );
        expect(pictures('stay-design-$template'), findsNothing);
        final words = find.descendant(
          of: key('stay-design-room-$id'),
          matching: find.byType(Text),
        );
        final row = t.getRect(key('stay-design-room-$id'));
        // The words start at the edge the picture used to have.
        expect(t.getTopLeft(words.first).dx, row.left);
        if (template == 'villas') {
          expect(t.getTopLeft(words.first).dy, row.top);
          expect(row.height, lessThan(tall));
        }
        await tap(t, 'stay-design-room-$id');
        expect(key('stay-place-page'), findsOneWidget);
      }
    });

    testWidgets('retreat: words leave a soft picture, and stand without one', (
      t,
    ) async {
      final heights = <String, double>{};
      for (final photo in ['original', 'soft', 'hidden']) {
        await t.pumpWidget(const SizedBox());
        await pump(
          t,
          _Hotel(villas),
          _design('retreat', styling: _style(photo: photo)),
        );
        final hero = pictures('stay-design-hero');
        final heading = t.widget<Text>(key('stay-design-heading'));
        heights[photo] = t.getSize(key('stay-design-hero')).height;
        expect(textOf(t, 'stay-design-price'), contains('980.00'));
        expect(textOf(t, 'stay-design-price'), contains('a night'));
        expect(hero, photo == 'hidden' ? findsNothing : findsOneWidget);
        if (photo == 'soft') {
          expect(
            t.getTopLeft(key('stay-design-heading')).dy,
            greaterThanOrEqualTo(t.getBottomLeft(hero).dy),
          );
          // White words would be lost on the page's own paper.
          expect(
            heading.style!.color,
            t.widget<Text>(key('stay-design-lead')).style!.color,
          );
          // A drawn picture still says so.
          expect(
            find.descendant(
              of: key('stay-design-hero'),
              matching: find.text('Illustration'),
            ),
            findsOneWidget,
          );
        } else {
          expect(heading.style!.color, Colors.white);
        }
        await t.fling(key('stay-design-hero'), const Offset(-250, 0), 1200);
        await settle(t);
        expect(textOf(t, 'stay-design-lead'), 'Garden flat');
        await tap(t, 'stay-design-hero');
        expect(textOf(t, 'stay-look-title'), 'Garden flat');
      }
      expect(heights['hidden'], lessThan(heights['original']!));
    });

    testWidgets('retreat: a rate below stands under the picture, once', (
      t,
    ) async {
      await pump(
        t,
        _Hotel(villas),
        _design('retreat', styling: _style(price: 'below')),
      );
      expect(textOf(t, 'stay-design-price'), contains('980.00'));
      expect(textOf(t, 'stay-design-price'), contains('a night'));
      expect(
        t.getTopLeft(key('stay-design-price')).dy,
        greaterThan(t.getBottomLeft(key('stay-design-hero')).dy),
      );
    });

    for (final template in ['tower', 'villas', 'retreat']) {
      testWidgets('$template, styled, fits a 320 phone at double text', (
        t,
      ) async {
        for (final (price, label, photo) in [
          ('aligned', 'category', 'soft'),
          ('aligned', 'numbered', 'hidden'),
          ('below', 'category', 'hidden'),
          ('below', 'numbered', 'soft'),
        ]) {
          await t.pumpWidget(const SizedBox());
          await pumpNarrow(
            t,
            [
              _room('Pool villa with the long name', ghs: '12450.50'),
              _room('2', floor: 2),
              _room('3', floor: null, ghs: null),
            ],
            _design(
              template,
              heading: 'A long heading that a manager typed',
              styling: _style(
                price: price,
                heading: 'bold',
                label: label,
                photo: photo,
              ),
            ),
          );
          expect(t.takeException(), isNull, reason: '$price $label $photo');
        }
      });
    }

    testWidgets('what is spoken does not change', (t) async {
      final handle = t.ensureSemantics();
      await pump(
        t,
        _Hotel(_building),
        _design(
          'tower',
          styling: _style(label: 'numbered', photo: 'hidden'),
        ),
      );
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Room 101, Deluxe · Sleeps 2.*450\.00 a night, Open for'),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  group('access', () {
    testWidgets('floors and stays say what they are', (t) async {
      final handle = t.ensureSemantics();
      await pump(t, _Hotel(_building), _design('tower'));
      expect(find.bySemanticsLabel('Floor 2, 2 of 2 open'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp(r'^Room 101, Deluxe · Sleeps 2.*450\.00 a night, Open for'),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    for (final template in ['tower', 'villas', 'retreat']) {
      testWidgets('$template fits a 320 phone at double text size', (t) async {
        final rooms = [
          _room('Pool villa with the long name', ghs: '12450.50'),
          _room('2', floor: 2),
          _room('3', floor: null, ghs: null),
        ];
        await pumpNarrow(
          t,
          rooms,
          _design(
            template,
            heading: 'A long heading that a manager typed for their house',
          ),
        );
        expect(t.takeException(), isNull);
        for (final k in switch (template) {
          'tower' => ['stay-design-floor-1', 'stay-design-dates'],
          'villas' => ['stay-design-room-r2', 'stay-design-dates'],
          _ => ['stay-design-previous', 'stay-design-next'],
        }) {
          final size = t.getSize(key(k));
          expect(size.width, greaterThanOrEqualTo(48), reason: k);
          expect(size.height, greaterThanOrEqualTo(48), reason: k);
        }
        await tap(
          t,
          template == 'retreat'
              ? 'stay-design-explore'
              : 'stay-design-room-${rooms.first.id}',
        );
        expect(key('stay-place-page'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('Full and Lite reach the same end state', (t) async {
      for (final tier in ['full', 'lite']) {
        await t.pumpWidget(const SizedBox());
        await pump(t, _Hotel(_building), _design('tower'), tier: tier);
        await tap(t, 'stay-design-floor-2');
        expect(inTile('201', '900.00'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
        await pump(t, _Hotel(villas), _design('retreat'), tier: tier);
        await tap(t, 'stay-design-next');
        expect(textOf(t, 'stay-design-lead'), 'Garden flat');
      }
    });
  });
}
