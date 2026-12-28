// =============================================================================
// RIDE: what the departure board reads.
//
// The shapes of GET /marketplace/transit/search, /search/days and /places
// (AZM-backend services/transitSearchService.js). Fares arrive as exact cedi
// strings ("120.00") and stay strings: they are shown with AzMoney.ghsExact,
// never rebuilt from a double. A trip from before cedi fares has no cedi
// figure, and the board says "Fare at booking" rather than showing USDC.
// =============================================================================

import 'dart:ui' show Color;

import 'package:azaman/utils/az_money.dart';

String? _ghs(dynamic v) {
  if (v == null) return null;
  final t = v.toString().trim();
  return RegExp(r'^\d+\.\d{2}$').hasMatch(t) ? t : null;
}

int? _int(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}');

/// A cedi fare as shown to a passenger: "GH₵ 120.00", or null.
String? rideFareText(String? amount2dp) => AzMoney.ghsExact(amount2dp);

/// Seats on one departure.
class RideSeats {
  final int? total;
  final int left;
  final bool soldOut;
  final bool nearlyFull;

  const RideSeats({
    this.total,
    required this.left,
    required this.soldOut,
    required this.nearlyFull,
  });

  factory RideSeats.fromJson(Map<String, dynamic>? json) {
    final j = json ?? const {};
    return RideSeats(
      total: _int(j['total']),
      left: _int(j['left']) ?? 0,
      soldOut: j['soldOut'] == true,
      nearlyFull: j['nearlyFull'] == true,
    );
  }
}

class RideParcelLimits {
  const RideParcelLimits({
    this.maxWeightKg,
    this.maxSize,
    this.allowFragile = true,
  });
  final double? maxWeightKg;
  final String? maxSize;
  final bool allowFragile;

  static const sizes = ['SMALL', 'MEDIUM', 'LARGE'];
  factory RideParcelLimits.fromJson(Object? raw) {
    if (raw is! Map) return const RideParcelLimits();
    final weight = raw['maxWeightKg'];
    final size = raw['maxSize'];
    return RideParcelLimits(
      maxWeightKg: weight is num && weight > 0 && weight <= 5000
          ? weight.toDouble()
          : null,
      maxSize: size is String && sizes.contains(size) ? size : null,
      allowFragile: raw['allowFragile'] != false,
    );
  }

  bool acceptsSize(String size) =>
      maxSize == null || sizes.indexOf(size) <= sizes.indexOf(maxSize!);
  String get summary => [
    if (maxWeightKg != null)
      'Up to ${maxWeightKg!.toString().replaceFirst(RegExp(r'\.0$'), '')} kg',
    if (maxSize != null) 'Maximum size: ${maxSize!.toLowerCase()}',
    if (!allowFragile) 'No fragile parcels',
  ].join(' \u00b7 ');
}

/// One departure on the board.
class RideDeparture {
  final String id;
  final String businessProfileId;
  final String? operatorName;
  final String? operatorLogoUrl;
  final String? operatorAccentHex;
  final String? operatorLiveryName;
  final String? vehiclePhoto;

  Color? get operatorAccent => parseOperatorAccent(operatorAccentHex);

