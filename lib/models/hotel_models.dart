import 'package:azaman/models/business_models.dart';
import 'package:azaman/utils/az_money.dart';

/// A server cedi amount: kept only when it is an exact 2dp string ("450.00");
/// anything else (null, a number, a malformed string) is unknown.
String? _hotelGhs(Object? v) =>
    v is String && AzMoney.ghsExact(v) != null ? v.trim() : null;

/// Customer-facing representation of a HotelRoom.
///
/// Unlike BusinessProduct, floor/room/capacity/status are first-class fields
/// here because they are authoritative inventory data, not presentation hints.
class HotelRoom {
  final String id;
  final String businessProfileId;
  final String? locationId;
  final String roomNumber;
  final String roomType;
  final int? floor;
  final int capacity;
  final String? bedConfig;
  final String status;
  final double basePriceUsdc;
  final double? weekendPriceUsdc;

  /// The nightly cedi rate (backend #447), an exact 2dp string, or null when
  /// the hotel has no confirmed cedi rate (always null until one exists).
  /// Never a conversion of [basePriceUsdc].
  final String? priceGhs;
  final String? weekendPriceGhs;
  final List<String> amenities;
  final List<String> imageUrls;

  const HotelRoom({
    required this.id,
    required this.businessProfileId,
    required this.roomNumber,
    required this.roomType,
    required this.capacity,
    required this.status,
    required this.basePriceUsdc,
    required this.amenities,
    required this.imageUrls,
    this.locationId,
    this.floor,
    this.bedConfig,
    this.weekendPriceUsdc,
    this.priceGhs,
    this.weekendPriceGhs,
  });

  bool get isBookable => status.toUpperCase() == 'AVAILABLE';

  /// The same room, not bookable for the dates being looked at (taken,
  /// blocked or too small): the floor plan greys it out.
  HotelRoom unavailableForStay() => HotelRoom(
    id: id,
    businessProfileId: businessProfileId,
    roomNumber: roomNumber,
    roomType: roomType,
    capacity: capacity,
    status: 'UNAVAILABLE_FOR_STAY',
    basePriceUsdc: basePriceUsdc,
    amenities: amenities,
    imageUrls: imageUrls,
    locationId: locationId,
    floor: floor,
    bedConfig: bedConfig,
    weekendPriceUsdc: weekendPriceUsdc,
    priceGhs: priceGhs,
    weekendPriceGhs: weekendPriceGhs,
  );
  String get displayType => roomType
      .toLowerCase()
      .split('_')
      .map(
        (part) => part.isEmpty
            ? part
            : '${part[0].toUpperCase()}${part.substring(1)}',
      )
      .join(' ');
  String? get primaryImage => imageUrls.isEmpty ? null : imageUrls.first;

  factory HotelRoom.fromJson(Map<String, dynamic> json) {
    return HotelRoom(
      id: json['id'].toString(),
      businessProfileId: (json['businessProfileId'] ?? '').toString(),
      locationId: json['locationId']?.toString(),
      roomNumber: (json['roomNumber'] ?? '').toString(),
      roomType: (json['roomType'] ?? 'ROOM').toString(),
      floor: json['floor'] == null
          ? null
          : int.tryParse(json['floor'].toString()),
      capacity: int.tryParse(json['capacity']?.toString() ?? '') ?? 1,
      bedConfig: json['bedConfig']?.toString(),
      status: (json['status'] ?? 'UNKNOWN').toString(),
      basePriceUsdc: _hotelToDouble(json['basePriceUsdc'] ?? json['priceUsdc']),
      weekendPriceUsdc: json['weekendPriceUsdc'] == null
          ? null
          : _hotelToDouble(json['weekendPriceUsdc']),
      priceGhs: _hotelGhs(json['priceGhs']),
      weekendPriceGhs: _hotelGhs(json['weekendPriceGhs']),
      amenities: _hotelStrings(json['amenities']),
      imageUrls: _hotelStrings(json['imageUrls']),
    );
  }

