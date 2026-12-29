// =============================================================================
// AZAMAN — MARKETPLACE BOOKING MODELS (2026-07-02)
//
// Models for the marketplace booking lifecycle overhaul:
//   - TransitTrip: scheduled departure for a vehicle
//   - TransitSeat: individual seat with availability status
//   - SeatAvailability: full seat map for a trip
//   - CheckInToken: HMAC-signed QR token for reservation check-in
//   - CheckInResult: result of a business check-in scan
//   - AzamanIdSearchResult: manual AZM-ID search result
//   - BookSeatResult: transit seat booking result
//   - BusinessStory: story linked to a business (viral loop)
// =============================================================================

import 'package:azaman/utils/person_name.dart';
import 'package:azaman/utils/picture_size.dart' show videoStillUrl;
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/models/hotel_models.dart' show StayPrice;
import 'package:azaman/models/stay_when.dart';

// ── HELPERS ──────────────────────────────────────────────────────────────────

DateTime _toDate(dynamic v) {
  if (v == null) return DateTime.fromMillisecondsSinceEpoch(0);
  return DateTime.tryParse(v.toString()) ??
      DateTime.fromMillisecondsSinceEpoch(0);
}

double _toDouble(dynamic v) {
  if (v == null) return 0.0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0.0;
}

/// An exact cedi amount as the server sends it ("120.00"), or null. Money
/// stays a string end to end; it is never rebuilt from a double.
String? _ghsOrNull(dynamic v) {
  if (v == null) return null;
  final t = v.toString().trim();
  return RegExp(r'^\d+\.\d{2}$').hasMatch(t) ? t : null;
}

int _toInt(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}

// ── TRANSIT TRIP ─────────────────────────────────────────────────────────────

enum TripStatus { scheduled, departed, completed, cancelled }

class TransitTrip {
  final String id;
  final String businessProfileId;
  final String vehicleId;
  final String routeName;
  final String origin;
  final String destination;
  final DateTime departureAt;
  final DateTime? arrivalAt;
  final double fareUsdc;

  /// The trip's cedi fare ("120.00") when the operator priced it in cedis;
  /// null for a trip from before cedi fares (still priced in USDC).
  final String? fareGhs;
  final int availableSeats;
  final TripStatus status;
  final String? vehicleType;
  final String? vehicleMake;
  final String? vehicleModel;
  final String? operatorName;
  final String? operatorLiveryName;
  final String? operatorAccentHex;
  final String? vehicleColor;
  final String? vehicleImageUrl;
  final String? driverName;
  final String? driverPhotoUrl;
  // ── Added 2026-08-23: vehicle & crew info for header strip ──
  final String? plateNumber;
  final String? coDriverName;
  final String? coDriverPhotoUrl;
  final int bookingCount;

  /// The operator is one of Azaman's own testing businesses (shown with its tag).
  final bool isTesting;

  const TransitTrip({
    required this.id,
    required this.businessProfileId,
    required this.vehicleId,
    required this.routeName,
    required this.origin,
    required this.destination,
    required this.departureAt,
    this.arrivalAt,
    required this.fareUsdc,
    this.fareGhs,
    required this.availableSeats,
    required this.status,
    this.vehicleType,
    this.vehicleMake,
    this.vehicleModel,
    this.operatorName,
    this.operatorLiveryName,
    this.operatorAccentHex,
    this.vehicleColor,
    this.vehicleImageUrl,
    this.driverName,
    this.driverPhotoUrl,
    this.plateNumber,
    this.coDriverName,
    this.coDriverPhotoUrl,
    this.bookingCount = 0,
    this.isTesting = false,
  });

  String get vehicleLabel {
    final parts = [
      vehicleMake,
      vehicleModel,
    ].where((p) => p != null && p.isNotEmpty);
    if (parts.isNotEmpty) return parts.join(' ');
    final type = vehicleType?.trim();
    return type == null || type.isEmpty || type == 'null' ? 'Coach' : type;
  }

  String get routeLabel => '$origin \u2192 $destination';

  static TripStatus _parseStatus(String? s) {
    switch (s) {
      case 'DEPARTED':
        return TripStatus.departed;
      case 'COMPLETED':
        return TripStatus.completed;
      case 'CANCELLED':
        return TripStatus.cancelled;
      default:
        return TripStatus.scheduled;
    }
  }

  factory TransitTrip.fromJson(Map<String, dynamic> json) {
    final op = json['operator'] as Map<String, dynamic>?;
    final legacy = json['businessProfile'] as Map<String, dynamic>?;
    final vehicle = json['vehicle'] as Map<String, dynamic>?;
    final count = json['_count'] as Map<String, dynamic>?;
    return TransitTrip(
      id: json['id'] as String? ?? '',
      businessProfileId: json['businessProfileId'] as String? ?? '',
      vehicleId: json['vehicleId'] as String? ?? '',
      routeName: json['routeName'] as String? ?? '',
      origin: json['origin'] as String? ?? '',
      destination: json['destination'] as String? ?? '',
      departureAt: _toDate(json['departureAt']).toLocal(),
      arrivalAt: json['arrivalAt'] != null
          ? _toDate(json['arrivalAt']).toLocal()
          : null,
      fareUsdc: _toDouble(json['fareUsdc']),
      fareGhs: _ghsOrNull(json['fareGhs']),
      availableSeats: _toInt(json['availableSeats']),
      status: _parseStatus(json['status'] as String?),
      vehicleType: vehicle?['type']?.toString(),
      vehicleMake: vehicle?['make']?.toString(),
      vehicleModel: vehicle?['model']?.toString(),
      operatorName: (op?['name'] ?? legacy?['businessName'])?.toString().trim(),
      isTesting: op?['isTesting'] == true || legacy?['isTesting'] == true,
      operatorLiveryName: op?['liveryName']?.toString().trim(),
      operatorAccentHex: op?['accentColor']?.toString(),
      vehicleColor: vehicle?['color']?.toString(),
      vehicleImageUrl: vehicle?['generic'] == true
          ? null
          : vehicle?['imageUrl']?.toString().trim(),
      driverName: vehicle?['driverName']?.toString(),
      driverPhotoUrl: vehicle?['driverPhotoUrl']?.toString(),
      plateNumber: vehicle?['plateNumber']?.toString(),
      coDriverName: vehicle?['coDriverName']?.toString(),
      coDriverPhotoUrl: vehicle?['coDriverPhotoUrl']?.toString(),
      bookingCount: count?['bookings'] != null ? _toInt(count!['bookings']) : 0,
    );
  }
}

// ── TRANSIT SEAT ─────────────────────────────────────────────────────────────

/// [held]: another passenger is holding the seat while they pay; it is not
/// for sale until their hold ends.
enum SeatStatus { available, occupied, blocked, held }

/// [none] is a cell the operator marked as empty space or walkway in the
/// seat-map editor ("NONE"). It is not a seat and is never drawn as one.
enum SeatType { window, aisle, extra, none }

enum SeatTier { economy, standard, vip }

class TransitSeat {
  final String seatId;
  final int row;
  final int col;
  final SeatType type;
  final SeatStatus status;
  final SeatTier tier;
  final double fare;

  /// The seat's cedi fare ("150.00") on a trip priced in cedis.
  final String? fareGhs;

  /// The viewer holds this seat (their own hold, still running).
  final bool heldByYou;
  final DateTime? holdExpiresAt;

  const TransitSeat({
    required this.seatId,
    required this.row,
    required this.col,
    required this.type,
    required this.status,
    this.tier = SeatTier.economy,
    this.fare = 0,
    this.fareGhs,
    this.heldByYou = false,
    this.holdExpiresAt,
  });

