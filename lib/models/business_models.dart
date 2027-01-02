// =============================================================================
// BUSINESS MODELS — Flutter V3 Marketplace Sprint (2026-06-21)
//
// Every model for the Premium Marketplace lives in this one file (both the
// customer-facing browse/order flow and the owner-facing dashboard use it).
// Mirrors the Prisma tables: BusinessProfile, BusinessProduct,
// BusinessLocation, BusinessTable, BusinessInvoice (+ line/tax lines),
// BusinessReview, BusinessOrder, BusinessNotification.
//
// Parsing notes (the backend is the source of truth, NOT the spec sketch):
//   • Decimals arrive as numbers OR strings → `_toDouble`.
//   • The related User is nested under json["user"] → { id, username,
//     profilePictureUrl }.
//   • Invoice line items use `unitPrice` / `lineTotal` (no Usdc suffix);
//     tax lines use `name` / `computedAmount` and type PERCENTAGE|FLAT.
//   • Image / gallery URL arrays are JSON arrays of Cloudinary strings.
// =============================================================================

import 'package:azaman/utils/person_name.dart';
import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/models/fuel_board.dart';
import 'package:flutter/material.dart';
import 'package:azaman/models/product_options.dart';
import 'package:azaman/models/store_offer.dart';
import 'package:azaman/marketplace/store_order_amount.dart';
import 'package:hugeicons_pro/hugeicons.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Shared parse helpers
// ─────────────────────────────────────────────────────────────────────────────

// Strict server-confirmed GHS price parse: exact 2dp decimal string only.
// Anything else (numbers, 1dp, 3dp, exponent, blank, wrong type) is absent.
String? _parsePriceGhs(dynamic v) {
  if (v is! String) return null;
  final t = v.trim();
  if (t.isEmpty) return null;
  return RegExp(r'^\d+\.\d{2}$').hasMatch(t) ? t : null;
}

double _toDouble(dynamic v) {
  if (v == null) return 0.0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0.0;
}

