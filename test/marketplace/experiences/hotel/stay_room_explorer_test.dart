// The Stay room explorer: the building's floors slide out to doors, a door
// opens on its room, and no room is called free until the server says so.
//
//   * the live hotel page shows it, and Continue opens booking on that room;
//   * booking starts on the same dates, guests and room;
//   * loading, failed, taken and unanswered rooms are never shown as free;
//   * the total is the quote's own, prices are cedi or said to be missing;
//   * Full swings the door, Lite fades it, Still and reduced motion skip it;
//   * every step has a spoken label, and it fits a narrow phone at large text;
//   * only a published "not by floor" choice opens the gallery of places, where
//     nothing is called free before dates and the picked place is the one booked.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/hotel/stay_decision.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_hotel_page.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_room_explorer.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/screens/marketplace/hotel_booking_screen.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/widgets/marketplace/stay_summary_bar.dart';

const _biz = 'BIZ-STAY01';

HotelRoom _room(
  String number, {
  int? floor = 1,
  String type = 'DELUXE',
  String? ghs = '450.00',
  double usdc = 0,
  int capacity = 2,
  String status = 'AVAILABLE',
  List<String> images = const [],
  List<String> amenities = const ['Wi-Fi'],
}) => HotelRoom(
  id: 'r$number',
  businessProfileId: 'biz-1',
  roomNumber: number,
  roomType: type,
  floor: floor,
  capacity: capacity,
  status: status,
  basePriceUsdc: usdc,
  priceGhs: ghs,
  amenities: amenities,
  imageUrls: images,
);

BusinessProfile _business() => BusinessProfile.fromJson({
  'id': 'biz-1',
  'bizId': _biz,
  'businessName': 'The Gallery',
  'category': 'HOSPITALITY',
});

StayQuote _quote(Map<String, RoomQuote> rooms) =>
    StayQuote(nights: 2, guests: 1, rooms: rooms);

const _free101 = RoomQuote(
  roomId: 'r101',
  bookable: true,
  totalUsdc: 0,
  totalGhs: '990.00',
);
const _taken102 = RoomQuote(
  roomId: 'r102',
  bookable: false,
  reason: 'BOOKED',
  totalUsdc: 0,
);

class _Hotel extends HotelMarketplaceService {
  _Hotel(this.rooms, {this.answer});
  final List<HotelRoom> rooms;
  Future<StayQuote> Function()? answer;
  final asked = <String>[];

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
  }) {
    asked.add('${checkOut.difference(checkIn).inDays}n ${guests}g');
    return answer!();
  }
}

