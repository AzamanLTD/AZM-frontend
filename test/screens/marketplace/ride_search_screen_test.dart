// The Ride departure board: from, to, a day, and the departures of that day.
//
//   1. The day's departures read like a timetable: leaves, how long, arrives,
//      the operator and the coach, seats left and the cedi fare. A nearly
//      full coach says how many seats are left; a delayed one says why; a
//      sold-out one stays on the board and cannot be opened.
//   2. The date strip offers each day with its lowest cedi fare; a day with
//      nothing left says so and offers the next day that has departures.
//   3. From and to come from the town picker and swap with one tap; every
//      change asks the server again.
//   4. A trip still priced in USDC shows no USDC: "Fare at booking".
//   5. The operator's own page lists only its departures, without repeating
//      its name on every row.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/ride_search_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_service.dart';

const _nb = ' ';
final _day = DateTime(2026, 12, 24);

RideDeparture _dep(
  String id, {
  required int hour,
  int minute = 0,
  int? mins = 270,
  String status = 'SCHEDULED',
  String? reason,
  int left = 30,
  bool nearlyFull = false,
  bool soldOut = false,
  String? fromGhs = '150.00',
  String operator = 'VIP Jeoun',
  bool parcel = false,
}) => RideDeparture(
  id: id,
  businessProfileId: 'biz-1',
  operatorName: operator,
  routeName: 'Accra - Kumasi',
  origin: 'Accra Circle',
  destination: 'Kumasi Asafo',
  parcelRequestsOpen: parcel,
  departureAt: DateTime(parcel ? 2099 : 2026, 12, 24, hour, minute),
  arrivalAt: mins == null
      ? null
      : DateTime(2026, 12, 24, hour, minute).add(Duration(minutes: mins)),
  durationMins: mins,
  status: status,
  delayReason: reason,
  vehicleMake: 'Scania',
  vehicleModel: 'Touring',
  seats: RideSeats(
    total: 50,
    left: left,
    soldOut: soldOut,
    nearlyFull: nearlyFull,
  ),
  fromGhs: fromGhs,
  bookable: !soldOut,
  notBookableReason: soldOut ? 'SOLD_OUT' : null,
);

class _FakeRide extends RideService {
  _FakeRide() : super(ApiClient());
  final searched = <RideQuery>[];
  Map<String, List<RideDeparture>> byDay = {
    '2026-12-24': [
      _dep(
        'six',
        hour: 6,
        status: 'DELAYED',
        reason: 'Tyre change',
        left: 4,
        nearlyFull: true,
      ),
      _dep('nine', hour: 9, operator: 'STC', fromGhs: '135.00'),
      _dep('noon', hour: 12, soldOut: true, left: 0),
      _dep('old', hour: 15, fromGhs: null, mins: null, operator: 'OA'),
    ],
  };

  @override
  Future<List<RideDeparture>> search(RideQuery query) async {
    searched.add(query);
    return byDay[rideDayKey(query.day)] ?? const [];
  }

  @override
  Future<List<RideDay>> days(
    RideQuery query, {
    required DateTime start,
    int days = 14,
  }) async => [
    for (var i = 0; i < days; i++)
      RideDay(
        date: DateTime(_day.year, _day.month, _day.day + i),
        departures: i == 0 ? 4 : (i == 1 ? 0 : 6),
        withSeats: i == 0 ? 3 : (i == 1 ? 0 : 6),
        fromGhs: i == 0 ? '135.00' : (i == 1 ? null : '140.00'),
      ),
  ];

  @override
  Future<List<RidePlace>> places({String? q}) async => const [
    RidePlace(name: 'Accra', departures: 20),
    RidePlace(name: 'Kumasi', departures: 18),
  ];
}

