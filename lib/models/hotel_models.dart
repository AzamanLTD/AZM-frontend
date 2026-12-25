import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/utils/az_money.dart';

/// A server cedi amount: kept only when it is an exact 2dp string ("450.00");
/// anything else (null, a number, a malformed string) is unknown.
String? _hotelGhs(Object? v) =>
    v is String && AzMoney.ghsExact(v) != null ? v.trim() : null;

/// A cedi Decimal as the server serialises a column ("900", "900.5",
/// "900.50"), as an exact 2dp string; null when it is not a whole number of
/// pesewas, not positive, or absent.
String? ghsFromServerDecimal(Object? v) {
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch('${v ?? ''}'.trim());
  if (m == null) return null;
  final whole = m.group(1)!.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final frac = (m.group(2) ?? '').padRight(2, '0');
  if (whole == '0' && frac == '00') return null;
  return '$whole.$frac';
}

/// A USDC amount the server sent: a positive number, else null. The backend
/// sends null for "no USDC price"; an older one sent 0, which is read as
/// unknown too, never as free.
double? _hotelUsdc(Object? v) {
  final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  return d != null && d.isFinite && d > 0 ? d : null;
}

/// A hotel price as the server gives it: cedis first (an exact 2dp string,
/// the hotel's own rate), a USDC price only when there is no cedi one, and
/// no price at all ([StayPrice.of] gives null) when neither is known. It is
/// never a conversion and never 0.
class StayPrice {
  final String? ghs;
  final double? usdc;

  const StayPrice._(this.ghs, this.usdc);

  /// Null when there is neither a cedi nor a USDC price (a 0 of either is
  /// no price).
  static StayPrice? of({String? ghs, double? usdc}) {
    final g = _hotelGhs(ghs);
    if (g != null && RegExp(r'[1-9]').hasMatch(g)) return StayPrice._(g, null);
    final u = _hotelUsdc(usdc);
    return u == null ? null : StayPrice._(null, u);
  }

  bool get isCedi => ghs != null;

  /// The amount as a number, for proportions only (bar heights): never for
  /// money arithmetic or display.
  double get magnitude => ghs != null ? double.parse(ghs!) : usdc!;

  /// "GH₵ 1,240.00", or "\$45.00 USDC" for a price kept in USDC only (to
  /// six places when it has them, as the marketplace shows USDC).
  String get label =>
      ghs != null ? AzMoney.ghsExact(ghs)! : '${_usdcText(usdc!)} USDC';

  /// A short form for a room tile: "GH₵ 450", "GH₵ 450.50", "45 USDC".
  String get short {
    if (ghs != null) {
      final whole = ghs!.endsWith('.00')
          ? ghs!.substring(0, ghs!.length - 3)
          : ghs!;
      return '${AzMoney.ghsSymbol}${AzMoney.nbsp}${_groupDigits(whole)}';
    }
    final u = usdc!;
    return u == u.roundToDouble() ? '\$${u.toInt()} USDC' : label;
  }

  /// "\$45.00", "\$96.455": two places at least, up to six.
  static String _usdcText(double v) {
    var s = v.toStringAsFixed(6).replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
    final dot = s.indexOf('.');
    if (dot < 0) {
      s = '$s.00';
    } else if (s.length - dot - 1 == 1) {
      s = '${s}0';
    }
    return '\$$s';
  }

