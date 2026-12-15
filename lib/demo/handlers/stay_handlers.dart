// =============================================================================
// AZAMAN — DEMO: STAY (HOTEL) ROOMS, QUOTES, BOOKING, CANCELLING
//
//   GET   /marketplace/business/:biz                 hotel + its rooms
//   GET   /marketplace/business/:biz/stay-quote      price per room for the dates
//   POST  /marketplace/business/:biz/reservations    book (and pay from the wallet)
//   GET   /reservations/me                           the member's stays
//   PATCH /reservations/:id/cancel                   cancel, with the hotel's terms
//   POST  /reservations/:id/checkin/confirm|report   ID-check check-in answers
//   GET   /marketplace/reservations/:id/checkin-qr   the check-in code
//
// Stays are priced in cedis. Paying from the wallet holds the price until
// check-in; the wallet is debited only when the booking call is answered, and
// a second booking of the same room and dates is refused as taken.
// =============================================================================

import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/demo_wallet.dart';
import 'package:azaman/demo/handlers/identity_handlers.dart';

const Map<String, String> _profileOf = {
  DemoMarketplaceSeed.hotelBizId: 'hotel-001',
  DemoMarketplaceSeed.hotel2BizId: 'hotel-002',
};

/// Nightly cedi rate by room type, per hotel (hotel 2 is a little cheaper).
const Map<String, int> _nightlyGhs = {
  'DELUXE_SUITE': 1200,
  'STANDARD_ROOM': 650,
  'ECONOMY_ROOM': 380,
};
const Map<String, int> _capacity = {
  'DELUXE_SUITE': 3,
  'STANDARD_ROOM': 2,
  'ECONOMY_ROOM': 2,
};

class DemoRoom {
  DemoRoom(this.bizId, this.floor, this.index) {
    number = floor * 100 + index;
    type = index <= 2
        ? 'DELUXE_SUITE'
        : (index <= 4 ? 'STANDARD_ROOM' : 'ECONOMY_ROOM');
  }
  final String bizId;
  final int floor;
  final int index;
  late final int number;
  late final String type;

  String get id => 'room-${_profileOf[bizId]}-$number';
  int get capacity => _capacity[type]!;
  int get nightly {
    final base = _nightlyGhs[type]!;
    return bizId == DemoMarketplaceSeed.hotel2BizId
        ? (base * 0.85 / 10).round() * 10
        : base;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'businessProfileId': _profileOf[bizId],
    'roomNumber': '$number',
    'roomType': type,
    'floor': floor,
    'capacity': capacity,
    'bedConfig': capacity >= 3 ? '1 king bed, 1 sofa bed' : '1 queen bed',
    'status': 'AVAILABLE',
    'basePriceUsdc': 0,
    'priceGhs': '$nightly.00',
    'amenities': const ['Air conditioning', 'Wi-Fi', 'Breakfast included'],
    // Our own room renders (one kind per room type, a different render per
    // room), never the building repeated.
    'imageUrls': [
      'art:room:${_roomArt[type] ?? 'double'}:${floor * 7 + number}',
      'art:room:${_roomArt[type] ?? 'double'}:${floor * 7 + number + 5}',
    ],
  };
}

const Map<String, String> _roomArt = {
  'Deluxe Suite': 'suite',
  'Standard Room': 'double',
  'Economy Room': 'single',
};

List<DemoRoom> demoRoomsOf(String bizId) => [
  for (var f = 1; f <= 4; f++)
    for (var r = 1; r <= 6; r++) DemoRoom(bizId, f, r),
];

class DemoStay {
  DemoStay({
    required this.id,
    required this.ref,
    required this.bizId,
    required this.room,
    required this.start,
    required this.end,
    required this.partySize,
    required this.totalGhs,
    required this.feeGhs,
    required this.paid,
  });

  final String id;
  final String ref;
  final String bizId;
  final DemoRoom room;
  final DateTime start;
  final DateTime end;
  final int partySize;
  final int totalGhs;
  final int feeGhs;
  final bool paid;
  String status = 'CONFIRMED';
  String? escrowStatus;
  DateTime? guestConfirmedAt;

  DateTime get lateFrom => start.subtract(const Duration(hours: 48));

  Map<String, dynamic> toJson() {
    final biz =
        DemoMarketplaceSeed.getBusinessByBizId(bizId)['business']
            as Map<String, dynamic>;
    return {
      'id': id,
      'reservationRef': ref,
      'status': status,
      'startDatetime': start.toUtc().toIso8601String(),
      'endDatetime': end.toUtc().toIso8601String(),
      'partySize': partySize,
      'amountUsdc': '0',
      'currency': 'GHS',
      'amountGhs': '$totalGhs.00',
      'businessProfile': {
        'bizId': bizId,
        'businessName': biz['businessName'],
        'logoUrl': biz['logoUrl'],
        'category': biz['category'],
      },
      'room': {
        'id': room.id,
        'roomNumber': '${room.number}',
        'roomType': room.type,
        'floor': room.floor,
      },
      if (escrowStatus != null)
        'escrow': {
          'status': escrowStatus,
          'amountUsdc': '0',
          'feeUsdc': '0',
          'amountGhs': '$totalGhs.00',
          'feeGhs': '$feeGhs.00',
        },
      'metadata': {
        'stayTerms': {
          'lateCancelHours': 48,
          'lateCancelBps': 3000,
          'noShowBps': 10000,
        },
        if (guestConfirmedAt != null)
          'checkIn': {
            'method': 'ID_CHECK',
            'guestConfirmedAt': guestConfirmedAt!.toUtc().toIso8601String(),
          },
      },
    };
  }
}

