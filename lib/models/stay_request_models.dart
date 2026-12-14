// =============================================================================
// WHAT A GUEST ASKS THE HOTEL FOR during a stay, as the app reads it from
// /api/stays/:reservationId/... (services/stayRequestService on the server):
//
//   • requests (towels, a clean, a repair, something brought), each a task
//     for the hotel's housekeepers that the guest watches move;
//   • staying on, late checkout and early check-in, at the hotel's own cedi
//     prices, which go on the room bill;
//   • the conversation with the front desk.
//
// Money stays as the server's exact cedi strings; an unpriced amount is null,
// never 0.
// =============================================================================

import 'package:azaman/models/hotel_models.dart';

/// What the guest can ask for: the server's kinds, in the order shown.
enum StayRequestKind {
  towels('TOWELS', 'Fresh towels'),
  housekeeping('HOUSEKEEPING', 'Clean the room'),
  maintenance('MAINTENANCE', 'Something needs fixing'),
  amenity('AMENITY', 'Something for the room');

  const StayRequestKind(this.wire, this.label);
  final String wire;
  final String label;

  /// A repair or something brought needs the guest's words.
  bool get needsNote =>
      this == StayRequestKind.maintenance || this == StayRequestKind.amenity;

  static StayRequestKind? fromWire(Object? raw) {
    for (final k in values) {
      if (k.wire == raw) return k;
    }
    return null;
  }
}

class StayRequest {
  final String id;
  final StayRequestKind? kind;
  final String label;
  final String? note;
  final String statusLabel;
  final bool done;
  final DateTime? createdAt;

  const StayRequest({
    required this.id,
    required this.kind,
    required this.label,
    required this.note,
    required this.statusLabel,
    required this.done,
    required this.createdAt,
  });

  factory StayRequest.fromJson(Map raw) {
    final kind = StayRequestKind.fromWire(raw['kind']);
    return StayRequest(
      id: raw['id']?.toString() ?? '',
      kind: kind,
      label: raw['label']?.toString() ?? kind?.label ?? 'Request',
      note: (raw['note'] as String?)?.trim().isNotEmpty == true
          ? raw['note'] as String
          : null,
      statusLabel: raw['statusLabel']?.toString() ?? 'Asked',
      done: raw['done'] == true,
      createdAt: DateTime.tryParse(raw['createdAt']?.toString() ?? ''),
    );
  }
}

/// One of the hotel's paid extras (late checkout or early check-in).
class StayExtraOffer {
  /// The hotel's price; null when unpriced (never shown as 0).
  final StayPrice? price;

  /// "14:00" (late checkout until) or "10:00" (early check-in from).
  final String time;

  /// Taken already (late checkout), or asked for (early check-in).
  final bool taken;

  /// What the server recorded when it was taken: the cedi price kept, and
  /// for early check-in where it stands (REQUESTED: waiting for the front
  /// desk; POSTED: on the room bill). Null when the server did not say.
  final StayPrice? takenPrice;
  final String? takenStatus;
  final bool possible;

  /// Why it is not possible now, in the hotel's words, when it is not.
  final String? reason;

  const StayExtraOffer({
    required this.price,
    required this.time,
    required this.taken,
    this.takenPrice,
    this.takenStatus,
    required this.possible,
    required this.reason,
  });

  static StayExtraOffer? fromJson(Object? raw, String timeKey) {
    if (raw is! Map) return null;
    final time = raw[timeKey]?.toString();
    if (time == null || time.isEmpty) return null;
    final taken = raw['taken'] is Map ? raw['taken'] as Map : null;
    return StayExtraOffer(
      price: StayPrice.of(ghs: raw['priceGhs']?.toString()),
      time: time,
      taken: taken != null,
      takenPrice: StayPrice.of(ghs: taken?['priceGhs']?.toString()),
      takenStatus: taken?['status']?.toString(),
      possible: raw['possible'] == true,
      reason: raw['reason']?.toString(),
    );
  }
}

class StayExtras {
  /// HOST (booked the stay) or GUEST (a companion on the room bill).
  final String role;

  /// The room bill is on: paid extras can be charged in the app.
  final bool charging;
  final bool canExtend;

  /// Why staying on is not possible now (late checkout taken), when the
  /// server says.
  final String? extendReason;
  final int maxNights;
  final StayExtraOffer? lateCheckout;
  final StayExtraOffer? earlyCheckIn;

  const StayExtras({
    required this.role,
    required this.charging,
    required this.canExtend,
    this.extendReason,
    required this.maxNights,
    required this.lateCheckout,
    required this.earlyCheckIn,
  });

  bool get isHost => role == 'HOST';

  factory StayExtras.fromJson(Map raw) {
    final extend = raw['extend'] is Map ? raw['extend'] as Map : const {};
    return StayExtras(
      role: raw['role']?.toString() ?? 'GUEST',
      charging: raw['charging'] == true,
      canExtend: extend['possible'] == true,
      extendReason: extend['reason']?.toString(),
      maxNights: (extend['maxNights'] as num?)?.toInt() ?? 1,
      lateCheckout: StayExtraOffer.fromJson(raw['lateCheckout'], 'until'),
      earlyCheckIn: StayExtraOffer.fromJson(raw['earlyCheckIn'], 'from'),
    );
  }
}

/// The price of staying on, as the hotel's rates make it.
class ExtensionQuote {
  final int nights;

  /// The first extra night as the server sent it, echoed back on confirm so
  /// a stay that changed meanwhile (a second tap) is refused, never charged
  /// twice.
  final String? from;
  final DateTime? to;

  /// The exact cedi total as the server sent it ("450.00"), echoed back on
  /// confirm so a changed price is refused, never charged.
  final String? totalGhs;
  final bool available;
  final String? reason;

  const ExtensionQuote({
    required this.nights,
    this.from,
    required this.to,
    required this.totalGhs,
    required this.available,
    required this.reason,
  });

  StayPrice? get total => StayPrice.of(ghs: totalGhs);
  bool get canConfirm => available && total != null && from != null;

  factory ExtensionQuote.fromJson(Map raw) => ExtensionQuote(
    nights: (raw['nights'] as num?)?.toInt() ?? 1,
    from: raw['from']?.toString(),
    to: DateTime.tryParse(raw['to']?.toString() ?? ''),
    totalGhs: raw['totalGhs']?.toString(),
    available: raw['available'] == true,
    reason: raw['reason']?.toString(),
  );
}

class FrontDeskMessage {
  final String id;
  final String text;

  /// Written by the guest (true) or by the hotel.
  final bool mine;
  final DateTime? at;

  const FrontDeskMessage({
    required this.id,
    required this.text,
    required this.mine,
    required this.at,
  });

  factory FrontDeskMessage.fromJson(Map raw) => FrontDeskMessage(
    id: raw['id']?.toString() ?? '',
    text: (raw['text'] ?? raw['content'])?.toString() ?? '',
    mine: raw['senderType'] == 'user',
    at: DateTime.tryParse(raw['createdAt']?.toString() ?? ''),
  );
}