bool _fontsLoaded = false;
Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  for (final (family, path) in [
    ('Inter', 'assets/fonts/Inter-Variable.ttf'),
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
  _fontsLoaded = true;
}

Future<(_FakeRide, List<String>)> _pump(
  WidgetTester tester, {
  bool dark = false,
  String? businessProfileId,
  bool parcels = false,
  bool initialParcel = false,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = const Size(360, 780) * 3.0
    ..devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.runAsync(_loadFonts);
  final ride = _FakeRide();
  if (parcels) {
    ride.byDay['2026-12-24'] = [
      _dep('parcel', hour: 12, left: 0, soldOut: true, parcel: true),
      _dep('other', hour: 8),
    ];
  }
  final pushed = <String>[];
  final tp = ThemeProvider();
  final router = GoRouter(
    initialLocation: '/ride',
    routes: [
      GoRoute(
        path: '/ride',
        builder: (_, _) => RepaintBoundary(
          child: RideSearchScreen(
            initialDay: _day,
            initialParcel: initialParcel,
            businessProfileId: businessProfileId,
          ),
        ),
      ),
      GoRoute(
        path: '/marketplace/transit/:id/seats',
        builder: (_, state) {
          pushed.add(state.uri.path);
          return const SizedBox();
        },
      ),
      GoRoute(
        path: '/marketplace/transit/my-trips',
        builder: (_, state) {
          pushed.add(state.uri.path);
          return const SizedBox();
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        rideServiceProvider.overrideWithValue(ride),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: ThemeProvider.getThemeData(
          dark ? AzamanTheme.dark : AzamanTheme.light,
        ),
        routerConfig: router,
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return (ride, pushed);
}

Finder get _board => find
    .descendant(
      of: find.byKey(const Key('ride-search')),
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Flips the departure crate one time at a time to each of [ids] (tapping a
/// side time brings it to the centre).
Future<void> _flipTo(WidgetTester tester, List<String> ids) async {
  for (final id in ids) {
    final stub = find.byKey(Key('ride-stub-$id'));
    await tester.ensureVisible(find.byKey(const Key('ride-departure-crate')));
    await tester.tap(stub);
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'retrying a declined parcel starts in parcel mode without booking a seat',
    (tester) async {
      final (_, pushed) = await _pump(
        tester,
        parcels: true,
        initialParcel: true,
      );
      expect(find.byKey(const ValueKey('parcel-trip-parcel')), findsOneWidget);
      expect(find.byKey(const ValueKey('ride-departure-other')), findsNothing);
      expect(pushed, isEmpty);
    },
  );
  testWidgets(
    'parcel mode uses eligible departures without seats or a passenger fare',
    (tester) async {
      final (_, pushed) = await _pump(tester, parcels: true);
      final mode = find.byKey(const ValueKey('ride-parcel-mode'));
      await tester.ensureVisible(mode);
      await tester.pump();
      await tester.tap(mode);
      await _frames(tester);
      expect(find.text('Accra Circle → Kumasi Asafo'), findsOneWidget);
      expect(find.byKey(const ValueKey('parcel-trip-parcel')), findsOneWidget);
      expect(find.byKey(const ValueKey('parcel-trip-other')), findsNothing);
      expect(find.byKey(const ValueKey('ride-departure-parcel')), findsNothing);
      expect(find.text('My parcels'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ride-seat-mode')));
      await _frames(tester);
      // Seats return to the first bookable coach, not the sold-out parcel trip.
      expect(
        find.byKey(const ValueKey('ride-departure-other')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('parcel-trip-parcel')), findsNothing);
      expect(pushed, isEmpty);
    },
  );
  testWidgets('journey duration stays centred between both clocks', (
    tester,
  ) async {
    await _pump(tester);
    final row = find.byKey(const Key('ride-departure-six'));
    Finder part(String text) =>
        find.descendant(of: row, matching: find.text(text));
    final left = tester.getTopRight(part('06:00')).dx;
    final right = tester.getTopLeft(part('10:30')).dx;
    expect(
      tester.getCenter(part('4h 30m')).dx,
      closeTo((left + right) / 2, 0.01),
    );
  });

  testWidgets('the day reads like a timetable, in cedis', (tester) async {
    await _pump(tester);
    expect(find.text('Ride'), findsOneWidget);
    expect(find.text('Thu 24 Dec'), findsOneWidget);
    final six = find.byKey(const Key('ride-departure-six'));
    expect(
      tester.getSemantics(six).label,
      allOf([
        contains('Leaves 06:00'),
        contains('arrives 10:30'),
        contains('4h 30m'),
        contains('VIP Jeoun'),
        contains('Scania Touring'),
        contains('Delayed · Tyre change'),
        contains('4 seats left'),
        contains('from GH₵${_nb}150.00'),
      ]),
    );
    expect(find.text('GH₵${_nb}150.00'), findsWidgets);
    // The day's times stand in the crate; the centred one's row is below.
    for (final id in ['six', 'nine']) {
      expect(find.byKey(Key('ride-stub-$id')), findsOneWidget);
    }
    await _flipTo(tester, ['nine']);
    expect(find.byKey(const Key('ride-departure-nine')), findsOneWidget);
    expect(find.text('GH₵${_nb}135.00'), findsOneWidget);
    expect(find.textContaining('USDC'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
  });

  testWidgets('sold out stays on the board and cannot be opened', (
    tester,
  ) async {
    final (_, pushed) = await _pump(tester);
    await _flipTo(tester, ['nine', 'noon']);
    await tester.scrollUntilVisible(
      find.byKey(const Key('ride-departure-noon')),
      200,
      scrollable: _board,
    );
    expect(find.text('Sold out'), findsWidgets);
    await tester.tap(find.byKey(const Key('ride-departure-noon')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.byKey(const Key('ride-stub-noon')));
    await tester.tap(find.byKey(const Key('ride-stub-noon')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(pushed, isEmpty);
  });

  testWidgets('a departure opens its seat map', (tester) async {
    final (_, pushed) = await _pump(tester);
    // Tapping the centred time opens it.
    await _flipTo(tester, ['nine']);
    await tester.tap(find.byKey(const Key('ride-stub-nine')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(pushed, ['/marketplace/transit/nine/seats']);
  });

  testWidgets('a trip still priced in USDC says Fare at booking', (
    tester,
  ) async {
    await _pump(tester);
    await _flipTo(tester, ['nine', 'noon', 'old']);
    await tester.scrollUntilVisible(
      find.byKey(const Key('ride-departure-old')),
      200,
      scrollable: _board,
    );
    final old = find.byKey(const Key('ride-departure-old'));
    expect(
      find.descendant(of: old, matching: find.text('Fare at booking')),
      findsOneWidget,
    );
    // Unknown arrival is a dash, never a guess.
    expect(find.descendant(of: old, matching: find.text('—')), findsOneWidget);
  });

  testWidgets('the date strip asks again; an empty day offers the next one', (
    tester,
  ) async {
    final (ride, _) = await _pump(tester);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('GH₵${_nb}135'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ride-day-2026-12-25')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(rideDayKey(ride.searched.last.day), '2026-12-25');
    expect(find.text('No departures left on Fri 25 Dec'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ride-next-day')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(rideDayKey(ride.searched.last.day), '2026-12-26');
  });

  testWidgets(
    'a route request searches both known towns on the selected operator and day',
    (tester) async {
      final (ride, pushed) = await _pump(tester, businessProfileId: 'biz-1');
      await tester.tap(find.byKey(const Key('ride-from')));
      await _frames(tester);
      final field = find.byKey(const Key('ride-town-field'));
      await tester.enterText(field, 'Find the next bus from Unknown to Accra');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _frames(tester);
      expect(field, findsOneWidget);
      await tester.enterText(field, 'Find the next bus from Kumasi to Accra?');
      await _frames(tester);
      await tester.tap(find.text('Find trips from Kumasi to Accra'));
      await _frames(tester);
      expect(ride.searched.last.from, 'Kumasi');
      expect(ride.searched.last.to, 'Accra');
      expect(ride.searched.last.businessProfileId, 'biz-1');
      expect(ride.searched.last.day, _day);
      expect(pushed, isEmpty);
    },
  );

  testWidgets('from and to come from the picker and swap', (tester) async {
    final (ride, _) = await _pump(tester);
    await tester.tap(find.byKey(const Key('ride-from')));
    await _frames(tester);
    await tester.tap(find.text('Accra').last);
    await _frames(tester);
    await tester.tap(find.byKey(const Key('ride-to')));
    await _frames(tester);
    await tester.tap(find.text('Kumasi').last);
    await _frames(tester);
    expect(ride.searched.last.from, 'Accra');
    expect(ride.searched.last.to, 'Kumasi');
    await tester.tap(find.byKey(const Key('ride-swap')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(ride.searched.last.from, 'Kumasi');
    expect(ride.searched.last.to, 'Accra');
  });

  testWidgets("an operator's own board lists its departures only", (
    tester,
  ) async {
    final (ride, _) = await _pump(tester, businessProfileId: 'biz-1');
    expect(find.text('Departures'), findsOneWidget);
    expect(ride.searched.last.businessProfileId, 'biz-1');
  });

  testWidgets('My trips is one tap away', (tester) async {
    final (_, pushed) = await _pump(tester);
    await tester.tap(find.byKey(const Key('ride-my-trips')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(pushed, ['/marketplace/transit/my-trips']);
  });

  for (final dark in [false, true]) {
    final name = 'ride_board_${dark ? 'dark' : 'light'}';
    testWidgets('ride $name capture', (tester) async {
      await _pump(tester, dark: dark);
      await expectLater(
        find.byType(RepaintBoundary).first,
        matchesGoldenFile('../../goldens/transit/$name.png'),
      );
    });
  }
}
