// A fuel station for somebody on the road: open or not, the way there, who to
// call, what they do and what people say. Nothing about stock or a price that
// nobody gave. A request goes to the selected branch.

import 'package:azaman/marketplace/fuel/station_page.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/fuel/fuel_station_data.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/business_page_harness.dart';

// Tuesday, 10:00 in Accra.
final _tuesday = DateTime.utc(2026, 12, 22, 10);

const _week = {
  'mon': '06:00-22:00',
  'tue': '06:00-22:00',
  'wed': '06:00-22:00',
  'thu': '06:00-22:00',
  'fri': '06:00-22:00',
  'sat': '06:00-22:00',
  'sun': 'closed',
};

StationDetails _station(
  String id, {
  Json more = const {},
  List<StationSpecialDay> special = const [],
}) => StationDetails(
  // As the public list sends it: no word of whose branch it is.
  BusinessLocation.fromJson({
    'id': id,
    'label': 'Station $id',
    'address': '12 Harbour Road',
    'city': 'Tema',
    'latitude': '5.6698',
    'longitude': '-0.0166',
    'phoneNumber': '+233 20 000 0000',
    'operatingHours': _week,
    ...more,
  }),
  special,
);

class _Server extends BusinessServer {
  List<Json> goods = [];

  @override
  String get kind => 'FUEL';

  @override
  Answer read(String path, Map<String, String> query) =>
      (200, {'success': true, 'products': goods, 'hasMore': false});

  @override
  Answer act(String method, String path, Json body) => (200, {'success': true});
}

class _Taps {
  final opened = <String>[];
  final pumps = <String>[];
  int reviews = 0, retries = 0;
  int shares = 0, reports = 0;
}

Future<_Taps> _show(
  WidgetTester tester,
  List<StationDetails> stations, {
  _Server? server,
  Json business = const {},
  bool failed = false,
  bool logoLeft = false,
  GlobalKey? landingKey,
  ValueNotifier<bool>? hideMark,
  String? at,
  DateTime? now,
  DateTime Function()? clock,
  double text = 1,
  Size size = const Size(390, 1500),
}) async {
  final taps = _Taps();
  final from = server ?? _Server();
  await showPage(
    tester,
    from,
    StationPage(
      business: BusinessProfile.fromJson({
        'id': 'b1',
        'bizId': 'AZB-1',
        'businessName': 'Star Fuel',
        'category': 'FUEL',
        ...business,
      }),
      stations: stations,
      logoLeft: logoLeft,
      landingKey: landingKey,
      hideMark: hideMark,
      failed: failed,
      stationId: at,
      clock: clock ?? () => now ?? _tuesday,
      onOpen: taps.opened.add,
      onReviews: () => taps.reviews++,
      onPump: (s) => taps.pumps.add(s.place.id),
      onShare: () => taps.shares++,
      onReport: () => taps.reports++,
      onRetry: () async => taps.retries++,
    ),
    text: text,
    size: size,
    more: [
      businessServiceProvider.overrideWithValue(
        BusinessService(apiClient: from.client),
      ),
    ],
  );
  return taps;
}

String _status(WidgetTester tester) =>
    tester.widget<Text>(byKey('station-status')).data!;

