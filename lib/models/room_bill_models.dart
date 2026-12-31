// =============================================================================
// THE ROOM BILL: one bill per checked-in hotel stay, in cedis.
//
// Read from GET /api/stays/:reservationId/bill (services/stayFolioService on
// the server). The bill is a dine-in tab tied to the stay, so ordering room
// service, splitting and paying happen on the dine-in tab screen
// (/business-market/dine-in/:tabId); this model is what Your stay shows.
//
// Money stays as the server's exact cedi strings ("947.35"), never doubles.
// A line or total the server could not price is null, never 0.
// =============================================================================

import 'package:azaman/utils/person_name.dart';
import 'package:azaman/models/hotel_models.dart';

/// Someone on the bill: the guest who booked, or a companion.
class RoomBillPerson {
  final String id;
  final String name;
  final String? avatarUrl;

  const RoomBillPerson({required this.id, required this.name, this.avatarUrl});

  static RoomBillPerson? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id == null) return null;
    return RoomBillPerson(
      id: id.toString(),
      name: PersonName.of(raw) != null ? PersonName.of(raw)! : 'Guest',
      avatarUrl: raw['profilePictureUrl'] as String?,
    );
  }
}

/// One line on the bill.
class RoomBillLine {
  final String id;
  final String name;
  final int quantity;
  final StayPrice? lineTotal;

  /// Who ordered it from the app (room service), or null when the hotel
  /// posted it (the nights, the minibar, a table charged to the room).
  final RoomBillPerson? orderedBy;
  final bool postedByHotel;

  const RoomBillLine({
    required this.id,
    required this.name,
    required this.quantity,
    required this.lineTotal,
    required this.orderedBy,
    required this.postedByHotel,
  });

  factory RoomBillLine.fromJson(Map raw) => RoomBillLine(
    id: raw['id']?.toString() ?? '',
    name: raw['name']?.toString() ?? 'Item',
    quantity: (raw['quantity'] as num?)?.toInt() ?? 1,
    lineTotal: StayPrice.of(ghs: raw['lineTotalGhs']?.toString()),
    orderedBy: RoomBillPerson.fromJson(raw['orderedBy']),
    postedByHotel: raw['postedByHotel'] == true,
  );
}

class RoomBill {
  final String? reservationId;
  final String? reservationStatus;
  final bool isCompanion;

  /// False while the room bill is switched off for everyone.
  final bool enabled;

  /// NONE (no bill yet: before check-in), OPEN, FINALIZED (the desk has
  /// brought it: pay it), CLOSED (paid in the app) or PAID (paid in cash).
  final String status;
  final String? tabId;
  final String label;
  final bool settled;
  final RoomBillPerson? host;
  final List<RoomBillPerson> companions;
  final List<RoomBillLine> lines;
  final StayPrice? subtotal;

  /// The business's default tax on the bill; null when there is none.
  final StayPrice? tax;

  /// Null on an empty bill, or when [totalsKnown] is false.
  final StayPrice? total;

  /// Whether the totals are known: a line without a cedi price makes them
  /// unknown, and the bill says so rather than adding up to a wrong sum.
  final bool totalsKnown;

  final bool isHost;
  final bool canAddCompanion;
  final bool canOrder;
  final bool canPay;

  const RoomBill({
    this.reservationId,
    this.reservationStatus,
    this.isCompanion = false,
    required this.enabled,
    required this.status,
    required this.tabId,
    required this.label,
    required this.settled,
    required this.host,
    required this.companions,
    required this.lines,
    required this.subtotal,
    required this.tax,
    required this.total,
    required this.totalsKnown,
    required this.isHost,
    required this.canAddCompanion,
    required this.canOrder,
    required this.canPay,
  });

  bool get exists => status != 'NONE' && tabId != null;

  factory RoomBill.fromJson(Map raw) {
    final totals = raw['totals'];
    final viewer = raw['viewer'] is Map ? raw['viewer'] as Map : const {};
    // A zero tax or an empty bill's zero total reads as null (no row shown),
    // never as a price of 0.
    StayPrice? cedis(Object? v) => StayPrice.of(ghs: v?.toString());
    return RoomBill(
      reservationId: raw['reservationId']?.toString(),
      reservationStatus: raw['reservationStatus']?.toString(),
      isCompanion: viewer['role'] == 'GUEST',
      enabled: raw['enabled'] == true,
      status: raw['status']?.toString() ?? 'NONE',
      tabId: raw['tabId']?.toString(),
      label: raw['label']?.toString() ?? 'Your room',
      settled: raw['settled'] == true,
      host: RoomBillPerson.fromJson(raw['host']),
      companions: [
        for (final p in (raw['companions'] as List? ?? const []))
          ?RoomBillPerson.fromJson(p),
      ],
      lines: [
        for (final l in (raw['items'] as List? ?? const []))
          if (l is Map) RoomBillLine.fromJson(l),
      ],
      subtotal: totals is Map ? cedis(totals['subtotalGhs']) : null,
      tax: totals is Map ? cedis(totals['taxTotalGhs']) : null,
      total: totals is Map ? cedis(totals['totalGhs']) : null,
      totalsKnown: totals is Map,
      isHost: viewer['role'] == 'HOST',
      canAddCompanion: viewer['canAddCompanion'] == true,
      canOrder: viewer['canOrder'] == true,
      canPay: viewer['canPay'] == true,
    );
  }

  /// Where the bill stands, in the guest's words.
  String get statusLabel => switch (status) {
    'OPEN' => 'Open',
    'FINALIZED' => 'Ready to pay',
    'CLOSED' || 'PAID' => 'Paid',
    _ => 'Not opened',
  };
}