  /// An operator-marked empty cell, not a seat.
  bool get isSpace => type == SeatType.none;

  static SeatType _parseType(String? s) {
    switch (s?.toUpperCase()) {
      case 'WINDOW':
        return SeatType.window;
      case 'AISLE':
        return SeatType.aisle;
      case 'NONE':
      case 'EMPTY':
        return SeatType.none;
      default:
        return SeatType.extra;
    }
  }

  static SeatTier _parseTier(String? s) {
    switch (s?.toUpperCase()) {
      case 'VIP':
        return SeatTier.vip;
      case 'STANDARD':
        return SeatTier.standard;
      default:
        return SeatTier.economy;
    }
  }

  static SeatStatus _parseStatus(String? s) {
    switch (s?.toUpperCase()) {
      case 'OCCUPIED':
        return SeatStatus.occupied;
      case 'BLOCKED':
        return SeatStatus.blocked;
      case 'HELD':
        return SeatStatus.held;
      default:
        return SeatStatus.available;
    }
  }

  factory TransitSeat.fromJson(Map<String, dynamic> json) {
    return TransitSeat(
      seatId: json['seatId'] as String? ?? '',
      row: _toInt(json['row']),
      col: _toInt(json['col']),
      type: _parseType(json['type']?.toString()),
      status: _parseStatus(json['status']?.toString()),
      tier: _parseTier(json['tier']?.toString()),
      fare: _toDouble(json['fare']),
      fareGhs: _ghsOrNull(json['fareGhs']),
      heldByYou: json['heldByYou'] == true,
      holdExpiresAt: json['holdExpiresAt'] == null
          ? null
          : DateTime.tryParse(json['holdExpiresAt'].toString()),
    );
  }
}

// ── SEAT AVAILABILITY RESPONSE ───────────────────────────────────────────────

class SeatAvailability {
  final String tripId;
  final List<TransitSeat> seats;
  final int availableCount;
  final int totalSeats;
  final String tripStatus;
  final double fareUsdc;
  final Map<String, double> tierFares;

  /// 'GHS' when the trip is priced in cedis, else 'USDC'.
  final String currency;
  final String? fareGhs;
  final Map<String, String> tierFaresGhs;

  bool get isCedi => currency == 'GHS' && fareGhs != null;

  const SeatAvailability({
    required this.tripId,
    required this.seats,
    required this.availableCount,
    required this.totalSeats,
    required this.tripStatus,
    required this.fareUsdc,
    this.tierFares = const {},
    this.currency = 'USDC',
    this.fareGhs,
    this.tierFaresGhs = const {},
  });

  factory SeatAvailability.fromJson(Map<String, dynamic> json) {
    final seatsList = json['seats'] as List? ?? [];
    final tierFaresJson = json['tierFares'] as Map? ?? {};
    return SeatAvailability(
      tripId: json['tripId'] as String? ?? '',
      seats: seatsList
          .map((s) => TransitSeat.fromJson(s as Map<String, dynamic>))
          .toList(),
      availableCount: _toInt(json['availableCount']),
      totalSeats: _toInt(json['totalSeats']),
      tripStatus: json['tripStatus'] as String? ?? 'SCHEDULED',
      fareUsdc: _toDouble(json['fareUsdc']),
      tierFares: tierFaresJson.map(
        (k, v) => MapEntry(k.toString(), _toDouble(v)),
      ),
      currency: json['currency']?.toString() == 'GHS' ? 'GHS' : 'USDC',
      fareGhs: _ghsOrNull(json['fareGhs']),
      tierFaresGhs: {
        for (final e in (json['tierFaresGhs'] as Map? ?? const {}).entries)
          if (_ghsOrNull(e.value) != null)
            e.key.toString(): _ghsOrNull(e.value)!,
      },
    );
  }
}

// ── CHECK-IN TOKEN ───────────────────────────────────────────────────────────

class CheckInToken {
  final String token;
  final String qrPayload;
  final String azamanId;
  final String reservationRef;
  final DateTime expiresAt;
  final String? businessName;
  final String? businessLogoUrl;

  const CheckInToken({
    required this.token,
    required this.qrPayload,
    required this.azamanId,
    required this.reservationRef,
    required this.expiresAt,
    this.businessName,
    this.businessLogoUrl,
  });

  factory CheckInToken.fromJson(Map<String, dynamic> json) {
    return CheckInToken(
      token: json['token'] as String? ?? '',
      qrPayload: json['qrPayload'] as String? ?? '',
      azamanId: json['azamanId'] as String? ?? '',
      reservationRef: json['reservationRef'] as String? ?? '',
      expiresAt: _toDate(json['expiresAt']),
      businessName: json['businessName']?.toString(),
      businessLogoUrl: json['businessLogoUrl']?.toString(),
    );
  }
}

// ── CHECK-IN RESULT ──────────────────────────────────────────────────────────

class CheckInResult {
  final bool success;

  /// A transit passenger boarded (rather than a hotel guest checked in).
  final bool isTransit;
  final String? customerAzamanId;
  final String? customerUsername;
  final String? customerProfilePictureUrl;
  final String? businessName;
  final String reservationRef;
  final String status;
  final DateTime? checkedInAt;

  /// Boarded by staff after an ID check (not by the passenger's QR).
  final bool boardedByIdCheck;

  /// Hours after departure an unconfirmed ID-check fare is held before it
  /// is paid to the operator (the passenger's window to report it).
  final int? fareHeldHours;

  const CheckInResult({
    required this.success,
    this.isTransit = false,
    this.customerAzamanId,
    this.customerUsername,
    this.customerProfilePictureUrl,
    this.businessName,
    required this.reservationRef,
    required this.status,
    this.checkedInAt,
    this.boardedByIdCheck = false,
    this.fareHeldHours,
  });

  /// The same result, naming the passenger staff just checked.
  CheckInResult withPassenger(PassengerIdCard? p) => p == null
      ? this
      : CheckInResult(
          success: success,
          isTransit: isTransit,
          customerAzamanId: p.azamanId.isEmpty ? customerAzamanId : p.azamanId,
          customerUsername: p.shownName,
          customerProfilePictureUrl:
              p.profilePictureUrl ?? customerProfilePictureUrl,
          businessName: businessName,
          reservationRef: reservationRef,
          status: status,
          checkedInAt: checkedInAt,
          boardedByIdCheck: boardedByIdCheck,
          fareHeldHours: fareHeldHours,
        );

  factory CheckInResult.fromJson(Map<String, dynamic> json) {
    final reservation = json['reservation'] as Map<String, dynamic>?;
    final customer = reservation?['customer'] as Map<String, dynamic>?;
    final business = reservation?['businessProfile'] as Map<String, dynamic>?;
    return CheckInResult(
      success: json['success'] == true,
      customerAzamanId:
          json['customerAzamanId']?.toString() ??
          customer?['azamanId']?.toString(),
      customerUsername: PersonName.of(customer),
      customerProfilePictureUrl: customer?['profilePictureUrl']?.toString(),
      businessName: business?['businessName']?.toString(),
      reservationRef: reservation?['reservationRef'] as String? ?? '',
      status: reservation?['status'] as String? ?? '',
      checkedInAt: reservation?['checkedInAt'] != null
          ? _toDate(reservation!['checkedInAt'])
          : null,
    );
  }
}

// ── AZM-ID SEARCH RESULT ─────────────────────────────────────────────────────

class AzamanIdSearchResult {
  final String customerId;
  final String username;
  final String azamanId;
  final String? profilePictureUrl;
  final List<SearchReservation> reservations;

