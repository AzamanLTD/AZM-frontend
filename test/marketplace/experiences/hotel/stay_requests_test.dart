// ASK THE HOTEL inside Your stay: towels, a clean, a repair with the guest's
// words; one more night at the hotel's price (a changed price is shown, not
// charged); late checkout and early check-in at the hotel's prices; and the
// front desk conversation. Only the guest who booked adds what costs money.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/hotel/hotel_experience.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/room_bill_models.dart';
import 'package:azaman/models/stay_request_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/room_bill_service.dart';
import 'package:azaman/services/stay_request_service.dart';

const _nb = ' ';

ReservationSummary _stay({String status = 'CHECKED_IN'}) {
  final s = DateTime.utc(2026, 12, 11, 14);
  return ReservationSummary.fromJson({
    'id': 'res-1',
    'reservationRef': 'RES-7Q2K',
    'status': status,
    'startDatetime': s.toIso8601String(),
    'endDatetime': s.add(const Duration(days: 2)).toIso8601String(),
    'partySize': 2,
    'currency': 'GHS',
    'amountGhs': '900.00',
    'amountUsdc': '0',
    'businessProfile': {
      'businessName': 'Labadi Beach Hotel',
      'bizId': 'BIZ-H',
      'category': 'HOSPITALITY',
    },
    'room': {'id': 'room-204', 'roomNumber': '204', 'floor': 2},
  });
}

Map<String, dynamic> _extras({
  String role = 'HOST',
  bool lateTaken = false,
  bool earlyPossible = false,
}) => {
  'role': role,
  'charging': true,
  'extend': {'possible': role == 'HOST', 'maxNights': 14},
  'lateCheckout': {
    'priceGhs': '150.00',
    'until': '14:00',
    'taken': lateTaken ? {'until': '14:00', 'priceGhs': '150.00'} : null,
    'possible': role == 'HOST' && !lateTaken,
    'reason': null,
  },
  'earlyCheckIn': {
    'priceGhs': '100.50',
    'from': '10:00',
    'taken': null,
    'possible': earlyPossible,
    'reason': null,
  },
};

class _FakeRequests extends StayRequestService {
  _FakeRequests({Map<String, dynamic>? extras})
    : extrasJson = extras ?? _extras(),
      super(ApiClient());
  Map<String, dynamic> extrasJson;
  final asked = <String>[];
  final extended = <String>[];
  final lateCheckouts = <String>[];
  final early = <String>[];
  final sent = <String>[];
  String quoteGhs = '450.00';
  String? confirmGhs; // the price on the server when the guest confirms
  // The stay's last night on the server, which a confirm must match.
  DateTime endsAt = DateTime.utc(2026, 12, 13, 14);
  bool lateTaken = false; // late checkout bought meanwhile
  final _requests = <StayRequest>[
    StayRequest.fromJson(const {
      'id': 'q1',
      'kind': 'TOWELS',
      'label': 'Fresh towels',
      'statusLabel': 'Done',
      'done': true,
    }),
  ];
  final _messages = <FrontDeskMessage>[
    FrontDeskMessage.fromJson(const {
      'id': 'm1',
      'text': 'Welcome to Labadi!',
      'senderType': 'business',
    }),
  ];

  @override
  Future<List<StayRequest>> requests(String reservationId) async => [
    ..._requests,
  ];

  @override
  Future<StayRequest> ask(
    String reservationId,
    StayRequestKind kind, {
    String? note,
  }) async {
    asked.add(note == null ? kind.wire : '${kind.wire}: $note');
    final r = StayRequest.fromJson({
      'id': 'q${_requests.length + 1}',
      'kind': kind.wire,
      'label': kind.label,
      'note': note,
      'statusLabel': 'Asked',
      'done': false,
    });
    _requests.insert(0, r);
    return r;
  }

  @override
  Future<StayExtras> extras(String reservationId) async =>
      StayExtras.fromJson(extrasJson);

  @override
  Future<ExtensionQuote> quoteExtension(
    String reservationId,
    int nights,
  ) async => ExtensionQuote.fromJson({
    'nights': nights,
    'from': endsAt.toIso8601String(),
    'to': endsAt.add(Duration(days: nights)).toIso8601String(),
    'totalGhs': quoteGhs,
    'available': true,
    'reason': null,
  });

