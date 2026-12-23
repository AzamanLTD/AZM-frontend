// Ride board: the optional operator filter and the recent from / to searches.
//
//   1. rideOperatorsOf gathers the distinct operators on the day (by business
//      id, first appearance first), skipping id-less rows and falling back to
//      the route name when an operator has no name.
//   2. Recent searches are kept per signed-in account: recorded only on an
//      intentional search, deduped, newest first, capped, cleared on demand,
//      and never readable or writable without a scope (so one account cannot
//      see another's, and an anonymous session keeps nothing).
//   3. On the board, picking an operator narrows the search to that business
//      id (the existing route's own filter) while keeping from / to; "All"
//      widens it again. Recent-road chips restore a from / to selection, and
//      opening a departure records that road.
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/ride_recent_searches.dart';
import 'package:azaman/screens/marketplace/ride_search_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_service.dart';

final _day = DateTime(2026, 12, 24);

RideDeparture _dep(
  String id, {
  required int hour,
  required String bizId,
  String? operator,
  int left = 30,
  bool soldOut = false,
  String? fromGhs = '150.00',
}) => RideDeparture(
  id: id,
  businessProfileId: bizId,
  operatorName: operator,
  routeName: 'Accra - Kumasi',
  origin: 'Accra Circle',
  destination: 'Kumasi Asafo',
  departureAt: DateTime(2026, 12, 24, hour),
  arrivalAt: DateTime(2026, 12, 24, hour + 4),
  durationMins: 240,
  status: 'SCHEDULED',
  vehicleMake: 'Scania',
  vehicleModel: 'Touring',
  seats: RideSeats(total: 50, left: left, soldOut: soldOut, nearlyFull: false),
  fromGhs: fromGhs,
  bookable: !soldOut,
);

class _FakeRide extends RideService {
  _FakeRide(this._departures) : super(ApiClient());
  final List<RideDeparture> _departures;
  final searched = <RideQuery>[];

  @override
  Future<List<RideDeparture>> search(RideQuery query) async {
    searched.add(query);
    final biz = query.businessProfileId;
    if (biz == null) return _departures;
    return _departures.where((d) => d.businessProfileId == biz).toList();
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
        departures: i == 0 ? _departures.length : 2,
        withSeats: i == 0 ? _departures.length : 2,
        fromGhs: '150.00',
      ),
  ];

  @override
  Future<List<RidePlace>> places({String? q}) async => const [
    RidePlace(name: 'Accra', departures: 20),
    RidePlace(name: 'Kumasi', departures: 18),
  ];
}