  /// The passenger's name as they show it, and the name on their ID (sent
  /// only when they hold a booking with this business).
  final String? displayName;
  final String? legalName;
  final bool idVerified;

  /// Their upcoming trips with this business (boarding by ID check).
  final List<TransitPassengerBooking> transitBookings;

  /// False when the business boards by QR code only.
  final bool allowIdCheck;

  const AzamanIdSearchResult({
    required this.customerId,
    required this.username,
    required this.azamanId,
    this.profilePictureUrl,
    required this.reservations,
    this.displayName,
    this.legalName,
    this.idVerified = false,
    this.transitBookings = const [],
    this.allowIdCheck = true,
  });

  String get shownName =>
      (displayName?.trim().isNotEmpty ?? false) ? displayName! : username;

  /// The passenger as staff check them, for a booking that carries none.
  PassengerIdCard get card => PassengerIdCard(
    azamanId: azamanId,
    username: username,
    displayName: displayName,
    legalName: legalName,
    profilePictureUrl: profilePictureUrl,
    idVerified: idVerified,
  );

  factory AzamanIdSearchResult.fromJson(Map<String, dynamic> json) {
    final customer = json['customer'] as Map<String, dynamic>? ?? {};
    final reservationsList = json['reservations'] as List? ?? [];
    final trips = json['transitBookings'] as List? ?? const [];
    final policy = json['boardingPolicy'];
    return AzamanIdSearchResult(
      customerId: customer['id']?.toString() ?? '',
      username: PersonName.of(customer) ?? 'Unknown',
      azamanId: customer['azamanId']?.toString() ?? '',
      profilePictureUrl: customer['profilePictureUrl']?.toString(),
      reservations: reservationsList
          .map((r) => SearchReservation.fromJson(r as Map<String, dynamic>))
          .toList(),
      displayName: customer['displayName']?.toString(),
      legalName: customer['legalName']?.toString(),
      idVerified: customer['idVerified'] == true,
      transitBookings: trips
          .whereType<Map>()
          .map(
            (t) =>
                TransitPassengerBooking.fromJson(Map<String, dynamic>.from(t)),
          )
          .toList(growable: false),
      allowIdCheck: !(policy is Map && policy['allowIdCheck'] == false),
    );
  }
}

// ── ID-CHECK BOARDING (beside the passenger's QR) ────────────────────────────

/// What staff check a passenger against: the account photo, AZM-ID and
/// names. [legalName] is the name on their ID.
class PassengerIdCard {
  final String azamanId;
  final String? username;
  final String? displayName;
  final String? legalName;
  final String? profilePictureUrl;
  final bool idVerified;

  const PassengerIdCard({
    required this.azamanId,
    this.username,
    this.displayName,
    this.legalName,
    this.profilePictureUrl,
    this.idVerified = false,
  });

  String get shownName => (displayName?.trim().isNotEmpty ?? false)
      ? displayName!
      : ((username?.trim().isNotEmpty ?? false) ? username! : azamanId);

  factory PassengerIdCard.fromJson(Map<String, dynamic> json) =>
      PassengerIdCard(
        azamanId: json['azamanId']?.toString() ?? '',
        username: json['username']?.toString(),
        displayName: json['displayName']?.toString(),
        legalName: json['legalName']?.toString(),
        profilePictureUrl: json['profilePictureUrl']?.toString(),
        idVerified: json['idVerified'] == true,
      );
}

/// One of a passenger's trips with this business, as staff see it when
/// they look the passenger up by AZM-ID.
class TransitPassengerBooking {
  final String id;
  final String bookingRef;
  final String status;
  final String origin;
  final String destination;
  final DateTime? departureAt;
  final List<String> seatIds;
  final double amountUsdc;

  /// HELD, PAID_OUT, REPORTED, REFUNDED or UNPAID; CASH for a counter ticket
  /// and PAID_DIRECT for a fare the operator recorded as paid to them.
  final String payment;
  final PassengerIdCard? passenger;
  final String? boardingMethod;
  final DateTime? boardedAt;

  /// Staff may board this passenger by ID check now (CONFIRMED, inside the
  /// boarding window, and the business allows it).
  final bool canBoardById;
  final DateTime? boardingOpensAt;
  final DateTime? boardingClosesAt;

  const TransitPassengerBooking({
    required this.id,
    required this.bookingRef,
    required this.status,
    required this.origin,
    required this.destination,
    required this.amountUsdc,
    this.departureAt,
    this.seatIds = const [],
    this.payment = 'UNPAID',
    this.passenger,
    this.boardingMethod,
    this.boardedAt,
    this.canBoardById = false,
    this.boardingOpensAt,
    this.boardingClosesAt,
  });

  /// Paid to the operator themselves, not through Azaman.
  bool get isPaidToOperator => payment == 'PAID_DIRECT' || payment == 'CASH';

  bool get isPaid =>
      payment == 'HELD' ||
      payment == 'PAID_OUT' ||
      payment == 'REPORTED' ||
      isPaidToOperator;
  bool get isWaiting => status.toUpperCase() == 'CONFIRMED';
  bool get isOnBoard => status.toUpperCase() == 'IN_PROGRESS';

  factory TransitPassengerBooking.fromJson(Map<String, dynamic> json) {
    DateTime? d(Object? v) => v == null ? null : DateTime.tryParse('$v');
    final seats = json['seats'] as List? ?? const [];
    final passenger = json['passenger'];
    final boarding = json['boarding'];
    final window = json['boardingWindow'];
    return TransitPassengerBooking(
      id: json['id']?.toString() ?? '',
      bookingRef: json['bookingRef']?.toString() ?? '',
      status: json['status']?.toString() ?? 'CONFIRMED',
      origin: json['origin']?.toString() ?? '',
      destination: json['destination']?.toString() ?? '',
      departureAt: d(json['departureAt']),
      seatIds: seats
          .map((s) => s is Map ? s['seatId']?.toString() : null)
          .whereType<String>()
          .toList(growable: false),
      amountUsdc: _toDouble(json['amountUsdc']),
      payment: json['payment']?.toString() ?? 'UNPAID',
      passenger: passenger is Map
          ? PassengerIdCard.fromJson(Map<String, dynamic>.from(passenger))
          : null,
      boardingMethod: boarding is Map ? boarding['method']?.toString() : null,
      boardedAt: boarding is Map ? d(boarding['at']) : null,
      canBoardById: json['canBoardById'] == true,
      boardingOpensAt: window is Map ? d(window['opensAt']) : null,
      boardingClosesAt: window is Map ? d(window['closesAt']) : null,
    );
  }
}

class SearchReservation {
  final String id;
  final String reservationRef;
  final String status;
  final DateTime startDatetime;
  final double amountUsdc;

  const SearchReservation({
    required this.id,
    required this.reservationRef,
    required this.status,
    required this.startDatetime,
    required this.amountUsdc,
  });

  factory SearchReservation.fromJson(Map<String, dynamic> json) {
    return SearchReservation(
      id: json['id'] as String? ?? '',
      reservationRef: json['reservationRef'] as String? ?? '',
      status: json['status'] as String? ?? '',
      startDatetime: _toDate(json['startDatetime']),
      amountUsdc: _toDouble(json['amountUsdc']),
    );
  }
}

// ── BOOK SEAT RESULT ─────────────────────────────────────────────────────────

class BookSeatResult {
  final bool success;
  final String bookingId;
  final String bookingRef;
  final List<String> seatIds;
  final double totalFare;
  final String status;

  /// Present when the seats were paid in the same request (wallet pay):
  /// what left the passenger's wallet, fare plus booking fee.
  final double? paidTotalUsdc;
  final double? paidFeeUsdc;

