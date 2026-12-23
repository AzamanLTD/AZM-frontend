// The full front desk confirms a pending booking, today's or tomorrow's, for
// the hotel whose guests it lists. The sheet and its call are covered by
// test/work/stay_confirm_test.dart; this is the desk around them.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/work/stay/stay_confirm.dart';

const _today = '2026-12-22';
const _tomorrow = '2026-12-23';

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// The hotel's server: arrivals by day, and every request it was sent.
class _Hotel {
  _Hotel({
    Map<String, String> today = const {},
    Map<String, String> tomorrow = const {},
  }) : days = {
         _today: {...today},
         _tomorrow: {...tomorrow},
       };

  final Map<String, Map<String, String>> days;
  final requests = <http.Request>[];

  /// Answers a confirm in place of the default, which records it.
  FutureOr<http.Response> Function(String id)? onConfirm;

  List<http.Request> get confirms =>
      requests.where((r) => r.method == 'PATCH').toList();
  int reads(String day) =>
      requests.where((r) => r.url.queryParameters['date'] == day).length;
  Set<String?> get businesses =>
      requests.map((r) => r.headers['x-azaman-business']).toSet();

  http.Response record(String id) {
    for (final day in days.values) {
      if (day.containsKey(id)) day[id] = 'CONFIRMED';
    }
    return _json(200, {
      'success': true,
      'reservation': {'id': id, 'status': 'CONFIRMED'},
    });
  }

  late final api = ApiClient(
    client: MockClient((req) async {
      requests.add(req);
      final confirm = RegExp(
        r'/reservations/([^/]+)/confirm$',
      ).firstMatch(req.url.path);
      if (req.method == 'PATCH' && confirm != null) {
        return await (onConfirm ?? record)(confirm.group(1)!);
      }
      if (req.method == 'GET' &&
          req.url.path.endsWith('/business-os/hotel/front-desk')) {
        final day = req.url.queryParameters['date']!;
        return _json(200, {
          'success': true,
          'overview': {
            'arrivalList': [
              for (final e in days[day]!.entries)
                {
                  'id': e.key,
                  'status': e.value,
                  'reservationRef': 'RES-${e.key.toUpperCase()}',
                  'customer': {'username': 'guest.${e.key}'},
                  'startDatetime': '${day}T14:00:00.000',
                  'endDatetime': '2026-12-25T11:00:00.000',
                  'partySize': 2,
                  'room': {
                    'id': 'room-${e.key}',
                    'roomNumber': '305',
                    'status': 'AVAILABLE',
                  },
                },
            ],
            'departureList': <Object>[],
            'inHouseList': <Object>[],
            'availableRooms': 1,
          },
        });
      }
      return _json(404, {'success': false, 'message': 'Not found.'});
    }),
  );
}

StaffAccess _access(Set<String> rights) => StaffAccess(
  business: BusinessProfile.fromJson({
    'id': 'hotel-b',
    'bizId': 'AZB-STAY02',
    'businessName': 'Test Hotel',
    'category': 'HOSPITALITY',
  }),
  permissions: rights,
);

