// lib/services/presence/presence_session.dart
// =============================================================================
// AZAMAN — PRESENCE SESSION (server contract: /presence/status, /resolve, /me)
//
// The server decides where a member is. It matches the beacon keys the phone
// heard, then falls back to venue signals (an open dine-in tab, a checked-in
// stay, a clocked-in shift) and finally to GPS near a branch. Whatever wins
// becomes ONE presence session, and this file is its typed shape.
//
// Two rules hold here:
//   1. Ids are data. The app builds its own routes from them
//      ([presenceActionRoute]); it never navigates to a string the server
//      sent without passing the in-app allowlist.
//   2. A session is context, never authority. Nothing here can approve a
//      payment, open a till, or prove a member is somewhere.
// =============================================================================

import 'package:flutter/foundation.dart';

import 'package:azaman/router/route_registry.dart';

/// The consent text version this build shows. The server's current version
/// comes back from GET /presence/status; the app never enables anything with
/// a lower version than the server asks for.
const int kPresenceConsentVersion = 1;

typedef NearbyTill = ({String businessId, String locationId});

/// GET /presence/status. Always answers, even when presence is switched off.
@immutable
class PresenceStatus {
  const PresenceStatus({required this.enabled, this.consentVersion = 1});

  /// The server flag (GlobalSettings.presenceEnabled). False means the whole
  /// feature is invisible in the app.
  final bool enabled;

  /// The consent version the server currently requires.
  final int consentVersion;

  static const PresenceStatus off = PresenceStatus(enabled: false);

  factory PresenceStatus.fromJson(Map<String, dynamic> json) => PresenceStatus(
    enabled: json['enabled'] == true,
    consentVersion: (json['consentVersion'] as num?)?.toInt() ?? 1,
  );
}

/// Who the member is at the place: a customer, or staff at work.
enum PresenceRole {
  customer('CUSTOMER'),
  staff('STAFF');

  const PresenceRole(this.wireName);
  final String wireName;

  static PresenceRole fromWire(String? raw) =>
      (raw ?? '').toUpperCase() == 'STAFF'
      ? PresenceRole.staff
      : PresenceRole.customer;
}

/// How the server placed the member.
enum PresenceMatchMethod {
  beacon('BEACON'),
  venueSignal('VENUE_SIGNAL'),
  gps('GPS');

  const PresenceMatchMethod(this.wireName);
  final String wireName;

  static PresenceMatchMethod fromWire(String? raw) =>
      switch ((raw ?? '').toUpperCase()) {
        'BEACON' => PresenceMatchMethod.beacon,
        'GPS' => PresenceMatchMethod.gps,
        _ => PresenceMatchMethod.venueSignal,
      };
}

/// The specific signal behind the match.
enum PresenceSignal {
  beacon('BEACON'),
  dineInTab('DINE_IN_TAB'),
  stayCheckIn('STAY_CHECKIN'),
  shift('SHIFT'),
  gps('GPS');

  const PresenceSignal(this.wireName);
  final String wireName;

  static PresenceSignal fromWire(String? raw) =>
      switch ((raw ?? '').toUpperCase()) {
        'BEACON' => PresenceSignal.beacon,
        'DINE_IN_TAB' => PresenceSignal.dineInTab,
        'STAY_CHECKIN' => PresenceSignal.stayCheckIn,
        'SHIFT' => PresenceSignal.shift,
        _ => PresenceSignal.gps,
      };
}

/// What a customer can do at the place.
enum PresenceActionType {
  menu('MENU'),
  tab('TAB'),
  pay('PAY'),
  stay('STAY'),
  storefront('STOREFRONT');

  const PresenceActionType(this.wireName);
  final String wireName;

  /// Unknown types return null and are dropped: the app never renders an
  /// action it cannot route on its own.
  static PresenceActionType? fromWire(String? raw) =>
      switch ((raw ?? '').toUpperCase()) {
        'MENU' => PresenceActionType.menu,
        'TAB' => PresenceActionType.tab,
        'PAY' => PresenceActionType.pay,
        'STAY' => PresenceActionType.stay,
        'STOREFRONT' => PresenceActionType.storefront,
        _ => null,
      };
}

@immutable
class PresenceAction {
  const PresenceAction({
    required this.type,
    required this.label,
    this.bizId,
    this.tabId,
    this.reservationId,
  });

  final PresenceActionType type;
  final String label;
  final String? bizId;
  final String? tabId;
  final String? reservationId;

  static PresenceAction? fromJson(Map<String, dynamic> json) {
    final type = PresenceActionType.fromWire(json['type'] as String?);
    if (type == null) return null;
    return PresenceAction(
      type: type,
      label: '${json['label'] ?? ''}',
      bizId: _id(json['bizId']),
      tabId: _id(json['tabId']),
      reservationId: _id(json['reservationId']),
    );
  }
}

/// Staff context, present only when the session's role is STAFF.
@immutable
class PresenceStaffContext {
  const PresenceStaffContext({
    required this.employeeId,
    this.role,
    this.title,
    this.onShift = false,
    this.shiftId,
  });

  final String employeeId;
  final String? role;
  final String? title;
  final bool onShift;
  final String? shiftId;

