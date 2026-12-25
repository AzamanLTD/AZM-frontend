// =============================================================================
// RIDE CREW: today's trips on the conductor's phone, and the taps waiting to
// be sent.
//
// A trip is the server's manifest (services/transitBoardingService.js
// buildTripManifest): the trip, and every passenger with their seats and
// whether they have boarded. The phone keeps the last one it downloaded, so
// the passenger list and boarding by scan still work in a yard with no
// signal.
//
// A tap (a status, or a scanned pass) is queued with the time it happened and
// an id made on the phone, then sent in order when there is a connection.
// The server treats a repeated id as already done, so sending twice is safe.
// =============================================================================

import 'dart:convert';
import 'dart:math';

/// One passenger booking on a trip (one person or a family on one booking).
class CrewPassenger {
  final String bookingId;
  final String bookingRef;
  final String status; // CONFIRMED, IN_PROGRESS (boarded), COMPLETED, NO_SHOW
  final String? name;
  final String? azamanId;
  final List<(String seatId, String? name)> seats;
  final bool paid;

  /// Boarded on this phone and not yet confirmed by the server.
  final bool boardedHere;

  const CrewPassenger({
    required this.bookingId,
    required this.bookingRef,
    required this.status,
    required this.seats,
    this.name,
    this.azamanId,
    this.paid = false,
    this.boardedHere = false,
  });

  bool get boarded =>
      boardedHere || status == 'IN_PROGRESS' || status == 'COMPLETED';
  bool get waiting => !boarded && status == 'CONFIRMED';

  CrewPassenger copyWith({String? status, bool? boardedHere}) => CrewPassenger(
    bookingId: bookingId,
    bookingRef: bookingRef,
    status: status ?? this.status,
    seats: seats,
    name: name,
    azamanId: azamanId,
    paid: paid,
    boardedHere: boardedHere ?? this.boardedHere,
  );

  /// "3A · 3B · 3C"
  String get seatText => seats.map((s) => s.$1).join(' · ');