Future<(_FakeRide, List<String>, RideRecentSearches)> _pump(
  WidgetTester tester, {
  required List<RideDeparture> departures,
  RideRecentSearches? recents,
  String? initialFrom,
  String? initialTo,
}) async {
  SharedPreferences.setMockInitialValues(const {'azaman_theme': 0});
  tester.view
    ..physicalSize = const Size(400, 900) * 2.0
    ..devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
  final ride = _FakeRide(departures);
  final notifier = recents ?? RideRecentSearches('AZM-TEST');
  final pushed = <String>[];
  final tp = ThemeProvider();
  final router = GoRouter(
    initialLocation: '/ride',
    routes: [
      GoRoute(
        path: '/ride',
        builder: (_, _) => RideSearchScreen(
          initialDay: _day,
          initialFrom: initialFrom,
          initialTo: initialTo,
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
        builder: (_, _) => const SizedBox(),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        rideServiceProvider.overrideWithValue(ride),
        rideRecentSearchesProvider.overrideWith((ref) => notifier),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        routerConfig: router,
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return (ride, pushed, notifier);
}

class _HistoryApi extends ApiClient {
  final calls = <String>[];
  bool refuse = true;
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    calls.add('GET');
    return http.Response('{"routes":[]}', 200);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    calls.add('POST');
    expect(endpoint, '/marketplace/transit/recent');
    expect(body, {'from': 'Accra', 'to': 'Ho'});
    return http.Response('{"routes":[{"from":"Accra","to":"Ho"}]}', 200);
  }

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    calls.add('DELETE');
    return http.Response('{"routes":[]}', refuse ? 503 : 200);
  }
}

void main() {
  test(
    'authenticated routes persist in order and clear only after confirmation',
    () async {
      final api = _HistoryApi();
      final history = RideRecentSearches('AZM-ONE', server: api);
      addTearDown(history.dispose);
      await history.record(const RideRecentSearch(from: 'Accra', to: 'Ho'));
      expect(history.state.single.to, 'Ho');
      expect(await history.clear(), isFalse);
      expect(history.state.single.from, 'Accra');
      api.refuse = false;
      expect(await history.clear(), isTrue);
      expect(history.state, isEmpty);
      expect(api.calls, ['GET', 'POST', 'DELETE', 'DELETE']);
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rideOperatorsOf', () {
    test('distinct operators in first-appearance order, id-less skipped', () {
      final ops = rideOperatorsOf([
        _dep('a', hour: 6, bizId: 'biz-1', operator: 'VIP'),
        _dep('b', hour: 7, bizId: 'biz-2', operator: 'STC'),
        _dep('c', hour: 8, bizId: 'biz-1', operator: 'VIP'),
        _dep('d', hour: 9, bizId: '', operator: 'Ghost'),
      ]);
      expect(ops.map((o) => o.id).toList(), ['biz-1', 'biz-2']);
      expect(ops.map((o) => o.name).toList(), ['VIP', 'STC']);
    });

    test('falls back to the route name when an operator has no name', () {
      final ops = rideOperatorsOf([
        _dep('a', hour: 6, bizId: 'biz-9', operator: null),
      ]);
      expect(ops.single.name, 'Accra - Kumasi');
    });
  });

  group('RideRecentSearch', () {
    test('json round-trips and drops empty ends', () {
      const s = RideRecentSearch(from: 'Accra', to: null);
      final back = RideRecentSearch.fromJson(s.toJson());
      expect(back.from, 'Accra');
      expect(back.to, isNull);
      expect(const RideRecentSearch(from: '', to: '').isEmpty, isTrue);
    });
  });

  group('RideRecentSearches (per account)', () {
    setUp(() => SharedPreferences.setMockInitialValues(const {}));

    test(
      'records intentional searches, newest first, deduped and capped',
      () async {
        final r = RideRecentSearches('AZM-A');
        for (var i = 0; i < RideRecentSearches.maxRecents + 2; i++) {
          await r.record(RideRecentSearch(from: 'T$i', to: 'Kumasi'));
        }
        // Re-record an existing road: it moves to the front, no duplicate.
        await r.record(const RideRecentSearch(from: 'T3', to: 'Kumasi'));
        expect(r.state.length, RideRecentSearches.maxRecents);
        expect(r.state.first, const RideRecentSearch(from: 'T3', to: 'Kumasi'));
        expect(
          r.state
              .where(
                (s) => s == const RideRecentSearch(from: 'T3', to: 'Kumasi'),
              )
              .length,
          1,
        );
      },
    );

    test('an empty search is never kept', () async {
      final r = RideRecentSearches('AZM-A');
      await r.record(const RideRecentSearch());
      await r.record(const RideRecentSearch(from: '', to: ''));
      expect(r.state, isEmpty);
    });

    test('an anonymous (null scope) session keeps nothing', () async {
      final r = RideRecentSearches(null);
      await r.record(const RideRecentSearch(from: 'Accra', to: 'Kumasi'));
      expect(r.state, isEmpty);
      await r.clear(); // safe without a scope
      expect(r.state, isEmpty);
    });

    test('one account cannot see another account\'s roads', () async {
      final a = RideRecentSearches('AZM-A');
      await a.record(const RideRecentSearch(from: 'Accra', to: 'Tamale'));
      // A fresh notifier for a different account loads nothing of A's.
      final b = RideRecentSearches('AZM-B');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(b.state, isEmpty);
      // A fresh notifier for the SAME account reloads A's roads from disk.
      final a2 = RideRecentSearches('AZM-A');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(a2.state, [const RideRecentSearch(from: 'Accra', to: 'Tamale')]);
    });

    test('clear forgets the account\'s roads on disk', () async {
      final a = RideRecentSearches('AZM-A');
      await a.record(const RideRecentSearch(from: 'Accra', to: 'Kumasi'));
      await a.clear();
      expect(a.state, isEmpty);
      final a2 = RideRecentSearches('AZM-A');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(a2.state, isEmpty);
    });
  });

  group('board', () {
    testWidgets('picks an operator (keeping from/to) and widens again', (
      tester,
    ) async {
      final deps = [
        _dep('a', hour: 6, bizId: 'biz-1', operator: 'VIP Jeoun'),
        _dep('b', hour: 9, bizId: 'biz-2', operator: 'STC'),
      ];
      final (ride, _, _) = await _pump(
        tester,
        departures: deps,
        initialFrom: 'Accra',
        initialTo: 'Kumasi',
      );
      // Any operator by default: the first search carries no business id, and
      // both operators stand in the crate.
      expect(ride.searched.first.businessProfileId, isNull);
      expect(find.byKey(const Key('ride-operator-filter')), findsOneWidget);
      expect(find.byKey(const Key('ride-departure-crate')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ride-operator-biz-2')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Narrowed to one business id, with the route selection preserved.
      expect(ride.searched.last.businessProfileId, 'biz-2');
      expect(ride.searched.last.from, 'Accra');
      expect(ride.searched.last.to, 'Kumasi');
      // Only STC's single departure is left (no crate).
      expect(find.byKey(const Key('ride-departure-b')), findsOneWidget);
      expect(find.byKey(const Key('ride-departure-crate')), findsNothing);
      // Every operator is still offered, so the board can be widened again.
      expect(find.byKey(const Key('ride-operator-biz-1')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ride-operator-all')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Widened: both operators are back on the board.
      expect(find.byKey(const Key('ride-departure-crate')), findsOneWidget);
    });

    testWidgets('no operator filter when the day has one operator', (
      tester,
    ) async {
      await _pump(
        tester,
        departures: [
          _dep('a', hour: 6, bizId: 'biz-1', operator: 'VIP Jeoun'),
          _dep('b', hour: 9, bizId: 'biz-1', operator: 'VIP Jeoun'),
        ],
      );
      expect(find.byKey(const Key('ride-operator-filter')), findsNothing);
    });

    testWidgets('opening a departure records the road; a chip restores it', (
      tester,
    ) async {
      // One departure renders a tappable row directly (no crate to flip).
      final (_, pushed, recents) = await _pump(
        tester,
        departures: [_dep('solo', hour: 6, bizId: 'biz-1', operator: 'VIP')],
        initialFrom: 'Accra',
        initialTo: 'Kumasi',
      );
      expect(find.byKey(const Key('ride-recents')), findsNothing);

      await tester.tap(find.byKey(const Key('ride-departure-solo')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(pushed, ['/marketplace/transit/solo/seats']);
      // The intentional search was recorded for this account. (Chip display
      // while the board is in front is covered by the next two tests; here the
      // board sits behind the pushed seats route.)
      expect(recents.state, [
        const RideRecentSearch(from: 'Accra', to: 'Kumasi'),
      ]);
    });

    testWidgets('a recent chip restores the from/to selection', (tester) async {
      final recents = RideRecentSearches('AZM-TEST');
      final (ride, _, _) = await _pump(
        tester,
        departures: [_dep('solo', hour: 6, bizId: 'biz-1', operator: 'VIP')],
        recents: recents,
      );
      // Seed one road and let the row appear.
      await recents.record(const RideRecentSearch(from: 'Tamale', to: 'Accra'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.byKey(const Key('ride-recent-0')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(ride.searched.last.from, 'Tamale');
      expect(ride.searched.last.to, 'Accra');
    });

    testWidgets('clear empties the recent-roads row', (tester) async {
      final recents = RideRecentSearches('AZM-TEST');
      await _pump(
        tester,
        departures: [_dep('solo', hour: 6, bizId: 'biz-1', operator: 'VIP')],
        recents: recents,
      );
      await recents.record(const RideRecentSearch(from: 'Accra', to: 'Kumasi'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('ride-recents')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ride-recents-clear')));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('ride-recents')), findsNothing);
    });
  });
}
