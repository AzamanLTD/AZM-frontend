// Hotel money on the guest's side: a stay priced in cedis reads in cedis
// to the pesewa, an unknown price is never 0, and what cancelling returns is
// split exactly as the server splits it.

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';

const _nb = ' ';

Map<String, dynamic> _stay({
  String currency = 'GHS',
  String? amountGhs = '900.00',
  Object? amountUsdc = '0',
  Map<String, dynamic>? escrow,
  Map<String, dynamic>? terms,
  String status = 'CONFIRMED',
  DateTime? start,
}) {
  final s = start ?? DateTime.utc(2026, 12, 11, 14);
  return {
    'id': 'res-1',
    'reservationRef': 'RES-7Q2K',
    'status': status,
    'startDatetime': s.toIso8601String(),
    'endDatetime': s.add(const Duration(days: 2)).toIso8601String(),
    'partySize': 2,
    'currency': currency,
    'amountGhs': amountGhs,
    'amountUsdc': amountUsdc,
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
    'escrow': ?escrow,
    if (terms != null) 'metadata': {'stayTerms': terms},
  };
}

void main() {
  group('StayPrice', () {
    test('cedis first, exact; USDC only when there are no cedis', () {
      expect(StayPrice.of(ghs: '1240.00')!.label, 'GH₵${_nb}1,240.00');
      expect(StayPrice.of(ghs: '450.00')!.short, 'GH₵${_nb}450');
      expect(StayPrice.of(ghs: '450.50')!.short, 'GH₵${_nb}450.50');
      expect(StayPrice.of(ghs: '450.00', usdc: 30)!.isCedi, isTrue);
      expect(StayPrice.of(usdc: 45)!.label, '\$45.00 USDC');
      expect(StayPrice.of(usdc: 96.455)!.label, '\$96.455 USDC');
      expect(StayPrice.of(usdc: 45)!.short, '\$45 USDC');
    });

    test('unknown is null, never 0', () {
      expect(StayPrice.of(), isNull);
      expect(StayPrice.of(usdc: 0), isNull);
      expect(StayPrice.of(ghs: '0.00'), isNull);
      expect(StayPrice.of(ghs: '450'), isNull, reason: 'not an exact 2dp');
      expect(StayPrice.of(ghs: '450.5'), isNull);
    });

    test('server Decimals become exact 2dp cedis', () {
      expect(ghsFromServerDecimal('900'), '900.00');
      expect(ghsFromServerDecimal('900.5'), '900.50');
      expect(ghsFromServerDecimal('0900.25'), '900.25');
      expect(ghsFromServerDecimal('0'), isNull);
      expect(ghsFromServerDecimal('9.999'), isNull);
      expect(ghsFromServerDecimal(null), isNull);
      expect(ghsFromServerDecimal('-5'), isNull);
    });
  });

  group('HotelRoom', () {
    HotelRoom room(Map<String, dynamic> extra) => HotelRoom.fromJson({
      'id': 'room-1',
      'businessProfileId': 'bp-h',
      'roomNumber': '101',
      'roomType': 'DELUXE',
      'capacity': 2,
      'status': 'AVAILABLE',
      ...extra,
    });

    test('a cedi rate wins; a USDC rate of 0 is no price', () {
      expect(
        room({'priceGhs': '450.00', 'basePriceUsdc': '30'}).nightly!.label,
        'GH₵${_nb}450.00',
      );
      expect(room({'basePriceUsdc': '30'}).nightly!.label, '\$30.00 USDC');
      expect(room({'basePriceUsdc': '0'}).nightly, isNull);
      expect(room({}).nightly, isNull);
    });
  });

  group('RoomQuote', () {
    test('a cedi quote pays in cedis', () {
      final q = RoomQuote.fromJson({
        'roomId': 'room-1',
        'bookable': true,
        'totalUsdc': '0',
        'totalGhs': '900.00',
        'feeGhs': '9.00',
        'payTotalGhs': '909.00',
        'payCurrency': 'GHS',
      });
      expect(q.total!.label, 'GH₵${_nb}900.00');
      expect(q.payTotal!.label, 'GH₵${_nb}909.00');
      expect(q.fee!.label, 'GH₵${_nb}9.00');
      expect(q.payCurrencyOrInferred, 'GHS');
    });

    test('a USDC quote with no total is unknown, not 0', () {
      final q = RoomQuote.fromJson({'roomId': 'room-1', 'bookable': true});
      expect(q.total, isNull);
      expect(q.payTotal, isNull);
    });
  });

  group('ReservationSummary, a cedi stay', () {
    test('reads its cedi price, the room and what was paid', () {
      final r = ReservationSummary.fromJson(
        _stay(
          escrow: {'status': 'FUNDED', 'amountGhs': '900.00', 'feeGhs': '9.00'},
        ),
      );
      expect(r.isCedi, isTrue);
      expect(r.price!.label, 'GH₵${_nb}900.00');
      expect(r.paidPrice!.label, 'GH₵${_nb}900.00');
      expect(r.paidTotal!.label, 'GH₵${_nb}909.00');
      expect(r.roomLine, 'Room 204 · Deluxe King');
      expect(r.roomFloor, 2);
      expect(r.paymentLine, 'Paid GH₵${_nb}900.00 · held until you check in');
    });

    test('a stay with no price says so: never 0', () {
      final r = ReservationSummary.fromJson(
        _stay(currency: 'USDC', amountGhs: null, amountUsdc: '0'),
      );
      expect(r.price, isNull);
      expect(r.paidPrice, isNull);
      expect(r.paymentLine, isNull);
    });

    test('the hotel cancelled: the fee came back too', () {
      final r = ReservationSummary.fromJson(
        _stay(
          status: 'CANCELLED_BUSINESS',
          escrow: {
            'status': 'REFUNDED',
            'amountGhs': '900.00',
            'feeGhs': '9.00',
          },
        ),
      );
      expect(r.paymentLine, 'Refunded GH₵${_nb}909.00 · the hotel cancelled');
    });

    test('a late cancellation splits to the pesewa, half up', () {
      final start = DateTime.utc(2026, 12, 11, 14);
      final r = ReservationSummary.fromJson(
        _stay(
          start: start,
          escrow: {'status': 'FUNDED', 'amountGhs': '333.33', 'feeGhs': '3.33'},
          terms: {'lateCancelHours': 48, 'lateCancelBps': 1250},
        ),
      );
      // Early: everything back.
      final early = r.cancellationSplit(DateTime.utc(2026, 12, 1))!;
      expect(early.kept, isNull);
      expect(early.back!.label, 'GH₵${_nb}333.33');
      // Inside the window: 12.5% of 333.33 = 41.66625, kept 41.67.
      final late = r.cancellationSplit(DateTime.utc(2026, 12, 10, 14))!;
      expect(late.kept!.label, 'GH₵${_nb}41.67');
      expect(late.back!.label, 'GH₵${_nb}291.66');
    });

    test('nothing paid in the app: no split', () {
      final r = ReservationSummary.fromJson(_stay());
      expect(r.cancellationSplit(DateTime.utc(2026, 12, 10)), isNull);
    });
  });
}