Finder _confirmPill(String id) => find.byKey(ValueKey('stay-confirm-$id'));
Finder _checkInPill(String id) => find.byKey(ValueKey('stay-checkin-$id'));
const _send = Key('stay-confirm-send');
const _notYet = Key('stay-confirm-cancel');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.tap(target);
    await settle(tester);
  }

  final desk = FrontDeskScreen(today: DateTime(2026, 12, 22));

  Future<void> pump(
    WidgetTester tester,
    _Hotel hotel, {
    FutureOr<StaffAccess?> Function()? access,
    Widget? home,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(hotel.api),
          activeWorkplaceProvider.overrideWith((ref) => 'hotel-b'),
          myWorkplacesProvider.overrideWith((ref) async => const []),
          staffAccessProvider.overrideWith(
            (ref) async => access == null
                ? _access({'hotel.front_desk.manage'})
                : await access(),
          ),
        ],
        child: MaterialApp(home: home ?? desk),
      ),
    );
    await settle(tester);
  }

  testWidgets('a pending arrival is confirmed for the selected workplace', (
    tester,
  ) async {
    final hotel = _Hotel(today: {'p1': 'PENDING', 'c1': 'CONFIRMED'});
    final answer = Completer<void>();
    hotel.onConfirm = (id) async {
      await answer.future;
      return hotel.record(id);
    };
    await pump(tester, hotel);
    expect(find.text('Not confirmed yet'), findsOneWidget);
    expect(_confirmPill('c1'), findsNothing);
    expect(_checkInPill('p1'), findsNothing);
    expect(find.textContaining('Decline'), findsNothing);

    await tap(tester, _confirmPill('p1'));
    expect(find.text('RES-P1'), findsOneWidget);
    expect(hotel.confirms, isEmpty);
    final before = hotel.reads(_today);

    await tap(tester, find.byKey(_send));
    // The server has not answered: nothing is claimed and nothing is reread.
    expect(find.textContaining('is confirmed'), findsNothing);
    expect(hotel.reads(_today), before);

    answer.complete();
    await settle(tester);
    expect(
      hotel.confirms.single.url.path,
      endsWith('/reservations/p1/confirm'),
    );
    expect(hotel.businesses, {'hotel-b'});
    expect(hotel.reads(_today), greaterThan(before));
    expect(find.text('The booking for guest.p1 is confirmed.'), findsOneWidget);
    expect(find.text('Not confirmed yet'), findsNothing);
    expect(_confirmPill('p1'), findsNothing);
    expect(_checkInPill('p1'), findsOneWidget);
  });

  testWidgets('a booking for tomorrow is confirmed and tomorrow is reread', (
    tester,
  ) async {
    final hotel = _Hotel(tomorrow: {'p2': 'PENDING'});
    await pump(tester, hotel);
    expect(_confirmPill('p2'), findsNothing);

    await tap(tester, find.byKey(const ValueKey('front-desk-tomorrow')));
    expect(find.text('Arriving tomorrow'), findsOneWidget);
    final before = hotel.reads(_tomorrow);
    await tap(tester, _confirmPill('p2'));
    await tap(tester, find.byKey(_send));

    expect(
      hotel.confirms.single.url.path,
      endsWith('/reservations/p2/confirm'),
    );
    expect(hotel.reads(_tomorrow), greaterThan(before));
    expect(find.text('Arriving tomorrow'), findsOneWidget);
    expect(find.text('Not confirmed yet'), findsNothing);
  });

  testWidgets('Not yet sends nothing but still rereads the desk', (
    tester,
  ) async {
    final hotel = _Hotel(today: {'p1': 'PENDING'});
    await pump(tester, hotel);
    await tap(tester, _confirmPill('p1'));
    final before = hotel.reads(_today);
    // The guest cancels while the sheet is open.
    hotel.days[_today]!.clear();
    await tap(tester, find.byKey(_notYet));
    expect(hotel.confirms, isEmpty);
    expect(hotel.reads(_today), greaterThan(before));
    expect(find.text('Nobody is due.'), findsOneWidget);
  });

  testWidgets('a lost answer claims nothing, and closing shows the truth', (
    tester,
  ) async {
    final hotel = _Hotel(today: {'p1': 'PENDING'});
    hotel.onConfirm = (id) {
      hotel.record(id);
      throw http.ClientException('connection closed');
    };
    await pump(tester, hotel);
    await tap(tester, _confirmPill('p1'));
    await tap(tester, find.byKey(_send));
    expect(find.byKey(const Key('stay-confirm-error')), findsOneWidget);
    expect(find.textContaining('is confirmed'), findsNothing);
    await tap(tester, find.byKey(_notYet));
    expect(_confirmPill('p1'), findsNothing);
    expect(_checkInPill('p1'), findsOneWidget);
  });

  group('the right to confirm', () {
    for (final right in ['reservations.manage', 'hotel.front_desk.manage']) {
      testWidgets('$right offers it', (tester) async {
        await pump(
          tester,
          _Hotel(today: {'p1': 'PENDING'}),
          access: () => _access({right}),
        );
        expect(_confirmPill('p1'), findsOneWidget);
      });
    }

    testWidgets('someone who may only see guests is not offered it', (
      tester,
    ) async {
      await pump(
        tester,
        _Hotel(today: {'p1': 'PENDING'}),
        access: () => _access({'hotel.guests.view', 'reservations.view'}),
      );
      expect(find.text('Not confirmed yet'), findsOneWidget);
      expect(_confirmPill('p1'), findsNothing);
    });

    testWidgets('unknown rights offer nothing, and a refresh asks again', (
      tester,
    ) async {
      var offline = true;
      await pump(
        tester,
        _Hotel(today: {'p1': 'PENDING'}),
        access: () => offline
            ? throw StateError('offline')
            : _access({'hotel.front_desk.manage'}),
      );
      expect(find.text('Not confirmed yet'), findsOneWidget);
      expect(_confirmPill('p1'), findsNothing);

      offline = false;
      unawaited(
        tester
            .widget<AzPullToRefresh>(find.byType(AzPullToRefresh))
            .onRefresh(),
      );
      await settle(tester);
      expect(_confirmPill('p1'), findsOneWidget);
    });
  });

  group('a desk opened for a named hotel, with another job selected', () {
    Widget owner({required bool confirmBound}) => Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ProviderScope(
              overrides: [
                hotelStaffServiceProvider.overrideWith(
                  (ref) => HotelStaffService(
                    ref.watch(apiClientProvider),
                    workplaceId: 'hotel-own',
                  ),
                ),
                if (confirmBound)
                  stayConfirmServiceProvider.overrideWith(
                    (ref) => StayConfirmService(
                      ref.watch(apiClientProvider),
                      workplaceId: 'hotel-own',
                    ),
                  ),
              ],
              child: desk,
            ),
          ),
        ),
        child: const Text('open desk'),
      ),
    );

    testWidgets('never confirms through the other job', (tester) async {
      final hotel = _Hotel(today: {'p1': 'PENDING'});
      await pump(tester, hotel, home: owner(confirmBound: false));
      await tap(tester, find.text('open desk'));
      expect(find.text('Not confirmed yet'), findsOneWidget);
      expect(_confirmPill('p1'), findsNothing);
      expect(hotel.businesses, {'hotel-own'});
    });

    testWidgets('confirms at that hotel once the call is bound to it', (
      tester,
    ) async {
      final hotel = _Hotel(today: {'p1': 'PENDING'});
      await pump(
        tester,
        hotel,
        // An owner has no staff rights record.
        access: () => null,
        home: owner(confirmBound: true),
      );
      await tap(tester, find.text('open desk'));
      await tap(tester, _confirmPill('p1'));
      await tap(tester, find.byKey(_send));
      expect(hotel.confirms, hasLength(1));
      expect(hotel.businesses, {'hotel-own'});
      expect(_checkInPill('p1'), findsOneWidget);
    });
  });
}