  /// A cedi payment: what left the cedi wallet ("162.00") and the fee.
  final String? paidTotalGhs;
  final String? paidFeeGhs;

  /// The cedi fare of an unpaid booking ("300.00"), owed to the operator.
  /// Null when the server sent none.
  final String? totalFareGhs;

  /// Until when the server keeps the seats if the operator has not confirmed
  /// them. Null when it did not say.
  final DateTime? heldUntil;

  const BookSeatResult({
    required this.success,
    required this.bookingId,
    required this.bookingRef,
    required this.seatIds,
    required this.totalFare,
    required this.status,
    this.paidTotalUsdc,
    this.paidFeeUsdc,
    this.paidTotalGhs,
    this.paidFeeGhs,
    this.totalFareGhs,
    this.heldUntil,
  });

  bool get paid => paidTotalUsdc != null || paidTotalGhs != null;

  factory BookSeatResult.fromJson(Map<String, dynamic> json) {
    final booking = json['booking'] as Map<String, dynamic>? ?? {};
    final payment = json['payment'] as Map<String, dynamic>?;
    return BookSeatResult(
      success: json['success'] == true,
      bookingId: booking['id'] as String? ?? '',
      bookingRef: booking['bookingRef'] as String? ?? '',
      seatIds:
          (json['seatIds'] as List?)?.map((s) => s.toString()).toList() ?? [],
      totalFare: _toDouble(json['totalFare']),
      status: booking['status'] as String? ?? 'PENDING',
      paidTotalUsdc: payment == null || payment['currency'] == 'GHS'
          ? null
          : _toDouble(payment['totalUsdc']),
      paidFeeUsdc: payment == null || payment['currency'] == 'GHS'
          ? null
          : _toDouble(payment['feeUsdc']),
      paidTotalGhs: payment == null ? null : _ghsOrNull(payment['totalGhs']),
      paidFeeGhs: payment == null ? null : _ghsOrNull(payment['feeGhs']),
      totalFareGhs: _ghsOrNull(json['totalFareGhs']),
      heldUntil: DateTime.tryParse(
        '${json['heldUntil'] ?? booking['expiresAt'] ?? ''}',
      ),
    );
  }
}

// ── WALLET PAY QUOTE ─────────────────────────────────────────────────────────

/// What booking these seats with wallet pay charges, from
/// GET /marketplace/transit/trips/:id/quote — the same seat pricing and fee
/// function the booking uses, so the dock shows exactly what will leave the
/// wallet.
class TransitPaymentQuote {
  final List<String> seatIds;
  final double fareUsdc;
  final double feeUsdc;
  final double feePct;
  final double totalUsdc;
  final double availableUsdc;
  final bool canPay;

  /// 'GHS' for a trip priced in cedis: the cedi figures below are exact
  /// strings and the USDC ones are zero.
  final String currency;
  final String? fareGhs;
  final String? feeGhs;
  final String? totalGhs;

  /// The cedi wallet's balance; null when the server has no figure.
  final String? availableGhs;

  /// Whether cedi wallet purchases are switched on.
  final bool cediPayEnabled;

  bool get isCedi => currency == 'GHS' && totalGhs != null;

  /// What the cedi wallet is short by, in pesewas (0 when it covers it or
  /// the balance is unknown).
  int get shortfallPesewas {
    final total = ghsToPesewas(totalGhs);
    final have = ghsToPesewas(availableGhs);
    if (total == null || have == null) return 0;
    return total > have ? total - have : 0;
  }

  const TransitPaymentQuote({
    required this.seatIds,
    required this.fareUsdc,
    required this.feeUsdc,
    required this.feePct,
    required this.totalUsdc,
    required this.availableUsdc,
    required this.canPay,
    this.currency = 'USDC',
    this.fareGhs,
    this.feeGhs,
    this.totalGhs,
    this.availableGhs,
    this.cediPayEnabled = false,
  });

  /// What the wallet is short by, or zero.
  double get shortfallUsdc =>
      totalUsdc > availableUsdc ? totalUsdc - availableUsdc : 0;

  factory TransitPaymentQuote.fromJson(Map<String, dynamic> json) =>
      TransitPaymentQuote(
        seatIds:
            (json['seatIds'] as List?)?.map((s) => s.toString()).toList() ??
            const [],
        fareUsdc: _toDouble(json['fareUsdc']),
        feeUsdc: _toDouble(json['feeUsdc']),
        feePct: _toDouble(json['feePct']),
        totalUsdc: _toDouble(json['totalUsdc']),
        availableUsdc: _toDouble(json['availableUsdc']),
        canPay: json['canPay'] == true,
        currency: json['currency']?.toString() == 'GHS' ? 'GHS' : 'USDC',
        fareGhs: _ghsOrNull(json['fareGhs']),
        feeGhs: _ghsOrNull(json['feeGhs']),
        totalGhs: _ghsOrNull(json['totalGhs']),
        availableGhs: _ghsOrNull(json['availableGhs']),
        cediPayEnabled: json['cediPayEnabled'] == true,
      );
}

/// "162.50" → 16250 pesewas; null for anything that is not an exact
/// 2-decimal amount.
int? ghsToPesewas(String? amount) {
  final v = _ghsOrNull(amount);
  if (v == null) return null;
  final dot = v.indexOf('.');
  return int.parse(v.substring(0, dot)) * 100 + int.parse(v.substring(dot + 1));
}

/// 16250 pesewas → "162.50".
String pesewasToGhs(int pesewas) {
  final p = pesewas < 0 ? 0 : pesewas;
  return '${p ~/ 100}.${(p % 100).toString().padLeft(2, '0')}';
}

// ── BUSINESS STORY (for viral loop) ──────────────────────────────────────────

class BusinessStory {
  final String id;
  final String userId;
  final String? businessProfileId;
  final String mediaUrl;
  final String caption;
  final DateTime createdAt;
  final DateTime expiresAt;
  final DateTime? eventStartsAt;
  final String? eventLocation;
  final String? username;
  final String? userProfilePictureUrl;

  // The business rail returns only mediaUrl. Match services/storyMedia.js
  // using the path alone so query parameters cannot change the media kind.
  static final _videoFile = RegExp(
    r'\.(mp4|m4v|mov|webm|mkv|3gp)$',
    caseSensitive: false,
  );

  bool get isVideo {
    final path = Uri.tryParse(mediaUrl)?.path;
    return path != null &&
        (path.contains('/video/upload/') || _videoFile.hasMatch(path));
  }

  /// A small still for video posters. Signed and unsupported URLs have no
  /// safe transformation and should use the placeholder in the event grid.
  String? get thumbnailUrl =>
      isVideo ? videoStillUrl(mediaUrl, less: true) : null;

  /// The server supplies both fields only for publicly scheduled venues.
  final bool? liked;
  final int? likeCount;

  const BusinessStory({
    this.liked,
    this.likeCount,
    required this.id,
    required this.userId,
    this.businessProfileId,
    required this.mediaUrl,
    required this.caption,
    required this.createdAt,
    required this.expiresAt,
    this.eventStartsAt,
    this.eventLocation,
    this.username,
    this.userProfilePictureUrl,
    this.offers = const [],
    this.shop,
  });

  /// What it sells, and whose shop it is.
  final List<StoryShopItem> offers;
  final StoryShopBrand? shop;