  static String _groupDigits(String n) {
    final dot = n.indexOf('.');
    final intPart = dot < 0 ? n : n.substring(0, dot);
    final frac = dot < 0 ? '' : n.substring(dot);
    final b = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) b.write(',');
      b.write(intPart[i]);
    }
    return '$b$frac';
  }

  @override
  bool operator ==(Object other) =>
      other is StayPrice && other.ghs == ghs && other.usdc == usdc;

  @override
  int get hashCode => Object.hash(ghs, usdc);

  @override
  String toString() => label;
}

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

  /// What the room costs for the day (exact 2dp cedis); null when this room,
  /// or the whole hotel, is not let for the day.
  final String? dayPriceGhs;

  /// The hotel's hours for a day; null when it lets no rooms for the day.
  final DayHours? dayHours;

  /// Whether the server says it can be booked, and in its words why not.
  /// [bookable] is null only from an older server.
  final bool? bookable;
  final String? notBookableText;

  /// The room as it is let for the day (see [sold]).
  final bool byDay;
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
    this.dayPriceGhs,
    this.dayHours,
    this.bookable,
    this.notBookableText,
    this.byDay = false,
  });

  /// The server's own answer. A room that is being cleaned today can still be
  /// booked for next week, so its status now says nothing; only an older
  /// server, which sends no answer, leaves the status to go by.
  bool get isBookable =>
      (bookable ?? status.toUpperCase() == 'AVAILABLE') &&
      (!byDay || dayPrice != null);

  /// Why it cannot be booked, for the guest.
  String get whyNotBookable => byDay && dayPrice == null
      ? 'Not sold for the day'
      : notBookableText ?? 'Not open for booking';

  StayPrice? get dayPrice =>
      dayHours == null ? null : StayPrice.of(ghs: dayPriceGhs);

  /// What [nightly] is for: "a night", or "for the day".
  String get per => byDay ? 'for the day' : 'a night';

  /// The room's nightly rate: its cedi rate, else an older USDC rate, else
  /// null (no price set; shown as such, never as 0). For a room [sold] for the
  /// day it is the day price.
  StayPrice? get nightly =>
      byDay ? dayPrice : StayPrice.of(ghs: priceGhs, usdc: basePriceUsdc);

  /// The Saturday and Sunday rate when the hotel set one, in the same
  /// currency as [nightly] (a cedi room never shows a USDC weekend rate).
  StayPrice? get weekendNightly {
    final base = nightly;
    if (base == null || byDay) return null;
    return base.isCedi
        ? StayPrice.of(ghs: weekendPriceGhs)
        : StayPrice.of(usdc: weekendPriceUsdc);
  }

  /// The same room, not bookable for the dates being looked at (taken,
  /// blocked or too small): the floor plan greys it out.
  HotelRoom unavailableForStay() =>
      _copy(status: 'UNAVAILABLE_FOR_STAY', bookable: false);

  /// The room as a guest buys it: for nights, or for the day at its day price.
  HotelRoom sold({required bool forDay}) =>
      forDay == byDay ? this : _copy(byDay: forDay);

  HotelRoom _copy({String? status, bool? bookable, bool? byDay}) => HotelRoom(
    id: id,
    businessProfileId: businessProfileId,
    roomNumber: roomNumber,
    roomType: roomType,
    capacity: capacity,
    status: status ?? this.status,
    basePriceUsdc: basePriceUsdc,
    amenities: amenities,
    imageUrls: imageUrls,
    locationId: locationId,
    floor: floor,
    bedConfig: bedConfig,
    weekendPriceUsdc: weekendPriceUsdc,
    priceGhs: priceGhs,
    weekendPriceGhs: weekendPriceGhs,
    dayPriceGhs: dayPriceGhs,
    dayHours: dayHours,
    bookable: bookable ?? this.bookable,
    notBookableText: notBookableText,
    byDay: byDay ?? this.byDay,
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

  factory HotelRoom.fromJson(Map<String, dynamic> json, {DayHours? dayHours}) {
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
      // 0 when the server has no USDC rate: [nightly] reads it as unknown.
      basePriceUsdc: _hotelToDouble(json['basePriceUsdc'] ?? json['priceUsdc']),
      weekendPriceUsdc: _hotelUsdc(json['weekendPriceUsdc']),
      priceGhs: _hotelGhs(json['priceGhs']),
      weekendPriceGhs: _hotelGhs(json['weekendPriceGhs']),
      dayPriceGhs: _hotelGhs(json['dayPriceGhs']),
      dayHours: dayHours,
      bookable: json['bookable'] is bool ? json['bookable'] as bool : null,
      notBookableText: json['notBookableText'] is String
          ? json['notBookableText'] as String
          : null,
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

/// One night of a quoted stay: the date and the cedi rate the server priced it
/// at (exact 2dp), or null when that night has no cedi rate. Never a
/// conversion and never 0.
class NightRate {
  final DateTime? date;
  final String? priceGhs;

  const NightRate({this.date, this.priceGhs});

  factory NightRate.fromJson(Map<String, dynamic> json) => NightRate(
    date: DateTime.tryParse('${json['date'] ?? ''}'),
    priceGhs: _hotelGhs(json['priceGhs']),
  );
}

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

  /// Paying in cedis (a stay with a cedi price for every night): the fee and
  /// price + fee, exact 2dp strings. [payTotalGhs] is what the guest approves.
  final String? feeGhs;
  final String? payTotalGhs;

  /// How this room is paid in the app: 'GHS' (the cedi wallet), 'USDC', or
  /// null when it cannot be paid in the app (an older server: inferred).
  final String? payCurrency;

  /// Where the room is (backend 2026-12-08), or null from an older server.
  final String? roomNumber;
  final int? floor;

  /// The server's price for each night, in order (empty from an older
  /// server). Shown only; the total is always the server's own [totalGhs].
  final List<NightRate> nightly;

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
    this.feeGhs,
    this.payTotalGhs,
    this.payCurrency,
    this.roomNumber,
    this.floor,
    this.nightly = const [],
  });

  /// The stay's price for these dates: cedis first, else USDC, else null.
  StayPrice? get total => StayPrice.of(ghs: totalGhs, usdc: totalUsdc);

  /// What paying in the app charges (price + fee), in the currency it is
  /// paid in; null when it cannot be paid in the app.
  StayPrice? get payTotal => switch (payCurrencyOrInferred) {
    'GHS' => StayPrice.of(ghs: payTotalGhs),
    'USDC' => StayPrice.of(usdc: payTotalUsdc),
    _ => null,
  };

  StayPrice? get fee => switch (payCurrencyOrInferred) {
    'GHS' => StayPrice.of(ghs: feeGhs),
    'USDC' => StayPrice.of(usdc: feeUsdc),
    _ => null,
  };

  /// [payCurrency], or for an older server (no field) USDC when it sent a
  /// USDC pay total.
  String? get payCurrencyOrInferred =>
      payCurrency ?? (_hotelUsdc(payTotalUsdc) != null ? 'USDC' : null);

  /// Why the room is greyed out, in a few words; [forDay] for a room by the
  /// day, which has hours and no nights.
  String? reasonFor({required bool forDay}) => !forDay
      ? reasonLabel
      : switch (reason) {
          'BOOKED' => 'Taken during those hours',
          'BLOCKED' => 'Closed that day',
          'OCCUPIED' => 'A guest is still in this room',
          'NO_PRICE' => 'Not sold for the day',
          _ => reasonLabel,
        };

  String? get reasonLabel => switch (reason) {
    'TOO_SMALL' => 'Too small for your group',
    'BOOKED' => 'Taken for these dates',
    'BLOCKED' => 'Closed for these dates',
    'ROOM_UNAVAILABLE' => 'Not available',
    'OCCUPIED' => 'A guest is still in it tonight',
    'NO_PRICE' => 'No price set',
    _ => null,
  };

  factory RoomQuote.fromJson(Map<String, dynamic> json) => RoomQuote(
    roomId: json['roomId']?.toString() ?? '',
    roomType: json['roomType'] is String ? json['roomType'] as String : null,
    totalGhs: _hotelGhs(json['totalGhs']),
    feeGhs: _hotelGhs(json['feeGhs']),
    payTotalGhs: _hotelGhs(json['payTotalGhs']),
    payCurrency: json['payCurrency'] is String
        ? (json['payCurrency'] as String).toUpperCase()
        : null,
    roomNumber: json['roomNumber']?.toString(),
    floor: json['floor'] == null ? null : int.tryParse('${json['floor']}'),
    bookable: json['bookable'] == true,
    reason: json['reason']?.toString(),
    // 0 when the server has no USDC price: [total] reads it as unknown.
    totalUsdc: _hotelUsdc(json['totalUsdc']) ?? 0,
    capacity: int.tryParse('${json['capacity'] ?? 1}') ?? 1,
    nightly: json['nightly'] is List
        ? [
            for (final n in json['nightly'] as List)
              if (n is Map) NightRate.fromJson(Map<String, dynamic>.from(n)),
          ]
        : const [],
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
