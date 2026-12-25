// The seat screen on a coach priced in cedis, with the server's seat hold.
//
//   1. Seats and the dock speak cedis, exactly as the server sends them; no
//      USDC anywhere.
//   2. Pay sends the cedi total the passenger approved (expectedTotalGhs)
//      and their hold (holdId), never a USDC total.
//   3. A seat another passenger holds is drawn as not for sale.
//   4. A refused hold (the seat just went to someone else) lets go of that
//      seat and says so.
//   5. Clearing the selection, and leaving the screen, let the hold go.
//   6. The cedi wallet short: Add money, with the shortfall in cedis.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/widgets/seat_selector/seat3d/seat3d_catalogue.dart';
import 'package:azaman/widgets/seat_selector/seat3d/seat3d_providers.dart';
import 'package:azaman/marketplace/experiences/transit/transit_experience.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/screens/marketplace/transit_seat_selection_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/services/second_factor_gate.dart'
    show SecondFactorCancelled, SecondFactorGate;
import 'package:azaman/utils/order_expiry.dart';
import 'package:azaman/widgets/security/second_factor.dart';

import '../../support/money_access_test_support.dart';

const _nb = ' ';

TransitTrip _trip({String? operatorName}) => TransitTrip(
  operatorName: operatorName,
  id: 'trip-6am',
  businessProfileId: 'b1',
  vehicleId: 'v1',
  routeName: 'Accra - Kumasi 6am',
  origin: 'Accra',
  destination: 'Kumasi',
  departureAt: DateTime(2026, 12, 24, 6),
  arrivalAt: DateTime(2026, 12, 24, 10, 30),
  fareUsdc: 0,
  fareGhs: '150.00',
  availableSeats: 15,
  status: TripStatus.scheduled,
);

SeatAvailability _availability() {
  final seats = <TransitSeat>[
    for (var r = 1; r <= 4; r++)
      for (var c = 1; c <= 4; c++)
        TransitSeat(
          seatId: '$r${String.fromCharCode(64 + c)}',
          row: r,
          col: c,
          type: SeatType.window,
          status: r == 4 && c == 4 ? SeatStatus.held : SeatStatus.available,
          fareGhs: '150.00',
        ),
  ];
  return SeatAvailability(
    tripId: 'trip-6am',
    seats: seats,
    availableCount: seats.length - 1,
    totalSeats: seats.length,
    tripStatus: 'SCHEDULED',
    fareUsdc: 0,
    currency: 'GHS',
    fareGhs: '150.00',
  );
}

/// The server's quote for [seats] seats at GH₵ 150.00 each, 8% fee.
TransitPaymentQuote _quote({String available = '500.00', int seats = 1}) =>
    TransitPaymentQuote(
      seatIds: [for (var i = 0; i < seats; i++) 'seat-$i'],
      fareUsdc: 0,
      feeUsdc: 0,
      feePct: 0.08,
      totalUsdc: 0,
      availableUsdc: 0,
      canPay: double.parse(available) >= 162 * seats,
      currency: 'GHS',
      fareGhs: '${150 * seats}.00',
      feeGhs: '${12 * seats}.00',
      totalGhs: '${162 * seats}.00',
      availableGhs: available,
      cediPayEnabled: true,
    );

class _FakeService extends MarketplaceBookingService {
  int quoteCalls = 0;
  _FakeService(this.quote);
  final TransitPaymentQuote quote;
  final calls =
      <({String? totalGhs, double? totalUsdc, String? holdId, bool wallet})>[];

  /// What an unpaid reservation answers; the default is the paid booking.
  Future<BookSeatResult> Function(List<String> seatIds)? reserve;

  @override
  Future<TransitPaymentQuote> quoteSeats({
    required String tripId,
    required List<String> seatIds,
  }) async {
    quoteCalls++;
    return _quote(
      available: quote.availableGhs ?? '500.00',
      seats: seatIds.isEmpty ? 1 : seatIds.length,
    );
  }