void main() {
  testWidgets('a real station logo keeps one decode width through collapse', (
    tester,
  ) async {
    await _show(
      tester,
      [_station('a'), _station('b')],
      business: {'logoUrl': 'art:fuel:1'},
      size: const Size(390, 690),
    );
    final image = find.descendant(
      of: byKey('business-header-mark'),
      matching: find.byType(AzamanNetworkImage),
    );
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    expect(tester.widget<AzamanNetworkImage>(image).width, 78);
    expect(tester.widget<AzamanNetworkImage>(image).requestWidth, 117);
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await settle(tester);
    expect(tester.widget<AzamanNetworkImage>(image).width, 36);
    expect(tester.widget<AzamanNetworkImage>(image).requestWidth, 117);
  });
  testWidgets(
    'the station keeps a single measurable mark as its banner becomes the return pill',
    (tester) async {
      final landing = GlobalKey();
      final hidden = ValueNotifier(true);
      addTearDown(hidden.dispose);
      final taps = await _show(
        tester,
        [_station('a'), _station('b')],
        size: const Size(390, 690),
        logoLeft: true,
        landingKey: landing,
        hideMark: hidden,
      );
      final mark = byKey('business-header-mark');
      final start = tester.getRect(mark);
      expect(start.left, 25);
      expect(start.width, 78);
      expect(tester.getRect(find.byKey(landing)), start);
      expect(byKey('station-water'), findsOneWidget);
      expect(find.text('Star Fuel'), findsOneWidget);
      final opacity = find.descendant(of: mark, matching: find.byType(Opacity));
      expect(tester.widget<Opacity>(opacity.first).opacity, 0);
      hidden.value = false;
      await tester.pump();
      expect(tester.widget<Opacity>(opacity.first).opacity, 1);
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await settle(tester);
      final pill = byKey('store-return-to-top');
      expect(tester.getSize(mark), const Size.square(36));
      expect(tester.getRect(pill).contains(tester.getCenter(mark)), isTrue);
      expect(find.text('Star Fuel'), findsOneWidget);
      await tester.tap(find.byTooltip('Share station'));
      await tester.tap(find.byTooltip('Report station'));
      expect(taps.shares, 1);
      expect(taps.reports, 1);
      await tester.tap(pill);
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      expect(tester.getRect(mark), start);
      await tapKey(tester, 'station-other-b');
      await tapKey(tester, 'station-pump');
      expect(taps.pumps, ['b']);
    },
  );

  testWidgets('open until when, and the way there is the main button', (
    tester,
  ) async {
    final taps = await _show(tester, [_station('a')]);
    expect(_status(tester), 'Open now, closes 22:00');
    final main = tester.widget<SettingsButton>(byKey('station-directions'));
    expect(main.solid, isTrue);
    expect(tester.widget<SettingsButton>(byKey('station-call')).solid, isFalse);
    await tapKey(tester, 'station-directions');
    await tapKey(tester, 'station-call');
    expect(taps.opened, [
      'https://www.google.com/maps/dir/?api=1&destination=5.6698,-0.0166',
      'tel:+233200000000',
    ]);
    // Nothing the server does not know.
    for (final word in ['stock', 'litre', 'Petrol', 'GH₵', 'available']) {
      expect(find.textContaining(word), findsNothing);
    }
  });

  testWidgets('a holiday closes it, whatever the week says', (tester) async {
    await _show(tester, [
      _station(
        'a',
        special: const [StationSpecialDay('2026-12-22', StationHours.shut)],
      ),
    ]);
    expect(_status(tester), 'Closed today');
    await tapKey(tester, 'station-hours');
    expect(find.text('Tue 22 Dec'), findsOneWidget);
    expect(find.text('Sunday'), findsOneWidget);
  });

  testWidgets(
    'the selected outlet keeps its special shift into a closed day and closes on time',
    (tester) async {
      var now = DateTime.utc(2026, 12, 31, 23, 59, 30);
      final taps = await _show(
        tester,
        [
          _station('a', more: const {'isPrimary': true}),
          _station(
            'b',
            special: [
              StationSpecialDay(
                '2026-12-31',
                StationHours.parse('22:00-00:01'),
              ),
              const StationSpecialDay('2027-01-01', StationHours.shut),
            ],
          ),
        ],
        at: 'b',
        clock: () => now,
      );
      expect(_status(tester), 'Open now, closes 00:01');
      now = DateTime.utc(2027, 1, 1);
      await tester.pump(const Duration(seconds: 30));
      expect(_status(tester), 'Open now, closes 00:01');
      expect(byKey('station-other-a'), findsOneWidget);
      await tapKey(tester, 'station-pump');
      expect(taps.pumps, ['b']);
      now = DateTime.utc(2027, 1, 1, 0, 1);
      await tester.pump(const Duration(minutes: 1));
      expect(_status(tester), 'Closed today');
      expect(byKey('station-other-a'), findsOneWidget);
      expect(taps.retries, 0);
    },
  );

  testWidgets('hours nobody gave are not guessed', (tester) async {
    await _show(tester, [
      _station('a', more: const {'operatingHours': null}),
    ]);
    expect(_status(tester), 'They have not said their hours');
    expect(byKey('station-hours'), findsNothing);
  });

  testWidgets('no pin on the map: calling is the main button', (tester) async {
    await _show(tester, [
      _station('a', more: const {'latitude': null, 'longitude': null}),
    ]);
    expect(byKey('station-directions'), findsNothing);
    expect(tester.widget<SettingsButton>(byKey('station-call')).solid, isTrue);
  });

  testWidgets('what they do at this station, and their own price for it', (
    tester,
  ) async {
    Json good(String id, Json more) => {
      'id': id,
      'name': id,
      'isActive': true,
      'businessProfileId': 'b1',
      ...more,
    };
    final server = _Server()
      ..goods = [
        good('Car wash', {'priceGhs': '40.00', 'locationId': 'a'}),
        good('Air for tyres', {}),
        good('Oil change', {'priceGhs': '90.00', 'locationId': 'b'}),
      ];
    await _show(tester, [_station('a'), _station('b')], server: server);
    expect(find.text('Car wash'), findsOneWidget);
    expect(find.textContaining('40.00'), findsOneWidget);
    expect(find.text('Air for tyres'), findsOneWidget);
    expect(find.text('Price unavailable'), findsNothing);
    expect(find.text('Oil change'), findsNothing);
    await tapKey(tester, 'station-other-b');
    expect(find.text('Oil change'), findsOneWidget);
    expect(find.text('Car wash'), findsNothing);
  });

  testWidgets('reviews and requests open for the selected station', (
    tester,
  ) async {
    final taps = await _show(
      tester,
      [_station('a'), _station('b')],
      at: 'b',
      business: const {'averageRating': '4.4', 'reviewCount': 7},
    );
    expect(find.text('4.4 of 5, from 7 reviews'), findsOneWidget);
    expect(find.text('Request fuel'), findsOneWidget);
    await tapKey(tester, 'station-reviews');
    await tapKey(tester, 'station-pump');
    expect(taps.reviews, 1);
    expect(taps.pumps, ['b']);
  });

  testWidgets('a mismatched station cannot receive a request', (tester) async {
    final taps = await _show(tester, [
      _station('foreign', more: {'businessProfileId': 'elsewhere'}),
      _station('a'),
    ], at: 'foreign');
    expect(find.text('Station foreign'), findsNothing);
    expect(byKey('station-pump'), findsNothing);
    expect(byKey('station-directions'), findsNothing);
    expect(taps.pumps, isEmpty);
    await tapKey(tester, 'station-other-a');
    await tapKey(tester, 'station-pump');
    expect(taps.pumps, ['a']);
  });

  testWidgets('a removed branch never silently selects the primary station', (
    tester,
  ) async {
    final taps = await _show(tester, [
      _station('a', more: {'isPrimary': true}),
      _station('b', more: {'isActive': false}),
    ], at: 'b');
    expect(find.text('This station is no longer available.'), findsOneWidget);
    expect(byKey('station-pump'), findsNothing);
    expect(byKey('station-other-b'), findsNothing);
    expect(taps.pumps, isEmpty);
    await tapKey(tester, 'station-other-a');
    await tapKey(tester, 'station-pump');
    expect(taps.pumps, ['a']);
  });

  testWidgets('nobody reviewed it yet', (tester) async {
    final taps = await _show(tester, [_station('a')]);
    expect(find.text('No reviews yet'), findsOneWidget);
    await tapKey(tester, 'station-reviews');
    expect(taps.reviews, 0);
  });

  testWidgets('what they have, with its age, and never an old word as true', (
    tester,
  ) async {
    Json line(
      String grade,
      String label,
      String state,
      int hours, [
      String? price,
    ]) => {
      'grade': grade,
      'label': label,
      'unit': 'litre',
      'state': state,
      'saidAt': _tuesday.subtract(Duration(hours: hours)).toIso8601String(),
      'priceGhs': price,
      'pricedAt': price == null
          ? null
          : _tuesday.subtract(const Duration(days: 3)).toIso8601String(),
    };
    String under(String grade) =>
        tester.widget<SettingsRow>(byKey('station-fuel-$grade')).subtitle!;
    await _show(tester, [
      _station(
        'a',
        more: {
          'fuel': [
            line('PETROL', 'Petrol', 'AVAILABLE', 2, '15.50'),
            line('DIESEL', 'Diesel', 'FINISHED', 1),
            // Said fifteen hours ago, by a server that still calls it so.
            line('LPG', 'Gas (LPG)', 'AVAILABLE', 15),
          ],
        },
      ),
    ]);
    expect(under('PETROL'), 'Available, 2 hours ago');
    expect(under('DIESEL'), 'Finished, 1 hour ago');
    expect(under('LPG'), 'Not confirmed. Last word 15 hours ago');
    expect(find.textContaining('15.50'), findsOneWidget);
    expect(find.text('a litre, 3 days ago'), findsOneWidget);
  });

  testWidgets('a station that said nothing is not one that has nothing', (
    tester,
  ) async {
    await _show(tester, [
      _station('a', more: {'fuel': <Object>[]}),
    ]);
    expect(find.text('They have not said what fuel they have'), findsOneWidget);
    expect(find.textContaining('inished'), findsNothing);
  });

  testWidgets('a station that did not load says so', (tester) async {
    final taps = await _show(tester, const [], failed: true);
    expect(find.text('The station did not load.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(taps.retries, 1);
  });

  testWidgets('a small phone with large text holds it', (tester) async {
    await _show(
      tester,
      [_station('a'), _station('b')],
      text: 1.6,
      size: const Size(320, 800),
      business: const {
        'averageRating': '4.4',
        'reviewCount': 7,
        'isTesting': true,
      },
    );
    expect(tester.takeException(), isNull);
    await tapKey(tester, 'station-hours');
    expect(tester.takeException(), isNull);
  });
}
