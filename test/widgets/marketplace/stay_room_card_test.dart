import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/marketplace/room_dossier_content.dart';
import 'package:azaman/widgets/marketplace/stay_room_card.dart';

HotelRoom _room({
  String? priceGhs = '450.00',
  String? weekendPriceGhs,
  double usdc = 0,
  String? bed = '1 KING',
  int? floor = 2,
}) => HotelRoom(
  id: 'r-204',
  businessProfileId: 'h1',
  roomNumber: '204',
  roomType: 'DELUXE_KING',
  capacity: 2,
  status: 'AVAILABLE',
  basePriceUsdc: usdc,
  amenities: const ['WIFI', 'AC'],
  imageUrls: const [],
  floor: floor,
  bedConfig: bed,
  priceGhs: priceGhs,
  weekendPriceGhs: weekendPriceGhs,
);

RoomQuote _quote({
  bool bookable = true,
  String? reason,
  String? totalGhs = '1350.00',
  List<NightRate> nightly = const [],
}) => RoomQuote(
  roomId: 'r-204',
  bookable: bookable,
  reason: reason,
  totalUsdc: 0,
  totalGhs: totalGhs,
  nightly: nightly,
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double textScale = 1,
  bool disableAnimations = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(360, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: disableAnimations,
            ),
            child: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      ),
    ),
  );
}

String _text(WidgetTester t, Key k) => t
    .widgetList<Text>(
      find.descendant(of: find.byKey(k), matching: find.byType(Text)),
    )
    .map((w) => w.data)
    .join('|');