  @override
  Future<BookSeatResult> bookSeats({
    required String tripId,
    required List<String> seatIds,
    List<String>? passengerNames,
    String? customerNote,
    String? businessProfileId,
    String? operationType,
    FinancialOperationRef? ref,
    bool payWithWallet = false,
    SecondFactor? secondFactor,
    double? expectedTotalUsdc,
    String? expectedTotalGhs,
    String? holdId,
  }) async {
    calls.add((
      totalGhs: expectedTotalGhs,
      totalUsdc: expectedTotalUsdc,
      holdId: holdId,
      wallet: payWithWallet,
    ));
    final reserving = reserve;
    if (reserving != null) return reserving(seatIds);
    return BookSeatResult(
      success: true,
      bookingId: 'bk-1',
      bookingRef: 'TRN-6AM',
      seatIds: seatIds,
      totalFare: 0,
      status: 'CONFIRMED',
      paidTotalGhs: '162.00',
      paidFeeGhs: '12.00',
    );
  }
}

/// The test's own clock: the hold ring is drawn against it, so a capture
/// does not depend on how long the machine took to get there.
final _now = DateTime(2026, 12, 24, 5, 30);

/// Stands in for the server hold: records holds and releases; can refuse.
class _ServerHold implements TransitHoldGateway, TransitHoldReleaser {
  final holds = <List<String>>[];
  final released = <String>[];
  TransitHoldFailure? refuse;

  /// When set, the hold answers only once this completes.
  Completer<void>? gate;

  @override
  Future<TransitHoldResult> hold(TransitSeatSelection selection) async {
    holds.add(selection.seatIds);
    final g = gate;
    if (g != null) await g.future;
    final r = refuse;
    if (r != null) {
      refuse = null;
      return r;
    }
    return TransitHoldSuccess(
      holdId: 'hold-${holds.length}',
      expiresAt: _now.add(const Duration(minutes: 6)),
      window: const Duration(minutes: 8),
    );
  }