  @override
  Future<void> extend(String reservationId, ExtensionQuote quote) async {
    if (lateTaken) {
      throw ApiException(
        message:
            'Late checkout is on your bill. Ask the front desk to stay on.',
        statusCode: 409,
        code: 'LATE_CHECKOUT_TAKEN',
      );
    }
    if (quote.from != endsAt.toIso8601String()) {
      throw ApiException(
        message: 'Your stay now ends Mon 14 Dec.',
        statusCode: 409,
        code: 'STAY_CHANGED',
        body: {
          'code': 'STAY_CHANGED',
          'quote': {
            'nights': quote.nights,
            'from': endsAt.toIso8601String(),
            'to': endsAt.add(Duration(days: quote.nights)).toIso8601String(),
            'totalGhs': '500.00',
            'available': true,
            'reason': null,
          },
        },
      );
    }
    if (confirmGhs != null && confirmGhs != quote.totalGhs) {
      final fresh = confirmGhs!;
      throw ApiException(
        message: 'The price has changed.',
        statusCode: 409,
        code: 'PRICE_CHANGED',
        body: {
          'code': 'PRICE_CHANGED',
          'quote': {
            'nights': quote.nights,
            'from': quote.from,
            'totalGhs': fresh,
            'available': true,
            'reason': null,
          },
        },
      );
    }
    extended.add('${quote.nights}:${quote.totalGhs}');
    endsAt = endsAt.add(Duration(days: quote.nights));
  }

  @override
  Future<void> takeLateCheckout(String reservationId, String priceGhs) async {
    lateCheckouts.add(priceGhs);
  }

  @override
  Future<void> askEarlyCheckIn(String reservationId, String priceGhs) async {
    early.add(priceGhs);
  }

  @override
  Future<List<FrontDeskMessage>> frontDesk(String reservationId) async => [
    ..._messages,
  ];

  @override
  Future<void> messageFrontDesk(String reservationId, String text) async {
    sent.add(text);
    _messages.add(
      FrontDeskMessage.fromJson({
        'id': 'm${_messages.length + 1}',
        'text': text,
        'senderType': 'user',
      }),
    );
  }
}

class _NoBill extends RoomBillService {
  _NoBill() : super(ApiClient());

  @override
  Future<RoomBill> bill(String reservationId) async =>
      RoomBill.fromJson(const {'enabled': true, 'status': 'NONE', 'items': []});
}