double? _toDoubleOrNull(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

int _toInt(dynamic v) {
  if (v is int) return v;
  return int.tryParse(v?.toString() ?? '') ?? 0;
}

DateTime? _toDate(dynamic v) {
  if (v == null) return null;
  return DateTime.tryParse(v.toString());
}

DateTime _toDateOr0(dynamic v) =>
    _toDate(v) ?? DateTime.fromMillisecondsSinceEpoch(0);

List<String> _toStringList(dynamic v) =>
    v is List ? v.map((e) => e.toString()).toList() : const [];

List<T> _list<T>(dynamic raw, T Function(Map<String, dynamic>) fromJson) =>
    (raw as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(fromJson)
        .toList();

extension _Let<T> on T {
  R let<R>(R Function(T) block) => block(this);
}

// ─────────────────────────────────────────────────────────────────────────────
// Category catalogue — single source of truth for wire value ↔ label ↔ icon.
// Used by the marketplace home carousel, the registration form dropdown and
// any chip that displays a category. `all` is a UI-only pseudo-category (no
// wire value) used to clear the filter.
// ─────────────────────────────────────────────────────────────────────────────

class BusinessCategory {
  /// Backend enum value (e.g. "RETAIL"). Empty for the "All" pseudo-category.
  final String wire;

  /// Human label shown in the UI.
  final String label;

  /// Outline icon used in the category carousel.
  final IconData icon;

  /// Brand color for this category (used in cards, badges, hero sections).
  final Color color;

  /// Whether this is a primary marketplace category (gets a hero card).
  final bool isPrimary;

  /// Optional subtitle for hero cards.
  final String? subtitle;

  const BusinessCategory({
    required this.wire,
    required this.label,
    required this.icon,
    this.color = const Color(0xFF7B7B9A),
    this.isPrimary = false,
    this.subtitle,
  });
}

class BusinessCategories {
  BusinessCategories._();

  /// The vertical-aware catalog label (joystick A, 2026-10-26): the ONE
  /// source for "Menu"/"Products"/"Services"/... — the storefront's
  /// catalogLabel and the listing-card joystick's menu satellite read
  /// the same words.
  static String catalogLabel(String? category) {
    switch (category) {
      case 'FOOD_BEVERAGE':
        return 'Menu';
      case 'RETAIL':
      case 'TECHNOLOGY':
        return 'Products';
      case 'HEALTH_WELLNESS':
      case 'FREELANCE_SERVICES':
      case 'FINANCIAL_SERVICES':
        return 'Services';
      case 'EDUCATION':
        return 'Courses';
      case 'ENTERTAINMENT':
        return 'Experiences';
      case 'HOSPITALITY':
      case 'REAL_ESTATE':
        return 'Amenities';
      case 'LOGISTICS':
        return 'Add-ons';
      default:
        return 'Catalog';
    }
  }

  /// UI-only "clear filter" entry — has no wire value.
  static const all = BusinessCategory(
    wire: '',
    label: 'All',
    icon: HugeIconsStroke.gridView,
  );

  /// V2 (2026-08-15): Simplified to 4 categories only.
  /// Wire values are unchanged so no backend migration is needed.
  /// HOSPITALITY wire is kept for hotels (matches existing backend records).
  /// OTHER is kept as a hidden fallback for fromWire() only.
  static const List<BusinessCategory> values = [
    BusinessCategory(
      wire: 'LOGISTICS',
      label: 'Transit',
      icon: HugeIconsStroke.bus01,
      color: Color(0xFF4F8EF7),
      isPrimary: true,
      subtitle: 'Book seats on scheduled trips',
    ),
    BusinessCategory(
      wire: 'FOOD_BEVERAGE',
      label: 'Restaurants',
      icon: HugeIconsStroke.restaurant01,
      color: Color(0xFFF59E0B),
      isPrimary: true,
      subtitle: 'Reserve tables & order meals',
    ),
    BusinessCategory(
      wire: 'HOSPITALITY',
      label: 'Hotels',
      icon: HugeIconsStroke.hotel01,
      color: Color(0xFFA78BFA),
      isPrimary: true,
      subtitle: 'Book rooms & check availability',
    ),
    BusinessCategory(
      wire: 'RETAIL',
      label: 'Retail',
      icon: HugeIconsStroke.shoppingBag01,
      color: Color(0xFF00D97E),
      isPrimary: true,
    ),
    // Hidden fallback — not shown in UI but fromWire needs it.
    BusinessCategory(
      wire: 'OTHER',
      label: 'Other',
      icon: HugeIconsStroke.dashboardSquare01,
      color: Color(0xFF7B7B9A),
    ),
  ];

  /// Only the primary categories (for hero section on marketplace home).
  static List<BusinessCategory> get primary =>
      values.where((c) => c.isPrimary).toList();

  /// Only the secondary categories (for compact grid).
  static List<BusinessCategory> get secondary =>
      values.where((c) => !c.isPrimary).toList();

  /// "All" carousel order (filter chip bar / category carousel).
  static const List<BusinessCategory> withAll = [all, ...values];

  /// Resolve a wire value to its catalogue entry (falls back to "Other").
  static BusinessCategory fromWire(String? wire) {
    if (wire == null || wire.isEmpty) return all;
    return values.firstWhere(
      (c) => c.wire == wire,
      orElse: () => values.last, // OTHER fallback
    );
  }

  /// Friendly label for any wire value (e.g. on a business card).
  static String labelFor(String? wire) => fromWire(wire).label;

  // ── WORKSTREAM G (2026-10-25): the CENTRAL business-category icon and
  // tint mapping — the single source for every surface that renders an
  // offering glyph (discovery list chips today, any future surface).
  // No scattered per-widget maps: they can drift from the canonical
  // BusinessCategories contract. Covers every canonical backend
  // BusinessCategory; a wire value outside the map still resolves to
  // the generic OTHER glyph so a future backend enum addition can never
  // blank a row.
  static const Map<String, IconData> offeringIcons = {
    'FREELANCE_SERVICES': HugeIconsStroke.ruler,
    'RETAIL': HugeIconsStroke.shoppingBag01,
    'FOOD_BEVERAGE': HugeIconsStroke.restaurant01,
    'TECHNOLOGY': HugeIconsStroke.laptop,
    'REAL_ESTATE': HugeIconsStroke.building03,
    'EDUCATION': HugeIconsStroke.mortarboard01,
    'HEALTH_WELLNESS': HugeIconsStroke.leaf01,
    'ENTERTAINMENT': HugeIconsStroke.maskTheater01,
    'LOGISTICS': HugeIconsStroke.bus01,
    'FINANCIAL_SERVICES': HugeIconsStroke.bank,
    'OTHER': HugeIconsStroke.dashboardSquare01,
    'HOSPITALITY': HugeIconsStroke.hotel01,
  };

  static const Map<String, Color> offeringTints = {
    'FREELANCE_SERVICES': Color(0xFF7B7B9A),
    'RETAIL': Color(0xFF00D97E),
    'FOOD_BEVERAGE': Color(0xFFF59E0B),
    'TECHNOLOGY': Color(0xFF4F8EF7),
    'REAL_ESTATE': Color(0xFF34D399),
    'EDUCATION': Color(0xFF60A5FA),
    'HEALTH_WELLNESS': Color(0xFFF472B6),
    'ENTERTAINMENT': Color(0xFFC084FC),
    'LOGISTICS': Color(0xFF4F8EF7),
    'FINANCIAL_SERVICES': Color(0xFFFBBF24),
    'OTHER': Color(0xFF7B7B9A),
    'HOSPITALITY': Color(0xFFA78BFA),
  };

  /// The offering glyph for a canonical wire value (OTHER fallback for
  /// unknown future enum additions — never a blank row).
  static IconData offeringIconFor(String wire) =>
      offeringIcons[wire] ?? HugeIconsStroke.dashboardSquare01;

  /// The offering tint for a canonical wire value (neutral fallback).
  static Color offeringTintFor(String wire) =>
      offeringTints[wire] ?? const Color(0xFF7B7B9A);
}

// ─────────────────────────────────────────────────────────────────────────────
// BusinessSubcategory — pre-seeded lookup for the category drill-down UI.
// Mirrors the backend BusinessSubcategory table.
// ─────────────────────────────────────────────────────────────────────────────

class BusinessSubcategory {
  final String id;
  final String parentWire; // maps to BusinessCategory.wire
  final String wire; // e.g. "RESTAURANT_FINE_DINING"
  final String label; // "Fine Dining"
  final String? imageUrl; // Cloudinary lifestyle photo
  final int displayOrder;
  final bool isActive;

  const BusinessSubcategory({
    required this.id,
    required this.parentWire,
    required this.wire,
    required this.label,
    this.imageUrl,
    required this.displayOrder,
    required this.isActive,
  });

  factory BusinessSubcategory.fromJson(Map<String, dynamic> json) {
    return BusinessSubcategory(
      id: json['id'] as String? ?? '',
      parentWire: json['parentWire'] as String? ?? '',
      wire: json['wire'] as String? ?? '',
      label: json['label'] as String? ?? '',
      imageUrl: json['imageUrl'] as String?,
      displayOrder: _toInt(json['displayOrder']),
      isActive: json['isActive'] as bool? ?? true,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// CatalogSection — menu section (Starters / Mains / Drinks / Rooms etc.)
// Each section contains an ordered list of BusinessProducts.
// ─────────────────────────────────────────────────────────────────────────────

class CatalogSection {
  final String id;
  final String businessProfileId;
  final String? locationId;
  final String name;
  final String? description;
  final int displayOrder;
  final String? availableFrom; // "06:00"
  final String? availableTo; // "11:00"
  final String? imageUrl;
  final bool isActive;
  final List<BusinessProduct> products;

  const CatalogSection({
    required this.id,
    required this.businessProfileId,
    this.locationId,
    required this.name,
    this.description,
    required this.displayOrder,
    this.availableFrom,
    this.availableTo,
    this.imageUrl,
    required this.isActive,
    this.products = const [],
  });

  factory CatalogSection.fromJson(Map<String, dynamic> json) {
    return CatalogSection(
      id: json['id'] as String? ?? '',
      businessProfileId: json['businessProfileId'] as String? ?? '',
      locationId: json['locationId'] as String?,
      name: json['name'] as String? ?? '',
      description: json['description'] as String?,
      displayOrder: _toInt(json['displayOrder']),
      availableFrom: json['availableFrom'] as String?,
      availableTo: json['availableTo'] as String?,
      imageUrl: json['imageUrl'] as String?,
      isActive: json['isActive'] as bool? ?? true,
      products: (json['products'] as List<dynamic>? ?? [])
          .map((e) => BusinessProduct.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  /// The same section holding [products] instead (used to carry server cedi
  /// prices onto menu products — see store_price.dart).
  CatalogSection withProducts(List<BusinessProduct> products) =>
      identical(products, this.products)
      ? this
      : CatalogSection(
          id: id,
          businessProfileId: businessProfileId,
          locationId: locationId,
          name: name,
          description: description,
          displayOrder: displayOrder,
          availableFrom: availableFrom,
          availableTo: availableTo,
          imageUrl: imageUrl,
          isActive: isActive,
          products: products,
        );
}

// ─────────────────────────────────────────────────────────────────────────────
// Reservation — customer-held time-based booking.
// ─────────────────────────────────────────────────────────────────────────────

enum ReservationStatus {
  pending,
  confirmed,
  checkedIn,
  checkedOut,
  completed,
  cancelledCustomer,
  cancelledBusiness,
  noShow,
}

class Reservation {
  final String id;
  final String reservationRef;
  final String businessProfileId;
  final String? locationId;
  final int customerId;
  final String? serviceItemId;
  final ReservationStatus status;
  final DateTime startDatetime;
  final DateTime endDatetime;
  final int partySize;
  final double amountUsdc;
  final double depositUsdc;
  final String? cancellationPolicy;
  final String? customerNotes;
  final String? businessNotes;
  final DateTime? confirmedAt;
  final DateTime? cancelledAt;
  final DateTime? checkedInAt;
  final DateTime? checkedOutAt;
  final String? escrowId;
  final Map<String, dynamic>? metadata;
  // Nested (from API include)
  final String? businessName;
  final String? businessLogoUrl;
  final String? businessBizId;

  const Reservation({
    required this.id,
    required this.reservationRef,
    required this.businessProfileId,
    this.locationId,
    required this.customerId,
    this.serviceItemId,
    required this.status,
    required this.startDatetime,
    required this.endDatetime,
    required this.partySize,
    required this.amountUsdc,
    required this.depositUsdc,
    this.cancellationPolicy,
    this.customerNotes,
    this.businessNotes,
    this.confirmedAt,
    this.cancelledAt,
    this.checkedInAt,
    this.checkedOutAt,
    this.escrowId,
    this.metadata,
    this.businessName,
    this.businessLogoUrl = "",
    this.businessBizId,
  });

  static ReservationStatus _parseStatus(String? s) {
    switch (s) {
      case 'CONFIRMED':
        return ReservationStatus.confirmed;
      case 'CHECKED_IN':
        return ReservationStatus.checkedIn;
      case 'CHECKED_OUT':
        return ReservationStatus.checkedOut;
      case 'COMPLETED':
        return ReservationStatus.completed;
      case 'CANCELLED_CUSTOMER':
        return ReservationStatus.cancelledCustomer;
      case 'CANCELLED_BUSINESS':
        return ReservationStatus.cancelledBusiness;
      case 'NO_SHOW':
        return ReservationStatus.noShow;
      default:
        return ReservationStatus.pending;
    }
  }

  factory Reservation.fromJson(Map<String, dynamic> json) {
    final biz = json['businessProfile'] as Map<String, dynamic>?;
    return Reservation(
      id: json['id'] as String? ?? '',
      reservationRef: json['reservationRef'] as String? ?? '',
      businessProfileId: json['businessProfileId'] as String? ?? '',
      locationId: json['locationId'] as String?,
      customerId: _toInt(json['customerId']),
      serviceItemId: json['serviceItemId'] as String?,
      status: _parseStatus(json['status'] as String?),
      startDatetime: _toDateOr0(json['startDatetime']),
      endDatetime: _toDateOr0(json['endDatetime']),
      partySize: _toInt(json['partySize']).let((v) => v == 0 ? 1 : v),
      amountUsdc: _toDouble(json['amountUsdc']),
      depositUsdc: _toDouble(json['depositUsdc']),
      cancellationPolicy: json['cancellationPolicy'] as String?,
      customerNotes: json['customerNotes'] as String?,
      businessNotes: json['businessNotes'] as String?,
      confirmedAt: _toDate(json['confirmedAt']),
      cancelledAt: _toDate(json['cancelledAt']),
      checkedInAt: _toDate(json['checkedInAt']),
      checkedOutAt: _toDate(json['checkedOutAt']),
      escrowId: json['escrowId'] as String?,
      metadata: json['metadata'] as Map<String, dynamic>?,
      businessName: biz?['businessName'] as String?,
      businessLogoUrl: biz?['logoUrl'] as String?,
      businessBizId: biz?['bizId'] as String?,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// PriceRange — renders 1=₵  2=₵₵  3=₵₵₵  4=₵₵₵₵
// ─────────────────────────────────────────────────────────────────────────────
class PriceRange {
  PriceRange._();
  static String label(int? range) {
    switch (range) {
      case 1:
        return '₵';
      case 2:
        return '₵₵';
      case 3:
        return '₵₵₵';
      case 4:
        return '₵₵₵₵';
      default:
        return '';
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// BusinessProfile
// ─────────────────────────────────────────────────────────────────────────────

/// BUSINESS STORY STATE (AZM-backend PR #371, "Backend B") — the
/// authoritative active/unseen story signal attached to business card
/// DTOs from /business/search and /follows/following.
///
/// HONESTY CONTRACT:
///   • `hasActiveStory` — a Story with expiresAt > now exists (real bool).
///   • `hasUnseenStory` — NULL for anonymous viewers. The client must
///     NEVER treat null as true or false: it draws the seen ring, not
///     the unseen emphasis, and never claims "new".
///   • `latestStoryAt` — ISO createdAt of the newest ACTIVE story; the
///     ring-ordering timestamp. Null when no active story exists.
/// Story availability must never be inferred from logo/description/
/// review/follow fields — only this block says a ring is real. A card
/// with no storyState block (legacy/backend-without-PR-371) renders NO
/// ring; absence is honest, never a fallback guess.
class BusinessStoryState {
  final bool hasActiveStory;
  final bool? hasUnseenStory;
  final DateTime? latestStoryAt;

  const BusinessStoryState({
    required this.hasActiveStory,
    this.hasUnseenStory,
    this.latestStoryAt,
  });

  factory BusinessStoryState.fromJson(Map<String, dynamic> json) {
    return BusinessStoryState(
      hasActiveStory: json['hasActiveStory'] == true,
      hasUnseenStory: json['hasUnseenStory'] is bool
          ? json['hasUnseenStory'] as bool
          : null,
      latestStoryAt: json['latestStoryAt'] is String
          ? DateTime.tryParse(json['latestStoryAt'] as String)
          : null,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// BusinessCardFacts
// ─────────────────────────────────────────────────────────────────────────────

/// The few live facts a marketplace place card shows for its vertical.
/// Every field is optional and only ever set from the server's `cardFacts`
/// block: a field the server did not send stays null and the card shows "—"
/// (never 0, never a guess).
class BusinessCardFacts {
  /// Eat: typical kitchen time in minutes.
  final int? prepMins;

  /// Shop: items for sale.
  final int? itemCount;

  /// Stay: the lowest nightly price in cedi, and rooms free tonight.
  final double? nightlyFromGhs;
  final int? roomsFree;

  /// Ride: the next departure and the seats left on it.
  final List<(String, String)> routes;
  final DateTime? nextDepartureAt;
  final int? seatsLeft;

  /// Fuel: cedi per litre (the cheapest grade) and pumps free now.
  final double? pricePerLitreGhs;
  final int? pumpsFree;

  const BusinessCardFacts({
    this.prepMins,
    this.itemCount,
    this.nightlyFromGhs,
    this.roomsFree,
    this.routes = const [],
    this.nextDepartureAt,
    this.seatsLeft,
    this.pricePerLitreGhs,
    this.pumpsFree,
  });

  static int? _count(Object? v) {
    final n = v is num ? v : num.tryParse('$v');
    return n == null || n < 0 ? null : n.toInt();
  }

  static double? _amount(Object? v) {
    final n = v is num ? v.toDouble() : double.tryParse('$v');
    return n == null || n <= 0 ? null : n;
  }

  factory BusinessCardFacts.fromJson(Map<String, dynamic> json) =>
      BusinessCardFacts(
        prepMins: _count(json['prepMins']),
        itemCount: _count(json['itemCount']),
        nightlyFromGhs: _amount(json['nightlyFromGhs']),
        roomsFree: _count(json['roomsFree']),
        nextDepartureAt: DateTime.tryParse('${json['nextDepartureAt']}'),
        routes: [
          if (json['routes'] case final List routes)
            for (final route in routes.take(6))
              if (route case {
                'origin': final String from,
                'destination': final String to,
              })
                if (from.trim().isNotEmpty && to.trim().isNotEmpty)
                  (from.trim(), to.trim()),
        ],
        seatsLeft: _count(json['seatsLeft']),
        pricePerLitreGhs: _amount(json['pricePerLitreGhs']),
        pumpsFree: _count(json['pumpsFree']),
      );
}

class BusinessProfile {
  final String id;
  final String bizId; // "BIZ-XXXXXXXXX"
  final String businessName;
  final String category;
  final String? description;
  final String? website;
  final String? logoUrl;
  final String?
  coverImageUrl; // Banner shown at top of StorefrontScreen AND marketplace accordion drop-down
  final String? contactEmail;
  final String? phoneNumber;
  final String? address;
  final String? country;
  final bool isVerified;
  final bool isSuspended;
  final String kybStatus; // UNVERIFIED | PENDING | VERIFIED | REJECTED
  final int totalEscrows;
  final int completedEscrows;
  final int userId;
  final double totalVolume;
  final double averageRating;

  /// Backend record creation time — sent by /business/search
  /// (raw Prisma row, no select prune). Grounds the discovery
  /// list's honest "Newest" ordering.
  final DateTime? createdAt;
  final int reviewCount;
  final List<BusinessReview> reviews;
  // Marketplace hierarchy additions (2026-06-24)
  final String? subcategory;
  final int? priceRange;
  final List<String> amenities;
  final List<String> cuisineTypes;
  final Map<String, dynamic>? businessMeta;

  /// Venue hire is a declared capability, independent of event posts.
  StayVenue? get stayVenue => category.toUpperCase() == 'HOSPITALITY'
      ? StayVenue.read(businessMeta?['stayVenue'])
      : null;

  // WORKSTREAM D (2026-10-21) — the business's ADDITIONAL declared
  // offerings, from the backend offeredCategories contract
  // (AZM-backend PR #366). Canonical BusinessCategory wire values only;
  // NEVER inferred from amenities/cuisine/description. Empty list = no
  // additional offerings — a valid state that renders NO extra icons.
  // The PRIMARY category stays in `category` and renders in the circular
  // avatar badge, not this list.
  final List<String> offeredCategories;
  // Ad appearance customization (2026-07-06): set from the business portal.
  // Hex string like "#FFAA00"; null falls back to the category-default tint
  // used in business_result_card.dart.
  final String? adAccentColor;
  final String? brandNeutralColor;
  final String? brandAccentColor;

  static Color? _brandColor(String? hex) {
    if (hex == null || !RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(hex)) return null;
    return Color(0xff000000 | int.parse(hex.substring(1), radix: 16));
  }

  String get vehicleLettering {
    final livery = businessMeta?['rideLivery'];
    final name = livery is Map ? livery['name'] : null;
    return name is String && name.trim().isNotEmpty
        ? name.trim()
        : businessName;
  }

  Color? get storefrontAccent =>
      _brandColor(brandAccentColor) ?? _brandColor(adAccentColor);
  Color? get storefrontNeutral => _brandColor(brandNeutralColor);

  Color? readableAccentOn(Color surface) {
    final accent = storefrontAccent;
    if (accent == null) return null;
    final a = accent.computeLuminance() + .05;
    final b = surface.computeLuminance() + .05;
    return (a > b ? a / b : b / a) >= 4.5 ? accent : null;
  }

  // BUSINESS STORY STATE (AZM-backend PR #371) — null when the payload
  // carries no storyState block (legacy / unmerged-backend). The card
  // layer renders a ring ONLY on hasActiveStory.
  final BusinessStoryState? storyState;

  /// The admin-set marketplace banner flag (AZM-backend #448): true while an
  /// Azaman admin features the business, false when not. Null when the
  /// payload has no `featured` (an older server): the grid then keeps its
  /// rhythm instead of guessing.
  final bool? featured;

  /// One of Azaman's own testing businesses (the server's mark): it carries a
  /// "Testing" tag wherever it is shown and takes no real money. False when
  /// the server doesn't say.
  final bool isTesting;

  /// Whether the restaurant lets a customer open their own table bill by
  /// scanning the code on the table (the owner switches it on). False when
  /// the server doesn't say.
  final bool selfServiceDineIn;

  /// Whether the restaurant takes table bookings from the app (the owner
  /// switches it on). False when the server doesn't say.
  final bool acceptsReservations;

  /// The nights a hotel charges its weekend price, 0 Sunday to 6 Saturday;
  /// null when the server does not say.
  final List<int>? weekendNights;

  /// Live facts for the place card (see [BusinessCardFacts]); null when the
  /// server sent none.
  final BusinessCardFacts? cardFacts;

  List<String> get showcaseUrls {
    if (businessMeta == null || !businessMeta!.containsKey('showcaseUrls')) {
      return [];
    }
    return List<String>.from(businessMeta!['showcaseUrls']);
  }

  PenaltyPolicyModel? get penaltyPolicy {
    if (businessMeta == null || !businessMeta!.containsKey('penaltyPolicy')) {
      return null;
    }
    return PenaltyPolicyModel.fromJson(businessMeta!['penaltyPolicy']);
  }

  /// Parsed adAccentColor, or null if unset/malformed (caller falls back to
  /// the category-default tint in that case).
  Color? get adAccentColorValue {
    final hex = adAccentColor;
    if (hex == null || hex.length != 7 || !hex.startsWith('#')) return null;
    final value = int.tryParse(hex.substring(1), radix: 16);
    if (value == null) return null;
    return Color(0xFF000000 | value);
  }

  final String username;
  final String? userProfilePictureUrl;
  // Marketplace Premium Upgrade (2026-06-21): the public getBusinessByBizId /
  // search payloads may embed the business's products + locations. Used by the
  // premium BusinessCard for the cover photo, "from X USDC" anchor and the
  // "Open Now" badge. Default to empty when the payload omits them.
  final List<BusinessProduct> products;
  final List<BusinessLocation> locations;

  const BusinessProfile({
    required this.id,
    required this.bizId,
    required this.businessName,
    required this.category,
    required this.isVerified,
    required this.isSuspended,
    required this.kybStatus,
    required this.totalEscrows,
    required this.completedEscrows,
    required this.userId,
    required this.totalVolume,
    required this.averageRating,
    this.createdAt,
    this.reviewCount = 0,
    this.reviews = const [],
    this.subcategory,
    this.priceRange,
    this.amenities = const [],
    this.cuisineTypes = const [],
    this.offeredCategories = const [],
    this.businessMeta,
    this.adAccentColor,
    this.brandNeutralColor,
    this.brandAccentColor,
    this.storyState,
    this.featured,
    this.isTesting = false,
    this.selfServiceDineIn = false,
    this.acceptsReservations = false,
    this.weekendNights,
    this.cardFacts,
    required this.username,
    this.description,
    this.website,
    this.logoUrl,
    this.coverImageUrl,
    this.contactEmail,
    this.phoneNumber,
    this.address,
    this.country,
    this.userProfilePictureUrl,
    this.products = const [],
    this.locations = const [],
  });

  /// The same business holding [products] instead — the store page hands
  /// its loaded catalogue (with server cedi prices) to the vertical stage,
  /// which reads `business.products`.
  BusinessProfile withProducts(List<BusinessProduct> products) =>
      _copy(products: products);

  /// The same business opened as [category]'s experience: the store
  /// experience endpoint (AZM-backend #448) can name a vertical other than
  /// the business's primary category (one of its declared offerings), and
  /// the experience stage picks its preset from `category`.
  BusinessProfile withExperienceCategory(String category) =>
      _copy(category: category);

  BusinessProfile _copy({String? category, List<BusinessProduct>? products}) =>
      BusinessProfile(
        id: id,
        bizId: bizId,
        businessName: businessName,
        category: category ?? this.category,
        isVerified: isVerified,
        isSuspended: isSuspended,
        kybStatus: kybStatus,
        totalEscrows: totalEscrows,
        completedEscrows: completedEscrows,
        userId: userId,
        totalVolume: totalVolume,
        averageRating: averageRating,
        createdAt: createdAt,
        reviewCount: reviewCount,
        reviews: reviews,
        subcategory: subcategory,
        priceRange: priceRange,
        amenities: amenities,
        cuisineTypes: cuisineTypes,
        offeredCategories: offeredCategories,
        businessMeta: businessMeta,
        adAccentColor: adAccentColor,
        brandNeutralColor: brandNeutralColor,
        brandAccentColor: brandAccentColor,
        storyState: storyState,
        featured: featured,
        isTesting: isTesting,
        selfServiceDineIn: selfServiceDineIn,
        acceptsReservations: acceptsReservations,
        weekendNights: weekendNights,
        cardFacts: cardFacts,
        username: username,
        description: description,
        website: website,
        logoUrl: logoUrl,
        coverImageUrl: coverImageUrl,
        contactEmail: contactEmail,
        phoneNumber: phoneNumber,
        address: address,
        country: country,
        userProfilePictureUrl: userProfilePictureUrl,
        products: products ?? this.products,
        locations: locations,
      );

  /// Sort key for the discovery list's honest "Newest" ordering: the
  /// backend row time, epoch only for legacy payloads that omit it.
  DateTime get createdOrEpoch =>
      createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  String get categoryLabel => BusinessCategories.labelFor(category);

  /// Workstream D defense (PR #174 review item): malformed or LEGACY
  /// payloads may repeat the PRIMARY category inside offeredCategories.
  /// Additional-offering surfaces (chips, semantics) must never render
  /// the primary a second time — this getter is the single filter point:
  /// deduped, primary-excluded, declaration order kept. An empty result
  /// is the valid no-additional-offerings state.
  List<String> get additionalOfferedCategories {
    final seen = <String>{};
    return offeredCategories
        .where((w) => w.isNotEmpty && w != category && seen.add(w))
        .toList(growable: false);
  }

  bool get isKybVerified => kybStatus.toUpperCase() == 'VERIFIED';

  factory BusinessProfile.fromJson(Map<String, dynamic> json) {
    final user = json['user'] is Map<String, dynamic>
        ? json['user'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final products = (json['products'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(BusinessProduct.fromJson)
        .toList();
    final locations = (json['locations'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(BusinessLocation.fromJson)
        .toList();
    return BusinessProfile(
      createdAt: _toDateOr0(json['createdAt']),
      id: json['id'].toString(),
      bizId: (json['bizId'] ?? '').toString(),
      businessName: (json['businessName'] ?? '').toString(),
      category: (json['category'] ?? 'OTHER').toString(),
      description: json['description']?.toString(),
      website: json['website']?.toString(),
      logoUrl: json['logoUrl']?.toString(),
      coverImageUrl: (json['coverImageUrl'] ?? json['coverPhotoUrl'])
          ?.toString(),
      contactEmail: json['contactEmail']?.toString(),
      phoneNumber: json['phoneNumber']?.toString(),
      address: json['address']?.toString(),
      country: json['country']?.toString(),
      isVerified: json['isVerified'] == true,
      isSuspended: json['isSuspended'] == true,
      kybStatus: (json['kybStatus'] ?? 'UNVERIFIED').toString(),
      totalEscrows: _toInt(json['totalEscrows']),
      completedEscrows: _toInt(json['completedEscrows']),
      userId: _toInt(user['id']),
      totalVolume: _toDouble(json['totalVolume']),
      averageRating: _toDouble(json['averageRating']),
      reviewCount: _toInt(json['reviewCount']),
      reviews: json['reviews'] is List
          ? _list(json['reviews'], BusinessReview.fromJson)
          : [],
      subcategory: json['subcategory'] as String?,
      priceRange: _toInt(json['priceRange']).let((v) => v == 0 ? null : v),
      amenities: _toStringList(json['amenities']),
      cuisineTypes: _toStringList(json['cuisineTypes']),
      offeredCategories: _toStringList(json['offeredCategories']),
      businessMeta: json['businessMeta'] as Map<String, dynamic>?,
      adAccentColor: json['adAccentColor'] as String?,
      brandNeutralColor: json['brandNeutralColor']?.toString(),
      brandAccentColor: json['brandAccentColor']?.toString(),
      featured: json['featured'] is bool ? json['featured'] as bool : null,
      isTesting: json['isTesting'] == true,
      selfServiceDineIn: json['selfServiceDineIn'] == true,
      acceptsReservations: json['acceptsReservations'] == true,
      weekendNights: json['weekendNights'] is List
          ? [
              for (final n in json['weekendNights'] as List)
                if (n is num) n.toInt(),
            ]
          : null,
      cardFacts: json['cardFacts'] is Map<String, dynamic>
          ? BusinessCardFacts.fromJson(
              json['cardFacts'] as Map<String, dynamic>,
            )
          : null,
      storyState: json['storyState'] is Map<String, dynamic>
          ? BusinessStoryState.fromJson(
              json['storyState'] as Map<String, dynamic>,
            )
          : null,
      username: (user['username'] ?? '').toString(),
      userProfilePictureUrl: user['profilePictureUrl']?.toString(),
      products: products,
      locations: locations,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// BusinessProduct
// ─────────────────────────────────────────────────────────────────────────────

class BusinessProduct {
  final String id;
  final String businessProfileId;
  final String name;
  final String slug;
  final String? description;
  final String? category;
  final String? locationId;
  final String? deliveryTerms;
  final String? estimatedDelivery;

  /// The product's USDC price, or null when the server sent none. Since
  /// merchants price in cedis (backend #450) a cedi-only product has no USDC
  /// price: unknown, never 0.
  final double? priceUsdc;
  // Authoritative server-confirmed merchant GHS price (exact 2dp string from
  // the product's eligible current BusinessPrice row — BE PR #359). Null when
  // no authoritative GHS price exists; NEVER a converted priceUsdc.
  final String? priceGhs;
  final double totalRevenue;
  final List<String> imageUrls;
  final bool isActive;
  final int totalOrders;
  final List<String> tags;

  /// Variants (Size…) and add-ons; chosen before the product goes in the
  /// cart (product_options.dart).
  final List<ProductOptionGroup> optionGroups;

  /// Optional calories declared by the merchant for this catalogue item.
  final int? calorieCount;

  /// The product alone on a transparent background, when its photo was made
  /// in the Photo Studio. Lets a card float the product over its own colour.
  final String? cutoutUrl;

  /// The kitchen has run out of it today (the server's `soldOut`, set by the
  /// 86 toggle). It stays on the menu, marked, and cannot be ordered.
  final bool soldOut;

  /// Minutes the kitchen takes to make it, when the business set it.
  final int? preparationMins;

  /// What the shop tells customers about stock ("Only 2 left", sold out,
  /// back soon): the server's stockState / stockLeft / restock fields.
  final ProductStock stock;

  /// The catalogue section (a shelf in a shop) it sits in, when it has one.
  final String? catalogSectionId;

  /// The offer as the server sent it; read [offerNow], which ends with it.
  final StoreOffer? offer;

  const BusinessProduct({
    required this.id,
    required this.businessProfileId,
    required this.name,
    required this.slug,
    this.priceUsdc,
    this.priceGhs,
    required this.totalRevenue,
    required this.imageUrls,
    required this.isActive,
    required this.totalOrders,
    this.tags = const [],
    this.description,
    this.category,
    this.locationId,
    this.deliveryTerms,
    this.estimatedDelivery,
    this.optionGroups = const [],
    this.calorieCount,
    this.cutoutUrl,
    this.soldOut = false,
    this.preparationMins,
    this.stock = ProductStock.untracked,
    this.catalogSectionId,
    this.offer,
  });

  /// The offer while it is on. A page left open does not go on promising it.
  StoreOffer? get offerNow =>
      offer == null || offer!.overAt(DateTime.now()) ? null : offer;

  /// What one piece costs now: with its offer when that changes the price.
  String? get priceNow => offerNow?.now ?? priceGhs;

  /// Orderable right now as far as the product itself goes (a section's
  /// serving window is checked by the menu).
  bool get orderable => isActive && !soldOut;

  String? get primaryImage => imageUrls.isNotEmpty ? imageUrls.first : null;

  static String? _cutoutOf(Object? media) {
    if (media is! Map) return null;
    final url = media['cutoutUrl'];
    return url is String && url.startsWith('https://') ? url : null;
  }

  bool get hasOptions => optionGroups.isNotEmpty;

  /// [priceUsdc] when it is a real price (finite, above zero), else null.
  /// The parser already maps a missing price to null; this also covers a
  /// product built in code with 0.
  double? get knownPriceUsdc {
    final p = priceUsdc;
    return p != null && p.isFinite && p > 0 ? p : null;
  }

  factory BusinessProduct.fromJson(Map<String, dynamic> json) {
    return BusinessProduct(
      id: json['id'].toString(),
      businessProfileId: (json['businessProfileId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      slug: (json['slug'] ?? '').toString(),
      description: json['description']?.toString(),
      category: json['category']?.toString(),
      locationId: json['locationId']?.toString(),
      deliveryTerms: json['deliveryTerms']?.toString(),
      estimatedDelivery: json['estimatedDelivery']?.toString(),
      priceUsdc: _positivePriceOrNull(json['priceUsdc']),
      // Strict parse: only a non-empty String matching the canonical exact
      // 2dp GHS contract is accepted. Numbers, malformed values and blank
      // strings are treated as absent (null) — never stringified, never
      // converted from priceUsdc.
      priceGhs: _parsePriceGhs(json['priceGhs']),
      totalRevenue: _toDouble(json['totalRevenue']),
      imageUrls: _toStringList(json['imageUrls']),
      isActive: json['isActive'] != false,
      totalOrders: _toInt(json['totalOrders']),
      tags: _toStringList(json['tags']),
      optionGroups: parseProductOptions(
        json['variants'],
        json['modifierGroups'],
      ),
      calorieCount:
          json['calorieCount'] is int && (json['calorieCount'] as int) >= 0
          ? json['calorieCount'] as int
          : null,
      // The Photo Studio cut-out: inside media on most reads, top level on
      // the shop's shelves read.
      cutoutUrl:
          _cutoutOf(json['media']) ??
          _cutoutOf({'cutoutUrl': json['cutoutUrl']}),
      soldOut: json['soldOut'] == true,
      preparationMins: _positiveIntOrNull(json['preparationMins']),
      stock: ProductStock.fromJson(json),
      catalogSectionId: json['catalogSectionId']?.toString(),
      offer: StoreOffer.read(json['offer']),
    );
  }

  /// A USDC price the server sent: a finite number above zero. Absent,
  /// null, blank, zero or garbage is unknown (null), never 0.
  static double? _positivePriceOrNull(Object? v) {
    final d = _toDoubleOrNull(v);
    return d != null && d.isFinite && d > 0 ? d : null;
  }

  static int? _positiveIntOrNull(Object? v) {
    final n = v is num ? v.toInt() : int.tryParse('${v ?? ''}');
    return n != null && n > 0 ? n : null;
  }

  /// This product with the server's cedi price [ghs] (an exact 2dp string
  /// from another product read). Never a converted figure.
  BusinessProduct withPriceGhs(String? ghs) => BusinessProduct(
    id: id,
    businessProfileId: businessProfileId,
    name: name,
    slug: slug,
    priceUsdc: priceUsdc,
    priceGhs: _parsePriceGhs(ghs),
    totalRevenue: totalRevenue,
    imageUrls: imageUrls,
    isActive: isActive,
    totalOrders: totalOrders,
    tags: tags,
    description: description,
    category: category,
    locationId: locationId,
    deliveryTerms: deliveryTerms,
    estimatedDelivery: estimatedDelivery,
    optionGroups: optionGroups,
    calorieCount: calorieCount,
    cutoutUrl: cutoutUrl,
    soldOut: soldOut,
    preparationMins: preparationMins,
    stock: stock,
    catalogSectionId: catalogSectionId,
    offer: offer,
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// BusinessLocation
// ─────────────────────────────────────────────────────────────────────────────

class BusinessLocation {
  final String id;
  final String businessProfileId;
  final String label;
  final String address;
  final String? city;
  final String? region;
  final String? country;
  final String? phoneNumber;

  /// Null when the outlet has no GPS fix (an online-only shop). Never treat
  /// null as 0: that is a real point in the Gulf of Guinea. Use
  /// [hasCoordinates] before drawing a pin, a distance or a directions link.
  final double? latitude;
  final double? longitude;
  final Map<String, dynamic>? operatingHours; // {mon: "8:00-22:00", ...}
  final List<String> galleryUrls;
  final bool isPrimary;
  final bool isActive;
  final double? distanceKm; // only present in searchNearby results
  // ── Embedded profile facts (the /business/search/nearby payload ships the
  // owning profile as a slim nested object on every row; the plain
  // /business/locations payloads do NOT). These power the Near You list
  // rows and the category-correct map markers WITHOUT a second per-row
  // fetch. Absent on legacy rows → nulls, never guesses.
  final String? businessCategory;
  final String? bizId;
  final String? businessName;
  final String? businessLogoUrl;
  final bool? businessVerified;

  /// The branch belongs to one of Azaman's own testing businesses.
  final bool businessTesting;

  /// What a map pin shows. All null on servers that do not send them yet.
  final String? coverPhotoUrl;

  /// `open` | `closed` | `unknown`, worked out by the server on Ghana's clock
  /// with today's holiday hours. Read it through [openStateNow].
  final String? openStateWire;

  /// This branch has a working Azaman Presence beacon.
  final bool hasPresence;

  /// What a fuel station says it has. Null when the server sends none, for
  /// anything that is not a fuel station; empty when nothing was said yet.
  final List<FuelLine>? fuel;

  const BusinessLocation({
    required this.id,
    required this.businessProfileId,
    required this.label,
    required this.address,
    required this.galleryUrls,
    required this.isPrimary,
    required this.isActive,
    this.latitude,
    this.longitude,
    this.city,
    this.region,
    this.country,
    this.phoneNumber,
    this.operatingHours,
    this.distanceKm,
    this.businessCategory,
    this.bizId,
    this.businessName,
    this.businessLogoUrl,
    this.businessVerified,
    this.businessTesting = false,
    this.coverPhotoUrl,
    this.openStateWire,
    this.hasPresence = false,
    this.fuel,
  });

  factory BusinessLocation.fromJson(Map<String, dynamic> json) {
    return BusinessLocation(
      id: json['id'].toString(),
      businessProfileId: (json['businessProfileId'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      address: (json['address'] ?? '').toString(),
      city: json['city']?.toString(),
      region: json['region']?.toString(),
      country: json['country']?.toString(),
      phoneNumber: json['phoneNumber']?.toString(),
      latitude: _toDoubleOrNull(json['latitude']),
      longitude: _toDoubleOrNull(json['longitude']),
      operatingHours: json['operatingHours'] is Map<String, dynamic>
          ? json['operatingHours'] as Map<String, dynamic>
          : null,
      galleryUrls: _toStringList(json['galleryUrls']),
      isPrimary: json['isPrimary'] == true,
      isActive: json['isActive'] != false,
      distanceKm: _toDoubleOrNull(json['distanceKm']),
      businessCategory: _embeddedString(json, 'category'),
      bizId: _embeddedString(json, 'bizId') ?? (json['bizId']?.toString()),
      businessName: _embeddedString(json, 'businessName'),
      businessLogoUrl: _embeddedString(json, 'logoUrl'),
      businessVerified: _embeddedBool(json, 'isVerified'),
      businessTesting: _embeddedBool(json, 'isTesting') == true,
      coverPhotoUrl: _embeddedString(json, 'coverPhotoUrl'),
      openStateWire: json['openState']?.toString(),
      hasPresence: json['hasPresence'] == true,
      fuel: FuelLine.listOf(json['fuel']),
    );
  }

  /// True only when both coordinates are real, finite and in range. A
  /// location without them (an online-only shop) has no map pin, no
  /// distance and no directions.
  bool get hasCoordinates {
    final lat = latitude;
    final lng = longitude;
    return lat != null &&
        lng != null &&
        lat.isFinite &&
        lng.isFinite &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180;
  }

  /// The maps directions link, or null when there are no coordinates.
  String? get directionsUrl => hasCoordinates
      ? 'https://www.google.com/maps/dir/?api=1&destination=$latitude,$longitude'
      : null;

  /// The distance to show, or null (render "—" or nothing, never 0 km).
  /// Hidden when the location has no coordinates, whatever a payload says.
  double? get distanceKmOrNull => hasCoordinates ? distanceKm : null;

  /// Sorts nearest first; locations without a known distance go last, in
  /// their original order. Does not change the input list.
  static List<BusinessLocation> sortedByDistance(
    Iterable<BusinessLocation> locations,
  ) {
    final indexed = locations.toList(growable: false);
    final order = <BusinessLocation, int>{
      for (var i = 0; i < indexed.length; i++) indexed[i]: i,
    };
    final copy = [...indexed];
    copy.sort((a, b) {
      final da = a.distanceKmOrNull;
      final db = b.distanceKmOrNull;
      if (da == null && db == null) return order[a]!.compareTo(order[b]!);
      if (da == null) return 1;
      if (db == null) return -1;
      final c = da.compareTo(db);
      return c != 0 ? c : order[a]!.compareTo(order[b]!);
    });
    return copy;
  }

  /// Reads a field from the row's slim embedded `businessProfile` object.
  /// Legacy payloads without the embedding → null, never a guess.
  static String? _embeddedString(Map<String, dynamic> json, String key) {
    final profile = json['businessProfile'];
    if (profile is! Map<String, dynamic>) return null;
    final v = profile[key];
    if (v == null) return null;
    final s = v.toString();
    return s.isEmpty ? null : s;
  }

  static bool? _embeddedBool(Map<String, dynamic> json, String key) {
    final profile = json['businessProfile'];
    if (profile is! Map<String, dynamic>) return null;
    return profile[key] == true ? true : (profile[key] == false ? false : null);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// BusinessTable
// ─────────────────────────────────────────────────────────────────────────────

class BusinessTable {
  final String id;
  final String locationId;
  final String label;
  final bool isActive;

  const BusinessTable({
    required this.id,
    required this.locationId,
    required this.label,
    required this.isActive,
  });

  factory BusinessTable.fromJson(Map<String, dynamic> json) {
    return BusinessTable(
      id: json['id'].toString(),
      locationId: (json['locationId'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      isActive: json['isActive'] != false,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Invoices
// ─────────────────────────────────────────────────────────────────────────────

class InvoiceLineItem {
  final String id;
  final String description;
  final int quantity;
  final double unitPriceUsdc;
  final double lineTotalUsdc;

  /// A cedi bill's exact figures ("45.00"); null on a USDC bill.
  final String? unitPriceGhs;
  final String? lineTotalGhs;

  const InvoiceLineItem({
    required this.id,
    required this.description,
    required this.quantity,
    required this.unitPriceUsdc,
    required this.lineTotalUsdc,
    this.unitPriceGhs,
    this.lineTotalGhs,
  });

  factory InvoiceLineItem.fromJson(Map<String, dynamic> json) {
    return InvoiceLineItem(
      id: json['id'].toString(),
      description: (json['description'] ?? '').toString(),
      quantity: _toInt(json['quantity']),
      // Backend column is `unitPrice` / `lineTotal` (Decimal, no Usdc suffix).
      unitPriceUsdc: _toDouble(json['unitPrice'] ?? json['unitPriceUsdc']),
      lineTotalUsdc: _toDouble(json['lineTotal'] ?? json['lineTotalUsdc']),
      unitPriceGhs: _ghs2dp(json['unitPriceGhs']),
      lineTotalGhs: _ghs2dp(json['lineTotalGhs']),
    );
  }
}

class InvoiceTaxLine {
  final String id;
  final String label;
  final String type; // PERCENTAGE | FLAT
  final double value;
  final double amountUsdc;

  /// A cedi bill's exact tax ("6.75"); null on a USDC bill.
  final String? amountGhs;

  const InvoiceTaxLine({
    required this.id,
    required this.label,
    required this.type,
    required this.value,
    required this.amountUsdc,
    this.amountGhs,
  });

  bool get isPercentage => type.toUpperCase() == 'PERCENTAGE';

  factory InvoiceTaxLine.fromJson(Map<String, dynamic> json) {
    return InvoiceTaxLine(
      id: json['id'].toString(),
      // Backend column is `name`; `computedAmount` for the resolved value.
      label: (json['name'] ?? json['label'] ?? '').toString(),
      type: (json['type'] ?? 'PERCENTAGE').toString(),
      value: _toDouble(json['value']),
      amountUsdc: _toDouble(json['computedAmount'] ?? json['amountUsdc']),
      amountGhs: _ghs2dp(json['computedAmountGhs']),
    );
  }
}

enum InvoiceStatus {
  draft,
  sent,
  paid,
  voided;

  static InvoiceStatus fromString(dynamic raw) {
    final s = raw?.toString().toUpperCase().trim() ?? '';
    switch (s) {
      case 'SENT':
        return InvoiceStatus.sent;
      case 'PAID':
        return InvoiceStatus.paid;
      case 'VOIDED':
        return InvoiceStatus.voided;
      case 'DRAFT':
      default:
        return InvoiceStatus.draft;
    }
  }

  String get label {
    switch (this) {
      case InvoiceStatus.draft:
        return 'Draft';
      case InvoiceStatus.sent:
        return 'Unpaid';
      case InvoiceStatus.paid:
        return 'Paid';
      case InvoiceStatus.voided:
        return 'Voided';
    }
  }
}

class BusinessInvoice {
  final String id;
  final String businessProfileId;
  final String invoiceRef;
  final String? locationId;
  final String? tableId;
  final int customerId;
  final InvoiceStatus status;
  final double subtotalUsdc;
  final double taxTotalUsdc;
  final double tipUsdc;
  final double billTotalUsdc;
  final double feeUsdc;
  final bool customerCoveredFee;
  final double? customerPaidUsdc;
  final String? customerNote;
  final String? businessNote;
  final DateTime? sentAt;
  final DateTime? paidAt;
  final DateTime? voidedAt;
  final DateTime createdAt;
  final List<InvoiceLineItem> lineItems;
  final List<InvoiceTaxLine> taxLines;
  // Nested includes
  final String? businessName;

  /// The bill is from one of Azaman's own testing businesses.
  final bool isTesting;
  final String? businessBizId;
  final String? businessLogoUrl;
  final String? locationLabel;
  final String? locationAddress;
  final String? tableLabel;

  /// The shop's own colour ("#14513F"), or null when it has none.
  final String? businessAccent;

  /// Who is billed: the customer's @name.
  final String? customerName;

  /// 'GHS' on a bill in cedis: then the *Ghs figures carry the money and the
  /// *Usdc ones are zero. Null or 'USDC' on an older bill.
  final String? currency;
  final String? subtotalGhs;
  final String? tipGhs;
  final String? billTotalGhs;
  final String? customerPaidGhs;

  bool get isGhs => currency == 'GHS';

  const BusinessInvoice({
    required this.id,
    required this.businessProfileId,
    required this.invoiceRef,
    required this.customerId,
    required this.status,
    required this.subtotalUsdc,
    required this.taxTotalUsdc,
    required this.tipUsdc,
    required this.billTotalUsdc,
    required this.feeUsdc,
    required this.customerCoveredFee,
    required this.createdAt,
    required this.lineItems,
    required this.taxLines,
    this.locationId,
    this.tableId,
    this.customerPaidUsdc,
    this.customerNote,
    this.businessNote,
    this.sentAt,
    this.paidAt,
    this.voidedAt,
    this.businessName,
    this.isTesting = false,
    this.businessBizId,
    this.businessLogoUrl = "",
    this.locationLabel,
    this.locationAddress,
    this.tableLabel,
    this.businessAccent,
    this.customerName,
    this.currency,
    this.subtotalGhs,
    this.tipGhs,
    this.billTotalGhs,
    this.customerPaidGhs,
  });

  factory BusinessInvoice.fromJson(Map<String, dynamic> json) {
    final biz = json['businessProfile'] is Map<String, dynamic>
        ? json['businessProfile'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final customer = json['customer'] is Map<String, dynamic>
        ? json['customer'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final loc = json['location'] is Map<String, dynamic>
        ? json['location'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final table = json['table'] is Map<String, dynamic>
        ? json['table'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final lines = (json['lineItems'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(InvoiceLineItem.fromJson)
        .toList();
    final taxes = (json['taxLines'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(InvoiceTaxLine.fromJson)
        .toList();
    return BusinessInvoice(
      id: json['id'].toString(),
      businessProfileId: (json['businessProfileId'] ?? '').toString(),
      invoiceRef: (json['invoiceRef'] ?? '').toString(),
      locationId: json['locationId']?.toString(),
      tableId: json['tableId']?.toString(),
      customerId: _toInt(json['customerId']),
      status: InvoiceStatus.fromString(json['status']),
      subtotalUsdc: _toDouble(json['subtotalUsdc']),
      taxTotalUsdc: _toDouble(json['taxTotalUsdc']),
      tipUsdc: _toDouble(json['tipUsdc']),
      billTotalUsdc: _toDouble(json['billTotalUsdc']),
      feeUsdc: _toDouble(json['feeUsdc']),
      customerCoveredFee: json['customerCoveredFee'] == true,
      customerPaidUsdc: _toDoubleOrNull(json['customerPaidUsdc']),
      customerNote: json['customerNote']?.toString(),
      businessNote: json['businessNote']?.toString(),
      sentAt: _toDate(json['sentAt']),
      paidAt: _toDate(json['paidAt']),
      voidedAt: _toDate(json['voidedAt']),
      createdAt: _toDateOr0(json['createdAt']),
      lineItems: lines,
      taxLines: taxes,
      businessName: biz['businessName']?.toString(),
      isTesting: biz['isTesting'] == true,
      businessBizId: biz['bizId']?.toString(),
      businessLogoUrl: biz['logoUrl']?.toString(),
      locationLabel: loc['label']?.toString(),
      locationAddress: loc['address']?.toString(),
      tableLabel: table['label']?.toString(),
      businessAccent: biz['accentColor']?.toString(),
      customerName: PersonName.of(customer),
      currency: json['currency']?.toString().toUpperCase(),
      subtotalGhs: _ghs2dp(json['subtotalGhs']),
      tipGhs: _ghs2dp(json['tipGhs']),
      billTotalGhs: _ghs2dp(json['billTotalGhs']),
      customerPaidGhs: _ghs2dp(json['customerPaidGhs']),
    );
  }
}

/// A cedi column as exact text. The server's decimals may drop trailing
/// zeros ("120", "45.5"), so they are put back; anything else is unknown.
String? _ghs2dp(Object? raw) {
  final m = RegExp(
    r'^(\d+)(?:\.(\d{1,2}))?$',
  ).firstMatch('${raw ?? ''}'.trim());
  return m == null ? null : '${m[1]}.${(m[2] ?? '').padRight(2, '0')}';
}

// ─────────────────────────────────────────────────────────────────────────────
// BusinessReview
// ─────────────────────────────────────────────────────────────────────────────

class BusinessReview {
  final String id;
  final String businessProfileId;
  final String? locationId;
  final int reviewerId;
  final int rating; // 1-5
  final String? comment;
  final String sourceType; // ORDER | INVOICE
  final String? orderId;
  final String? invoiceId;
  final DateTime createdAt;
  final String reviewerUsername;
  final String? reviewerProfilePictureUrl;
  final String? locationLabel;
  final List<String> pictures;

  /// What the business answered, and when.
  final String? answer;
  final DateTime? answeredAt;

  const BusinessReview({
    required this.id,
    required this.businessProfileId,
    required this.reviewerId,
    required this.rating,
    required this.sourceType,
    required this.createdAt,
    required this.reviewerUsername,
    this.locationId,
    this.comment,
    this.orderId,
    this.invoiceId,
    this.reviewerProfilePictureUrl,
    this.locationLabel,
    this.pictures = const [],
    this.answer,
    this.answeredAt,
  });

  factory BusinessReview.fromJson(Map<String, dynamic> json) {
    final reviewer = json['reviewer'] is Map<String, dynamic>
        ? json['reviewer'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final loc = json['location'] is Map<String, dynamic>
        ? json['location'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return BusinessReview(
      id: json['id'].toString(),
      businessProfileId: (json['businessProfileId'] ?? '').toString(),
      locationId: json['locationId']?.toString(),
      reviewerId: _toInt(json['reviewerId']),
      rating: _toInt(json['rating']),
      comment: json['comment']?.toString(),
      sourceType: (json['sourceType'] ?? 'ORDER').toString(),
      orderId: json['orderId']?.toString(),
      invoiceId: json['invoiceId']?.toString(),
      createdAt: _toDateOr0(json['createdAt']),
      reviewerUsername: (reviewer['username'] ?? 'User').toString(),
      reviewerProfilePictureUrl: reviewer['profilePictureUrl']?.toString(),
      locationLabel: loc['label']?.toString(),
      pictures: [
        if (json['photoUrls'] case final List<dynamic> urls)
          for (final url in urls)
            if (url is String && url.isNotEmpty) url,
      ],
      answer: switch (json['businessResponse']?.toString().trim()) {
        '' || null => null,
        final said => said,
      },
      answeredAt: DateTime.tryParse(
        '${json['businessResponseAt'] ?? ''}',
      )?.toLocal(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Notifications
// ─────────────────────────────────────────────────────────────────────────────

class BizNotification {
  final String id;
  final String type;
  final String title;
  final String body;
  final Map<String, dynamic>? metadata;
  final bool isRead;
  final DateTime createdAt;

  /// The business it is about.
  final String? businessId;

  const BizNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.isRead,
    required this.createdAt,
    this.metadata,
    this.businessId,
  });

  BizNotification get asRead => BizNotification(
    id: id,
    type: type,
    title: title,
    body: body,
    metadata: metadata,
    isRead: true,
    createdAt: createdAt,
    businessId: businessId,
  );

  factory BizNotification.fromJson(Map<String, dynamic> json) {
    return BizNotification(
      id: json['id'].toString(),
      type: (json['type'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      body: (json['body'] ?? '').toString(),
      metadata: json['metadata'] is Map<String, dynamic>
          ? json['metadata'] as Map<String, dynamic>
          : null,
      isRead: json['isRead'] == true,
      createdAt: _toDateOr0(json['createdAt']),
      businessId: json['businessProfileId']?.toString(),
    );
  }
}

class BizNotificationFeed {
  final List<BizNotification> notifications;
  final bool hasMore;
  final String? nextCursor;
  final int unreadCount;

  const BizNotificationFeed({
    required this.notifications,
    required this.hasMore,
    required this.unreadCount,
    this.nextCursor,
  });
}

// ─────────────────────────────────────────────────────────────────────────────
// Orders + Stats
// ─────────────────────────────────────────────────────────────────────────────

enum BusinessOrderStatus {
  awaitingPayment,
  paid,
  delivered,
  completed,
  disputed,
  refunded,
  cancelled;

  static BusinessOrderStatus fromString(dynamic raw) {
    final s = raw?.toString().toUpperCase().trim() ?? '';
    switch (s) {
      case 'PAID':
        return BusinessOrderStatus.paid;
      case 'DELIVERED':
        return BusinessOrderStatus.delivered;
      case 'COMPLETED':
        return BusinessOrderStatus.completed;
      case 'DISPUTED':
        return BusinessOrderStatus.disputed;
      case 'REFUNDED':
        return BusinessOrderStatus.refunded;
      case 'CANCELLED':
        return BusinessOrderStatus.cancelled;
      case 'AWAITING_PAYMENT':
      default:
        return BusinessOrderStatus.awaitingPayment;
    }
  }

  String get label {
    switch (this) {
      case BusinessOrderStatus.awaitingPayment:
        return 'Awaiting Payment';
      case BusinessOrderStatus.paid:
        return 'Paid';
      case BusinessOrderStatus.delivered:
        return 'Delivered';
      case BusinessOrderStatus.completed:
        return 'Completed';
      case BusinessOrderStatus.disputed:
        return 'Disputed';
      case BusinessOrderStatus.refunded:
        return 'Refunded';
      case BusinessOrderStatus.cancelled:
        return 'Cancelled';
    }
  }

  /// Active = customer has an open obligation / live order.
  bool get isActive =>
      this == BusinessOrderStatus.awaitingPayment ||
      this == BusinessOrderStatus.paid ||
      this == BusinessOrderStatus.delivered ||
      this == BusinessOrderStatus.disputed;

  bool get isDone =>
      this == BusinessOrderStatus.completed ||
      this == BusinessOrderStatus.refunded ||
      this == BusinessOrderStatus.cancelled;
}

class BusinessOrder {
  final String id;
  final String businessProfileId;
  final String orderRef;
  final String title;
  final int customerId;
  final String? productId;
  final String? escrowId;
  final String? ticketId;
  final BusinessOrderStatus status;

  /// The USDC amount, read as-is. A cedi order has none (0 here): show
  /// [amount] instead, which reads the order's own currency.
  final double amountUsdc;

  /// 'GHS', 'USDC', or null for a legacy (USDC) order.
  final String? currency;

  /// The exact cedi amount of a GHS order, as the server sent it.
  final String? amountGhs;

  /// The amount as read from the server JSON (see [amount]).
  final StoreOrderAmount? _jsonAmount;
  final bool _fromJson;

  /// The amount in the order's own currency, or null when it cannot be read.
  /// From JSON it is read from the raw fields (a missing USDC amount is not
  /// 0); an order built in code reads its own fields.
  StoreOrderAmount? get amount => _fromJson
      ? _jsonAmount
      : StoreOrderAmount.fromParts(
          currency: currency,
          amountGhs: amountGhs,
          amountUsdc: amountUsdc,
        );
  final String? description;
  final String? customerNotes;
  final String? deliveryNotes;
  final DateTime? deliveredAt;
  final DateTime? completedAt;
  final DateTime? cancelledAt;
  final DateTime createdAt;

  /// Pay-by time from the server; null when it did not say (no countdown).
  final DateTime? expiresAt;
  final bool awaitingShop;

  /// 'UNPAID_TIMEOUT' or 'NOT_ACCEPTED_TIMEOUT' on an auto-cancelled order.
  final String? cancelReason;

  /// The order is at one of Azaman's own testing businesses.
  final bool isTesting;

  const BusinessOrder({
    required this.id,
    required this.businessProfileId,
    required this.orderRef,
    required this.title,
    required this.customerId,
    required this.status,
    required this.amountUsdc,
    required this.createdAt,
    this.currency,
    this.amountGhs,
    this.productId,
    this.escrowId,
    this.ticketId,
    this.description,
    this.customerNotes,
    this.deliveryNotes,
    this.deliveredAt,
    this.completedAt,
    this.cancelledAt,
    this.awaitingShop = false,
    this.expiresAt,
    this.cancelReason,
    this.isTesting = false,
  }) : _jsonAmount = null,
       _fromJson = false;

  const BusinessOrder._json({
    required this.id,
    required this.businessProfileId,
    required this.orderRef,
    required this.title,
    required this.customerId,
    required this.status,
    required this.amountUsdc,
    required this.createdAt,
    required StoreOrderAmount? jsonAmount,
    this.currency,
    this.amountGhs,
    this.productId,
    this.escrowId,
    this.ticketId,
    this.description,
    this.customerNotes,
    this.deliveryNotes,
    this.deliveredAt,
    this.completedAt,
    this.cancelledAt,
    this.awaitingShop = false,
    this.expiresAt,
    this.cancelReason,
    this.isTesting = false,
  }) : _jsonAmount = jsonAmount,
       _fromJson = true;

  factory BusinessOrder.fromJson(Map<String, dynamic> json) {
    return BusinessOrder._json(
      id: json['id'].toString(),
      businessProfileId: (json['businessProfileId'] ?? '').toString(),
      orderRef: (json['orderRef'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      customerId: _toInt(json['customerId']),
      productId: json['productId']?.toString(),
      escrowId: json['escrowId']?.toString(),
      ticketId: json['ticketId']?.toString(),
      status: BusinessOrderStatus.fromString(json['status']),
      amountUsdc: _toDouble(json['amountUsdc']),
      currency: json['currency']?.toString(),
      amountGhs: json['amountGhs']?.toString(),
      jsonAmount: StoreOrderAmount.fromOrder(json),
      description: json['description']?.toString(),
      customerNotes: json['customerNotes']?.toString(),
      deliveryNotes: json['deliveryNotes']?.toString(),
      deliveredAt: _toDate(json['deliveredAt']),
      completedAt: _toDate(json['completedAt']),
      cancelledAt: _toDate(json['cancelledAt']),
      createdAt: _toDateOr0(json['createdAt']),
      awaitingShop:
          json['awaitingShop'] == true && json['status'] == 'AWAITING_PAYMENT',
      expiresAt: json['awaitingShop'] == true
          ? null
          : _toDate(json['expiresAt']),
      cancelReason: json['cancelReason']?.toString().trim().toUpperCase(),
      isTesting: json['isTesting'] == true,
    );
  }
}

class BusinessStats {
  final int totalOrders;
  final int completedOrders;
  final int pendingOrders;
  final int disputedOrders;
  final int cancelledOrders;
  final double totalRevenue;
  final double avgOrderValue;
  final List<BusinessOrder> recentOrders;

  /// Completed-order revenue per UTC day over the last 30 days, straight
  /// from the backend's `revenueByDay` (businessOrderService._getRevenueByDay:
  /// status = COMPLETED only, zero-filled, date + label + revenue).
  ///
  /// `recentOrders` is the five most recent orders of ANY status, so it is
  /// never a revenue source: the dashboard chart must aggregate this dated
  /// series instead. Defaults to empty so older backend responses still parse.
  final List<DailyRevenue> revenueByDay;

  /// Completed-order revenue per currency (the backend's `revenue`:
  /// { GHS, USDC, counts }). Cedis are real; USDC is converted for display.
  /// An older answer without it is read as USDC only ([totalRevenue] over
  /// [completedOrders]).
  final double? revenueGhs;
  final double? revenueUsdc;
  final int ghsOrders;
  final int usdcOrders;

  const BusinessStats({
    required this.totalOrders,
    required this.completedOrders,
    required this.pendingOrders,
    required this.disputedOrders,
    required this.cancelledOrders,
    required this.totalRevenue,
    required this.avgOrderValue,
    required this.recentOrders,
    this.revenueByDay = const [],
    this.revenueGhs,
    this.revenueUsdc,
    this.ghsOrders = 0,
    this.usdcOrders = 0,
  });

  BusinessStats copyWith({
    List<BusinessOrder>? recentOrders,
    List<DailyRevenue>? revenueByDay,
  }) => BusinessStats(
    totalOrders: totalOrders,
    completedOrders: completedOrders,
    pendingOrders: pendingOrders,
    disputedOrders: disputedOrders,
    cancelledOrders: cancelledOrders,
    totalRevenue: totalRevenue,
    avgOrderValue: avgOrderValue,
    recentOrders: recentOrders ?? this.recentOrders,
    revenueByDay: revenueByDay ?? this.revenueByDay,
    revenueGhs: revenueGhs,
    revenueUsdc: revenueUsdc,
    ghsOrders: ghsOrders,
    usdcOrders: usdcOrders,
  );

  factory BusinessStats.fromJson(Map<String, dynamic> json) {
    final recent = (json['recentOrders'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(BusinessOrder.fromJson)
        .toList();
    final perCurrency = json['revenue'];
    final counts = perCurrency is Map ? perCurrency['counts'] : null;
    final totalRevenue = _toDouble(json['totalRevenue']);
    final completedOrders = _toInt(json['completedOrders']);
    return BusinessStats(
      revenueGhs: perCurrency is Map
          ? _toDoubleOrNull(perCurrency['GHS'])
          : null,
      revenueUsdc: perCurrency is Map
          ? _toDoubleOrNull(perCurrency['USDC'])
          : totalRevenue,
      ghsOrders: counts is Map ? _toInt(counts['GHS']) : 0,
      usdcOrders: counts is Map ? _toInt(counts['USDC']) : completedOrders,
      totalOrders: _toInt(json['totalOrders']),
      completedOrders: completedOrders,
      pendingOrders: _toInt(json['pendingOrders']),
      disputedOrders: _toInt(json['disputedOrders']),
      cancelledOrders: _toInt(json['cancelledOrders']),
      totalRevenue: totalRevenue,
      avgOrderValue: _toDouble(json['avgOrderValue']),
      recentOrders: recent,
      revenueByDay: (json['revenueByDay'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(DailyRevenue.fromJson)
          .toList(),
    );
  }
}

/// One UTC-day bucket of completed-order revenue (USDC).
///
/// `date` is 'YYYY-MM-DD'; `label` is the backend-rendered short date
/// ('Oct 21', Intl en, UTC); `revenue` is the summed amountUsdc of
/// COMPLETED BusinessOrders for that day (0 when none).
class DailyRevenue {
  final String date;
  final String label;
  final double revenue;

  /// The day's takings per currency (the backend's `byCurrency`): null is no
  /// activity in that currency. Without `byCurrency` the day is USDC only
  /// ([revenue]).
  final double? ghs;
  final double? usdc;

  const DailyRevenue({
    required this.date,
    required this.label,
    required this.revenue,
    this.ghs,
    double? usdc,
  }) : usdc = usdc ?? revenue;

  factory DailyRevenue.fromJson(Map<String, dynamic> json) {
    final by = json['byCurrency'];
    final revenue = _toDouble(json['revenue']);
    return DailyRevenue(
      date: (json['date'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      revenue: revenue,
      ghs: by is Map ? _toDoubleOrNull(by['GHS']) : null,
      usdc: by is Map ? (_toDoubleOrNull(by['USDC']) ?? 0) : revenue,
    );
  }
}

class DineInTabModel {
  final String id;
  final String businessName;
  final String status; // OPEN, CONFIRMED, CLOSED
  final List<DineInTabItemModel> items;
  final double totalUsdc;

  DineInTabModel({
    required this.id,
    required this.businessName,
    required this.status,
    required this.items,
    required this.totalUsdc,
  });

  factory DineInTabModel.fromJson(Map<String, dynamic> j) => DineInTabModel(
    id: j['id'],
    businessName: j['businessName'] ?? '',
    status: j['status'] ?? 'OPEN',
    items:
        (j['items'] as List?)
            ?.map((i) => DineInTabItemModel.fromJson(i))
            .toList() ??
        [],
    totalUsdc: (j['totalUsdc'] as num?)?.toDouble() ?? 0.0,
  );
}

class DineInTabItemModel {
  final String name;
  final int quantity;
  final double unitPriceUsdc;
  final double totalUsdc;

  DineInTabItemModel({
    required this.name,
    required this.quantity,
    required this.unitPriceUsdc,
    required this.totalUsdc,
  });

  factory DineInTabItemModel.fromJson(Map<String, dynamic> j) =>
      DineInTabItemModel(
        name: j['name'] ?? '',
        quantity: j['quantity'] ?? 1,
        unitPriceUsdc: (j['unitPriceUsdc'] as num?)?.toDouble() ?? 0.0,
        totalUsdc: (j['totalUsdc'] as num?)?.toDouble() ?? 0.0,
      );
}

class PenaltyPolicyModel {
  final double penaltyPct;
  final int gracePeriodMins;
  final bool businessSideNoShowEnabled;

  PenaltyPolicyModel({
    required this.penaltyPct,
    required this.gracePeriodMins,
    required this.businessSideNoShowEnabled,
  });

  factory PenaltyPolicyModel.fromJson(Map<String, dynamic> j) =>
      PenaltyPolicyModel(
        penaltyPct: (j['penaltyPct'] as num?)?.toDouble() ?? 0.0,
        gracePeriodMins: j['gracePeriodMins'] ?? 30,
        businessSideNoShowEnabled: j['businessSideNoShowEnabled'] ?? false,
      );
}

class BusinessAdPostModel {
  final String id;
  final String template;
  final String? caption;
  final String? imageUrl;
  final DateTime createdAt;

  BusinessAdPostModel({
    required this.id,
    required this.template,
    required this.caption,
    required this.imageUrl,
    required this.createdAt,
  });

  factory BusinessAdPostModel.fromJson(Map<String, dynamic> j) =>
      BusinessAdPostModel(
        id: j['id'],
        template: j['template'] ?? 'PROMO',
        caption: j['caption'],
        imageUrl: j['imageUrl'],
        createdAt: DateTime.tryParse(j['createdAt'] ?? '') ?? DateTime.now(),
      );
}

// =============================================================================
// LOYALTY PROGRAM MODELS
//
// Square-style loyalty: stamp cards, points, tier discounts, cashback.
// Reference: Square Loyalty, Starbucks Rewards, Punchh
// =============================================================================

enum LoyaltyType { stampCard, pointsPerVisit, tierDiscount, cashback }

class BusinessLoyaltyProgram {
  final String id;
  final String businessProfileId;
  final LoyaltyType type;
  final int stampsRequired; // e.g., 10 stamps = 1 free coffee
  final String rewardDescription; // "Free coffee" / "20% off"
  final int validityDays; // Stamps expire after N days
  final bool isActive;

  const BusinessLoyaltyProgram({
    required this.id,
    required this.businessProfileId,
    required this.type,
    this.stampsRequired = 10,
    this.rewardDescription = '',
    this.validityDays = 90,
    this.isActive = true,
  });

  factory BusinessLoyaltyProgram.fromJson(Map<String, dynamic> json) {
    return BusinessLoyaltyProgram(
      id: json['id']?.toString() ?? '',
      businessProfileId: json['businessProfileId']?.toString() ?? '',
      type: LoyaltyType.values.firstWhere(
        (e) => e.name == json['type'],
        orElse: () => LoyaltyType.stampCard,
      ),
      stampsRequired: (json['stampsRequired'] as num?)?.toInt() ?? 10,
      rewardDescription: json['rewardDescription']?.toString() ?? '',
      validityDays: (json['validityDays'] as num?)?.toInt() ?? 90,
      isActive: json['isActive'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'businessProfileId': businessProfileId,
    'type': type.name,
    'stampsRequired': stampsRequired,
    'rewardDescription': rewardDescription,
    'validityDays': validityDays,
    'isActive': isActive,
  };
}

class LoyaltyStamp {
  final String id;
  final String programId;
  final String userId;
  final DateTime earnedAt;
  final String orderId;

  const LoyaltyStamp({
    required this.id,
    required this.programId,
    required this.userId,
    required this.earnedAt,
    required this.orderId,
  });

  factory LoyaltyStamp.fromJson(Map<String, dynamic> json) {
    return LoyaltyStamp(
      id: json['id']?.toString() ?? '',
      programId: json['programId']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      earnedAt: json['earnedAt'] != null
          ? DateTime.tryParse(json['earnedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      orderId: json['orderId']?.toString() ?? '',
    );
  }
}

/// User's loyalty card for a specific business — their collected stamps.
class UserLoyaltyCard {
  final String programId;
  final String businessName;
  final String businessLogoUrl;
  final LoyaltyType type;
  final int stampsCollected;
  final int stampsRequired;
  final String rewardDescription;
  final DateTime? lastStampAt;
  final List<LoyaltyStamp> history;

  const UserLoyaltyCard({
    required this.programId,
    required this.businessName,
    this.businessLogoUrl = "",
    required this.type,
    this.stampsCollected = 0,
    this.stampsRequired = 10,
    this.rewardDescription = '',
    this.lastStampAt,
    this.history = const [],
  });

  int get stampsRemaining =>
      (stampsRequired - stampsCollected).clamp(0, stampsRequired);
  double get progress => stampsRequired > 0
      ? (stampsCollected / stampsRequired).clamp(0.0, 1.0)
      : 0.0;
  bool get isComplete => stampsCollected >= stampsRequired;
}

// ─────────────────────────────────────────────────────────────────────────────
// StoreExperience — GET /business/:bizId/experience (AZM-backend #448)
// ─────────────────────────────────────────────────────────────────────────────

/// Which vertical experience the app opens a store into, as the server says:
/// `{ success, bizId, vertical, source, options: { escrowProtectionAvailable,
/// pausedByOwner } }`. [vertical] is a BusinessCategory value or null;
/// [source] is 'merchant' (the business chose it) or 'category'. Anything
/// the server did not send stays null — never guessed.
class StoreExperience {
  final String? vertical;
  final String? source;
  final bool? escrowProtectionAvailable;
  final bool? pausedByOwner;

  const StoreExperience({
    this.vertical,
    this.source,
    this.escrowProtectionAvailable,
    this.pausedByOwner,
  });

  factory StoreExperience.fromJson(Map<String, dynamic> json) {
    String? text(Object? v) =>
        v is String && v.trim().isNotEmpty ? v.trim() : null;
    final options = json['options'];
    final o = options is Map ? options : const {};
    final source = text(json['source']);
    return StoreExperience(
      vertical: text(json['vertical'])?.toUpperCase(),
      source: source == 'merchant' || source == 'category' ? source : null,
      escrowProtectionAvailable: o['escrowProtectionAvailable'] is bool
          ? o['escrowProtectionAvailable'] as bool
          : null,
      pausedByOwner: o['pausedByOwner'] is bool
          ? o['pausedByOwner'] as bool
          : null,
    );
  }
}

class StayVenue {
  const StayVenue._(this.types, this.capacity);

  static const _labels = {
    'POOL_PARTY': 'Pool parties',
    'GATHERING': 'Gatherings',
    'WEDDING': 'Weddings',
    'CONFERENCE': 'Conferences',
    'MEETING': 'Meetings',
    'PARTY': 'Parties',
    'FUNERAL': 'Funerals',
    'OTHER': 'Other events',
  };

  final List<String> types;
  final int? capacity;

  static StayVenue? read(Object? raw) {
    if (raw is! Map || raw['enabled'] != true || raw['types'] is! List) {
      return null;
    }
    final types = <String>{
      for (final code in raw['types'] as List)
        if (_labels[code] case final label?) label,
    };
    if (types.isEmpty) return null;
    final limit = raw['capacity'];
    return StayVenue._(
      List.unmodifiable(types),
      limit is int && limit > 0 ? limit : null,
    );
  }

  String get description => [
    types.join(', '),
    if (capacity case final count?)
      count == 1 ? 'Up to 1 guest' : 'Up to $count guests',
  ].join(' · ');
}