  /// Preserve the existing generic-business APIs while the hotel flow moves
  /// fully onto HotelRoom. Useful only for legacy widgets that still render a
  /// BusinessProduct-shaped preview; booking continues to use [id].
  BusinessProduct toLegacyProduct() => BusinessProduct(
    id: id,
    businessProfileId: businessProfileId,
    name: 'Room $roomNumber',
    slug: 'hotel-room-$id',
    description: bedConfig,
    category: 'HOSPITALITY',
    locationId: locationId,
    priceUsdc: basePriceUsdc,
    totalRevenue: 0,
    imageUrls: imageUrls,
    isActive: isBookable,
    totalOrders: 0,
    tags: [roomType, ...amenities],
  );
}

double _hotelToDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

List<String> _hotelStrings(dynamic value) =>
    value is List ? value.map((item) => item.toString()).toList() : const [];

/// One room in a stay quote: its exact total for the dates (the server's own
/// per-night pricing) and whether it can be booked, with the reason if not.
class RoomQuote {
  final String roomId;

  /// The room's type label (backend #447), or null from an older server.
  final String? roomType;

  /// The stay's cedi total, exact 2dp, or null (no cedi room rate yet).
  /// Never a conversion of [totalUsdc].
  final String? totalGhs;
  final bool bookable;
  final String? reason;
  final double totalUsdc;
  final int capacity;

  /// Paying in the app: the Azaman fee, and price + fee (what the guest
  /// approves and is charged, held until check-in).
  final double? feeUsdc;
  final double? payTotalUsdc;

  const RoomQuote({
    required this.roomId,
    required this.bookable,
    required this.totalUsdc,
    this.reason,
    this.capacity = 1,
    this.feeUsdc,
    this.payTotalUsdc,
    this.roomType,
    this.totalGhs,
  });

  /// Why the room is greyed out, in a few words.
  String? get reasonLabel => switch (reason) {
    'TOO_SMALL' => 'Too small for your group',
    'BOOKED' => 'Taken for these dates',
    'BLOCKED' => 'Closed for these dates',
    'ROOM_UNAVAILABLE' => 'Not available',
    'NO_PRICE' => 'No price set',
    _ => null,
  };

  factory RoomQuote.fromJson(Map<String, dynamic> json) => RoomQuote(
    roomId: json['roomId']?.toString() ?? '',
    roomType: json['roomType'] is String ? json['roomType'] as String : null,
    totalGhs: _hotelGhs(json['totalGhs']),
    bookable: json['bookable'] == true,
    reason: json['reason']?.toString(),
    totalUsdc: double.tryParse('${json['totalUsdc'] ?? 0}') ?? 0,
    capacity: int.tryParse('${json['capacity'] ?? 1}') ?? 1,
    feeUsdc: json['feeUsdc'] == null
        ? null
        : double.tryParse('${json['feeUsdc']}'),
    payTotalUsdc: json['payTotalUsdc'] == null
        ? null
        : double.tryParse('${json['payTotalUsdc']}'),
  );
}

/// A hotel's cancellation and no-show terms for a stay paid in the app, as
/// the backend fixes them when the guest pays (basis points of the stay
/// price; the Azaman fee is separate).
class StayTerms {
  final int lateCancelHours;
  final int lateCancelBps;
  final int noShowBps;

  /// The exact moment a cancellation becomes late (null: no late fee).
  final DateTime? lateFrom;

  const StayTerms({
    this.lateCancelHours = 0,
    this.lateCancelBps = 0,
    this.noShowBps = 0,
    this.lateFrom,
  });

  /// What the payment sends back: the terms the guest was shown. The backend
  /// refuses the payment when they are not the terms in force.
  Map<String, int> toWire() => {
    'lateCancelHours': lateCancelHours,
    'lateCancelBps': lateCancelBps,
    'noShowBps': noShowBps,
  };

  static int _i(Object? v) => int.tryParse('${v ?? 0}') ?? 0;