Future<_FakeRequests> _pump(
  WidgetTester tester, {
  ReservationSummary? stay,
  _FakeRequests? fake,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(390, 2000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final f = fake ?? _FakeRequests();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => YourStayScreen(
          reservationId: 'res-1',
          now: DateTime.utc(2026, 12, 12, 9),
        ),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        myReservationsProvider.overrideWith((ref) async => [stay ?? _stay()]),
        roomBillServiceProvider.overrideWithValue(_NoBill()),
        stayRequestServiceProvider.overrideWithValue(f),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await _settle(tester);
  return f;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await _settle(tester);
}

void main() {
  testWidgets('asks for towels, and the request shows as Asked', (
    tester,
  ) async {
    final f = await _pump(tester);
    expect(find.byKey(const Key('stay-ask')), findsOneWidget);
    expect(find.text('Done'), findsOneWidget); // the towels brought earlier
    await _tap(tester, const Key('stay-ask-towels'));
    expect(f.asked, ['TOWELS']);
    expect(find.text('Fresh towels: the hotel has it.'), findsOneWidget);
    expect(find.text('Asked'), findsOneWidget);
  });

  testWidgets('a repair takes the guest\'s words', (tester) async {
    final f = await _pump(tester);
    await _tap(tester, const Key('stay-ask-maintenance'));
    await tester.enterText(
      find.byKey(const Key('stay-ask-note')),
      'The shower tap drips',
    );
    await _tap(tester, const Key('stay-ask-send'));
    expect(f.asked, ['MAINTENANCE: The shower tap drips']);
    expect(find.text('The shower tap drips'), findsOneWidget);
  });

  testWidgets('one more night: the price first, then on the room bill', (
    tester,
  ) async {
    final f = await _pump(tester);
    await _tap(tester, const Key('stay-extend-action'));
    expect(find.byKey(const Key('stay-extend-sheet')), findsOneWidget);
    expect(find.text('GH₵${_nb}450.00'), findsOneWidget);
    expect(find.text('Stay on for GH₵${_nb}450.00'), findsOneWidget);
    await _tap(tester, const Key('stay-extend-more'));
    expect(find.text('2 more nights'), findsOneWidget);
    await _tap(tester, const Key('stay-extend-less'));
    await _tap(tester, const Key('stay-extend-confirm'));
    expect(f.extended, ['1:450.00']);
    expect(
      find.text('Your stay is longer. It is on the room bill.'),
      findsOneWidget,
    );
  });

  testWidgets('a price that changed is shown, not charged', (tester) async {
    final fake = _FakeRequests()..confirmGhs = '600.00';
    final f = await _pump(tester, fake: fake);
    await _tap(tester, const Key('stay-extend-action'));
    await _tap(tester, const Key('stay-extend-confirm'));
    expect(f.extended, isEmpty);
    expect(find.byKey(const Key('stay-extend-changed')), findsOneWidget);
    expect(find.text('Stay on for GH₵${_nb}600.00'), findsOneWidget);
    await _tap(tester, const Key('stay-extend-confirm'));
    expect(f.extended, ['1:600.00']);
  });

  testWidgets(
    'a stay that already moved on is quoted again, not charged twice',
    (tester) async {
      final f = await _pump(tester);
      await _tap(tester, const Key('stay-extend-action'));
      // Another tap (or another phone) went through first: the stay now ends a
      // night later, so the quote the guest holds is stale.
      f.endsAt = DateTime.utc(2026, 12, 14, 14);
      await _tap(tester, const Key('stay-extend-confirm'));
      expect(f.extended, isEmpty);
      expect(find.byKey(const Key('stay-extend-changed')), findsOneWidget);
      expect(
        find.text('Your stay now ends Mon 14 Dec. Now GH₵${_nb}500.00.'),
        findsOneWidget,
      );
      await _tap(tester, const Key('stay-extend-confirm'));
      expect(f.extended, ['1:500.00']);
    },
  );

  testWidgets('late checkout taken meanwhile: told why, nothing charged', (
    tester,
  ) async {
    final f = await _pump(tester);
    await _tap(tester, const Key('stay-extend-action'));
    f.lateTaken = true;
    await _tap(tester, const Key('stay-extend-confirm'));
    expect(f.extended, isEmpty);
    expect(find.byKey(const Key('stay-extend-error')), findsOneWidget);
    expect(
      find.text(
        'Late checkout is on your bill. Ask the front desk to stay on.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('staying on not possible: the hotel says why', (tester) async {
    final x = _extras(lateTaken: true);
    x['extend'] = {
      'possible': false,
      'maxNights': 14,
      'reason': 'Late checkout is on your bill. Ask the front desk to stay on.',
    };
    await _pump(tester, fake: _FakeRequests(extras: x));
    expect(find.byKey(const Key('stay-extend')), findsNothing);
    expect(find.byKey(const Key('stay-extend-why')), findsOneWidget);
    expect(
      find.text(
        'Late checkout is on your bill. Ask the front desk to stay on.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('late checkout at the hotel\'s price', (tester) async {
    final f = await _pump(tester);
    expect(find.text('Late checkout until 14:00'), findsOneWidget);
    expect(find.text('GH₵${_nb}150.00'), findsOneWidget);
    await _tap(tester, const Key('stay-late-checkout-action'));
    expect(find.text('Add for GH₵${_nb}150.00'), findsOneWidget);
    await _tap(tester, const Key('stay-extra-confirm'));
    expect(f.lateCheckouts, ['150.00']);
  });

  testWidgets('late checkout already taken reads as added', (tester) async {
    await _pump(tester, fake: _FakeRequests(extras: _extras(lateTaken: true)));
    expect(find.text('Added to the room bill.'), findsOneWidget);
    expect(find.byKey(const Key('stay-late-checkout-action')), findsNothing);
  });

  testWidgets('a companion can ask, but adds nothing that costs money', (
    tester,
  ) async {
    await _pump(
      tester,
      fake: _FakeRequests(extras: _extras(role: 'GUEST')),
    );
    expect(find.byKey(const Key('stay-ask')), findsOneWidget);
    expect(find.byKey(const Key('stay-extras')), findsNothing);
  });

  testWidgets('before arriving: early check-in, no requests yet', (
    tester,
  ) async {
    final f = await _pump(
      tester,
      stay: _stay(status: 'CONFIRMED'),
      fake: _FakeRequests(extras: _extras(earlyPossible: true)),
    );
    expect(find.byKey(const Key('stay-ask')), findsNothing);
    expect(find.byKey(const Key('stay-extend')), findsNothing);
    expect(find.text('Early check-in from 10:00'), findsOneWidget);
    await _tap(tester, const Key('stay-early-check-in-action'));
    await _tap(tester, const Key('stay-extra-confirm'));
    expect(f.early, ['100.50']);
  });

  testWidgets('messages the front desk and sees the answer thread', (
    tester,
  ) async {
    final f = await _pump(tester);
    await _tap(tester, const Key('stay-front-desk'));
    expect(find.text('Welcome to Labadi!'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('stay-front-desk-input')),
      'Can we have a late dinner?',
    );
    await _tap(tester, const Key('stay-front-desk-send'));
    expect(f.sent, ['Can we have a late dinner?']);
    expect(find.text('Can we have a late dinner?'), findsOneWidget);
  });
}
