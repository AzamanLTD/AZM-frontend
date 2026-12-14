// Hotel rooms and the stay quote on one room type (backend #447):
//   1. Rooms parse priceGhs / weekendPriceGhs (exact 2dp or unknown); the
//      quote parses its roomType and each room's roomType and totalGhs.
//   2. The quote is asked for the room type (encoded); the cache key keeps
//      it apart from the all-rooms quote.
//   3. Opened on a room type, the booking screen quotes that type, greys the
//      others and books the room picked by its id.
//   4. 400 ROOM_TYPE_UNKNOWN / ROOM_TYPE_INVALID read as plain sentences and
//      "Show all rooms" quotes every room again.
//   5. The store page leads with a cedi rate once the backend sends one, and
//      a room-type card opens booking on that type.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/hotel_booking_screen.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/marketplace/stay_date_ribbon.dart';

Map<String, dynamic> _roomJson(
  String n,
  String type, {
  Object? priceGhs,
  bool omitGhs = false,
}) => {
  'id': 'room-$n',
  'businessProfileId': 'bp-h',
  'roomNumber': n,
  'roomType': type,
  'floor': 1,
  'capacity': 2,
  'status': 'AVAILABLE',
  'basePriceUsdc': 80,
  'weekendPriceUsdc': null,
  if (!omitGhs) 'priceGhs': priceGhs,
  if (!omitGhs) 'weekendPriceGhs': null,
  'amenities': const [],
  'imageUrls': const [],
};

class _Hotel extends HotelMarketplaceService {
  _Hotel({this.failCode});

  /// When set, a quote for a room type fails with this 400 code.
  final String? failCode;
  final quotedTypes = <String?>[];
  final reserved = <String>[];

  @override
  Future<HotelBusinessDetail> fetchHotel(String bizId) async =>
      HotelBusinessDetail(
        business: BusinessProfile.fromJson({
          'id': 'bp-h',
          'bizId': bizId,
          'businessName': 'Labadi Beach Hotel',
          'category': 'HOSPITALITY',
        }),
        rooms: [
          HotelRoom.fromJson(_roomJson('101', 'DELUXE')),
          HotelRoom.fromJson(_roomJson('102', 'STANDARD')),
        ],
      );

  @override
  Future<StayQuote> stayQuote({
    required String bizId,
    required DateTime checkIn,
    required DateTime checkOut,
    required int guests,
    String? roomType,
  }) async {
    quotedTypes.add(roomType);
    if (roomType != null && failCode != null) {
      throw ApiException(message: 'refused', statusCode: 400, code: failCode);
    }
    final nights = checkOut.difference(checkIn).inDays;
    return StayQuote.fromJson({
      'nights': nights,
      'guests': guests,
      'payAt': 'HOTEL',
      'roomType': roomType,
      'rooms': [
        if (roomType == null || roomType == 'DELUXE')
          {
            'roomId': 'room-101',
            'roomType': 'DELUXE',
            'bookable': true,
            'totalUsdc': 90 * nights,
            'totalGhs': null,
            'capacity': 2,
          },
        if (roomType == null || roomType == 'STANDARD')
          {
            'roomId': 'room-102',
            'roomType': 'STANDARD',
            'bookable': true,
            'totalUsdc': 70 * nights,
            'totalGhs': null,
            'capacity': 2,
          },
      ],
    });
  }

  @override
  Future<Map<String, dynamic>> reserve({
    required String bizId,
    required String roomId,
    required DateTime checkIn,
    required DateTime checkOut,
    int partySize = 1,
    String? operationType,
    FinancialOperationRef? ref,
    bool payWithWallet = false,
    double? expectedTotalUsdc,
    String? expectedTotalGhs,
    Map<String, int>? expectedTerms,
    Map<String, String>? secondFactor,
  }) async {
    reserved.add(roomId);
    return {
      'id': 'res-1',
      'reservationRef': 'RES-7Q2K',
      'amountUsdc': '90',
      'status': 'PENDING',
    };
  }
}

class _UrlClient extends ApiClient {
  final urls = <String>[];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    urls.add(endpoint);
    return http.Response(
      jsonEncode({'success': true, 'nights': 1, 'guests': 1, 'rooms': []}),
      200,
    );
  }
}