class DemoStays {
  DemoStays._(this.list);
  final List<DemoStay> list;

  static DemoStays get current {
    final b = DemoState.instance.bucket('stays');
    return (b['stays'] ??= DemoStays._(<DemoStay>[])) as DemoStays;
  }

  DemoStay? byId(String id) {
    for (final s in list) {
      if (s.id == id) return s;
    }
    return null;
  }

  bool taken(DemoRoom room, DateTime start, DateTime end) => list.any(
    (s) =>
        s.room.id == room.id &&
        s.status != 'CANCELLED' &&
        start.isBefore(s.end) &&
        end.isAfter(s.start),
  );
}

DateTime? _day(String? s) => s == null ? null : DateTime.tryParse(s);

int _fee(int total) => (total / 100).round();

DemoReply? stayHandler(DemoCall call) {
  final path = call.path;
  final m = call.method;

  final bizMatch = RegExp(r'^/marketplace/business/([^/]+)$').firstMatch(path);
  if (m == 'GET' && bizMatch != null && _profileOf[bizMatch.group(1)] != null) {
    final bizId = bizMatch.group(1)!;
    final business = DemoMarketplaceSeed.getBusinessByBizId(bizId)['business'];
    return DemoReply.ok({
      'success': true,
      'business': business,
      'data': {
        'business': business,
        'hotelRooms': [for (final r in demoRoomsOf(bizId)) r.toJson()],
      },
    });
  }

  final quoteMatch = RegExp(
    r'^/marketplace/business/([^/]+)/stay-quote$',
  ).firstMatch(path);
  if (m == 'GET' && quoteMatch != null) {
    final bizId = quoteMatch.group(1)!;
    if (_profileOf[bizId] == null) return null;
    final q = call.query;
    final from = _day(q['checkIn']);
    final to = _day(q['checkOut']);
    if (from == null || to == null || !to.isAfter(from)) {
      return DemoReply.error(
        400,
        'Pick a check-out day after check-in.',
        code: 'INVALID_DATES',
      );
    }
    final nights = to.difference(from).inDays;
    final guests = int.tryParse(q['guests'] ?? '1') ?? 1;
    final type = q['roomType']?.toUpperCase().replaceAll(' ', '_');
    final stays = DemoStays.current;
    final rooms = <Map<String, dynamic>>[];
    for (final r in demoRoomsOf(bizId)) {
      if (type != null && type.isNotEmpty && r.type != type) continue;
      final total = r.nightly * nights;
      final fee = _fee(total);
      String? reason;
      if (guests > r.capacity) {
        reason = 'TOO_SMALL';
      } else if (stays.taken(r, from, to)) {
        reason = 'BOOKED';
      }
      rooms.add({
        'roomId': r.id,
        'roomType': r.type,
        'roomNumber': '${r.number}',
        'floor': r.floor,
        'capacity': r.capacity,
        'bookable': reason == null,
        'reason': ?reason,
        'totalGhs': '$total.00',
        'feeGhs': '$fee.00',
        'payTotalGhs': '${total + fee}.00',
        'payCurrency': 'GHS',
        'nightly': [
          for (var i = 0; i < nights; i++)
            {
              'date': from
                  .add(Duration(days: i))
                  .toIso8601String()
                  .substring(0, 10),
              'priceGhs': '${r.nightly}.00',
            },
        ],
      });
    }
    return DemoReply.ok({
      'success': true,
      'nights': nights,
      'guests': guests,
      'payAt': 'APP',
      'roomType': q['roomType'],
      'terms': {
        'lateCancelHours': 48,
        'lateCancelBps': 3000,
        'noShowBps': 10000,
        'lateFrom': from.subtract(const Duration(hours: 48)).toIso8601String(),
      },
      'rooms': rooms,
    });
  }

  final resMatch = RegExp(
    r'^/marketplace/business/([^/]+)/reservations$',
  ).firstMatch(path);
  if (m == 'POST' && resMatch != null) {
    final bizId = resMatch.group(1)!;
    if (_profileOf[bizId] == null) return null;
    final roomId = '${call.body['roomId']}';
    final room = demoRoomsOf(bizId).where((r) => r.id == roomId).firstOrNull;
    final from = _day('${call.body['checkInDate']}');
    final to = _day('${call.body['checkOutDate']}');
    if (room == null || from == null || to == null || !to.isAfter(from)) {
      return DemoReply.error(
        400,
        'Pick a room and valid dates.',
        code: 'INVALID_REQUEST',
      );
    }
    final party = (call.body['partySize'] as num?)?.toInt() ?? 1;
    if (party > room.capacity) {
      return DemoReply.error(
        400,
        'That room is too small for your group.',
        code: 'TOO_SMALL',
      );
    }
    final stays = DemoStays.current;
    if (stays.taken(room, from, to)) {
      return DemoReply.error(
        409,
        'That room was just taken for these dates.',
        code: 'ROOM_UNAVAILABLE',
      );
    }
    final nights = to.difference(from).inDays;
    final total = room.nightly * nights;
    final fee = _fee(total);
    final wallet = call.body['payWith'] == 'WALLET';
    if (wallet) {
      final expected = '${call.body['expectedTotalGhs']}';
      if (expected != '${total + fee}.00') {
        return DemoReply.error(
          409,
          'The price changed. Check the new total.',
          code: 'PRICE_CHANGED',
        );
      }
      final w = DemoWallet.current;
      final cost = double.parse(
        ((total + fee) / DemoWallet.rate).toStringAsFixed(2),
      );
      if (cost > w.balance) {
        return DemoReply.error(
          400,
          'Not enough in your wallet for this stay.',
          code: 'INSUFFICIENT_BALANCE',
        );
      }
      w.balance = double.parse((w.balance - cost).toStringAsFixed(2));
      w.add({
        'id': w.nextId('stay'),
        'type': 'STAY_PAYMENT',
        'amount': total + fee,
        'currency': 'GHS',
        'status': 'COMPLETED',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'description': 'Stay held until check-in',
      });
    }
    final n = stays.list.length + 1;
    final stay = DemoStay(
      id: 'res-demo-$n',
      ref: 'AZM-RES-${(1000 + n)}',
      bizId: bizId,
      room: room,
      start: from,
      end: to,
      partySize: party,
      totalGhs: total,
      feeGhs: wallet ? fee : 0,
      paid: wallet,
    );
    if (wallet) stay.escrowStatus = 'FUNDED';
    stays.list.insert(0, stay);
    DemoState.instance.poke();
    return DemoReply.created({'success': true, 'reservation': stay.toJson()});
  }

  if (m == 'GET' && path == '/reservations/me') {
    return DemoReply.ok({
      'success': true,
      'reservations': [for (final s in DemoStays.current.list) s.toJson()],
    });
  }

  final act = RegExp(
    r'^/reservations/([^/]+)/(cancel|checkin/confirm|checkin/report)$',
  ).firstMatch(path);
  if (act != null && (m == 'PATCH' || m == 'POST')) {
    final stay = DemoStays.current.byId(Uri.decodeComponent(act.group(1)!));
    if (stay == null) return null;
    switch (act.group(2)) {
      case 'cancel':
        if (stay.status == 'CANCELLED' || stay.status == 'COMPLETED') {
          return DemoReply.error(
            409,
            'This stay can no longer be cancelled.',
            code: 'NOT_CANCELLABLE',
          );
        }
        stay.status = 'CANCELLED';
        if (stay.paid && stay.escrowStatus == 'FUNDED') {
          final late = !DateTime.now().isBefore(stay.lateFrom);
          final back = late
              ? stay.totalGhs - (stay.totalGhs * 3000 / 10000).round()
              : stay.totalGhs;
          final w = DemoWallet.current;
          w.balance = double.parse(
            (w.balance + back / DemoWallet.rate).toStringAsFixed(2),
          );
          w.add({
            'id': w.nextId('ref'),
            'type': 'REFUND',
            'amount': back,
            'currency': 'GHS',
            'status': 'COMPLETED',
            'createdAt': DateTime.now().toUtc().toIso8601String(),
            'description': 'Stay cancelled: refund',
          });
          stay.escrowStatus = 'REFUNDED';
        }
        DemoState.instance.poke();
        return const DemoReply.ok({'success': true});
      case 'checkin/confirm':
        stay.guestConfirmedAt = DateTime.now();
        stay.status = 'CHECKED_IN';
        if (stay.escrowStatus == 'FUNDED') stay.escrowStatus = 'SETTLED';
        DemoState.instance.poke();
        return const DemoReply.ok({'success': true});
      default:
        return const DemoReply.ok({'success': true, 'alreadyReported': false});
    }
  }

  final qr = RegExp(
    r'^/marketplace/reservations/([^/]+)/checkin-qr$',
  ).firstMatch(path);
  if (m == 'GET' && qr != null) {
    final stay = DemoStays.current.byId(Uri.decodeComponent(qr.group(1)!));
    if (stay == null) return null;
    return DemoReply.ok({
      'success': true,
      'token': 'demo-${stay.id}',
      'qrPayload': 'azaman:checkin:${stay.ref}',
      'azamanId': kDemoOwnAzamanId,
      'reservationRef': stay.ref,
      'expiresAt': stay.end.toUtc().toIso8601String(),
    });
  }

  return null;
}