  factory BusinessStory.fromJson(Map<String, dynamic> json) {
    final user = json['user'] as Map<String, dynamic>?;
    final count = json['likeCount'];
    final liked = json['liked'];
    final available =
        count is int && count >= 0 && liked is bool && (!liked || count > 0);
    return BusinessStory(
      liked: available ? liked : null,
      likeCount: available ? count : null,
      id: json['id']?.toString() ?? '',
      eventStartsAt: DateTime.tryParse(json['eventStartsAt']?.toString() ?? ''),
      eventLocation: switch (json['eventLocation']) {
        final String location
            when location.trim().isNotEmpty &&
                location.trim().length <= 120 &&
                !RegExp(
                  r'[\x00-\x1f\x7f-\x9f\u2028\u2029]',
                ).hasMatch(location) =>
          location.trim(),
        _ => null,
      },
      userId: json['userId']?.toString() ?? '',
      businessProfileId: json['businessProfileId']?.toString(),
      mediaUrl: json['mediaUrl'] as String? ?? '',
      caption: json['caption'] as String? ?? '',
      createdAt: _toDate(json['createdAt']),
      expiresAt: _toDate(json['expiresAt']),
      username: user?['username']?.toString(),
      userProfilePictureUrl: user?['profilePictureUrl']?.toString(),
      offers: [
        for (final item in json['offers'] is List ? json['offers'] as List : [])
          ?StoryShopItem.fromJson(item, StoryShopState.unknown),
      ],
      shop: StoryShopBrand.fromJson(json['shop']),
    );
  }
}

// ── PASSENGER TRIPS ──────────────────────────────────────────────────────────

/// One of the passenger's transit bookings, from GET /transit/bookings.
class TransitBookingSummary {
  final String id;
  final String bookingRef;
  final String status;
  final String origin;
  final String destination;
  final DateTime? departureAt;
  final double amountUsdc;
  final double feeUsdc;
  final String? operatorName;
  final String? boardingMethod;
  final DateTime? boardedAt;

  /// When the passenger confirmed an ID-check boarding ("That was me").
  final DateTime? boardingConfirmedAt;

  /// Where the fare is: HELD, PAID_OUT, REPORTED, REFUNDED, UNPAID, or
  /// PAID_DIRECT when the operator recorded that it was paid to them.
  final String? payment;

  /// Where the coach is (boarding, late, on the road, arrived), from the
  /// crew's taps. Null from an older server.
  final RideJourney? journey;

  /// The vehicle the operator put on the trip, as the server sent it (null
  /// where it sent nothing). Lists show the type's picture; the opened ticket
  /// shows the real make and model.
  final String? vehicleType;
  final String? vehicleMake;
  final String? vehicleModel;
  final String? licensePlate;
  final String? driverName;

  /// Pay-by time and, once auto-cancelled, why (server: UNPAID_TIMEOUT).
  /// Null when the server sent none: no countdown.
  final DateTime? expiresAt;
  final String? cancelReason;

  /// 'GHS' on a seat booked at a cedi fare; null on a booking from before
  /// cedi fares. The cedi fare and fee are exactly as the server stored them
  /// ("120.00"); null when the server has none yet (a fee exists only once
  /// the fare is paid).
  final String? currency;
  final String? amountGhs;
  final String? feeGhs;

  /// The trip and the operator's business, to ask them about it. Null when
  /// the server sent none (a booking without a trip).
  final String? tripId;
  final String? businessProfileId;

  /// The operator is one of Azaman's own testing businesses (shown with its tag).
  final bool isTesting;

  /// The operator put the passenger on another coach after they booked.
  final bool coachChanged;

  const TransitBookingSummary({
    required this.id,
    required this.bookingRef,
    required this.status,
    required this.origin,
    required this.destination,
    required this.amountUsdc,
    this.feeUsdc = 0,
    this.departureAt,
    this.operatorName,
    this.boardingMethod,
    this.boardedAt,
    this.boardingConfirmedAt,
    this.payment,
    this.journey,
    this.vehicleType,
    this.vehicleMake,
    this.vehicleModel,
    this.licensePlate,
    this.driverName,
    this.expiresAt,
    this.cancelReason,
    this.currency,
    this.amountGhs,
    this.feeGhs,
    this.tripId,
    this.businessProfileId,
    this.isTesting = false,
    this.coachChanged = false,
  });

  /// The seats can still be given up: booked, and the coach has not left.
  bool get canGiveUp =>
      const {'PENDING', 'CONFIRMED'}.contains(status.toUpperCase()) &&
      !(journey?.isCancelled ?? false) &&
      (journey?.step ?? 0) < 2;

  /// The operator called the whole trip off.
  bool get tripCancelled => journey?.isCancelled ?? false;

  /// Whether the booking carries a cedi fare.
  bool get isCedi => currency == 'GHS' && amountGhs != null;

  /// The passenger's trip is still ahead of them or under way (a status strip
  /// is worth showing).
  bool get isLive => const {
    'PENDING',
    'CONFIRMED',
    'IN_PROGRESS',
  }.contains(status.toUpperCase());

  /// The operator recorded the fare as paid to them. Azaman never held it.
  bool get isPaidToOperator => payment == 'PAID_DIRECT';

  /// The seats are kept and the passenger still pays the operator.
  bool get owesOperator => payment == 'UNPAID' && isLive && !tripCancelled;

  /// The operator can be paid now, by MoMo or bank, and shown the payment.
  bool get canPayOperator =>
      owesOperator &&
      canGiveUp &&
      isCedi &&
      const {'PENDING', 'CONFIRMED'}.contains(status.toUpperCase());

  /// Confirmed and waiting to board: the boarding QR applies.
  bool get canShowBoardingQr =>
      status.toUpperCase() == 'CONFIRMED' && canGiveUp;

  bool get boardedByIdCheck => boardingMethod == 'ID_CHECK';

  /// Staff boarded this passenger after an ID check, the fare is still held,
  /// and the passenger has not said whether it was them.
  bool get awaitsBoardingAnswer =>
      boardedByIdCheck &&
      boardingConfirmedAt == null &&
      payment == 'HELD' &&
      const {'IN_PROGRESS', 'COMPLETED'}.contains(status.toUpperCase());

  bool get isReported => payment == 'REPORTED';

  factory TransitBookingSummary.fromJson(Map<String, dynamic> json) {
    final business = json['businessProfile'] as Map<String, dynamic>?;
    final metadata = json['metadata'];
    final boarding = metadata is Map ? metadata['boarding'] : null;
    final vehicle = json['vehicle'] is Map
        ? json['vehicle'] as Map
        : const <dynamic, dynamic>{};
    String? text(Object? v) {
      final t = v?.toString().trim();
      return t == null || t.isEmpty ? null : t;
    }

    final rawJourney = json['journey'];
    final tripId = text(json['tripId']);
    final active =
        rawJourney is Map &&
            (rawJourney['tripId'] == null ||
                text(rawJourney['tripId']) == tripId)
        ? rawJourney
        : null;
    String? terminal(Object? value) => value is String ? text(value) : null;
    final journey = active == null
        ? null
        : RideJourney.fromJson(Map<String, dynamic>.from(active));
    return TransitBookingSummary(
      expiresAt: json['expiresAt'] == null
          ? null
          : DateTime.tryParse('${json['expiresAt']}')?.toLocal(),
      cancelReason: text(json['cancelReason'])?.toUpperCase(),
      id: json['id']?.toString() ?? '',
      bookingRef: json['bookingRef']?.toString() ?? '',
      status: json['status']?.toString() ?? 'PENDING',
      origin:
          terminal(active?['origin']) ??
          json['pickupAddress']?.toString() ??
          '',
      destination:
          terminal(active?['destination']) ??
          json['dropoffAddress']?.toString() ??
          '',
      departureAt:
          journey?.departureAt ?? DateTime.tryParse('${json['scheduledAt']}'),
      amountUsdc: _toDouble(json['amountUsdc']),
      feeUsdc: _toDouble(json['feeUsdc']),
      operatorName: business?['businessName']?.toString(),
      isTesting: business?['isTesting'] == true,
      coachChanged: metadata is Map && metadata['reassigned'] is Map,
      boardingMethod: boarding is Map ? boarding['method']?.toString() : null,
      boardedAt: boarding is Map && boarding['at'] != null
          ? DateTime.tryParse('${boarding['at']}')
          : null,
      boardingConfirmedAt:
          boarding is Map && boarding['passengerConfirmedAt'] != null
          ? DateTime.tryParse('${boarding['passengerConfirmedAt']}')
          : null,
      payment: json['payment']?.toString(),
      journey: journey,
      vehicleType: text(vehicle['type']),
      vehicleMake: text(vehicle['make']),
      vehicleModel: text(vehicle['model']),
      licensePlate: text(vehicle['licensePlate']),
      driverName: text(vehicle['driverName']),
      currency: text(json['currency'])?.toUpperCase(),
      amountGhs: _ghsTwoDp(json['amountGhs']),
      feeGhs: _ghsTwoDp(json['feeGhs']),
      tripId: tripId,
      businessProfileId:
          text(json['businessProfileId']) ?? text(business?['id']),
    );
  }
}

