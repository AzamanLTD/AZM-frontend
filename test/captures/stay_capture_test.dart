// =============================================================================
// STAY — phone-size screenshots of the guest's stay page and the hotel's
// building on its store page.
//
// Not a golden comparison: these render the real widgets with a realistic
// hotel (a couple in room 204, paid in cedis, on their check-in day; a
// three-floor building with a closed room and a room with no rate) so a pull
// request can show what they look like. They only run when AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/stay_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/stay/.
// =============================================================================

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/hotel/hotel_experience.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/storefront_hotel_stay.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';
import 'package:azaman/models/room_bill_models.dart';
import 'package:azaman/services/room_bill_service.dart';
import 'package:azaman/models/stay_request_models.dart';
import 'package:azaman/services/stay_request_service.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';

import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

Map<String, dynamic> _room(
  String id,
  String number,
  String type,
  int floor, {
  String? ghs,
  String status = 'AVAILABLE',
}) => {
  'id': id,
  'businessProfileId': 'bp-h',
  'roomNumber': number,
  'roomType': type,
  'floor': floor,
  'capacity': 2,
  'bedConfig': 'King bed',
  'status': status,
  'basePriceUsdc': 0,
  'priceGhs': ?ghs,
  'amenities': const ['Wi-Fi', 'Air conditioning', 'Pool', 'Breakfast'],
  'imageUrls': const [],
};