  @override
  Future<void> release(String holdId) async => released.add(holdId);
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

Future<(_FakeService, _ServerHold)> _pump(
  WidgetTester tester, {
  TransitPaymentQuote? quote,
  bool dark = false,
  bool launch = false,
  BalanceCardVariant? savedCard,
  String? operatorName,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({
    'azaman_theme': dark ? 1 : 0,
    if (savedCard != null) kBalanceCardVariantPrefKey: savedCard.storageValue,
  });
  tester.view
    ..physicalSize = const Size(360, 780) * 3.0
    ..devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.runAsync(_loadFonts);
  final svc = _FakeService(quote ?? _quote());
  final gateway = _ServerHold();
  final tp = ThemeProvider();
  final container = ProviderContainer(
    overrides: [
      // Exercise the full-edition wallet contract explicitly.
      if (!launch) launchEditionServerProvider.overrideWith((ref) => false),
      // These tests are about booking, holds and money: a vehicle with
      // no body keeps them on the drawn seat plan.
      seat3dCatalogueProvider.overrideWith(
        (ref) async => Seat3dCatalogue.empty,
      ),
      unlockedMoneyAccess(),
      themeProvider.overrideWith((ref) => tp),
      tripDetailProvider(
        'trip-6am',
      ).overrideWith((ref) async => _trip(operatorName: operatorName)),
      seatAvailabilityProvider(
        'trip-6am',
      ).overrideWith((ref) async => _availability()),
      marketplaceBookingServiceProvider.overrideWithValue(svc),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeProvider.getThemeData(
          dark ? AzamanTheme.dark : AzamanTheme.light,
        ),
        home: RepaintBoundary(
          child: TransitSeatSelectionScreen(
            tripId: 'trip-6am',
            holdGateway: gateway,
            holdClock: () => _now,
            secondFactorPrompt: ({required kind, errorText}) async =>
                const SecondFactor.password('pw'),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return (svc, gateway);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _pick(WidgetTester tester, String seat) async {
  await tester.tap(find.bySemanticsLabel(RegExp('^Seat $seat,')));
  await _settle(tester);
}

class _Operators extends BusinessService {
  @override
  Future<BusinessPage> searchBusinesses({
    String? q,
    String? category,
    bool? verified,
    String? subcategory,
    int limit = 20,
    String? cursor,
  }) async => (
    businesses: [
      for (final (id, phone) in [('other', '0200000000'), ('b1', '0240000001')])
        BusinessProfile.fromJson({
          'id': id,
          'bizId': 'BIZ-$id',
          'businessName': q,
          'category': 'LOGISTICS',
          'phoneNumber': phone,
        }),
    ],
    hasMore: false,
    nextCursor: null,
  );
}

void main() {
  group('reserving at launch', () {
    setUp(() => orderExpiryNow = () => DateTime(2026, 12, 24, 1));
    tearDown(() => orderExpiryNow = DateTime.now);

    testWidgets('asks for no password or code, and names another day', (
      tester,
    ) async {
      var asked = 0;
      SecondFactorGate.install((ask) async {
        asked++;
        return null;
      });
      addTearDown(SecondFactorGate.uninstall);
      const storage = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(storage, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(storage, null));
      final sent = <String>[];
      final service = MarketplaceBookingService(
        apiClient: ApiClient(
          client: MockClient((request) async {
            sent.add(request.body);
            return http.Response(
              jsonEncode({
                'success': true,
                'booking': {
                  'id': 'bk-1',
                  'bookingRef': 'TRN-1',
                  'status': 'PENDING',
                },
                'seatIds': ['1A'],
                'totalFare': 0,
                'currency': 'GHS',
                'totalFareGhs': '150.00',
                'paid': false,
                'heldUntil': DateTime(2026, 12, 25, 5, 38).toIso8601String(),
              }),
              201,
            );
          }),
        ),
      );
      final (fake, _) = await _pump(tester, launch: true);
      final reserved = await tester.runAsync(
        () => service.bookSeats(tripId: 'trip-6am', seatIds: ['1A']),
      );
      fake.reserve = (_) async => reserved!;
      await _pick(tester, '1A');
      await tester.tap(find.byKey(const ValueKey('ride-reserve')));
      await _settle(tester);
      expect(asked, 0);
      expect(fake.calls.single.wallet, isFalse);
      expect(sent.single, isNot(contains('password')));
      expect(sent.single, isNot(contains('totpToken')));
      expect(sent.single, isNot(contains('payWith')));
      expect(
        find.textContaining('Held until Fri, Dec 25, 5:38 AM'),
        findsOneWidget,
      );
      await _unmount(tester);
    });

    testWidgets('a refusal is shown in the server\'s own words and keeps the '
        'chosen seat', (tester) async {
      for (final (code, words) in [
        (
          'TOO_LATE_TO_RESERVE',
          'This coach leaves too soon to reserve a seat. Buy your ticket '
              'from the operator.',
        ),
        (
          'RESERVATION_SEAT_LIMIT',
          'You can reserve up to 4 seats on one trip before paying. You '
              'already have 4.',
        ),
        (
          'RESERVATION_LIMIT',
          'You have unpaid seats on 3 trips. Pay the operator or cancel one, '
              'then reserve again.',
        ),
        (
          'RESERVED_TOO_OFTEN',
          'You have reserved on this trip 3 times without keeping the seats. '
              'Buy your ticket from the operator.',
        ),
        (
          'OWN_TRIP',
          'This is your own trip. Hold or sell its seats at the counter.',
        ),
      ]) {
        final (service, _) = await _pump(tester, launch: true);
        service.reserve = (_) async =>
            throw ApiException(message: words, statusCode: 409, code: code);
        await _pick(tester, '1A');
        await tester.tap(find.byKey(const ValueKey('ride-reserve')));
        await _settle(tester);
        expect(find.text(words), findsOneWidget, reason: code);
        expect(find.text('Seats reserved'), findsNothing);
        expect(find.byKey(const ValueKey('ride-reserve')), findsOneWidget);
        await _unmount(tester);
      }
    });

    testWidgets('sends no payment, and says reserved only when the server '
        'confirms', (tester) async {
      final (service, gateway) = await _pump(tester, launch: true);
      final answer = Completer<BookSeatResult>();
      service.reserve = (_) => answer.future;
      await _pick(tester, '1A');
      await tester.tap(find.byKey(const ValueKey('ride-reserve')));
      await _settle(tester);

      expect(service.calls, [
        (totalGhs: null, totalUsdc: null, holdId: null, wallet: false),
      ]);
      expect(gateway.holds, isEmpty);
      expect(find.text('Reserving…'), findsOneWidget);
      expect(find.text('Seats reserved'), findsNothing);

      answer.complete(
        BookSeatResult.fromJson({
          'success': true,
          'booking': {
            'id': 'bk-1',
            'bookingRef': 'TRN-1',
            'status': 'PENDING',
            'expiresAt': DateTime(2026, 12, 24, 5, 38).toIso8601String(),
          },
          'seatIds': ['1A'],
          'totalFare': 0,
          'currency': 'GHS',
          'totalFareGhs': '150.00',
        }),
      );
      await _settle(tester);
      expect(find.text('Seats reserved'), findsOneWidget);
      expect(
        find.textContaining('Pay the operator from your own MoMo or bank'),
        findsOneWidget,
      );
      expect(find.textContaining('Held until 5:38'), findsOneWidget);
      expect(find.textContaining('Not paid yet'), findsOneWidget);
      expect(find.text('To pay'), findsOneWidget);
      expect(find.text('Pay the operator'), findsOneWidget);
      expect(find.text('GH₵${_nb}150.00'), findsWidgets);
      expect(find.textContaining('USDC'), findsNothing);
      await _unmount(tester);
    });

    for (final (failure, words) in <(Object, String)>[
      (
        ApiException(message: 'Seats already booked: 1A.', statusCode: 400),
        'Your seats are not reserved. Seats already booked: 1A.',
      ),
      (
        const SecondFactorCancelled(),
        'Your seats are not reserved. The check was not finished.',
      ),
      (
        ApiException(message: 'boom', statusCode: 500),
        'We could not tell if your seats are reserved.',
      ),
    ]) {
      testWidgets('a failure is told plainly: $words', (tester) async {
        final (service, _) = await _pump(tester, launch: true);
        service.reserve = (_) async => throw failure;
        await _pick(tester, '1A');
        await tester.tap(find.byKey(const ValueKey('ride-reserve')));
        await _settle(tester);
        expect(find.textContaining(words), findsOneWidget);
        expect(find.text('Seats reserved'), findsNothing);
        expect(find.textContaining('charged'), findsNothing);
        await _unmount(tester);
      });
    }

    testWidgets('offers the number this operator publishes', (tester) async {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async {
          calls.add('${call.arguments}');
          return false;
        },
      );
      await _pump(
        tester,
        launch: true,
        operatorName: 'Adom Express',
        overrides: [businessServiceProvider.overrideWithValue(_Operators())],
      );
      await _pick(tester, '1A');
      await tester.tap(find.byTooltip('Call the operator'));
      await _settle(tester);
      // The business with the trip's own id, not another with the same name.
      expect(find.textContaining('0240000001'), findsOneWidget);
      await _unmount(tester);
    });
  });

  testWidgets(
    'launch seat selection never holds a seat or offers wallet checkout',
    (tester) async {
      final (service, gateway) = await _pump(tester, launch: true);
      await _pick(tester, '1A');
      expect(find.byKey(const ValueKey('ride-seat-preview')), findsOneWidget);
      expect(find.text('GH\u20b5${_nb}150.00'), findsWidgets);
      expect(find.byKey(const ValueKey('transit-booking-dock')), findsNothing);
      expect(find.textContaining('wallet'), findsNothing);
      expect(gateway.holds, isEmpty);
      expect(service.quoteCalls, 0);
      expect(service.calls, isEmpty);
      await _unmount(tester);
    },
  );
  testWidgets('seats and the dock speak cedis, exactly', (tester) async {
    final (_, gateway) = await _pump(tester);
    // The strip carries the trip's cedi fare; seats announce theirs.
    expect(find.text('GH₵${_nb}150.00'), findsWidgets);
    expect(
      find.bySemanticsLabel(RegExp(r'^Seat 1A,.*GH₵ 150\.00')),
      findsOneWidget,
    );
    await _pick(tester, '1A');
    expect(gateway.holds, [
      ['1A'],
    ]);
    expect(
      find.textContaining('GH₵${_nb}12.00', findRichText: true),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('transit-dock-total')), findsOneWidget);
    expect(find.text('GH₵${_nb}162.00'), findsOneWidget);
    expect(find.text('Pay GH₵${_nb}162.00'), findsOneWidget);
    expect(find.textContaining('cedi wallet'), findsOneWidget);
    expect(find.textContaining('USDC'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
    await _unmount(tester);
  });

  testWidgets('Pay sends the cedi total and the hold, never a USDC total', (
    tester,
  ) async {
    final (svc, _) = await _pump(tester);
    await _pick(tester, '1A');
    await tester.tap(find.text('Pay GH₵${_nb}162.00'));
    await _settle(tester);
    expect(svc.calls, hasLength(1));
    expect(svc.calls.single.wallet, isTrue);
    expect(svc.calls.single.totalGhs, '162.00');
    expect(svc.calls.single.totalUsdc, isNull);
    expect(svc.calls.single.holdId, 'hold-1');
    expect(find.text('Booking confirmed'), findsOneWidget);
    // The paid drop belongs to the confirmed booking only.
    expect(find.byKey(const ValueKey('booking-paid-drop')), findsOneWidget);
    expect(find.text('GH₵${_nb}162.00'), findsWidgets);
    await _unmount(tester);
  });

  testWidgets('the bus pulls in only after the server confirms the hold', (
    tester,
  ) async {
    final (_, gateway) = await _pump(tester);
    final bus = find.byKey(const Key('transit-bus-pulls-in'));
    gateway.gate = Completer<void>();
    await _pick(tester, '1A');
    expect(bus, findsNothing, reason: 'no bus before the hold is confirmed');
    gateway.gate!.complete();
    await _settle(tester);
    expect(bus, findsOneWidget);
    await _unmount(tester);
  });

  testWidgets('a seat someone else holds is not for sale', (tester) async {
    final (_, gateway) = await _pump(tester);
    expect(
      find.bySemanticsLabel(RegExp(r'^Seat 4D,.*Held for another passenger')),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel(RegExp('^Seat 4D,')));
    await _settle(tester);
    expect(gateway.holds, isEmpty);
    expect(find.byKey(const ValueKey('transit-booking-dock')), findsNothing);
    await _unmount(tester);
  });

  testWidgets('a refused hold lets go of the seat that went and says so', (
    tester,
  ) async {
    final (_, gateway) = await _pump(tester);
    gateway.refuse = const TransitHoldFailure(
      message: 'Seat 2B just went to another passenger. Pick again.',
      retryable: false,
      seatGone: true,
      seats: ['2B'],
    );
    await _pick(tester, '2B');
    expect(
      find.text('Seat 2B just went to another passenger. Pick again.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('transit-booking-dock')), findsNothing);
    await _unmount(tester);
  });

  testWidgets('clearing the seats and leaving the screen let the hold go', (
    tester,
  ) async {
    final (_, gateway) = await _pump(tester);
    await _pick(tester, '1A');
    await _pick(tester, '1A'); // deselect: nothing selected
    expect(gateway.released, ['hold-1']);
    await _pick(tester, '1B');
    await _unmount(tester);
    expect(gateway.released, ['hold-1', 'hold-2']);
  });

  testWidgets('a short cedi wallet offers Add money with the gap in cedis', (
    tester,
  ) async {
    await _pump(tester, quote: _quote(available: '100.00'));
    await _pick(tester, '1A');
    expect(find.text('Add money'), findsOneWidget);
    expect(
      find.text(
        'Your cedi wallet has GH₵${_nb}100.00. Add GH₵${_nb}62.00 to pay.',
      ),
      findsOneWidget,
    );
    await _unmount(tester);
  });

  for (final dark in [false, true]) {
    final name = 'seat_cedi_${dark ? 'dark' : 'light'}';
    testWidgets('ride $name capture', (tester) async {
      // These legacy booking captures represent the saved Blue theme.
      // Functional tests above still exercise the current install default.
      await _pump(tester, dark: dark, savedCard: BalanceCardVariant.blue);
      await _pick(tester, '1A');
      await _pick(tester, '1B');
      await expectLater(
        find.byType(RepaintBoundary).first,
        matchesGoldenFile('../../goldens/transit/$name.png'),
      );
      await _unmount(tester);
    });
  }
}