  factory CrewPassenger.fromJson(Map<String, dynamic> j) {
    final p = j['passenger'] as Map<String, dynamic>?;
    final name =
        [
              p?['displayName'],
              p?['legalName'],
              p?['username'],
              j['name'],
              if (p == null) j['buyerName'],
            ]
            .map((v) => v?.toString().trim() ?? '')
            .firstWhere((v) => v.isNotEmpty && v != 'null', orElse: () => '');
    return CrewPassenger(
      bookingId: '${j['id'] ?? j['bookingId'] ?? ''}',
      bookingRef: '${j['bookingRef'] ?? ''}',
      status: '${j['status'] ?? 'CONFIRMED'}',
      name: name.isEmpty ? null : name,
      azamanId: (p?['azamanId'] ?? j['azamanId'])?.toString(),
      seats: [
        for (final s in (j['seats'] as List? ?? const []))
          if (s is Map) ('${s['seatId']}', s['passengerName']?.toString()),
      ],
      paid: j['paid'] == true,
      boardedHere: j['boardedHere'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': bookingId,
    'bookingRef': bookingRef,
    'status': status,
    'name': name,
    'azamanId': azamanId,
    'seats': [
      for (final s in seats) {'seatId': s.$1, 'passengerName': s.$2},
    ],
    'paid': paid,
    'boardedHere': boardedHere,
  };
}

/// One trip of the day, as the conductor sees it.
class CrewTrip {
  final String id;
  final String routeName;
  final String origin;
  final String destination;
  final DateTime departureAt;
  final String status;
  final List<CrewPassenger> passengers;

  const CrewTrip({
    required this.id,
    required this.routeName,
    required this.origin,
    required this.destination,
    required this.departureAt,
    required this.status,
    required this.passengers,
  });

  /// Passengers who are booked (not no-shows), counted by seat.
  int get seatsBooked => passengers
      .where((p) => p.status != 'NO_SHOW')
      .fold(0, (n, p) => n + p.seats.length);
  int get seatsBoarded =>
      passengers.where((p) => p.boarded).fold(0, (n, p) => n + p.seats.length);

  bool get hasLeft => status == 'DEPARTED' || status == 'ARRIVED';

  CrewTrip copyWith({String? status, List<CrewPassenger>? passengers}) =>
      CrewTrip(
        id: id,
        routeName: routeName,
        origin: origin,
        destination: destination,
        departureAt: departureAt,
        status: status ?? this.status,
        passengers: passengers ?? this.passengers,
      );

  factory CrewTrip.fromManifest(Map<String, dynamic> m) {
    final t = (m['trip'] as Map<String, dynamic>?) ?? m;
    return CrewTrip(
      id: '${t['id'] ?? ''}',
      routeName: '${t['routeName'] ?? ''}',
      origin: '${t['origin'] ?? ''}',
      destination: '${t['destination'] ?? ''}',
      departureAt:
          DateTime.tryParse('${t['departureAt']}')?.toLocal() ??
          DateTime.fromMillisecondsSinceEpoch(0),
      status: '${t['status'] ?? 'SCHEDULED'}',
      passengers: [
        for (final p in (m['passengers'] as List? ?? const []))
          if (p is Map<String, dynamic>) CrewPassenger.fromJson(p),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'trip': {
      'id': id,
      'routeName': routeName,
      'origin': origin,
      'destination': destination,
      'departureAt': departureAt.toUtc().toIso8601String(),
      'status': status,
    },
    'passengers': [for (final p in passengers) p.toJson()],
  };
}

/// Something done on the phone, waiting to be sent.
class CrewTap {
  /// 'status' or 'board'.
  final String kind;
  final String eventId;
  final String tripId;
  final DateTime at;

  // A status tap.
  final String? status;
  final int? minutes;
  final String? reason;

  // A scanned pass.
  final String? token;
  final String? bookingId;

  const CrewTap({
    required this.kind,
    required this.eventId,
    required this.tripId,
    required this.at,
    this.status,
    this.minutes,
    this.reason,
    this.token,
    this.bookingId,
  });

  factory CrewTap.status({
    required String tripId,
    required String status,
    required DateTime at,
    int? minutes,
    String? reason,
  }) => CrewTap(
    kind: 'status',
    eventId: newCrewEventId(),
    tripId: tripId,
    at: at,
    status: status,
    minutes: minutes,
    reason: reason,
  );

  factory CrewTap.board({
    required String tripId,
    required String bookingId,
    required String token,
    required DateTime at,
  }) => CrewTap(
    kind: 'board',
    eventId: newCrewEventId(),
    tripId: tripId,
    at: at,
    token: token,
    bookingId: bookingId,
  );

  factory CrewTap.fromJson(Map<String, dynamic> j) => CrewTap(
    kind: '${j['kind']}',
    eventId: '${j['eventId']}',
    tripId: '${j['tripId']}',
    at: DateTime.tryParse('${j['at']}')?.toLocal() ?? DateTime.now(),
    status: j['status']?.toString(),
    minutes: j['minutes'] is num ? (j['minutes'] as num).toInt() : null,
    reason: j['reason']?.toString(),
    token: j['token']?.toString(),
    bookingId: j['bookingId']?.toString(),
  );

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'eventId': eventId,
    'tripId': tripId,
    'at': at.toUtc().toIso8601String(),
    'status': ?status,
    'minutes': ?minutes,
    'reason': ?reason,
    'token': ?token,
    'bookingId': ?bookingId,
  };
}

final _rand = Random.secure();

/// An id the phone makes for a tap: letters and digits, 24 long.
String newCrewEventId() {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  return 'crew-${List.generate(19, (_) => chars[_rand.nextInt(chars.length)]).join()}';
}

/// Whether [raw] claims to be a counter ticket, readable or not.
bool isCounterTicket(String raw) =>
    raw.trim().toUpperCase().startsWith('AZT1.');

/// A ticket's reference as the server writes it, from what was typed:
/// "AZM-20261225-123456789" with or without its letters and lines, or the short
/// "TRN-1A2B3C4D" of tickets sold before. Null when it is neither.
String? readTicketReference(String typed) {
  final t = typed.toUpperCase().replaceAll(RegExp(r'\s'), '');
  final long = RegExp(r'^(?:AZM)?-?(\d{8})-?(\d{9})$').firstMatch(t);
  if (long != null) return 'AZM-${long[1]}-${long[2]}';
  final short = RegExp(r'^(?:TRN-?)?([0-9A-F]{8})$').firstMatch(t);
  return short == null ? null : 'TRN-${short[1]}';
}

/// The two parts of a counter ticket's QR, `AZT1.<booking ref>.<code>`, as the
/// server reads it (services/transitCounterSaleService.js parseTicket). Null
/// when it is anything else.
///
/// The code is what boards the passenger: it is held only while a scan is
/// being checked, and is never queued, saved or logged.
({String bookingRef, String code})? readCounterTicket(String raw) {
  final m = RegExp(
    r'^AZT1\.(AZM-\d{8}-\d{9}|TRN-[0-9A-F]{8})\.([A-Z0-9]{6})$',
  ).firstMatch(raw.trim().toUpperCase());
  return m == null ? null : (bookingRef: m[1]!, code: m[2]!);
}

/// What a signed boarding pass says about itself, read without the signing
/// key (the server checks the signature when the scan is sent). Null when it
/// is not a boarding pass.
({String bookingId, String tripId, DateTime? expiresAt})? readBoardingPass(
  String token,
) {
  final dot = token.indexOf('.');
  if (dot <= 0) return null;
  try {
    final part = token.substring(0, dot);
    final padded = part.padRight((part.length + 3) ~/ 4 * 4, '=');
    final json = jsonDecode(utf8.decode(base64Url.decode(padded)));
    if (json is! Map || json['typ'] != 'TRANSIT_CHECKIN') return null;
    final bid = json['bid']?.toString();
    final tid = json['tid']?.toString();
    if (bid == null || bid.isEmpty || tid == null || tid.isEmpty) return null;
    final exp = json['exp'];
    return (
      bookingId: bid,
      tripId: tid,
      expiresAt: exp is num
          ? DateTime.fromMillisecondsSinceEpoch(exp.toInt())
          : null,
    );
  } catch (_) {
    return null;
  }
}