  static Color? parseOperatorAccent(String? hex) {
    if (hex == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
    return Color(0xff000000 | int.parse(hex.substring(1), radix: 16));
  }

  final String routeName;
  final String origin;
  final String destination;
  final DateTime departureAt;
  final DateTime? arrivalAt;
  final int? durationMins;
  final String status;
  final String? delayReason;
  final String? vehicleType;
  final String? vehicleMake;
  final String? vehicleModel;
  final RideSeats seats;

  /// The lowest cedi fare on the coach ("120.00"); null when the trip is
  /// still priced in USDC.
  final String? fromGhs;

  /// Tier → cedi fare, in the order the coach has them.
  final List<(String, String)> tierFaresGhs;
  final bool bookable;
  final bool parcelRequestsOpen;
  final RideParcelLimits parcelLimits;
  final String? notBookableReason;

  /// The operator is one of Azaman's own testing businesses (shown with its tag).
  final bool isTesting;

  const RideDeparture({
    required this.id,
    required this.businessProfileId,
    required this.routeName,
    required this.origin,
    required this.destination,
    required this.departureAt,
    required this.status,
    required this.seats,
    required this.bookable,
    this.parcelRequestsOpen = false,
    this.parcelLimits = const RideParcelLimits(),
    this.operatorName,
    this.operatorLogoUrl,
    this.operatorAccentHex,
    this.operatorLiveryName,
    this.vehiclePhoto,
    this.arrivalAt,
    this.durationMins,
    this.delayReason,
    this.vehicleType,
    this.vehicleMake,
    this.vehicleModel,
    this.fromGhs,
    this.tierFaresGhs = const [],
    this.notBookableReason,
    this.isTesting = false,
  });

  bool get isDelayed => status == 'DELAYED';
  bool get isBoarding => status == 'BOARDING';

  /// "VIP Jeoun · Scania Touring", "Coach" when nothing is known. Never
  /// prints "null".
  String get vehicleLabel {
    final parts = [
      vehicleMake,
      vehicleModel,
    ].where((p) => p != null && p.trim().isNotEmpty && p != 'null').join(' ');
    if (parts.isNotEmpty) return parts;
    final t = vehicleType?.trim();
    if (t == null || t.isEmpty || t == 'null') return 'Coach';
    return t[0].toUpperCase() + t.substring(1).toLowerCase();
  }

  factory RideDeparture.fromJson(Map<String, dynamic> json) {
    final op = json['operator'] as Map<String, dynamic>?;
    final vehicle = json['vehicle'] as Map<String, dynamic>?;
    final fare = json['fare'] as Map<String, dynamic>?;
    final cedi = fare?['currency'] == 'GHS';
    return RideDeparture(
      id: '${json['id'] ?? ''}',
      businessProfileId: '${json['businessProfileId'] ?? ''}',
      operatorName: op?['name']?.toString(),
      isTesting: op?['isTesting'] == true,
      operatorLogoUrl: op?['logoUrl']?.toString(),
      operatorAccentHex: op?['accentColor']?.toString(),
      operatorLiveryName: op?['liveryName']?.toString().trim(),
      vehiclePhoto: vehicle?['generic'] == true
          ? null
          : vehicle?['imageUrl']?.toString().trim(),
      routeName: '${json['routeName'] ?? ''}',
      origin: '${json['origin'] ?? ''}',
      destination: '${json['destination'] ?? ''}',
      departureAt:
          DateTime.tryParse('${json['departureAt']}')?.toLocal() ??
          DateTime.fromMillisecondsSinceEpoch(0),
      arrivalAt: DateTime.tryParse('${json['arrivalAt']}')?.toLocal(),
      durationMins: _int(json['durationMins']),
      status: '${json['status'] ?? 'SCHEDULED'}',
      delayReason: json['delayReason']?.toString(),
      vehicleType: vehicle?['type']?.toString(),
      vehicleMake: vehicle?['make']?.toString(),
      vehicleModel: vehicle?['model']?.toString(),
      seats: RideSeats.fromJson(json['seats'] as Map<String, dynamic>?),
      fromGhs: cedi ? _ghs(fare?['fromGhs']) : null,
      tierFaresGhs: cedi
          ? [
              for (final t in (fare?['tiers'] as List? ?? const []))
                if (t is Map && _ghs(t['fareGhs']) != null)
                  ('${t['tier']}', _ghs(t['fareGhs'])!),
            ]
          : const [],
      parcelRequestsOpen: json['parcelRequestsOpen'] == true,
      parcelLimits: RideParcelLimits.fromJson(json['parcelLimits']),
      bookable: json['bookable'] != false,
      notBookableReason: json['notBookableReason']?.toString(),
    );
  }
}

/// One day on the date strip.
class RideDay {
  final DateTime date;
  final int departures;
  final int withSeats;
  final String? fromGhs;

  const RideDay({
    required this.date,
    required this.departures,
    required this.withSeats,
    this.fromGhs,
  });

  factory RideDay.fromJson(Map<String, dynamic> json) => RideDay(
    date: rideDayOf('${json['date']}'),
    departures: _int(json['departures']) ?? 0,
    withSeats: _int(json['withSeats']) ?? 0,
    fromGhs: _ghs(json['fromGhs']),
  );
}

/// The soonest departure with seats over the days searched, or none.
class RideNext {
  final RideDeparture? departure;

  /// The last Ghana day the server answered for.
  final DateTime searchedTo;

