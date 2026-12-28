// lib/services/table_booking_service.dart
// =============================================================================
// Booking a table: /api/dine-in/bookings (AZM-backend
// services/tableBookingService.js).
//
// The server decides everything that matters: which times are free for the
// party (opening hours, tables that seat them, bookings already held), which
// table the guest gets, and the guest's place on the waitlist. The app shows
// what it was told. Refusals are ApiExceptions carrying the server's code
// (NO_TABLE, SLOT_FULL, OUTSIDE_HOURS, TOO_MANY_BOOKINGS, BOOKINGS_OFF, ...).
// =============================================================================

import 'dart:convert';

import 'package:azaman/utils/person_name.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';

DateTime? _date(Object? v) =>
    v is String ? DateTime.tryParse(v)?.toUtc() : null;
int _int(Object? v, [int fallback = 0]) =>
    v is int ? v : (v is num ? v.toInt() : fallback);
Map<String, dynamic> _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};

class BookingSlot {
  final DateTime startsAt;
  final DateTime endsAt;
  final bool available;
  const BookingSlot(this.startsAt, this.endsAt, this.available);

  factory BookingSlot.fromJson(Map<String, dynamic> j) => BookingSlot(
    _date(j['startsAt']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    _date(j['endsAt']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    j['available'] == true,
  );
}

class BookingDay {
  final String date;
  final int partySize;
  final int bookingMinutes;
  final int? largestTable;
  final bool tooLarge;
  final bool defaultHours;
  final List<BookingSlot> slots;
  const BookingDay({
    required this.date,
    required this.partySize,
    required this.bookingMinutes,
    required this.largestTable,
    required this.tooLarge,
    required this.defaultHours,
    required this.slots,
  });

  bool get anyFree => slots.any((s) => s.available);

  factory BookingDay.fromJson(Map<String, dynamic> j) => BookingDay(
    date: j['date']?.toString() ?? '',
    partySize: _int(j['partySize'], 1),
    bookingMinutes: _int(j['bookingMinutes'], 90),
    largestTable: j['largestTable'] is num
        ? (j['largestTable'] as num).toInt()
        : null,
    tooLarge: j['tooLarge'] == true,
    defaultHours: j['defaultHours'] == true,
    slots: [
      for (final s in (j['slots'] is List ? j['slots'] as List : const []))
        BookingSlot.fromJson(_map(s)),
    ],
  );
}

class TableBooking {
  final String id;
  final String ref;
  final String? businessName;
  final String? businessProfileId;
  final String? tableLabel;
  final int partySize;
  final DateTime startsAt;
  final DateTime endsAt;

  /// BOOKED | SEATED | CANCELLED | NO_SHOW
  final String status;
  final String? note;

  // What the restaurant sees.
  final String? guest;
  final String? phone;
  final String? tableId;

  /// Staff said yes to it.
  final bool confirmed;

  /// The guest booked in the app, so the app tells them.
  final bool inApp;
  const TableBooking({
    required this.id,
    required this.ref,
    required this.partySize,
    required this.startsAt,
    required this.endsAt,
    required this.status,
    this.businessName,
    this.businessProfileId,
    this.tableLabel,
    this.note,
    this.guest,
    this.phone,
    this.tableId,
    this.confirmed = false,
    this.inApp = false,
  });

  bool get isBooked => status == 'BOOKED';

  String get statusText => switch (status) {
    'BOOKED' => 'Booked',
    'SEATED' => 'Seated',
    'CANCELLED' => 'Cancelled',
    'NO_SHOW' => 'Missed',
    _ => status,
  };

  factory TableBooking.fromJson(Map<String, dynamic> j) {
    final table = _map(j['table']);
    final biz = _map(j['business']);
    final customer = _map(j['customer']);
    return TableBooking(
      id: j['id']?.toString() ?? '',
      ref: j['ref']?.toString() ?? '',
      businessName: biz['name']?.toString(),
      businessProfileId: (biz['id'] ?? j['businessProfileId'])?.toString(),
      tableLabel: table['label']?.toString(),
      partySize: _int(j['partySize'], 1),
      startsAt:
          _date(j['startsAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      endsAt:
          _date(j['endsAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      status: j['status']?.toString() ?? 'BOOKED',
      note: j['note']?.toString(),
      guest: (j['guestName'] ?? PersonName.of(customer))?.toString(),
      phone: j['phone']?.toString(),
      tableId: table['id']?.toString(),
      confirmed: j['confirmedAt'] != null,
      inApp: customer['id'] != null,
    );
  }
}

class WaitlistPlace {
  final String id;
  final String? businessProfileId;
  final String? businessName;
  final int partySize;

  /// WAITING | NOTIFIED | SEATED | LEFT | CANCELLED
  final String status;
  final int? position;
  final int? quotedWaitMinutes;
  final DateTime? notifiedAt;
  const WaitlistPlace({
    required this.id,
    required this.partySize,
    required this.status,
    this.businessProfileId,
    this.businessName,
    this.position,
    this.quotedWaitMinutes,
    this.notifiedAt,
  });

  /// Still in the queue, called or not.
  bool get waiting => status == 'WAITING' || called;

  /// The restaurant called the party: their table is ready.
  bool get called =>
      status == 'NOTIFIED' || (status == 'WAITING' && notifiedAt != null);

  factory WaitlistPlace.fromJson(Map<String, dynamic> j) {
    final biz = _map(j['business']);
    return WaitlistPlace(
      id: j['id']?.toString() ?? '',
      businessProfileId: biz['id']?.toString(),
      businessName: biz['name']?.toString(),
      partySize: _int(j['partySize'], 1),
      status: j['status']?.toString() ?? 'WAITING',
      position: j['position'] is num ? (j['position'] as num).toInt() : null,
      quotedWaitMinutes: j['quotedWaitMinutes'] is num
          ? (j['quotedWaitMinutes'] as num).toInt()
          : null,
      notifiedAt: _date(j['notifiedAt']),
    );
  }
}

class TableBookingService {
  TableBookingService(this._api);
  final ApiClient _api;

  static Map<String, dynamic> _body(String raw) {
    final decoded = raw.isEmpty ? null : jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
  }

  /// "2026-12-24" for a day (UTC: Ghana keeps GMT).
  static String dayKey(DateTime d) {
    final u = DateTime.utc(d.year, d.month, d.day);
    return u.toIso8601String().substring(0, 10);
  }

  Future<BookingDay> slots({
    required String bizId,
    required DateTime day,
    required int partySize,
  }) async {
    final q = Uri(
      queryParameters: {
        'bizId': bizId,
        'date': dayKey(day),
        'partySize': '$partySize',
      },
    ).query;
    final res = await _api.get('/dine-in/bookings/slots?$q');
    return BookingDay.fromJson(_body(res.body));
  }

  Future<TableBooking> book({
    required String bizId,
    required DateTime startsAt,
    required int partySize,
    String? note,
  }) async {
    final message = note?.trim() ?? '';
    bool matches(Map<String, dynamic> row) =>
        row['status'] == 'BOOKED' &&
        row['id'] is String &&
        (row['id'] as String).isNotEmpty &&
        row['ref'] is String &&
        (row['ref'] as String).isNotEmpty &&
        row['partySize'] == partySize &&
        _date(row['startsAt'])?.isAtSameMomentAs(startsAt) == true;
    try {
      final res = await _api.post('/dine-in/bookings', {
        'bizId': bizId,
        'startsAt': startsAt.toUtc().toIso8601String(),
        'partySize': partySize,
        if (message.isNotEmpty) 'note': message,
      });
      final body = _body(res.body);
      final row = _map(body['booking']);
      if (body['success'] == true && matches(row)) {
        return TableBooking.fromJson(row);
      }
    } catch (error) {
      if (error is ApiException &&
          error.statusCode >= 400 &&
          error.statusCode < 500 &&
          error.statusCode != 408) {
        rethrow;
      }
    }

    // A lost reply might follow a successful booking. Read once, never post twice.
    try {
      final body = _body((await _api.get('/dine-in/bookings/me')).body);
      if (body['success'] == true && body['bookings'] is List) {
        final found = (body['bookings'] as List)
            .map(_map)
            .where(
              (row) =>
                  matches(row) &&
                  _map(row['business'])['bizId'] == bizId &&
                  (row['note'] ?? '') == message,
            )
            .toList();
        if (found.length == 1) return TableBooking.fromJson(found.single);
      }
    } catch (_) {
      // The read also failed. Leave the outcome unknown.
    }
    throw ApiException(
      statusCode: 0,
      code: 'BOOKING_UNKNOWN',
      message:
          'We could not confirm your table. Check your bookings before trying again.',
    );
  }

  Future<List<TableBooking>> mine() async {
    final res = await _api.get('/dine-in/bookings/me');
    final list = _body(res.body)['bookings'];
    return [
      for (final b in (list is List ? list : const []))
        TableBooking.fromJson(_map(b)),
    ];
  }

  Future<TableBooking> cancel(String id) async {
    final res = await _api.post('/dine-in/bookings/$id/cancel', const {});
    return TableBooking.fromJson(_map(_body(res.body)['booking']));
  }

  Future<WaitlistPlace> joinWaitlist({
    required String bizId,
    required int partySize,
  }) async {
    final res = await _api.post('/dine-in/bookings/waitlist', {
      'bizId': bizId,
      'partySize': partySize,
    });
    return WaitlistPlace.fromJson(_map(_body(res.body)['entry']));
  }

  Future<List<WaitlistPlace>> myWaitlist() async {
    final res = await _api.get('/dine-in/bookings/waitlist/me');
    final list = _body(res.body)['entries'];
    return [
      for (final e in (list is List ? list : const []))
        WaitlistPlace.fromJson(_map(e)),
    ];
  }

  Future<WaitlistPlace> leaveWaitlist(String id) async {
    final res = await _api.post(
      '/dine-in/bookings/waitlist/$id/leave',
      const {},
    );
    return WaitlistPlace.fromJson(_map(_body(res.body)['entry']));
  }
}

final tableBookingServiceProvider = Provider<TableBookingService>(
  (ref) => TableBookingService(ref.read(apiClientProvider)),
);

/// What a refusal means to a guest.
String bookingErrorText(Object error) {
  if (error is ApiException) {
    switch (error.code) {
      case 'NO_TABLE':
      case 'SLOT_FULL':
        return 'That time has just gone. Choose another.';
      case 'OUTSIDE_HOURS':
        return 'That time is outside the opening hours.';
      case 'TOO_SOON':
        return 'That time is too soon. Choose a later one.';
      case 'TOO_MANY_BOOKINGS':
        return 'You already have three bookings here. Cancel one first.';
      case 'BOOKINGS_OFF':
        return 'This restaurant is not taking bookings right now.';
      case 'OWN_BUSINESS':
        return 'You cannot book a table at your own restaurant.';
      case 'BOOKING_NOT_OPEN':
        return 'This booking has already changed.';
    }
    return error.message;
  }
  return 'Bookings could not be reached. Check your connection and try again.';
}