class _Client extends ApiClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    return http.Response(
      jsonEncode({
        'success': true,
        'data': {
          'business': {
            'id': 'bp-h',
            'bizId': 'BIZ-H',
            'businessName': 'Labadi Beach Hotel',
            'category': 'HOSPITALITY',
          },
          'hotelRooms': [
            _room('1', '101', 'STANDARD', 1, ghs: '450.00'),
            _room('2', '102', 'STANDARD', 1, ghs: '450.00'),
            _room('3', '103', 'STANDARD', 1, status: 'MAINTENANCE'),
            _room('4', '201', 'DELUXE_KING', 2, ghs: '900.00'),
            _room('5', '204', 'DELUXE_KING', 2, ghs: '900.00'),
            _room('6', '205', 'DELUXE_KING', 2),
            _room('7', '301', 'FAMILY_SUITE', 3, ghs: '1450.50'),
          ],
        },
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

// The couple's room bill on Saturday: the nights (paid at the hotel), dinner
// to the room, the minibar, and lunch at the restaurant charged to the room.
class _RoomBills extends RoomBillService {
  _RoomBills() : super(ApiClient());

  @override
  Future<RoomBill> bill(String reservationId) async => RoomBill.fromJson({
    'enabled': true,
    'status': 'OPEN',
    'tabId': 'tab-9',
    'label': 'Room 204',
    'settled': false,
    'host': {'id': 1, 'username': 'Ama'},
    'companions': [
      {'id': 2, 'username': 'Kofi'},
    ],
    'items': [
      {
        'id': 'l2',
        'name': 'Jollof with chicken',
        'quantity': 2,
        'lineTotalGhs': '170.00',
        'orderedBy': {'id': 2, 'username': 'Kofi'},
      },
      {
        'id': 'l3',
        'name': 'Minibar',
        'quantity': 1,
        'lineTotalGhs': '45.00',
        'orderedBy': null,
      },
      {
        'id': 'l4',
        'name': 'Lunch at the Pool Bar',
        'quantity': 1,
        'lineTotalGhs': '96.50',
        'orderedBy': null,
      },
    ],
    'totals': {
      'subtotalGhs': '311.50',
      'taxTotalGhs': '0.00',
      'totalGhs': '311.50',
    },
    'viewer': {
      'role': 'HOST',
      'canAddCompanion': true,
      'canOrder': true,
      'canPay': false,
    },
  });
}

/// What the couple asked for, and the hotel's late checkout.
class _Requests extends StayRequestService {
  _Requests() : super(ApiClient());

  @override
  Future<List<StayRequest>> requests(String reservationId) async => [
    StayRequest.fromJson(const {
      'id': 'q2',
      'kind': 'MAINTENANCE',
      'label': 'Something needs fixing',
      'note': 'The shower tap drips',
      'statusLabel': 'On the way',
      'done': false,
    }),
    StayRequest.fromJson(const {
      'id': 'q1',
      'kind': 'TOWELS',
      'label': 'Fresh towels',
      'statusLabel': 'Done',
      'done': true,
    }),
  ];

  @override
  Future<StayExtras> extras(String reservationId) async =>
      StayExtras.fromJson(const {
        'role': 'HOST',
        'charging': true,
        'extend': {'possible': true, 'maxNights': 14},
        'lateCheckout': {
          'priceGhs': '150.00',
          'until': '14:00',
          'taken': null,
          'possible': true,
        },
        'earlyCheckIn': {
          'priceGhs': '100.00',
          'from': '10:00',
          'taken': null,
          'possible': true,
        },
      });

  @override
  Future<ExtensionQuote> quoteExtension(
    String reservationId,
    int nights,
  ) async => ExtensionQuote.fromJson({
    'nights': nights,
    'from': DateTime.utc(2026, 12, 13, 11).toIso8601String(),
    'to': DateTime.utc(2026, 12, 13 + nights, 11).toIso8601String(),
    'totalGhs': nights == 1 ? '520.00' : '${520 + (nights - 1) * 450}.00',
    'available': true,
  });
}

ReservationSummary _stay({String status = 'CONFIRMED'}) =>
    ReservationSummary.fromJson({
      'id': 'res-1',
      'reservationRef': 'RES-7Q2K',
      'status': status,
      'startDatetime': DateTime(2026, 12, 11, 14).toUtc().toIso8601String(),
      'endDatetime': DateTime(2026, 12, 13, 11).toUtc().toIso8601String(),
      'partySize': 2,
      'currency': 'GHS',
      'amountGhs': '1800.00',
      'amountUsdc': '0',
      'businessProfile': {
        'businessName': 'Labadi Beach Hotel',
        'bizId': 'BIZ-H',
        'category': 'HOSPITALITY',
      },
      'room': {
        'id': 'room-204',
        'roomNumber': '204',
        'roomType': 'DELUXE_KING',
        'floor': 2,
      },
      // Checked in: the stay's price has been paid to the hotel.
      'escrow': {
        'status': status == 'CHECKED_IN' ? 'SETTLED' : 'FUNDED',
        'amountGhs': '1800.00',
        'feeGhs': '18.00',
      },
      'metadata': {
        'stayTerms': {'lateCancelHours': 48, 'lateCancelBps': 2000},
      },
    });

Future<void> _fonts() async {
  await loadGoldenFonts();
  for (final (family, path) in const [
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsSolid',
      'test/goldens/fonts/hugeicons-solid.ttf',
    ),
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
}

Future<void> _shot(
  WidgetTester tester, {
  required bool dark,
  required String shot,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  tester.view
    ..physicalSize = const Size(390, 844) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.runAsync(_fonts);
  final theme = ThemeProvider();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );

  final Widget body = switch (shot) {
    'your_stay' || 'room_bill' || 'stay_requests' || 'stay_extend' =>
      YourStayScreen(reservationId: 'res-1', now: DateTime(2026, 12, 11, 9)),
    _ => Builder(
      builder: (context) {
        final lower = homeLowerColors(theme);
        return Scaffold(
          backgroundColor: homeLowerFill(
            theme.colors.isDark,
            theme.cardVariant,
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: StorefrontHotelStay(
                bizId: 'BIZ-H',
                colors: lower,
                onBook: () {},
                onBookRoom: (_) {},
              ),
            ),
          ),
        );
      },
    ),
  };

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => theme),
        myReservationsProvider.overrideWith(
          (ref) async => [
            _stay(
              status:
                  ['room_bill', 'stay_requests', 'stay_extend'].contains(shot)
                  ? 'CHECKED_IN'
                  : 'CONFIRMED',
            ),
          ],
        ),
        roomBillServiceProvider.overrideWithValue(_RoomBills()),
        stayRequestServiceProvider.overrideWithValue(_Requests()),
        hotelMarketplaceServiceProvider.overrideWithValue(
          HotelMarketplaceService(apiClient: _Client()),
        ),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: kGoldenFontFamily, useMaterial3: true),
          home: body,
        ),
      ),
    ),
  );
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  if (shot == 'room_bill') {
    await tester.ensureVisible(find.byKey(const Key('room-bill')));
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (shot == 'stay_requests') {
    await tester.ensureVisible(find.byKey(const Key('stay-extras')));
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (shot == 'stay_extend') {
    await tester.ensureVisible(find.byKey(const Key('stay-extras')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(find.byKey(const Key('stay-extend-action')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
  if (shot == 'building') {
    await tester.ensureVisible(find.text('Pick your room'));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/stay/${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  );
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final shot in [
    'your_stay',
    'room_bill',
    'stay_requests',
    'stay_extend',
    'building',
  ]) {
    for (final dark in [false, true]) {
      testWidgets(
        'Stay, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _shot(tester, dark: dark, shot: shot),
        skip: !_capture,
      );
    }
  }
}