  factory PresenceStaffContext.fromJson(Map<String, dynamic> json) =>
      PresenceStaffContext(
        employeeId: '${json['employeeId'] ?? ''}',
        role: json['role'] as String?,
        title: json['title'] as String?,
        onShift: json['onShift'] == true,
        shiftId: _id(json['shiftId']),
      );
}

/// One presence session, as the server keeps it.
@immutable
class PresenceSession {
  const PresenceSession({
    required this.id,
    required this.role,
    required this.method,
    required this.signal,
    required this.businessId,
    required this.bizId,
    required this.businessName,
    required this.locationId,
    this.branchName,
    this.category,
    this.logoUrl,
    this.startedAt,
    this.lastSeenAt,
    this.expiresAt,
    this.actions = const <PresenceAction>[],
    this.staff,
  });

  final String id;
  final PresenceRole role;
  final PresenceMatchMethod method;
  final PresenceSignal signal;
  final String businessId;
  final String bizId;
  final String businessName;
  final String? branchName;
  final String locationId;
  final String? category;
  final String? logoUrl;
  final DateTime? startedAt;
  final DateTime? lastSeenAt;
  final DateTime? expiresAt;

  /// Customer actions. Always empty for staff.
  final List<PresenceAction> actions;

  /// Staff context, or null for a customer.
  final PresenceStaffContext? staff;

  bool get isStaff => role == PresenceRole.staff;

  /// Only a server-matched customer at this specific beacon location can
  /// ask a till to find them. GPS and an open tab are not interchangeable.
  bool get customerAtBranch =>
      role == PresenceRole.customer &&
      staff == null &&
      _safeId.hasMatch(id) &&
      _safeId.hasMatch(businessId) &&
      _safeId.hasMatch(locationId) &&
      expiresAt != null;

  bool get receiptLocation =>
      customerAtBranch &&
      method == PresenceMatchMethod.beacon &&
      signal == PresenceSignal.beacon;

  /// The name to show: the business, else the branch.
  String get venueName =>
      businessName.trim().isNotEmpty ? businessName : (branchName ?? '');

  static PresenceSession? maybeFromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    if (json['role'] != 'CUSTOMER' && json['role'] != 'STAFF') return null;
    if (json['role'] == 'CUSTOMER' && json['staff'] != null) return null;
    final role = PresenceRole.fromWire(json['role'] as String?);
    final actions = <PresenceAction>[
      if (role == PresenceRole.customer)
        for (final a in (json['actions'] as List?) ?? const [])
          if (a is Map) ?PresenceAction.fromJson(Map<String, dynamic>.from(a)),
    ];
    final staffRaw = json['staff'];
    return PresenceSession(
      id: '${json['id'] ?? ''}',
      role: role,
      method: PresenceMatchMethod.fromWire(json['method'] as String?),
      signal: PresenceSignal.fromWire(json['signal'] as String?),
      businessId: '${json['businessId'] ?? ''}',
      bizId: '${json['bizId'] ?? ''}',
      businessName: '${json['businessName'] ?? ''}',
      branchName: json['branchName'] as String?,
      locationId: '${json['locationId'] ?? ''}',
      category: json['category'] as String?,
      logoUrl: json['logoUrl'] as String?,
      startedAt: _date(json['startedAt']),
      lastSeenAt: _date(json['lastSeenAt']),
      expiresAt: _date(json['expiresAt']),
      actions: List<PresenceAction>.unmodifiable(actions),
      staff: role == PresenceRole.staff && staffRaw is Map
          ? PresenceStaffContext.fromJson(Map<String, dynamic>.from(staffRaw))
          : null,
    );
  }
}

/// GET /presence/me.
@immutable
class PresenceMe {
  const PresenceMe({required this.enabled, this.session});
  final bool enabled;
  final PresenceSession? session;
}

// ── Routes built on the client ─────────────────────────────────────────────

final RegExp _safeId = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

/// The in-app route for a customer action, built from ids only.
///
/// Returns null when an id is missing or is not a plain id, so a malformed
/// server value can never become navigation:
///   * MENU / PAY / STOREFRONT → the store (`/business/<bizId>`)
///   * TAB                     → the table bill (`/business-market/dine-in/<tabId>`)
///   * STAY                    → the member's bookings, stays tab
String? presenceActionRoute(PresenceAction action, PresenceSession session) {
  String? biz() {
    final id = action.bizId ?? session.bizId;
    return _safeId.hasMatch(id) ? id : null;
  }

  switch (action.type) {
    case PresenceActionType.menu:
    case PresenceActionType.pay:
    case PresenceActionType.storefront:
      final id = biz();
      return id == null ? null : AzRoutes.businessProfile(id);
    case PresenceActionType.tab:
      final tabId = action.tabId;
      if (tabId == null || !_safeId.hasMatch(tabId)) return null;
      return AzRoutes.dineInTab(tabId);
    case PresenceActionType.stay:
      return AzRoutes.ordersBookingsTab('stays');
  }
}

String? _id(Object? raw) {
  if (raw == null) return null;
  final s = '$raw'.trim();
  return s.isEmpty ? null : s;
}

DateTime? _date(Object? raw) => raw == null ? null : DateTime.tryParse('$raw');
