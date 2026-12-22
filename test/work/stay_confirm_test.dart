// Work mode, Stay: the front desk confirms a pending booking.
// PATCH /reservations/:id/confirm, as the business portal does.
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
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/stay/stay_confirm.dart';
import 'package:azaman/work/stay/work_stay_tab.dart';
import 'package:azaman/work/work_ui.dart';

final _today = DateTime(2026, 12, 22);

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// The hotel's server: what it holds, and every request it was sent.
class _Hotel {
  _Hotel(this.statuses);

  /// Arrivals today, by id, in order.
  final Map<String, String> statuses;
  final requests = <http.Request>[];

  /// Answers a confirm in place of the default, which records it.
  FutureOr<http.Response> Function(String id)? onConfirm;

  List<http.Request> get confirms =>
      requests.where((r) => r.method == 'PATCH').toList();
  int get reads => requests.where((r) => r.method == 'GET').length;

  http.Response record(String id) {
    statuses[id] = 'CONFIRMED';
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
        final id = confirm.group(1)!;
        return await (onConfirm ?? record)(id);
      }
      if (req.method == 'GET' &&
          req.url.path.endsWith('/business-os/hotel/front-desk')) {
        return _json(200, {
          'success': true,
          'overview': {
            'arrivalList': [
              for (final e in statuses.entries)
                {
                  'id': e.key,
                  'status': e.value,
                  'reservationRef': 'RES-${e.key.toUpperCase()}',
                  'customer': {'username': 'guest.${e.key}'},
                  'startDatetime': '2026-12-22T14:00:00.000',
                  'endDatetime': '2026-12-24T11:00:00.000',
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

  group('the call', () {
    test('confirms on the portal route, for the selected business', () async {
      final hotel = _Hotel({'p1': 'PENDING'});
      final scope = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(hotel.api)],
      );
      addTearDown(scope.dispose);
      scope.read(activeWorkplaceProvider.notifier).state = 'hotel-b';
      await scope.read(stayConfirmServiceProvider).confirm('p1');

      final sent = hotel.confirms.single;
      expect(sent.url.path, endsWith('/reservations/p1/confirm'));
      expect(sent.headers['x-azaman-business'], 'hotel-b');
      // Without a body the server has no req.body to read and answers 500.
      expect(jsonDecode(sent.body), isEmpty);
      expect(sent.body, '{}');
    });

    test('a change of workplace changes the business named', () async {
      final hotel = _Hotel({'p1': 'PENDING', 'p2': 'PENDING'});
      final scope = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(hotel.api)],
      );
      addTearDown(scope.dispose);
      await scope.read(stayConfirmServiceProvider).confirm('p1');
      scope.read(activeWorkplaceProvider.notifier).state = 'hotel-c';
      await scope.read(stayConfirmServiceProvider).confirm('p2');

      expect(hotel.confirms.map((r) => r.headers['x-azaman-business']), [
        null,
        'hotel-c',
      ]);
    });

    test('only this stay, recorded as confirmed, counts as success', () async {
      final hotel = _Hotel({'p1': 'PENDING'});
      final service = StayConfirmService(hotel.api);
      for (final body in <Object>[
        {'success': true},
        {
          'success': true,
          'reservation': {'id': 'p1', 'status': 'PENDING'},
        },
        {
          'success': true,
          'reservation': {'id': 'other', 'status': 'CONFIRMED'},
        },
        {
          'success': false,
          'reservation': {'id': 'p1', 'status': 'CONFIRMED'},
        },
      ]) {
        hotel.onConfirm = (_) => _json(200, body);
        await expectLater(service.confirm('p1'), throwsFormatException);
      }
    });
  });

  test('only a pending stay can be confirmed', () {
    bool offered(String status) =>
        stayNeedsConfirming(FrontDeskStay(id: 'x', status: status));
    expect(offered('PENDING'), isTrue);
    for (final status in [
      'CONFIRMED',
      'CHECKED_IN',
      'CHECKED_OUT',
      'CANCELLED_CUSTOMER',
      'CANCELLED_BUSINESS',
      'NO_SHOW',
      '',
    ]) {
      expect(offered(status), isFalse, reason: status);
    }
  });

  group('the desk', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> pump(
      WidgetTester tester,
      _Hotel hotel, {
      Set<String> rights = const {'hotel.front_desk.manage'},
    }) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => ThemeProvider()),
            apiClientProvider.overrideWithValue(hotel.api),
            activeWorkplaceProvider.overrideWith((ref) => 'hotel-b'),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: WorkStaySection(
                  inShell: true,
                  demo: false,
                  access: _access(rights),
                  tone: WorkTone.of(null),
                  clock: () => _today,
                ),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    const send = Key('stay-confirm-send');
    const error = Key('stay-confirm-error');
    Future<void> open(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await settle(tester);
      expect(find.byKey(send), findsOneWidget);
    }

    testWidgets('a pending arrival is confirmed, then can be checked in', (
      tester,
    ) async {
      final hotel = _Hotel({'p1': 'PENDING'});
      final answer = Completer<void>();
      hotel.onConfirm = (id) async {
        await answer.future;
        return hotel.record(id);
      };
      await pump(tester, hotel);
      expect(find.text('Awaiting confirmation'), findsOneWidget);
      expect(find.byKey(const ValueKey('arrival-checkin-p1')), findsNothing);
      expect(find.byKey(const ValueKey('arrivals-open-desk')), findsOneWidget);

      await open(tester, 'arrival-confirm-p1');
      expect(find.text('RES-P1'), findsOneWidget);
      expect(hotel.confirms, isEmpty);

      await tester.tap(find.byKey(send));
      await settle(tester);
      // Waiting: nothing is claimed, a second tap or a tap outside does nothing.
      expect(find.text('Confirming\u2026'), findsOneWidget);
      expect(find.textContaining('is confirmed'), findsNothing);
      await tester.tap(find.byKey(send));
      await tester.tapAt(const Offset(195, 10));
      await settle(tester);
      expect(find.byKey(send), findsOneWidget);
      expect(hotel.confirms, hasLength(1));

      answer.complete();
      await settle(tester);
      expect(find.byKey(send), findsNothing);
      expect(
        find.text('The booking for guest.p1 is confirmed.'),
        findsOneWidget,
      );
      expect(find.text('Awaiting confirmation'), findsNothing);
      expect(find.byKey(const ValueKey('arrival-checkin-p1')), findsOneWidget);
      expect(
        hotel.requests.map((r) => r.headers['x-azaman-business']).toSet(),
        {'hotel-b'},
      );
    });

    testWidgets(
      'a pending arrival further down the list opens the same sheet',
      (tester) async {
        final hotel = _Hotel({'c1': 'CONFIRMED', 'p2': 'PENDING'});
        await pump(tester, hotel);
        expect(find.byKey(const ValueKey('arrival-confirm-c1')), findsNothing);
        await open(tester, 'arrival-p2');
        await tester.tap(find.byKey(send));
        await settle(tester);
        expect(
          hotel.confirms.single.url.path,
          endsWith('/reservations/p2/confirm'),
        );
        expect(find.text('Awaiting confirmation'), findsNothing);
      },
    );

    testWidgets('Not yet sends nothing', (tester) async {
      final hotel = _Hotel({'p1': 'PENDING'});
      await pump(tester, hotel);
      await open(tester, 'arrival-confirm-p1');
      await tester.tap(find.byKey(const Key('stay-confirm-cancel')));
      await settle(tester);
      expect(find.byKey(send), findsNothing);
      expect(hotel.confirms, isEmpty);
      expect(find.text('Awaiting confirmation'), findsOneWidget);
    });

    testWidgets('a booking that already changed closes and reads the desk', (
      tester,
    ) async {
      final hotel = _Hotel({'p1': 'PENDING'});
      hotel.onConfirm = (id) {
        hotel.statuses.remove(id);
        return _json(409, {
          'success': false,
          'message': 'Reservation is already CANCELLED_CUSTOMER.',
        });
      };
      await pump(tester, hotel);
      final before = hotel.reads;
      await open(tester, 'arrival-confirm-p1');
      await tester.tap(find.byKey(send));
      await settle(tester);
      expect(find.byKey(send), findsNothing);
      expect(find.textContaining('had already changed'), findsOneWidget);
      expect(find.textContaining('CANCELLED_CUSTOMER'), findsNothing);
      expect(hotel.reads, greaterThan(before));
      expect(find.text('No arrivals left today'), findsOneWidget);
    });

    testWidgets('a refused right is said and the booking stays pending', (
      tester,
    ) async {
      final hotel = _Hotel({'p1': 'PENDING'});
      hotel.onConfirm = (_) => _json(403, {
        'success': false,
        'code': 'NOT_PERMITTED',
        'message': 'You do not have permission.',
      });
      await pump(tester, hotel);
      await open(tester, 'arrival-confirm-p1');
      await tester.tap(find.byKey(send));
      await settle(tester);
      expect(
        tester.widget<Text>(find.byKey(error)).data,
        contains('Ask your manager'),
      );
      await tester.tap(find.byKey(const Key('stay-confirm-cancel')));
      await settle(tester);
      expect(find.text('Awaiting confirmation'), findsOneWidget);
    });

    testWidgets('a lost answer claims nothing, and closing shows the truth', (
      tester,
    ) async {
      final hotel = _Hotel({'p1': 'PENDING'});
      hotel.onConfirm = (id) {
        hotel.record(id);
        throw http.ClientException('connection closed');
      };
      await pump(tester, hotel);
      await open(tester, 'arrival-confirm-p1');
      await tester.tap(find.byKey(send));
      await settle(tester);
      expect(
        tester.widget<Text>(find.byKey(error)).data,
        contains('could not tell'),
      );
      expect(find.text('Confirm booking'), findsWidgets);
      await tester.tap(find.byKey(const Key('stay-confirm-cancel')));
      await settle(tester);
      expect(find.byKey(const ValueKey('arrival-checkin-p1')), findsOneWidget);
    });

    testWidgets('housekeeping alone sees no booking to confirm', (
      tester,
    ) async {
      final hotel = _Hotel({'p1': 'PENDING'});
      await pump(tester, hotel, rights: {'hotel.housekeeping.manage'});
      expect(find.byKey(const ValueKey('arrival-confirm-p1')), findsNothing);
      expect(
        hotel.requests.where((r) => r.url.path.endsWith('/front-desk')),
        isEmpty,
      );
    });
  });
}