Future<void> _frames(WidgetTester tester, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _pumpBooking(
  WidgetTester tester,
  _Hotel svc, {
  String? roomType,
}) async {
  await tester.binding.setSurfaceSize(const Size(430, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) =>
            HotelBookingScreen(bizId: 'BIZ-H', roomType: roomType),
      ),
      GoRoute(
        path: '/bookings',
        builder: (_, _) => const Scaffold(body: Text('bookings')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [hotelMarketplaceServiceProvider.overrideWithValue(svc)],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await _frames(tester);
  final day = DateTime.now().add(const Duration(days: 2));
  await tester.tap(
    find
        .descendant(
          of: find.byType(StayDateRibbon),
          matching: find.text('${day.day}'),
        )
        .first,
  );
  await _frames(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
    SharedPreferences.setMockInitialValues({});
    ApiClient.operationAccountOverride = () async => 'acct-test';
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, null);
    ApiClient.operationAccountOverride = null;
  });

  group('parsing', () {
    test('room cedi rates: exact 2dp kept, null/missing/garbage unknown', () {
      final known = HotelRoom.fromJson(
        _roomJson('1', 'DELUXE', priceGhs: '450.00'),
      );
      expect(known.priceGhs, '450.00');
      expect(known.weekendPriceGhs, isNull);
      expect(known.unavailableForStay().priceGhs, '450.00');
      for (final raw in [
        _roomJson('2', 'DELUXE'),
        _roomJson('3', 'DELUXE', omitGhs: true),
        _roomJson('4', 'DELUXE', priceGhs: 450),
        _roomJson('5', 'DELUXE', priceGhs: '450'),
        _roomJson('6', 'DELUXE', priceGhs: ''),
      ]) {
        final room = HotelRoom.fromJson(raw);
        expect(room.priceGhs, isNull, reason: '${raw['priceGhs']}');
        expect(room.weekendPriceGhs, isNull);
        // The USDC rate is untouched and never converted.
        expect(room.basePriceUsdc, 80);
      }
      expect(
        HotelRoom.fromJson({
          ..._roomJson('7', 'DELUXE'),
          'weekendPriceGhs': '520.50',
        }).weekendPriceGhs,
        '520.50',
      );
    });

    test('quote roomType and per-room roomType / totalGhs', () {
      final q = StayQuote.fromJson({
        'nights': 2,
        'guests': 1,
        'roomType': 'DELUXE',
        'rooms': [
          {
            'roomId': 'a',
            'roomType': 'DELUXE',
            'bookable': true,
            'totalUsdc': 180,
            'totalGhs': null,
          },
          {
            'roomId': 'b',
            'roomType': 'DELUXE',
            'bookable': true,
            'totalUsdc': 180,
            'totalGhs': '2700.00',
          },
        ],
      });
      expect(q.roomType, 'DELUXE');
      expect(q.rooms['a']!.roomType, 'DELUXE');
      expect(q.rooms['a']!.totalGhs, isNull);
      expect(q.rooms['b']!.totalGhs, '2700.00');
    });

    test('an older quote (no roomType, no totalGhs) is all rooms', () {
      final q = StayQuote.fromJson({
        'nights': 1,
        'guests': 1,
        'rooms': [
          {'roomId': 'a', 'bookable': true, 'totalUsdc': 90},
        ],
      });
      expect(q.roomType, isNull);
      expect(q.rooms['a']!.roomType, isNull);
      expect(q.rooms['a']!.totalGhs, isNull);
      expect(
        StayQuote.fromJson({
          'roomType': null,
          'rooms': [
            {'roomId': 'a', 'totalGhs': 12.5},
          ],
        }).rooms['a']!.totalGhs,
        isNull,
        reason: 'a number is not the exact cedi contract',
      );
    });
  });

  group('asking for one room type', () {
    test('the quote URL carries roomType, encoded; none when null', () async {
      final client = _UrlClient();
      final svc = HotelMarketplaceService(apiClient: client);
      await svc.stayQuote(
        bizId: 'BIZ-H',
        checkIn: DateTime(2027, 1, 2),
        checkOut: DateTime(2027, 1, 3),
        guests: 2,
        roomType: 'SEA VIEW & SUITE',
      );
      await svc.stayQuote(
        bizId: 'BIZ-H',
        checkIn: DateTime(2027, 1, 2),
        checkOut: DateTime(2027, 1, 3),
        guests: 2,
      );
      expect(
        client.urls.first,
        '/marketplace/business/BIZ-H/stay-quote'
        '?checkIn=2027-01-02&checkOut=2027-01-03&guests=2'
        '&roomType=SEA+VIEW+%26+SUITE',
      );
      expect(client.urls.last, isNot(contains('roomType')));
    });

    test('the cache key keeps the type apart and survives a pipe', () {
      final a = stayQuoteKey(
        'BIZ-H',
        DateTime(2027, 1, 2),
        DateTime(2027, 1, 3),
        2,
      );
      final b = stayQuoteKey(
        'BIZ-H',
        DateTime(2027, 1, 2),
        DateTime(2027, 1, 3),
        2,
        roomType: 'A|B',
      );
      expect(a, 'BIZ-H|2027-01-02|2027-01-03|2');
      expect(b, isNot(a));
      expect(b.split('|'), hasLength(5));
      expect(Uri.decodeComponent(b.split('|')[4]), 'A|B');
    });

    test('ROOM_TYPE_UNKNOWN / ROOM_TYPE_INVALID read plainly', () {
      expect(
        stayQuoteErrorMessage(
          ApiException(
            message: 'x',
            statusCode: 400,
            code: 'ROOM_TYPE_UNKNOWN',
          ),
        ),
        'This hotel has no rooms of that type now. Choose from all rooms.',
      );
      expect(
        stayQuoteErrorMessage(
          ApiException(
            message: 'x',
            statusCode: 400,
            code: 'ROOM_TYPE_INVALID',
          ),
        ),
        'That room type could not be read. Choose from all rooms.',
      );
      expect(
        stayQuoteErrorMessage(
          ApiException(message: 'x', statusCode: 400, code: 'STAY_TOO_LONG'),
        ),
        isNull,
      );
      expect(stayQuoteErrorMessage(StateError('x')), isNull);
      expect(stayQuoteErrorMessage(null), isNull);
    });
  });

  group('booking on a room type', () {
    testWidgets('quotes the type, greys the others, books the picked room', (
      tester,
    ) async {
      final svc = _Hotel();
      await _pumpBooking(tester, svc, roomType: 'DELUXE');

      expect(svc.quotedTypes, ['DELUXE']);
      expect(find.text('Showing Deluxe rooms'), findsOneWidget);
      // The standard room is greyed: not offered for this type.
      expect(find.text('Unavailable'), findsOneWidget);

      await tester.tap(find.text('101'));
      await _frames(tester);
      // The room card above the action makes the sheet taller than the screen.
      await tester.ensureVisible(find.text('Select this room'));
      await tester.pump();
      await tester.tap(find.text('Select this room'));
      await _frames(tester);
      await tester.tap(find.text('Request stay'));
      await _frames(tester, 30);
      expect(svc.reserved, ['room-101']);
    });

    testWidgets('without a type every room is quoted, as before', (
      tester,
    ) async {
      final svc = _Hotel();
      await _pumpBooking(tester, svc);
      expect(svc.quotedTypes, [null]);
      expect(
        find.byKey(const ValueKey('hotel-room-type-filter')),
        findsNothing,
      );
      expect(find.text('Unavailable'), findsNothing);
    });

    for (final code in ['ROOM_TYPE_UNKNOWN', 'ROOM_TYPE_INVALID']) {
      testWidgets('$code says so plainly, then all rooms are offered', (
        tester,
      ) async {
        final svc = _Hotel(failCode: code);
        await _pumpBooking(tester, svc, roomType: 'PENTHOUSE');

        final message = stayQuoteErrorMessage(
          ApiException(message: '', statusCode: 400, code: code),
        )!;
        expect(find.text(message), findsWidgets);
        expect(find.text('Could not price these dates'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('hotel-show-all-rooms')));
        await _frames(tester);
        expect(svc.quotedTypes, ['PENTHOUSE', null]);
        expect(find.text(message), findsNothing);
        expect(find.text('Unavailable'), findsNothing);
      });
    }
  });

  group('store page', () {
    HotelRoom room(String n, String type, {String? ghs, double usdc = 80}) =>
        HotelRoom.fromJson({
          ..._roomJson(n, type, priceGhs: ghs),
          'basePriceUsdc': usdc,
        });

    test('cedi rate leads once the backend sends one; else USDC', () {
      final types = hotelRoomTypes([
        room('1', 'DELUXE', ghs: '900.00', usdc: 60),
        room('2', 'DELUXE', ghs: '750.50', usdc: 50),
        room('3', 'STANDARD', usdc: 40),
      ]);
      final deluxe = types.firstWhere((t) => t.type == 'Deluxe');
      final standard = types.firstWhere((t) => t.type == 'Standard');
      expect(deluxe.fromPriceGhs, '750.50');
      expect(deluxe.priceLabel, 'from ${AzMoney.ghsExact('750.50')} / night');
      expect(standard.fromPriceGhs, isNull);
      expect(standard.priceLabel, 'from 40.00 USDC / night');
      expect(deluxe.roomType, 'DELUXE');
    });

    testWidgets('a room-type card opens booking on that type', (tester) async {
      String? picked;
      var booked = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storefrontHotelRoomsProvider(
              'BIZ-H',
            ).overrideWith((ref) async => [room('1', 'DELUXE')]),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: StorefrontHotelStay(
                  bizId: 'BIZ-H',
                  colors: ThemeProvider.getColors(AzamanTheme.light),
                  onBook: () => booked++,
                  onBookRoomType: (t) => picked = t,
                ),
              ),
            ),
          ),
        ),
      );
      await _frames(tester);
      await tester.tap(find.byKey(const Key('storefront-hotel-type-Deluxe')));
      expect(picked, 'DELUXE');
      expect(booked, 0);
    });
  });
}