  static StayTerms? fromJson(Object? json) => json is Map
      ? StayTerms(
          lateCancelHours: _i(json['lateCancelHours']),
          lateCancelBps: _i(json['lateCancelBps']),
          noShowBps: _i(json['noShowBps']),
          lateFrom: DateTime.tryParse('${json['lateFrom'] ?? ''}'),
        )
      : null;

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// "Tue 8 Dec, 00:00" in Ghana time (UTC), the time the backend counts in.
  static String _when(DateTime t) {
    final u = t.toUtc();
    final hh = u.hour.toString().padLeft(2, '0');
    final mm = u.minute.toString().padLeft(2, '0');
    return '${_days[u.weekday - 1]} ${u.day} ${_months[u.month - 1]}, $hh:$mm';
  }

  bool get hasLateFee => lateCancelBps > 0 && lateCancelHours > 0;

  static String _pct(int bps) {
    final p = bps / 100;
    return p == p.roundToDouble()
        ? '${p.toInt()}%'
        : '${p.toStringAsFixed(2)}%';
  }

  String get lateCancelPct => _pct(lateCancelBps);
  String get noShowPct => _pct(noShowBps);

  /// True when cancelling at [now] is late for a stay starting at [start].
  bool isLate(DateTime? start, DateTime now) =>
      hasLateFee &&
      start != null &&
      !now.isBefore(start.subtract(Duration(hours: lateCancelHours)));

  /// The terms in a sentence, for before paying.
  String summaryAt(DateTime now) {
    final String cancel;
    if (hasLateFee && lateFrom != null && !now.isBefore(lateFrom!)) {
      cancel =
          'This stay is already inside the hotel\'s late window: cancelling costs $lateCancelPct of the stay price.';
    } else if (hasLateFee) {
      final until = lateFrom != null
          ? _when(lateFrom!)
          : '$lateCancelHours hours before the check-in day';
      cancel =
          'Cancel free until $until; after that the hotel keeps $lateCancelPct of the stay price.';
    } else {
      cancel = 'Cancel before the check-in day and the stay price comes back.';
    }
    final noShow = noShowBps > 0
        ? 'If you do not show up, or cancel on the day, the hotel keeps $noShowPct.'
        : 'If you do not show up, the stay price comes back.';
    return '$cancel $noShow The Azaman fee is not refunded.';
  }

  String get summary => summaryAt(DateTime.now());
}

/// GET /marketplace/business/:bizId/stay-quote: what each room costs for the
/// chosen dates and guests, and where the stay is paid.
class StayQuote {
  final int nights;
  final int guests;

  /// The hotel's terms a stay paid now carries (null: an older backend).
  final StayTerms? terms;

  /// 'HOTEL': requested in the app, paid at the hotel.
  final String payAt;
  final Map<String, RoomQuote> rooms;

  /// The room type this quote is limited to (the `roomType` asked for), or
  /// null for every room (or an older server).
  final String? roomType;

  const StayQuote({
    required this.nights,
    required this.guests,
    required this.rooms,
    this.payAt = 'HOTEL',
    this.terms,
    this.roomType,
  });

  bool get payAtHotel => payAt.toUpperCase() == 'HOTEL';

  /// Paid in the app from the wallet, held until the guest checks in.
  bool get payInApp => payAt.toUpperCase() == 'APP';

  factory StayQuote.fromJson(Map<String, dynamic> json) {
    final list = (json['rooms'] as List? ?? const []).whereType<Map>().map(
      (r) => RoomQuote.fromJson(Map<String, dynamic>.from(r)),
    );
    return StayQuote(
      nights: int.tryParse('${json['nights'] ?? 0}') ?? 0,
      guests: int.tryParse('${json['guests'] ?? 1}') ?? 1,
      payAt: json['payAt']?.toString() ?? 'HOTEL',
      rooms: {for (final r in list) r.roomId: r},
      terms: StayTerms.fromJson(json['terms']),
      roomType: json['roomType'] is String ? json['roomType'] as String : null,
    );
  }
}