void main() {
  group('parseBedConfig', () {
    test('reads the hotel bed descriptions', () {
      expect(parseBedConfig('1 KING'), [const BedSpec(BedKind.king, 1)]);
      expect(parseBedConfig('2 QUEEN'), [const BedSpec(BedKind.queen, 2)]);
      expect(parseBedConfig('1 QUEEN + 1 SINGLE'), [
        const BedSpec(BedKind.queen, 1),
        const BedSpec(BedKind.single, 1),
      ]);
      expect(parseBedConfig('Twin beds'), [const BedSpec(BedKind.twin, 1)]);
    });

    test('anything it cannot read fully is null, never a guess', () {
      expect(parseBedConfig(null), isNull);
      expect(parseBedConfig('  '), isNull);
      expect(parseBedConfig('1 KING + CRIB??'), isNull);
      expect(parseBedConfig('HAMMOCK'), isNull);
    });
  });

  group('stayAvailabilityFor', () {
    test('only a server quote makes a room free or unavailable', () {
      expect(
        stayAvailabilityFor(nights: 0, pricing: false, quote: null).state,
        StayAvailability.noDates,
      );
      expect(
        stayAvailabilityFor(nights: 2, pricing: true, quote: null).state,
        StayAvailability.checking,
      );
      final none = stayAvailabilityFor(nights: 2, pricing: false, quote: null);
      expect(none.state, StayAvailability.unknown);
      expect(none.label, '—');
      expect(
        stayAvailabilityFor(nights: 2, pricing: false, quote: _quote()).state,
        StayAvailability.free,
      );
      final taken = stayAvailabilityFor(
        nights: 2,
        pricing: false,
        quote: _quote(bookable: false, reason: 'BOOKED'),
      );
      expect(taken.state, StayAvailability.unavailable);
      expect(taken.label, 'Taken for these dates');
    });
  });

  group('RoomQuote.nightly', () {
    test('reads the server nights; absent or odd values stay unknown', () {
      final q = RoomQuote.fromJson({
        'roomId': 'r',
        'bookable': true,
        'nightly': [
          {'date': '2026-12-20T00:00:00.000Z', 'priceGhs': '450.00'},
          {'date': '2026-12-21T00:00:00.000Z', 'priceGhs': null},
          'junk',
        ],
      });
      expect(q.nightly, hasLength(2));
      expect(q.nightly.first.priceGhs, '450.00');
      expect(q.nightly.last.priceGhs, isNull);
      expect(RoomQuote.fromJson({'roomId': 'r'}).nightly, isEmpty);
    });
  });

  group('StayRoomCard', () {
    testWidgets(
      'no dates: per-night rate shown, total and availability say so',
      (tester) async {
        await _pump(tester, StayRoomCard(room: _room(), tier: AzTier.still));
        expect(
          _text(tester, const Key('stay-room-per-night')),
          contains('450.00'),
        );
        expect(_text(tester, const Key('stay-room-total')), contains('—'));
        expect(_text(tester, const Key('stay-room-total')), contains('TOTAL'));
        expect(
          _text(tester, const Key('stay-room-availability')),
          'Choose your dates',
        );
        expect(find.textContaining('Booked'), findsNothing);
      },
    );

    testWidgets('the total is the server total, labelled with its nights', (
      tester,
    ) async {
      await _pump(
        tester,
        StayRoomCard(
          room: _room(),
          quote: _quote(),
          nights: 3,
          tier: AzTier.still,
        ),
      );
      final total = _text(tester, const Key('stay-room-total'));
      expect(total, contains('TOTAL · 3 NIGHTS'));
      expect(total, contains('1,350.00'));
      expect(
        _text(tester, const Key('stay-room-availability')),
        'Free for your dates',
      );
    });

    testWidgets('while the quote loads nothing is claimed', (tester) async {
      await _pump(
        tester,
        StayRoomCard(
          room: _room(),
          quote: _quote(),
          nights: 3,
          pricing: true,
          tier: AzTier.still,
        ),
      );
      expect(_text(tester, const Key('stay-room-total')), contains('—'));
      expect(
        _text(tester, const Key('stay-room-total')),
        isNot(contains('1,350')),
      );
      expect(
        _text(tester, const Key('stay-room-availability')),
        'Checking your dates…',
      );
    });

    testWidgets('a taken room shows the server reason and no total', (
      tester,
    ) async {
      await _pump(
        tester,
        StayRoomCard(
          room: _room(),
          quote: _quote(bookable: false, reason: 'BOOKED', totalGhs: null),
          nights: 2,
          tier: AzTier.still,
        ),
      );
      expect(
        _text(tester, const Key('stay-room-availability')),
        'Taken for these dates',
      );
      expect(_text(tester, const Key('stay-room-total')), contains('—'));
    });

    testWidgets('a room with no cedi rate shows "—" and never USDC', (
      tester,
    ) async {
      await _pump(
        tester,
        StayRoomCard(room: _room(priceGhs: null, usdc: 45), tier: AzTier.still),
      );
      final box = _text(tester, const Key('stay-room-per-night'));
      expect(box, contains('—'));
      expect(box, isNot(contains('USDC')));
      expect(box, isNot(contains('45')));
    });

    testWidgets('weekend rate and night-by-night rows come from the server', (
      tester,
    ) async {
      await _pump(
        tester,
        StayRoomCard(
          room: _room(weekendPriceGhs: '520.00'),
          quote: _quote(
            totalGhs: '970.00',
            nightly: [
              NightRate(date: DateTime.utc(2026, 12, 18), priceGhs: '450.00'),
              NightRate(date: DateTime.utc(2026, 12, 19), priceGhs: '520.00'),
            ],
          ),
          nights: 2,
          tier: AzTier.still,
        ),
      );
      expect(
        _text(tester, const Key('stay-room-per-night')),
        contains('Weekend nights'),
      );
      expect(find.byKey(const Key('stay-room-night-row-0')), findsOneWidget);
      expect(find.byKey(const Key('stay-room-night-row-1')), findsOneWidget);
      expect(find.text('Fri 18 Dec'), findsOneWidget);
    });

    testWidgets('night rows are left out when a night has no cedi rate', (
      tester,
    ) async {
      await _pump(
        tester,
        StayRoomCard(
          room: _room(),
          quote: _quote(
            nightly: [
              NightRate(date: DateTime.utc(2026, 12, 18), priceGhs: '450.00'),
              NightRate(date: DateTime.utc(2026, 12, 19)),
            ],
          ),
          nights: 2,
          tier: AzTier.still,
        ),
      );
      expect(find.byKey(const Key('stay-room-night-row-0')), findsNothing);
    });

    testWidgets('Still: flipping swaps the faces at once', (tester) async {
      await _pump(
        tester,
        StayRoomCard(
          room: _room(bed: '1 QUEEN + 1 SINGLE'),
          tier: AzTier.still,
        ),
      );
      expect(find.byKey(const Key('stay-room-price-face')), findsOneWidget);
      await tester.tap(find.byKey(const Key('stay-room-flip-button')));
      await tester.pump();
      expect(find.byKey(const Key('stay-room-bed-face')), findsOneWidget);
      expect(find.byKey(const Key('stay-room-price-face')), findsNothing);
      expect(find.textContaining('1 Queen + 1 Single'), findsOneWidget);
      await tester.tap(find.byKey(const Key('stay-room-flip-button')));
      await tester.pump();
      expect(find.byKey(const Key('stay-room-price-face')), findsOneWidget);
    });

    testWidgets('Full: the flip turns in 3D and ends on the bed face', (
      tester,
    ) async {
      await _pump(tester, StayRoomCard(room: _room(), tier: AzTier.full));
      await tester.tap(find.byKey(const Key('stay-room-flip-button')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('stay-room-flip')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stay-room-bed-face')), findsOneWidget);
    });

    testWidgets('Lite: the flip fades and ends on the bed face', (
      tester,
    ) async {
      await _pump(tester, StayRoomCard(room: _room(), tier: AzTier.lite));
      await tester.tap(find.byKey(const Key('stay-room-flip-button')));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stay-room-bed-face')), findsOneWidget);
    });

    testWidgets('reduced motion makes the resolved tier Still', (tester) async {
      await _pump(tester, StayRoomCard(room: _room()), disableAnimations: true);
      await tester.tap(find.byKey(const Key('stay-room-flip-button')));
      await tester.pump();
      // No animation frames needed: the bed face is there after one pump.
      expect(find.byKey(const Key('stay-room-bed-face')), findsOneWidget);
    });

    testWidgets('missing or unreadable beds are said, not drawn', (
      tester,
    ) async {
      await _pump(
        tester,
        StayRoomCard(room: _room(bed: null), tier: AzTier.still),
      );
      await tester.tap(find.byKey(const Key('stay-room-flip-button')));
      await tester.pump();
      expect(find.byKey(const Key('stay-room-beds-unknown')), findsOneWidget);
      expect(find.byKey(const Key('stay-room-beds')), findsNothing);
    });

    testWidgets('large text on a narrow phone does not overflow', (
      tester,
    ) async {
      await _pump(
        tester,
        StayRoomCard(
          room: _room(weekendPriceGhs: '520.00', bed: '1 KING + 2 SINGLE'),
          quote: _quote(
            nightly: [
              NightRate(date: DateTime.utc(2026, 12, 18), priceGhs: '450.00'),
              NightRate(date: DateTime.utc(2026, 12, 19), priceGhs: '520.00'),
            ],
          ),
          nights: 2,
          tier: AzTier.still,
        ),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('stay-room-flip-button')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the room dossier opens with the card on top', (tester) async {
    final colors = ThemeProvider.getColors(AzamanTheme.dark);
    await _pump(
      tester,
      RoomDossierContent(
        room: _room(),
        floorMates: [_room()],
        colors: colors,
        quote: _quote(),
        nights: 2,
      ),
    );
    expect(find.byKey(const Key('stay-room-card')), findsOneWidget);
    expect(find.text('FLOOR PLAN'), findsOneWidget);
  });
}