/// A stored cedi amount as exactly two decimals. The server's decimal columns
/// reach the app as "120", "95.5" or "120.00"; all are the same amount, so
/// they are padded (never rounded, never through a float). Null for anything
/// that is not a cedi amount.
String? _ghsTwoDp(Object? v) {
  if (v == null) return null;
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(v.toString().trim());
  if (m == null) return null;
  return '${m.group(1)}.${(m.group(2) ?? '').padRight(2, '0')}';
}

/// Where a coach is, from GET /transit/bookings (journey): what the crew
/// tapped on the conductor's phone.
class RideJourney {
  final String status;
  final DateTime? departureAt;
  final DateTime? arrivalAt;
  final DateTime? boardingAt;
  final DateTime? departedAt;
  final DateTime? arrivedAt;
  final DateTime? expectedDepartureAt;
  final int? delayMinutes;
  final String? delayReason;
  final bool delayOnRoad;
  final DateTime? expectedArrivalAt;

  const RideJourney({
    required this.status,
    this.departureAt,
    this.arrivalAt,
    this.boardingAt,
    this.departedAt,
    this.arrivedAt,
    this.expectedDepartureAt,
    this.delayMinutes,
    this.delayReason,
    this.delayOnRoad = false,
    this.expectedArrivalAt,
  });

  factory RideJourney.fromJson(Map<String, dynamic> j) {
    DateTime? d(Object? v) =>
        v == null ? null : DateTime.tryParse('$v')?.toLocal();
    final delay = j['delay'] is Map ? j['delay'] as Map : null;
    return RideJourney(
      status: '${j['status'] ?? ''}'.toUpperCase(),
      departureAt: d(j['departureAt']),
      arrivalAt: d(j['arrivalAt']),
      boardingAt: d(j['boardingAt']),
      departedAt: d(j['departedAt']),
      arrivedAt: d(j['arrivedAt']),
      expectedDepartureAt: d(delay?['expectedDepartureAt']),
      delayMinutes: delay?['minutes'] is num
          ? (delay!['minutes'] as num).toInt()
          : null,
      delayReason: delay?['reason']?.toString(),
      delayOnRoad: delay?['onRoad'] == true,
      expectedArrivalAt: d(delay?['expectedArrivalAt']),
    );
  }

  /// Where on the track the coach is: 0 scheduled, 1 boarding, 2 on the road,
  /// 3 arrived. Null for a status the app does not know and for a cancelled
  /// trip (never guessed).
  int? get step => switch (status) {
    'SCHEDULED' || 'ACTIVE' || 'DELAYED' => 0,
    'BOARDING' => 1,
    'DEPARTED' => 2,
    'ARRIVED' || 'COMPLETED' => 3,
    _ => null,
  };

  bool get isCancelled => status == 'CANCELLED';

  /// Running late, and not yet arrived (the server only sends a delay while it
  /// still matters).
  bool get isLate => delayMinutes != null && (step ?? 3) < 3;

  /// The headline of the status strip: [line], else a plain word for the
  /// status, else "Trip status —" (the server said nothing we know).
  String get statusText =>
      line ??
      switch (status) {
        'SCHEDULED' || 'ACTIVE' =>
          'Scheduled${departureAt == null ? '' : ' · leaves ${_hm(departureAt!)}'}',
        'COMPLETED' => 'Trip completed',
        'CANCELLED' => 'Trip cancelled',
        _ => 'Trip status —',
      };

  static String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// One line for My trips, or null when there is nothing to add.
  String? get line {
    final late = delayMinutes == null
        ? null
        : 'Running $delayMinutes min late'
              '${delayReason == null ? '' : ': $delayReason'}';
    switch (status) {
      case 'BOARDING':
        return late == null ? 'Boarding now' : 'Boarding now · $late';
      case 'DELAYED':
        final at = departureAt == null
            ? ''
            : ' · now leaves ${_hm(departureAt!)}';
        return '${late ?? 'Running late'}$at';
      case 'DEPARTED':
        final eta = expectedArrivalAt ?? arrivalAt;
        return [
          'On the road${departedAt == null ? '' : ' since ${_hm(departedAt!)}'}',
          if (late != null && delayOnRoad) late,
          if (eta != null) 'arrives about ${_hm(eta)}',
        ].join(' · ');
      case 'ARRIVED':
        return 'Arrived${arrivedAt == null ? '' : ' at ${_hm(arrivedAt!)}'}';
      default:
        return null;
    }
  }
}

/// What became of seats a passenger gave up.
typedef GivenUpSeats = ({
  List<String> seats,
  bool paidDirectly,
  String? paidGhs,
  String? refundGhs,
});

/// The passenger's signed boarding code for one booking, from
/// GET /marketplace/transit/bookings/:id/checkin-qr. Valid inside the
/// boarding window (an hour either side of departure), each code for at
/// most 30 minutes.
class TransitBoardingCode {
  final String qrPayload;
  final DateTime? validFrom;
  final DateTime? validUntil;
  final DateTime? expiresAt;

  const TransitBoardingCode({
    required this.qrPayload,
    this.validFrom,
    this.validUntil,
    this.expiresAt,
  });

  factory TransitBoardingCode.fromJson(Map<String, dynamic> json) {
    DateTime? d(Object? v) => v == null ? null : DateTime.tryParse('$v');
    return TransitBoardingCode(
      qrPayload: json['qrPayload']?.toString() ?? '',
      validFrom: d(json['validFrom']),
      validUntil: d(json['validUntil']),
      expiresAt: d(json['expiresAt']),
    );
  }
}

// ── RESERVATIONS (stays and tables) ──────────────────────────────────────────

/// One of the customer's reservations, from GET /reservations/me: a hotel
/// stay or a table. The check-in QR (CheckInQrScreen) applies from a day
/// before it starts until it ends, while it is CONFIRMED.
class ReservationSummary {
  final String id;
  final String reservationRef;
  final String status;
  final DateTime? start;
  final DateTime? end;
  final int partySize;
  final double amountUsdc;
  final String businessName;
  final String? logoUrl;
  final String? category;
  final String? bizId;

  /// Paid in the app: the escrow's state (FUNDED = held until check-in,
  /// SETTLED = paid to the hotel at check-in, REFUNDED), price and fee.
  final String? escrowStatus;
  final double? paidUsdc;
  final double? feeUsdc;