  const RideNext({this.departure, required this.searchedTo});
}

/// A town on the from / to pickers.
class RidePlace {
  final String name;
  final int departures;
  const RidePlace({required this.name, required this.departures});

  factory RidePlace.fromJson(Map<String, dynamic> json) => RidePlace(
    name: '${json['name'] ?? ''}',
    departures: _int(json['departures']) ?? 0,
  );
}

/// What the passenger is looking for.
class RideQuery {
  final String? from;
  final String? to;

  /// The Ghana day (Ghana keeps UTC all year), at 00:00 local of that date.
  final DateTime day;

  /// One operator's departures (its own page), or null for every operator.
  final String? businessProfileId;

  const RideQuery({
    this.from,
    this.to,
    required this.day,
    this.businessProfileId,
  });

  RideQuery copyWith({String? from, String? to, DateTime? day}) => RideQuery(
    from: from ?? this.from,
    to: to ?? this.to,
    day: day ?? this.day,
    businessProfileId: businessProfileId,
  );

  RideQuery swapped() => RideQuery(
    from: to,
    to: from,
    day: day,
    businessProfileId: businessProfileId,
  );

  @override
  bool operator ==(Object other) =>
      other is RideQuery &&
      other.from == from &&
      other.to == to &&
      rideDayKey(other.day) == rideDayKey(day) &&
      other.businessProfileId == businessProfileId;

  @override
  int get hashCode => Object.hash(from, to, rideDayKey(day), businessProfileId);
}

/// "2026-12-24" for a day.
String rideDayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "2026-12-24" → that date (no time).
DateTime rideDayOf(String key) {
  final d = DateTime.tryParse(key);
  return d == null ? DateTime(1970) : DateTime(d.year, d.month, d.day);
}

/// Whether [place] names [town] as whole words: "Accra Circle" is in Accra,
/// but "Hohoe" is not Ho. The server matches any part of a name.
bool ridePlaceIsIn(String place, String? town) {
  final want = town?.trim() ?? '';
  if (want.isEmpty) return true;
  return RegExp(
    '(^|[^\\p{L}\\p{N}])${RegExp.escape(want)}(\$|[^\\p{L}\\p{N}])',
    caseSensitive: false,
    unicode: true,
  ).hasMatch(place);
}

/// "4h 30m", "45m"; null when unknown (never a guess).
String? rideDurationText(int? mins) {
  if (mins == null || mins <= 0) return null;
  final h = mins ~/ 60;
  final m = mins % 60;
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

/// Ghana service dates use UTC even when the passenger is abroad.
DateTime rideToday(DateTime instant) {
  final g = instant.toUtc();
  return DateTime.utc(g.year, g.month, g.day);
}

/// "06:00" on the Ghana timetable.
String rideClock(DateTime t) {
  final l = t.toUtc();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// Short labels for the Ride cards. Preserve unfamiliar terminal names.
/// These are display labels only. Queries always use the full server name.
String rideTownLabel(String name) {
  const towns = {
    'tamale': 'TL',
    'kumasi': 'KS',
    'accra': 'AC',
    'cape coast': 'CC',
    'ho': 'HO',
    'takoradi': 'TK',
    'sekondi': 'SK',
    'sunyani': 'SY',
    'bolgatanga': 'BG',
    'wa': 'WA',
    'tema': 'TM',
    'koforidua': 'KF',
    'techiman': 'TC',
    'hohoe': 'HH',
    'tarkwa': 'TW',
    'obuasi': 'OB',
    'winneba': 'WN',
    'kintampo': 'KT',
  };
  final lower = name.trim().toLowerCase();
  for (final entry in towns.entries) {
    if (lower == entry.key ||
        lower.startsWith('${entry.key} ') ||
        lower.startsWith('${entry.key},')) {
      return entry.value;
    }
  }
  return name.trim();
}

String rideRouteLabels(List<(String, String)> routes) {
  final pairs = {
    for (final (a, b) in routes) (rideTownLabel(a), rideTownLabel(b)),
  };
  final seen = <(String, String)>{};
  final labels = <String>[];
  for (final (a, b) in pairs) {
    if (!seen.add((a, b)) || a == b) continue;
    final both = pairs.contains((b, a));
    if (both) seen.add((b, a));
    labels.add('$a ${both ? "\u2194" : "\u2192"} $b');
  }
  return labels.join('  \u00b7  ');
}