final _from = DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 3));
final _to = _from.add(const Duration(days: 2));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('room status', () {
    test('open without dates, never free', () {
      final s = stayRoomStatus(_room('101'), guests: 2);
      expect(s.light, StayRoomLight.open);
    });

    test('closed and too small rooms need no quote', () {
      expect(
        stayRoomStatus(_room('101', status: 'OCCUPIED'), guests: 1).light,
        StayRoomLight.closed,
      );
      expect(
        stayRoomStatus(_room('101'), guests: 3).light,
        StayRoomLight.tooSmall,
      );
    });

    test('the quote decides; loading, failed and missing are not free', () {
      StayRoomLight light(AsyncValue<StayQuote> q, [String n = '101']) =>
          stayRoomStatus(_room(n), guests: 1, quote: q).light;
      final q = _quote(const {'r101': _free101, 'r102': _taken102});
      expect(light(AsyncData(q)), StayRoomLight.free);
      expect(light(AsyncData(q), '102'), StayRoomLight.taken);
      expect(light(AsyncData(q), '103'), StayRoomLight.unknown);
      expect(light(const AsyncLoading()), StayRoomLight.checking);
      expect(
        light(AsyncError(Exception('x'), StackTrace.empty)),
        StayRoomLight.unknown,
      );
    });

    test('floor counts say what is known', () {
      expect(
        stayFloorCount([
          StayRoomLight.open,
          StayRoomLight.closed,
        ], dated: false),
        '1 of 2 open',
      );
      expect(
        stayFloorCount([StayRoomLight.free, StayRoomLight.taken], dated: true),
        '1 of 2 free',
      );
      expect(stayFloorCount([StayRoomLight.taken], dated: true), 'None free');
      expect(
        stayFloorCount([StayRoomLight.unknown], dated: true),
        'Not confirmed',
      );
      expect(
        stayFloorCount([StayRoomLight.checking], dated: true),
        'Checking 1 room',
      );
    });
  });

  Future<ProviderContainer> pump(
    WidgetTester t,
    _Hotel hotel, {
    VoidCallback? onBook,
    String? initialRoomId,
    String tier = 'full',
    bool reducedMotion = false,
    Future<Map<String, dynamic>?> Function()? experience,
  }) async {
    SharedPreferences.setMockInitialValues({
      'azaman_visual_tier_override': tier,
    });
    // Tall enough that the whole page is laid out without scrolling.
    await t.binding.setSurfaceSize(const Size(390, 4200));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          hotelMarketplaceServiceProvider.overrideWithValue(hotel),
          storefrontExperienceProvider('biz-1').overrideWith(
            (ref) async => experience == null ? null : await experience(),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reducedMotion),
            child: child!,
          ),
          home: StayHotelPage(
            initialRoomId: initialRoomId,
            business: _business(),
            photos: const [],
            locations: const [],
            isBookmarked: false,
            onBack: () {},
            onShare: () {},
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
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    return ProviderScope.containerOf(
      t.element(find.byType(StayRoomExplorer)),
      listen: false,
    );
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('a public room link opens its matching door without reserving', (
    tester,
  ) async {
    var calls = 0;
    await pump(
      tester,
      _Hotel([_room('101'), _room('102')]),
      initialRoomId: 'r102',
      onBook: () => calls++,
    );
    await settle(tester);
    expect(find.byKey(const Key('stay-look-r102')), findsOneWidget);
    expect(find.text('Share this room'), findsOneWidget);
    expect(calls, 0);
  });

  void chooseDates(ProviderContainer c) {
    final n = c.read(stayDecisionProvider(_biz).notifier);
    n.state = n.state.copyWith(checkIn: _from, checkOut: _to);
  }

  Future<void> tapOn(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    final f = find.byKey(Key(key));
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  String textOf(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('the hotel page: floor, door, room, then booking on that room', (
    t,
  ) async {
    var booked = 0;
    final hotel = _Hotel([
      _room('101'),
      _room('102'),
      _room('201', floor: 2),
    ], answer: () async => _quote(const {'r101': _free101, 'r102': _taken102}));
    final c = await pump(t, hotel, onBook: () => booked++);

    expect(find.byKey(const ValueKey('stay-door-r101')), findsNothing);
    await tapOn(t, 'stay-floor-1');
    expect(find.byKey(const ValueKey('stay-door-r101')), findsOneWidget);
    // Only that floor slides out.
    expect(find.byKey(const ValueKey('stay-door-r201')), findsNothing);

    await tapOn(t, 'stay-door-r101');
    expect(textOf(t, 'stay-look-title'), 'Room 101');
    expect(textOf(t, 'stay-look-price'), contains('450.00'));
    expect(find.text('Add dates for this room'), findsOneWidget);
    expect(hotel.asked, isEmpty);

    chooseDates(c);
    await settle(t);
    expect(hotel.asked, ['2n 1g']);
    // The quote's own total, not two nights at 450.
    expect(textOf(t, 'stay-look-price'), contains('990.00'));
    expect(textOf(t, 'stay-look-status'), 'Free for your dates');

    await tapKey(t, 'stay-look-action');
    expect(booked, 1);
    final picked = c.read(stayDecisionProvider(_biz));
    expect(picked.roomId, 'r101');
    expect(picked.checkIn, _from);

    // The inline summary starts without a room.
    await t.tap(find.byKey(const Key('stay-choose-dates')));
    expect(c.read(stayDecisionProvider(_biz)).roomId, isNull);
  });

  testWidgets('a door says the day price once the guest wants a day', (
    t,
  ) async {
    final room = HotelRoom.fromJson(
      {
        'id': 'r101',
        'businessProfileId': 'biz-1',
        'roomNumber': '101',
        'roomType': 'DELUXE',
        'floor': 1,
        'capacity': 2,
        'status': 'AVAILABLE',
        'priceGhs': '450.00',
        'dayPriceGhs': '250.00',
        'bookable': true,
      },
      dayHours: (from: '09:00', until: '17:00'),
    );
    await pump(t, _Hotel([room]));
    await tapOn(t, 'stay-floor-1');
    String said() =>
        t.getSemantics(find.byKey(const ValueKey('stay-door-r101'))).label;
    expect(said(), contains('450 a night'));
    await tapKey(t, 'stay-kind-day');
    expect(said(), contains('250 for the day'));
    expect(said(), isNot(contains('night')));
  });

  testWidgets('a taken room cannot continue and points to a free one', (
    t,
  ) async {
    final hotel = _Hotel([
      _room('101'),
      _room('102'),
    ], answer: () async => _quote(const {'r101': _free101, 'r102': _taken102}));
    final c = await pump(t, hotel);
    chooseDates(c);
    await settle(t);
    await tapOn(t, 'stay-floor-1');
    await tapOn(t, 'stay-door-r102');
    expect(textOf(t, 'stay-look-status'), 'Taken for these dates');
    expect(
      t
          .widget<FilledButton>(find.byKey(const Key('stay-look-action')))
          .onPressed,
      isNull,
    );
    await tapKey(t, 'stay-look-alternative');
    expect(textOf(t, 'stay-look-title'), 'Room 101');
  });

  testWidgets('no room is free while checking or after a failed check', (
    t,
  ) async {
    final gate = Completer<StayQuote>();
    final hotel = _Hotel([_room('101')], answer: () => gate.future);
    final c = await pump(t, hotel);
    await tapOn(t, 'stay-floor-1');
    await tapOn(t, 'stay-door-r101');
    chooseDates(c);
    await settle(t);
    expect(textOf(t, 'stay-look-status'), 'Checking your dates');
    expect(find.text('Free'), findsOneWidget); // the legend only

    gate.completeError(Exception('offline'));
    await settle(t);
    expect(textOf(t, 'stay-explorer-status'), contains('Could not check'));
    expect(textOf(t, 'stay-look-status'), 'Not confirmed for these dates');
    expect(find.text('Free'), findsOneWidget);

    hotel.answer = () async => _quote(const {'r101': _free101});
    await tapKey(t, 'stay-explorer-retry');
    expect(textOf(t, 'stay-look-status'), 'Free for your dates');
    expect(hotel.asked.length, 2);
  });

  testWidgets('a room with no cedi rate says so, with no USDC or 0', (t) async {
    await pump(t, _Hotel([_room('101', ghs: null, usdc: 60)]));
    await tapOn(t, 'stay-floor-1');
    await tapOn(t, 'stay-door-r101');
    expect(textOf(t, 'stay-look-price'), 'Price unavailable');
    expect(
      find.descendant(
        of: find.byType(StayRoomExplorer),
        matching: find.textContaining('USDC'),
      ),
      findsNothing,
    );
  });

  testWidgets('more guests than a room takes puts its light out', (t) async {
    await pump(t, _Hotel([_room('101'), _room('102', capacity: 4)]));
    await tapKey(t, 'stay-explorer-more');
    await tapKey(t, 'stay-explorer-more');
    expect(textOf(t, 'stay-explorer-guests'), '3 guests');
    expect(find.text('1 of 2 open'), findsOneWidget);
  });

  testWidgets('previous and next walk the corridor; pictures have buttons', (
    t,
  ) async {
    await pump(
      t,
      _Hotel([
        _room('101', images: ['art:room:suite:1', 'art:room:suite:2']),
        _room('102'),
      ]),
    );
    await tapOn(t, 'stay-floor-1');
    await tapOn(t, 'stay-door-r101');
    // Drawn art is said to be an illustration, not the hotel's photo.
    expect(textOf(t, 'stay-look-caption'), contains('illustration'));
    await tapKey(t, 'stay-look-photo-next');
    expect(textOf(t, 'stay-look-photo-count'), '2 / 2');
    await tapKey(t, 'stay-look-next');
    expect(textOf(t, 'stay-look-title'), 'Room 102');
    await tapKey(t, 'stay-look-previous');
    expect(textOf(t, 'stay-look-title'), 'Room 101');
  });

  testWidgets('a tall hotel shows five floors and a lift', (t) async {
    await pump(
      t,
      _Hotel([for (var f = 1; f <= 9; f++) _room('${f}01', floor: f)]),
    );
    expect(find.byKey(const ValueKey('stay-floor-9')), findsOneWidget);
    expect(find.byKey(const ValueKey('stay-floor-1')), findsNothing);
    await tapKey(t, 'stay-lift-down');
    expect(find.byKey(const ValueKey('stay-floor-1')), findsOneWidget);
  });

  group('tiers', () {
    Future<void> openDoor(WidgetTester t) async {
      final floor = find.byKey(const ValueKey('stay-floor-1'));
      await t.ensureVisible(floor);
      await t.tap(floor);
      await settle(t);
      await t.tap(find.byKey(const ValueKey('stay-door-r101')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
    }

    final leaf = find.byKey(const Key('stay-door-leaf'));

    testWidgets('Full swings the door, then it is gone', (t) async {
      await pump(t, _Hotel([_room('101')]));
      await openDoor(t);
      expect(leaf, findsOneWidget);
      expect(
        find.ancestor(of: leaf, matching: find.byType(Opacity)),
        // The drawer's own (at full strength) is the only one.
        findsOneWidget,
      );
      await settle(t);
      expect(leaf, findsNothing);
    });

    testWidgets('Lite fades the door', (t) async {
      await pump(t, _Hotel([_room('101')]), tier: 'lite');
      await openDoor(t);
      expect(
        find.ancestor(of: leaf, matching: find.byType(Opacity)),
        findsNWidgets(2),
      );
      await settle(t);
      expect(leaf, findsNothing);
    });

    testWidgets('Still never draws the door', (t) async {
      await pump(t, _Hotel([_room('101')]), tier: 'still');
      await openDoor(t);
      expect(leaf, findsNothing);
      expect(textOf(t, 'stay-look-title'), 'Room 101');
    });

    testWidgets('reduced motion beats Full', (t) async {
      await pump(t, _Hotel([_room('101')]), reducedMotion: true);
      await t.ensureVisible(find.byKey(const ValueKey('stay-floor-1')));
      await t.tap(find.byKey(const ValueKey('stay-floor-1')));
      await t.pump();
      // Flat at once, so its doors can be tapped in the next frame.
      await t.tap(find.byKey(const ValueKey('stay-door-r101')));
      await t.pump();
      expect(leaf, findsNothing);
      expect(textOf(t, 'stay-look-title'), 'Room 101');
    });
  });

  testWidgets('floors and doors speak their state', (t) async {
    final handle = t.ensureSemantics();
    await pump(t, _Hotel([_room('101')]));
    expect(find.bySemanticsLabel('Floor 1, 1 of 1 open'), findsOneWidget);
    await tapOn(t, 'stay-floor-1');
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Room 101, Deluxe, .*a night, Open for booking'),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('it fits a 320 phone at double text size', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.binding.setSurfaceSize(const Size(320, 3600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: StayRoomExplorer(
                    bizId: _biz,
                    rooms: [
                      _room('101', ghs: '1450.50'),
                      _room('102'),
                      _room('103', floor: null),
                    ],
                    colors: ref.watch(themeProvider).colors,
                    onContinue: (_) {},
                    onAboutType: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(t);
    await tapOn(t, 'stay-floor-1');
    await tapOn(t, 'stay-door-r101');
    expect(textOf(t, 'stay-look-title'), 'Room 101');
    // An overflow would be reported here.
    expect(t.takeException(), isNull);
    final door = t.getSize(find.byKey(const ValueKey('stay-door-r101')));
    expect(door.height, greaterThanOrEqualTo(48));
    expect(door.width, greaterThanOrEqualTo(48));
  });

  testWidgets('booking starts on the dates, guests and room picked here', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await t.binding.setSurfaceSize(const Size(430, 1600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final hotel = _Hotel([
      _room('101'),
    ], answer: () async => _quote(const {'r101': _free101}));
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          hotelMarketplaceServiceProvider.overrideWithValue(hotel),
          stayDecisionProvider(_biz).overrideWith(
            (ref) => StayDecision(
              checkIn: _from,
              checkOut: _to,
              guests: 2,
              roomId: 'r101',
            ),
          ),
        ],
        child: const MaterialApp(home: HotelBookingScreen(bizId: _biz)),
      ),
    );
    await settle(t);
    expect(hotel.asked, ['2n 2g']);
    final bar = t.widget<StaySummaryBar>(find.byType(StaySummaryBar));
    expect(bar.room?.id, 'r101');
    expect(bar.checkIn, _from);
    expect(bar.nights, 2);
  });

  testWidgets('booking drops dates that have passed', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.binding.setSurfaceSize(const Size(430, 1600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final hotel = _Hotel([_room('101')]);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          hotelMarketplaceServiceProvider.overrideWithValue(hotel),
          stayDecisionProvider(_biz).overrideWith(
            (ref) => StayDecision(
              checkIn: DateTime(2020, 1, 1),
              checkOut: DateTime(2020, 1, 3),
            ),
          ),
        ],
        child: const MaterialApp(home: HotelBookingScreen(bizId: _biz)),
      ),
    );
    await settle(t);
    expect(hotel.asked, isEmpty);
  });

  // ── Floors, windows and the room on show ──────────────────────────────────

  Finder says(String label, {bool? selected, String? value}) =>
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            (w.properties.label ?? '').startsWith(label) &&
            (selected == null || w.properties.selected == selected) &&
            (value == null || w.properties.value == value),
      );

  Future<void> pumpAlone(
    WidgetTester t,
    ValueNotifier<List<HotelRoom>> rooms, {
    StayLayout layout = StayLayout.building,
    double width = 390,
    double scale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({
      'azaman_visual_tier_override': 'still',
    });
    await t.binding.setSurfaceSize(Size(width, 4200));
    addTearDown(() => t.binding.setSurfaceSize(null));
    addTearDown(rooms.dispose);
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ValueListenableBuilder(
                    valueListenable: rooms,
                    builder: (_, list, _) => StayRoomExplorer(
                      bizId: _biz,
                      rooms: list,
                      layout: layout,
                      colors: ref.watch(themeProvider).colors,
                      onContinue: (_) {},
                      onAboutType: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(t);
  }

  testWidgets('floors carry a plate, and the room on show is marked', (
    t,
  ) async {
    await pump(
      t,
      _Hotel([
        _room('001', floor: 0),
        _room('101'),
        _room('102'),
        _room('A', floor: null),
      ]),
    );
    expect(find.text('G'), findsOneWidget);
    expect(find.text('Ground floor'), findsOneWidget);
    expect(find.text('Floor 1'), findsOneWidget);
    // A missing floor is said to be missing, never guessed.
    expect(find.text('Floor not listed'), findsOneWidget);

    await tapOn(t, 'stay-floor-1');
    expect(says('Room 101', selected: true), findsNothing);
    await tapOn(t, 'stay-door-r102');
    expect(says('Room 102', selected: true), findsOneWidget);
    expect(says('Room 101', selected: false), findsOneWidget);
    expect(says('Floor 1', value: 'Showing Room 102'), findsOneWidget);
    expect(textOf(t, 'stay-look-position'), '2 of 2 on this floor');
  });

  testWidgets('a long floor counts the windows it does not draw', (t) async {
    await pump(t, _Hotel([for (var i = 1; i <= 15; i++) _room('${100 + i}')]));
    // The open floor also repeats its count in the room details.
    final floor = find.byKey(const ValueKey('stay-floor-1'));
    expect(
      find.descendant(of: floor, matching: find.text('15 of 15 open')),
      findsOneWidget,
    );
    expect(find.text('15 of 15 open'), findsNWidgets(2));
    expect(find.text('+3 more'), findsOneWidget);
  });

  // ── The gallery of places ─────────────────────────────────────────────────

  const byPlace = {
    'preset': 'BUILDING_WALK',
    'navigation': {'mode': 'CONTEXTUAL'},
  };
  final flat = _room('Garden flat', floor: null, type: 'FLAT');
  final villa = _room('Courtyard villa', floor: null, type: 'VILLA');

  test('only a published choice opens the gallery', () {
    expect(stayLayoutFor(byPlace), StayLayout.gallery);
    for (final other in <Map<String, dynamic>?>[
      null,
      {},
      {'navigation': 'CONTEXTUAL'},
      {
        'navigation': {'mode': 'FLOOR_TRAVERSE'},
      },
      {
        'navigation': {'mode': 'SOMETHING_NEW'},
      },
    ]) {
      expect(stayLayoutFor(other), StayLayout.building, reason: '$other');
    }
  });

  test('a place goes by its own name, else its type and number', () {
    String name(HotelRoom r) => stayRoomName(r, StayLayout.gallery);
    expect(name(flat), 'Garden flat');
    expect(name(_room('2', type: 'VILLA')), 'Villa 2');
    expect(name(_room('', type: 'VILLA')), 'Villa');
    expect(stayRoomName(_room('2'), StayLayout.building), 'Room 2');
  });

  test('access facts are the listed ones only', () {
    expect(
      stayAccessFacts(
        _room('1', amenities: ['Wi-Fi', 'Step-free entrance', 'Lift']),
      ),
      ['Step-free entrance', 'Lift'],
    );
    expect(
      stayAccessFacts(_room('1', amenities: ['Airport shuttle'])),
      isEmpty,
    );
  });

  testWidgets('missing floors, or a failed check, keep the building', (
    t,
  ) async {
    await pump(
      t,
      _Hotel([flat, villa]),
      experience: () async => throw Exception('offline'),
    );
    expect(find.byKey(const Key('stay-facade-floors')), findsOneWidget);
    expect(find.byKey(const Key('stay-gallery-places')), findsNothing);
  });

  testWidgets('the gallery opens on a place and books the one picked', (
    t,
  ) async {
    var booked = 0;
    final hotel = _Hotel(
      [flat, villa],
      answer: () async => _quote({
        flat.id: RoomQuote(
          roomId: flat.id,
          bookable: false,
          reason: 'BOOKED',
          totalUsdc: 0,
        ),
        villa.id: RoomQuote(
          roomId: villa.id,
          bookable: true,
          totalUsdc: 0,
          totalGhs: '990.00',
        ),
      }),
    );
    final c = await pump(
      t,
      hotel,
      onBook: () => booked++,
      experience: () async => byPlace,
    );
    expect(find.byKey(const Key('stay-facade-floors')), findsNothing);
    expect(textOf(t, 'stay-look-title'), 'Garden flat');
    expect(textOf(t, 'stay-look-position'), '1 of 2');
    // No dates: nothing is called free, and nothing has been picked.
    expect(find.text('Free'), findsNothing);
    expect(textOf(t, 'stay-look-status'), contains('Add dates'));
    expect(find.text('Add dates for this place'), findsOneWidget);
    expect(hotel.asked, isEmpty);
    expect(c.read(stayDecisionProvider(_biz)).roomId, isNull);

    await tapKey(t, 'stay-look-next');
    expect(textOf(t, 'stay-look-title'), 'Courtyard villa');
    await tapOn(t, 'stay-door-${flat.id}');
    expect(textOf(t, 'stay-look-title'), 'Garden flat');

    chooseDates(c);
    await settle(t);
    expect(textOf(t, 'stay-look-status'), 'Taken for these dates');
    expect(
      t
          .widget<FilledButton>(find.byKey(const Key('stay-look-action')))
          .onPressed,
      isNull,
    );
    await tapOn(t, 'stay-door-${villa.id}');
    expect(textOf(t, 'stay-look-price'), contains('990.00'));
    expect(find.text('Continue with Courtyard villa'), findsOneWidget);
    await tapKey(t, 'stay-look-action');
    expect(booked, 1);
    expect(c.read(stayDecisionProvider(_biz)).roomId, villa.id);
  });

  testWidgets('a shared place opens in the gallery', (t) async {
    await pump(
      t,
      _Hotel([flat, villa]),
      initialRoomId: villa.id,
      experience: () async => byPlace,
    );
    await settle(t);
    expect(textOf(t, 'stay-look-title'), 'Courtyard villa');
  });

  testWidgets('a place taken off the list is said to be gone', (t) async {
    final rooms = ValueNotifier([flat, villa]);
    await pumpAlone(t, rooms, layout: StayLayout.gallery);
    // Another place joining in front does not move the guest.
    rooms.value = [_room('Pool house'), flat, villa];
    await settle(t);
    expect(textOf(t, 'stay-look-title'), 'Garden flat');
    expect(find.byKey(const Key('stay-gallery-gone')), findsNothing);

    rooms.value = [villa];
    await settle(t);
    expect(find.byKey(const Key('stay-gallery-gone')), findsOneWidget);
    expect(textOf(t, 'stay-look-title'), 'Courtyard villa');
  });

  testWidgets('the gallery fits a 320 phone at double text size', (t) async {
    await pumpAlone(
      t,
      ValueNotifier([
        flat,
        villa,
        _room(
          'Pool house',
          floor: null,
          ghs: '12450.50',
          amenities: ['Step-free entrance'],
        ),
      ]),
      layout: StayLayout.gallery,
      width: 320,
      scale: 2,
    );
    expect(t.takeException(), isNull);
    for (final key in ['stay-look-previous', 'stay-look-next']) {
      final size = t.getSize(find.byKey(Key(key)));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    await tapOn(t, 'stay-door-rPool house');
    expect(textOf(t, 'stay-look-access'), 'Access: Step-free entrance');
    expect(t.takeException(), isNull);
  });
}