  /// How staff checked the guest in (metadata.checkIn.method): 'QR',
  /// 'MANUAL' or 'ID_CHECK'; and, after an ID check, when the guest said it
  /// was them and when the hotel was paid.
  final String? checkInMethod;
  final DateTime? guestConfirmedAt;
  final DateTime? releasedAt;

  /// The hotel's cancellation terms this stay was paid under
  /// (metadata.stayTerms): a cancellation within [lateCancelHours] of the
  /// start costs [lateCancelBps] of the stay price. Zero: none.
  final int lateCancelHours;
  final int lateCancelBps;
  final int noShowBps;

  /// A stay priced in cedis: currency 'GHS' and its cedi price (exact 2dp);
  /// paid in the app, the cedis held ([paidGhs]) and the fee ([feeGhs]).
  final String? currency;
  final String? amountGhs;
  final String? paidGhs;
  final String? feeGhs;

  /// What the business confirmed it was paid directly (metadata.directPayment,
  /// exact 2dp), outside the app. Null: nothing yet.
  final String? directGhs;

  /// The room booked (a hotel stay), or null.
  final String? roomId;
  final String? roomNumber;
  final String? roomType;

  /// Pay-by time and, once auto-released, why. Null: no countdown.
  final DateTime? expiresAt;
  final String? cancelReason;
  final int? roomFloor;

  /// The business is one of Azaman's own testing businesses (shown with its tag).
  final bool isTesting;

  /// When a hotel stay is, by nights or for the day. Null for a table, and
  /// when the server gave no dates.
  final StayWhen? when;

  /// Other dates the business offered, waiting for the guest's answer.
  final OtherDates? otherDates;

  /// The hotel's own times, "14:00"; null when it never said.
  final String? checkInTime;
  final String? checkOutTime;

  const ReservationSummary({
    this.when,
    this.otherDates,
    this.checkInTime,
    this.checkOutTime,
    required this.id,
    required this.reservationRef,
    required this.status,
    required this.businessName,
    this.start,
    this.end,
    this.partySize = 1,
    this.amountUsdc = 0,
    this.logoUrl,
    this.category,
    this.bizId,
    this.escrowStatus,
    this.paidUsdc,
    this.feeUsdc,
    this.checkInMethod,
    this.guestConfirmedAt,
    this.releasedAt,
    this.lateCancelHours = 0,
    this.lateCancelBps = 0,
    this.noShowBps = 0,
    this.currency,
    this.amountGhs,
    this.paidGhs,
    this.feeGhs,
    this.directGhs,
    this.roomId,
    this.roomNumber,
    this.roomType,
    this.roomFloor,
    this.expiresAt,
    this.cancelReason,
    this.isTesting = false,
  });

  bool get isCedi => currency?.toUpperCase() == 'GHS';

  /// The stay's price: cedis for a cedi stay, else USDC; null when the
  /// server has none (never 0).
  StayPrice? get price =>
      isCedi ? StayPrice.of(ghs: amountGhs) : StayPrice.of(usdc: amountUsdc);

  /// What the guest paid in the app (price + fee), in the stay's currency.
  StayPrice? get paidTotal {
    if (isCedi) {
      final p = _ghsPesewas(paidGhs);
      final f = _ghsPesewas(feeGhs) ?? 0;
      return p == null ? null : StayPrice.of(ghs: _ghsText(p + f));
    }
    final p = paidUsdc;
    return p == null ? null : StayPrice.of(usdc: p + (feeUsdc ?? 0));
  }

  /// The stay price held in the app (the fee not included), in the stay's
  /// currency; null when nothing was paid in the app.
  StayPrice? get paidPrice =>
      isCedi ? StayPrice.of(ghs: paidGhs) : StayPrice.of(usdc: paidUsdc);

  /// Cancelling now: what the hotel keeps and what comes back to the
  /// wallet, split as the server splits it (a cedi stay to the pesewa, the
  /// hotel's share rounded half up; a USDC stay to six places). Null when
  /// nothing was paid in the app. [kept] is null when the hotel keeps
  /// nothing; [back] is null when nothing comes back.
  ({StayPrice? kept, StayPrice? back})? cancellationSplit(DateTime now) {
    final bps = cancellationShareBps(now);
    if (isCedi) {
      final p = _ghsPesewas(paidGhs);
      if (p == null || p <= 0) return null;
      final kept = (p * bps + 5000) ~/ 10000;
      final k = kept > p ? p : kept;
      return (
        kept: k > 0 ? StayPrice.of(ghs: _ghsText(k)) : null,
        back: p - k > 0 ? StayPrice.of(ghs: _ghsText(p - k)) : null,
      );
    }
    final p = paidUsdc;
    if (p == null || p <= 0) return null;
    final kept = (p * bps / 10000 * 1e6).round() / 1e6;
    final back = ((p - kept) * 1e6).round() / 1e6;
    return (kept: StayPrice.of(usdc: kept), back: StayPrice.of(usdc: back));
  }

  /// The Azaman fee paid on top of the stay in the app, in the stay's
  /// currency; null when none was paid.
  StayPrice? get paidFee =>
      isCedi ? StayPrice.of(ghs: feeGhs) : StayPrice.of(usdc: feeUsdc);

  /// The business has taken the booking and is still to be paid: it can be
  /// paid now, by MoMo or bank, and shown the payment.
  bool get canPayDirect =>
      isCedi &&
      price != null &&
      directGhs == null &&
      (escrowStatus == null ||
          const {'EXPIRED', 'REFUNDED'}.contains(escrowStatus)) &&
      const {'CONFIRMED', 'CHECKED_IN'}.contains(status.toUpperCase());

  /// "Paid GH₵ 900.00 to Labadi Beach Hotel directly", or null.
  String? get directLine {
    final paid = StayPrice.of(ghs: directGhs)?.label;
    return paid == null ? null : 'Paid $paid to $businessName directly';
  }

  /// Where the stay's money is, as a short phrase ("Held until you check
  /// in"), or null when nothing was paid in the app.
  String? get paymentState {
    if (paidPrice == null) return null;
    return switch (escrowStatus) {
      'FUNDED' || 'IN_PROGRESS' || 'PENDING_SETTLEMENT'
          when checkedInByIdCheck =>
        'Held until you confirm it was you',
      'FUNDED' ||
      'IN_PROGRESS' ||
      'PENDING_SETTLEMENT' => 'Held until you check in',
      'SETTLED' || 'RELEASED' => 'Paid to the hotel at check-in',
      'REFUNDED' || 'EXPIRED'
          when status.toUpperCase() == 'CANCELLED_BUSINESS' =>
        'Refunded with the fee: the hotel cancelled',
      'REFUNDED' || 'EXPIRED' => 'Refunded',
      'DISPUTED' || 'ADMIN_REVIEW' => 'Under review',
      _ => null,
    };
  }

  /// The payment in one line ("Paid GH₵ 900.00 · held until you check in"),
  /// or null when nothing was paid in the app.
  String? get paymentLine {
    final paid = paidPrice?.label;
    if (paid == null) return null;
    return switch (escrowStatus) {
      'FUNDED' || 'IN_PROGRESS' || 'PENDING_SETTLEMENT'
          when checkedInByIdCheck =>
        'Paid $paid · held until you confirm it was you',
      'FUNDED' ||
      'IN_PROGRESS' ||
      'PENDING_SETTLEMENT' => 'Paid $paid · held until you check in',
      'SETTLED' || 'RELEASED' => 'Paid $paid · paid to the hotel at check-in',
      // The hotel cancelled: the fee came back too.
      'REFUNDED' || 'EXPIRED'
          when status.toUpperCase() == 'CANCELLED_BUSINESS' &&
              paidTotal != null =>
        'Refunded ${paidTotal!.label} · the hotel cancelled',
      'REFUNDED' || 'EXPIRED' => 'Refunded $paid',
      'DISPUTED' || 'ADMIN_REVIEW' => 'Paid $paid · under review',
      _ => null,
    };
  }

  /// "Room 204 · Deluxe", or null when no room is named.
  String? get roomLine {
    final n = roomNumber;
    if (n == null || n.isEmpty) return null;
    final t = roomType;
    if (t == null || t.isEmpty) return 'Room $n';
    final words = t
        .toLowerCase()
        .split('_')
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
    return 'Room $n · $words';
  }

  static String? _hourOf(Object? v) {
    final t = v?.toString().trim() ?? '';
    return t.isEmpty ? null : t;
  }

  static int? _ghsPesewas(String? v) {
    final m = RegExp(r'^(\d+)\.(\d{2})$').firstMatch(v?.trim() ?? '');
    if (m == null) return null;
    return int.parse(m.group(1)!) * 100 + int.parse(m.group(2)!);
  }

  static String _ghsText(int pesewas) =>
      '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}';

  /// The share (basis points) the hotel keeps if the guest cancels now, as
  /// the backend decides it: nothing before the late window, the late share
  /// inside it, and from the check-in day the larger of the late and
  /// no-show shares.
  int cancellationShareBps(DateTime now) {
    final s = start;
    if (s == null) return 0;
    if (!now.isBefore(s)) {
      return lateCancelBps > noShowBps ? lateCancelBps : noShowBps;
    }
    final late =
        lateCancelBps > 0 &&
        lateCancelHours > 0 &&
        !now.isBefore(s.subtract(Duration(hours: lateCancelHours)));
    return late ? lateCancelBps : 0;
  }

  bool isLateCancellation(DateTime now) => cancellationShareBps(now) > 0;

  bool get checkedInByIdCheck => checkInMethod == 'ID_CHECK';

  /// Staff checked the guest in by an ID check, the payment is still held,
  /// and the guest has not said whether it was them.
  bool get awaitsCheckInAnswer =>
      checkedInByIdCheck &&
      guestConfirmedAt == null &&
      releasedAt == null &&
      isPaidHeld &&
      const {
        'CHECKED_IN',
        'CHECKED_OUT',
        'COMPLETED',
      }.contains(status.toUpperCase());

  /// The guest reported the check-in; the payment is held for review.
  bool get isUnderReview =>
      const {'DISPUTED', 'ADMIN_REVIEW'}.contains(escrowStatus);

  bool get isPaidHeld => const {
    'FUNDED',
    'IN_PROGRESS',
    'PENDING_SETTLEMENT',
  }.contains(escrowStatus);

  /// The guest can still cancel (before check-in); a paid stay is refunded.
  bool canCancel(DateTime now) =>
      const {'PENDING', 'CONFIRMED'}.contains(status.toUpperCase()) &&
      (end == null || now.isBefore(end!));

  /// Nights for a stay; 0 for a same-day booking (a table).
  int get nights {
    if (start == null || end == null) return 0;
    final a = DateTime(start!.year, start!.month, start!.day);
    final b = DateTime(end!.year, end!.month, end!.day);
    return b.difference(a).inDays.clamp(0, 365);
  }

  bool get isStay => nights > 0 || forDay || category == 'HOSPITALITY';

  /// A room taken for the day, between two hours, without a night.
  bool get forDay => when?.forDay ?? false;

  bool get isActive => const {
    'PENDING',
    'CONFIRMED',
    'CHECKED_IN',
  }.contains(status.toUpperCase());

  bool canShowCheckInQr(DateTime now) =>
      status.toUpperCase() == 'CONFIRMED' &&
      start != null &&
      end != null &&
      !now.isBefore(start!.subtract(const Duration(hours: 24))) &&
      now.isBefore(end!);

  factory ReservationSummary.fromJson(Map<String, dynamic> json) {
    final business = json['businessProfile'];
    final room = json['room'];
    DateTime? d(Object? v) => v == null ? null : DateTime.tryParse('$v');
    final metadata = json['metadata'];
    final checkIn = metadata is Map ? metadata['checkIn'] : null;
    final stayTerms = metadata is Map ? metadata['stayTerms'] : null;
    final direct = metadata is Map ? metadata['directPayment'] : null;
    int termInt(String k) =>
        stayTerms is Map ? (int.tryParse('${stayTerms[k] ?? 0}') ?? 0) : 0;
    // The server says DAY or NIGHT for a hotel's bookings only.
    final isRoom =
        json['kind'] != null ||
        (business is Map && business['category'] == 'HOSPITALITY');
    return ReservationSummary(
      when: isRoom ? StayWhen.read(json) : null,
      otherDates: OtherDates.read(json['otherDates'], room: isRoom),
      checkInTime: _hourOf(json['checkInTime']),
      checkOutTime: _hourOf(json['checkOutTime']),
      expiresAt: d(json['expiresAt'])?.toLocal(),
      cancelReason: json['cancelReason'] == null
          ? null
          : '${json['cancelReason']}'.trim().toUpperCase(),
      lateCancelHours: termInt('lateCancelHours'),
      lateCancelBps: termInt('lateCancelBps'),
      noShowBps: termInt('noShowBps'),
      checkInMethod: checkIn is Map ? checkIn['method']?.toString() : null,
      guestConfirmedAt: checkIn is Map ? d(checkIn['guestConfirmedAt']) : null,
      releasedAt: checkIn is Map ? d(checkIn['releasedAt']) : null,
      id: json['id']?.toString() ?? '',
      reservationRef: json['reservationRef']?.toString() ?? '',
      status: json['status']?.toString() ?? 'PENDING',
      start: d(json['startDatetime']),
      end: d(json['endDatetime']),
      partySize: (json['partySize'] as num?)?.toInt() ?? 1,
      amountUsdc: _toDouble(json['amountUsdc']),
      businessName: business is Map
          ? (business['businessName']?.toString() ?? 'Reservation')
          : 'Reservation',
      logoUrl: business is Map ? business['logoUrl']?.toString() : null,
      category: business is Map ? business['category']?.toString() : null,
      bizId: business is Map ? business['bizId']?.toString() : null,
      isTesting: business is Map && business['isTesting'] == true,
      escrowStatus: json['escrow'] is Map
          ? json['escrow']['status']?.toString()
          : null,
      paidUsdc: json['escrow'] is Map
          ? double.tryParse('${json['escrow']['amountUsdc'] ?? ''}')
          : null,
      feeUsdc: json['escrow'] is Map
          ? double.tryParse('${json['escrow']['feeUsdc'] ?? ''}')
          : null,
      currency: json['currency']?.toString(),
      amountGhs: json['amountGhs'] is String
          ? json['amountGhs'] as String
          : null,
      paidGhs: json['escrow'] is Map && json['escrow']['amountGhs'] is String
          ? json['escrow']['amountGhs'] as String
          : null,
      feeGhs: json['escrow'] is Map && json['escrow']['feeGhs'] is String
          ? json['escrow']['feeGhs'] as String
          : null,
      directGhs: direct is Map && direct['amountGhs'] is String
          ? direct['amountGhs'] as String
          : null,
      roomId: room is Map ? room['id']?.toString() : null,
      roomNumber: room is Map ? room['roomNumber']?.toString() : null,
      roomType: room is Map ? room['roomType']?.toString() : null,
      roomFloor: room is Map && room['floor'] != null
          ? int.tryParse('${room['floor']}')
          : null,
    );
  }
}
