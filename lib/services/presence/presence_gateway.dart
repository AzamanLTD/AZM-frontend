// lib/services/presence/presence_gateway.dart
// =============================================================================
// AZAMAN — PRESENCE API GATEWAY (typed, Part 6.3 backend contract)
//
// The client side of the server's /api/presence routes. Two switches must
// both be on before the app shows anything presence-shaped:
//   * the client build gate (AppConfig.presenceApiBuildEnabled), which says
//     this binary may talk to the presence API at all, and
//   * the server flag (GlobalSettings.presenceEnabled), read from
//     GET /presence/status. That one is the real switch. While it is off,
//     every other route answers 404 PRESENCE_DISABLED, which this file turns
//     into [PresenceDisabledException]: "off", never an error to show.
//
// FOUR RULES THIS FILE ENFORCES:
//   1. When presence is off or not deployed, the feature is UNAVAILABLE — it
//      throws PresenceUnavailableException and the UI stays invisible. It
//      must never fall back to fabricated candidate stores in a production
//      build.
//   2. A presence token is SUPPLEMENTARY CONTEXT, never payment authority.
//      Nothing here can authorise a charge, bypass step-up authentication, or
//      imply that a transaction succeeded.
//   3. Candidate identity comes from the SERVER. The client never invents a
//      merchant name, verification badge or storefront mode.
//   4. A server-supplied `storefrontRoute` is a HINT, not navigation. It is
//      validated against the app's own permitted routes before use, so a
//      backend string can never become unrestricted navigation.
//
// Fakes live in FakePresenceGateway and are only wired by tests, the demo
// harness and the worker-test simulation.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/config.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';

import 'beacon_key.dart';
import 'presence_models.dart';
import 'presence_session.dart';

export 'presence_session.dart';

/// Thrown when the presence backend is not available in this build.
class PresenceUnavailableException implements Exception {
  final String reason;
  const PresenceUnavailableException([
    this.reason = 'presence backend unavailable',
  ]);

  @override
  String toString() => 'PresenceUnavailableException: $reason';
}

/// The server flag is off (404 PRESENCE_DISABLED). The app treats this as
/// "presence does not exist right now" and renders nothing — never an error.
class PresenceDisabledException extends PresenceUnavailableException {
  const PresenceDisabledException() : super('presence is switched off');
}

/// The server refused a presence call with a known code, e.g.
/// CONSENT_REQUIRED, CHALLENGE_INVALID or TOO_MANY_CHALLENGES.
class PresenceRefusedException implements Exception {
  const PresenceRefusedException(this.code, {this.statusCode, this.message});

  final String code;
  final int? statusCode;
  final String? message;

  bool get isConsentRequired => code == 'CONSENT_REQUIRED';
  bool get isChallengeInvalid => code == 'CHALLENGE_INVALID';
  bool get isRateLimited => code == 'TOO_MANY_CHALLENGES' || statusCode == 429;

  @override
  String toString() => 'PresenceRefusedException($code)';
}

/// Why this resolve ran. MANUAL is the member pressing the Presence button;
/// AUTO is one of the foreground triggers (Home mount, resume, refresh).
enum PresenceTrigger {
  manual('MANUAL'),
  auto('AUTO');

  const PresenceTrigger(this.wireName);
  final String wireName;
}

// ── Storefront mode ─────────────────────────────────────────────────────────

enum StorefrontMode {
  /// Approved listing only. The customer sees the branch's listing
  /// experience; there is no payment surface.
  listingOnly('LISTING_ONLY'),

  /// The branch's existing catalogue experience (browse and order).
  catalogueAndPayment('CATALOGUE_AND_PAYMENT'),

  /// Payment-only branch. NO branch-payment intent exists yet, so this
  /// renders the honest coming-soon state. It must never fabricate an
  /// amount-entry screen.
  paymentOnly('PAYMENT_ONLY');

  const StorefrontMode(this.wireName);
  final String wireName;

  /// True only where a genuine client payment surface already exists. The
  /// retail pilot has none for PAYMENT_ONLY, so it must never render one.
  bool get isPayableHere => this == StorefrontMode.catalogueAndPayment;

  static StorefrontMode fromWire(String? raw) =>
      switch ((raw ?? '').toUpperCase()) {
        'CATALOGUE_AND_PAYMENT' => StorefrontMode.catalogueAndPayment,
        'PAYMENT_ONLY' => StorefrontMode.paymentOnly,
        _ => StorefrontMode.listingOnly,
      };
}

// ── Candidate ───────────────────────────────────────────────────────────────

/// One eligible branch the server matched to the observations.
///
/// Every field is rendered as supplied. There is deliberately NO `verified`
/// field: the backend only returns branches belonging to verified businesses,
/// so the client has no separate verification signal and must not invent one.
class PresenceCandidate {
  final String locationId;
  final String businessId;
  final String businessName;
  final String branchName;
  final String? logoUrl;
  final String? floor;
  final String? zone;
  final String? proximityHint;
  final StorefrontMode storefrontMode;
  final String? storefrontRoute;
  final bool gpsCorroboration;

  /// The public business id used in app routes (`/business/<bizId>`).
  final String? bizId;

  /// How the server matched this branch: beacon, venue signal or GPS.
  final PresenceMatchMethod matchedBy;

  /// A discovery result may suggest where to check, never authorize a till.
  Map<String, String>? get nearbyTillHint =>
      matchedBy == PresenceMatchMethod.beacon &&
          businessId.isNotEmpty &&
          locationId.isNotEmpty
      ? {'nearbyBusiness': businessId, 'nearbyLocation': locationId}
      : null;

  String? get openStoreRoute {
    final publicId = bizId?.trim() ?? '';
    return safeStorefrontRoute(storefrontRoute) ??
        (publicId.isEmpty ? null : AzRoutes.businessProfile(publicId));
  }

  /// The business category, as the server sends it.
  final String? category;

  const PresenceCandidate({
    required this.locationId,
    required this.businessId,
    required this.businessName,
    required this.branchName,
    required this.storefrontMode,
    this.logoUrl,
    this.floor,
    this.zone,
    this.proximityHint,
    this.storefrontRoute,
    this.gpsCorroboration = false,
    this.bizId,
    this.matchedBy = PresenceMatchMethod.beacon,
    this.category,
  });

  factory PresenceCandidate.fromJson(Map<String, dynamic> json) =>
      PresenceCandidate(
        locationId: '${json['locationId'] ?? ''}',
        businessId: '${json['businessId'] ?? ''}',
        bizId: json['bizId'] as String?,
        matchedBy: PresenceMatchMethod.fromWire(json['matchedBy'] as String?),
        category: json['category'] as String?,
        businessName: '${json['businessName'] ?? ''}',
        branchName: '${json['branchName'] ?? ''}',
        logoUrl: json['logoUrl'] as String?,
        floor: json['floor'] as String?,
        zone: json['zone'] as String?,
        proximityHint: json['proximityHint'] as String?,
        storefrontMode: StorefrontMode.fromWire(
          json['storefrontMode'] as String?,
        ),
        storefrontRoute: json['storefrontRoute'] as String?,
        gpsCorroboration: json['gpsCorroboration'] == true,
      );
}

// ── GPS ─────────────────────────────────────────────────────────────────────

/// General-location corroboration. Optional; never a replacement for
/// Bluetooth, never proof of indoor position, never a payment authorisation.
class PresenceGpsCorroboration {
  final double lat;
  final double lng;
  final double? accuracyM;

  const PresenceGpsCorroboration({
    required this.lat,
    required this.lng,
    this.accuracyM,
  });

  Map<String, dynamic> toJson() => {
    'lat': lat,
    'lng': lng,
    if (accuracyM != null) 'accuracyM': accuracyM,
  };
}

// ── Challenge / resolve ─────────────────────────────────────────────────────

/// The issued challenge.
///
/// [nonce] is returned to the client ONCE and the server keeps only its HASH.
/// Resolving must therefore prove possession of that nonce — sending an
/// opaque [challengeId] alone proves nothing. The resolve request carries
/// both, and the server must verify `hash(nonce)` against the stored value
/// AND consume the challenge atomically (one successful resolve per
/// challenge) before any candidate is returned.
class PresenceChallenge {
  final String challengeId;
  final String nonce;
  final DateTime expiresAt;

  const PresenceChallenge({
    required this.challengeId,
    required this.nonce,
    required this.expiresAt,
  });

  factory PresenceChallenge.fromJson(Map<String, dynamic> json) =>
      PresenceChallenge(
        challengeId: '${json['challengeId'] ?? ''}',
        nonce: '${json['nonce'] ?? ''}',
        expiresAt:
            DateTime.tryParse('${json['expiresAt'] ?? ''}') ??
            DateTime.now().add(const Duration(minutes: 2)),
      );

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// The resolve result.
///
/// [presenceToken] is SHORT-LIVED SUPPLEMENTARY CONTEXT only: it never
/// authorises a payment, never bypasses step-up authentication, and never
/// implies that a transaction succeeded.
class PresenceResolveResult {
  final List<PresenceCandidate> candidates;
  final String? presenceToken;
  final DateTime? tokenExpiresAt;

  /// The ONE session the server created or refreshed for the best match, or
  /// null when nothing placed the member.
  final PresenceSession? session;

  const PresenceResolveResult(
    this.candidates, {
    this.presenceToken,
    this.tokenExpiresAt,
    this.session,
  });

  bool get isEmpty => candidates.isEmpty;
}

// ── Server event contract ───────────────────────────────────────────────────

/// The SERVER event vocabulary. These are the only customer events this
/// client may submit.
///
/// Client-local diagnostics (scan started/completed/throttled/failed) are
/// deliberately NOT here: they stay on the device. There is also no
/// `isTestEvent` field, because the server contract does not define one —
/// worker-test scans simply never build a customer batch at all.
enum PresenceEventType {
  beaconObserved('BEACON_OBSERVED'),
  presenceResolved('PRESENCE_RESOLVED'),
  storefrontCandidateShown('STOREFRONT_CANDIDATE_SHOWN'),
  storefrontSelected('STOREFRONT_SELECTED'),
  storefrontDismissed('STOREFRONT_DISMISSED'),
  storefrontOpened('STOREFRONT_OPENED'),
  unknownBeaconObserved('UNKNOWN_BEACON_OBSERVED');

  const PresenceEventType(this.wireName);
  final String wireName;
}

/// One customer presence event.
///
/// Carries NO customer identity and NO merchant-visible personal data — the
/// backend derives authenticated identity and user pseudonyms itself.
class PresenceEvent {
  final PresenceEventType type;
  final DateTime occurredAt;
  final String? locationId;

  PresenceEvent({
    required this.type,
    required this.occurredAt,
    this.locationId,
  });

  /// Worker-test scans must never reach here. This assertion makes the
  /// invariant loud rather than silent if a caller ever gets it wrong.
  Map<String, dynamic> toJson() {
    assert(
      type != PresenceEventType.storefrontSelected ||
          (locationId != null && locationId!.isNotEmpty),
      'a selected storefront event must name the location',
    );
    return {
      'eventType': type.wireName,
      'occurredAt': occurredAt.toUtc().toIso8601String(),
      if (locationId != null) 'locationId': locationId,
    };
  }
}

/// The batch envelope. The server deduplicates per authenticated user on
/// `(eventType, occurredAt, locationId)`, so a retried batch is safe.
class PresenceEventBatch {
  final List<PresenceEvent> events;
  const PresenceEventBatch(this.events);

  bool get isEmpty => events.isEmpty;

  Map<String, dynamic> toJson() => {
    'events': events.map((e) => e.toJson()).toList(growable: false),
  };
}

// ── Route validation ────────────────────────────────────────────────────────

/// The ONLY route prefixes a server-supplied `storefrontRoute` may resolve to.
/// A backend string is data, never authority: anything outside this list is
/// rejected and the caller falls back to the client's own destination for the
/// storefront mode.
const List<String> _permittedStorefrontRoutePrefixes = <String>[
  '/biz/',
  '/business/',
  '/storefront/',
  '/marketplace/business/',
];

/// Returns [route] when it is a safe, in-app, relative Azaman route; otherwise
/// null. Rejects absolute URLs, schemes, protocol-relative forms, traversal
/// and anything outside the permitted prefixes.
String? safeStorefrontRoute(String? route) {
  if (route == null) return null;
  final r = route.trim();
  if (r.isEmpty || r.length > 512) return null;
  if (!r.startsWith('/')) return null; // absolute URL or scheme
  if (r.startsWith('//')) return null; // protocol-relative
  if (r.contains('..') || r.contains('\\')) return null;
  if (r.contains('://')) return null;
  for (final prefix in _permittedStorefrontRoutePrefixes) {
    if (r.startsWith(prefix)) return r;
  }
  return null;
}

// ── Preferences (server-persisted consent) ──────────────────────────────────

/// The server's preference record. Distinct from the LOCAL preference state,
/// and the only thing that authorises live customer event submission.
class ServerPresencePreferences {
  final bool nearbyDiscovery;
  final bool notifications;
  final bool personalisation;

  /// "Let the place I'm at see I'm here". Off by default. The business's
  /// Present-now list shows only customers with this on.
  final bool shareWithVenue;
  final int consentVersion;
  final DateTime? consentedAt;

  const ServerPresencePreferences({
    required this.nearbyDiscovery,
    required this.notifications,
    required this.personalisation,
    this.shareWithVenue = false,
    this.consentVersion = 0,
    this.consentedAt,
  });

  static const ServerPresencePreferences allOff = ServerPresencePreferences(
    nearbyDiscovery: false,
    notifications: false,
    personalisation: false,
  );

  bool get hasConsent => consentedAt != null && consentVersion > 0;

  /// True when the member has agreed to at least [requiredVersion] and has
  /// discovery on, so a presence check may run.
  bool allowsDiscovery(int requiredVersion) =>
      nearbyDiscovery &&
      consentVersion >= requiredVersion &&
      consentVersion > 0;

  factory ServerPresencePreferences.fromJson(Map<String, dynamic> json) =>
      ServerPresencePreferences(
        nearbyDiscovery: json['nearbyDiscovery'] == true,
        notifications: json['notifications'] == true,
        personalisation: json['personalisation'] == true,
        shareWithVenue: json['shareWithVenue'] == true,
        consentVersion: (json['consentVersion'] as num?)?.toInt() ?? 0,
        consentedAt: DateTime.tryParse('${json['consentedAt'] ?? ''}'),
      );

  ServerPresencePreferences copyWith({
    bool? nearbyDiscovery,
    bool? notifications,
    bool? personalisation,
    bool? shareWithVenue,
    int? consentVersion,
  }) => ServerPresencePreferences(
    nearbyDiscovery: nearbyDiscovery ?? this.nearbyDiscovery,
    notifications: notifications ?? this.notifications,
    personalisation: personalisation ?? this.personalisation,
    shareWithVenue: shareWithVenue ?? this.shareWithVenue,
    consentVersion: consentVersion ?? this.consentVersion,
    consentedAt: consentedAt,
  );

  /// The wire body for an update. Enabling anything requires
  /// `consentVersion >= 1`; the server answers 400 CONSENT_REQUIRED otherwise
  /// and stamps `consentedAt` itself.
  Map<String, dynamic> toJson() => {
    'nearbyDiscovery': nearbyDiscovery,
    'notifications': notifications,
    'personalisation': personalisation,
    'shareWithVenue': shareWithVenue,
    'consentVersion': consentVersion,
    if (consentedAt != null)
      'consentedAt': consentedAt!.toUtc().toIso8601String(),
  };
}

/// Mirror of the local preference switches onto the server wire names.
/// `presenceNotifications` locally IS the server's `notifications`.
ServerPresencePreferences serverPreferencesFromLocal(
  PresencePreferences local, {
  required int consentVersion,
  DateTime? consentedAt,
  bool shareWithVenue = false,
}) => ServerPresencePreferences(
  nearbyDiscovery: local.nearbyDiscovery,
  notifications: local.presenceNotifications,
  personalisation: local.personalisation,
  shareWithVenue: shareWithVenue,
  consentVersion: consentVersion,
  consentedAt: consentedAt,
);

// ── The seam ────────────────────────────────────────────────────────────────

abstract class PresenceApiGateway {
  /// True when this build may talk to the presence API at all (the client
  /// build gate). The server flag is separate: see [fetchStatus].
  bool get isAvailable;

  /// GET /presence/status. Always answers; `enabled` is the server flag.
  Future<PresenceStatus> fetchStatus();

  Future<PresenceChallenge> requestChallenge();

  /// [nonce] proves possession of the challenge the server issued. The server
  /// verifies hash(nonce) and consumes the challenge atomically.
  ///
  /// [observations] may be empty: the server still places the member from
  /// venue signals and [gps].
  Future<PresenceResolveResult> resolve({
    bool discoveryOnly = false,
    required String challengeId,
    required String nonce,
    required List<BeaconObservation> observations,
    PresenceGpsCorroboration? gps,
    PresenceTrigger? trigger,
  });

  /// GET /presence/me — the member's current session, if any.
  Future<PresenceMe> fetchMe();

  /// POST /presence/end — ends every open session of the member. Returns how
  /// many were ended.
  Future<int> endPresence();

  Future<void> submitEvents(PresenceEventBatch batch);

  Future<ServerPresencePreferences> fetchPreferences();

  Future<ServerPresencePreferences> savePreferences(
    ServerPresencePreferences preferences,
  );
}

/// The wire body for POST /presence/resolve. One builder, shared by the HTTP
/// gateway and the fake, so a field rename cannot drift between them.
Map<String, dynamic> presenceResolveBody({
  required String challengeId,
  required String nonce,
  required List<BeaconObservation> observations,
  PresenceGpsCorroboration? gps,
  PresenceTrigger? trigger,
}) => <String, dynamic>{
  'challengeId': challengeId,
  'nonce': nonce,
  // The wire carries the CANONICAL KEY and a coarse bucket only. No frame
  // struct, no raw packet, no continuous RSSI stream — the model has no
  // field for them, which is the strongest form of "cannot upload it".
  'observations': [
    for (final o in observations.take(kPresenceMaxObservations))
      {
        'beaconKey': canonicalBeaconKey(o.beaconKey) ?? o.beaconKey,
        'rssiBucket': o.bucket.wireName,
        'sampleCount': o.sampleCount,
        'observedAt': o.lastSeenAt.toUtc().toIso8601String(),
      },
  ],
  if (gps != null) 'gps': gps.toJson(),
  if (trigger != null) 'trigger': trigger.wireName,
};

/// The server accepts at most 20 observations per resolve.
const int kPresenceMaxObservations = 20;

/// Parses a resolve response body.
PresenceResolveResult presenceResolveResultFromJson(Map<String, dynamic> json) {
  final raw = (json['candidates'] as List?) ?? const [];
  return PresenceResolveResult(
    [
      for (final c in raw)
        if (c is Map) PresenceCandidate.fromJson(Map<String, dynamic>.from(c)),
    ],
    presenceToken: json['presenceToken'] as String?,
    tokenExpiresAt: DateTime.tryParse('${json['tokenExpiresAt'] ?? ''}'),
    session: PresenceSession.maybeFromJson(json['session']),
  );
}

/// Production gateway. Fails CLOSED when the build gate is off, and maps the
/// server's 404 PRESENCE_DISABLED to [PresenceDisabledException].
class HttpPresenceGateway implements PresenceApiGateway {
  HttpPresenceGateway(this._client);

  final ApiClient _client;

  /// The effective build gate: the compile-time PRESENCE_API flag (a test
  /// may override it; production never does).
  @override
  bool get isAvailable => AppConfig.presenceApiEnabled;

  void _requireAvailable() {
    if (!isAvailable) {
      throw const PresenceUnavailableException(
        'Presence API is not enabled in this build '
        '(--dart-define=PRESENCE_API=true).',
      );
    }
  }

  /// Runs one call and turns the server's presence refusals into typed
  /// exceptions. Anything else (network, 5xx) is rethrown as it came.
  Future<T> _call<T>(Future<T> Function() body) async {
    _requireAvailable();
    try {
      return await body();
    } on ApiException catch (e) {
      final code = e.code ?? '';
      if (code == 'PRESENCE_DISABLED') {
        throw const PresenceDisabledException();
      }
      if (code.isNotEmpty) {
        throw PresenceRefusedException(
          code,
          statusCode: e.statusCode,
          message: e.message,
        );
      }
      if (e.statusCode == 429) {
        throw PresenceRefusedException(
          'TOO_MANY_CHALLENGES',
          statusCode: 429,
          message: e.message,
        );
      }
      rethrow;
    }
  }

  @override
  Future<PresenceStatus> fetchStatus() => _call(() async {
    final res = await _client.get('/presence/status');
    return PresenceStatus.fromJson(_decode(res));
  });

  @override
  Future<PresenceChallenge> requestChallenge() => _call(() async {
    final res = await _client.post('/presence/challenge', const {});
    return PresenceChallenge.fromJson(_decode(res));
  });

  @override
  Future<PresenceResolveResult> resolve({
    bool discoveryOnly = false,
    required String challengeId,
    required String nonce,
    required List<BeaconObservation> observations,
    PresenceGpsCorroboration? gps,
    PresenceTrigger? trigger,
  }) => _call(() async {
    final body = presenceResolveBody(
      challengeId: challengeId,
      nonce: nonce,
      observations: observations,
      gps: gps,
      trigger: trigger,
    );
    final res = await _client.post(
      discoveryOnly ? '/presence/discover' : '/presence/resolve',
      body,
    );
    return presenceResolveResultFromJson(_decode(res));
  });

  @override
  Future<PresenceMe> fetchMe() => _call(() async {
    final res = await _client.get('/presence/me');
    final json = _decode(res);
    return PresenceMe(
      enabled: json['enabled'] != false,
      session: PresenceSession.maybeFromJson(json['session']),
    );
  });

  @override
  Future<int> endPresence() => _call(() async {
    final res = await _client.post('/presence/end', const {});
    return (_decode(res)['ended'] as num?)?.toInt() ?? 0;
  });

  @override
  Future<void> submitEvents(PresenceEventBatch batch) => _call(() async {
    if (batch.isEmpty) return;
    await _client.post('/presence/events', batch.toJson());
  });

  @override
  Future<ServerPresencePreferences> fetchPreferences() => _call(() async {
    final res = await _client.get('/presence/preferences');
    return ServerPresencePreferences.fromJson(_decode(res));
  });

  @override
  Future<ServerPresencePreferences> savePreferences(
    ServerPresencePreferences preferences,
  ) => _call(() async {
    final res = await _client.put(
      '/presence/preferences',
      preferences.toJson(),
    );
    return ServerPresencePreferences.fromJson(_decode(res));
  });

  Map<String, dynamic> _decode(http.Response res) {
    final parsed = jsonDecode(res.body);
    if (parsed is! Map) {
      throw const PresenceUnavailableException('malformed presence payload');
    }
    final map = Map<String, dynamic>.from(parsed);
    // Presence bodies are top-level; an older `data` envelope is still read.
    final data = map['data'];
    return data is Map ? Map<String, dynamic>.from(data) : map;
  }
}

/// TEST / DEMO ONLY. Never wired into a production build: the provider below
/// returns the HTTP gateway, and this class is only constructed explicitly by
/// tests, captures and the worker-test simulation.
///
/// It behaves like the server: while [enabled] is false every call except
/// [fetchStatus] throws [PresenceDisabledException]; a challenge needs
/// discovery consent; resolve returns [session] (or a session built from the
/// first candidate) and remembers it for [fetchMe].
class FakePresenceGateway implements PresenceApiGateway {
  FakePresenceGateway({
    List<PresenceCandidate>? candidates,
    this.available = true,
    this.enabled = true,
    this.presenceToken,
    this.challengeId = 'challenge-test',
    this.nonce = 'nonce-test-123',
    this.failResolve = false,
    this.session,
    this.consentVersion = kPresenceConsentVersion,
    this.enforceConsent = false,
    this.challengeRefusal,
    ServerPresencePreferences? preferences,
  }) : candidates = candidates ?? const <PresenceCandidate>[],
       _prefs = preferences ?? ServerPresencePreferences.allOff;

  List<PresenceCandidate> candidates;

  /// The client build gate as this fake reports it.
  final bool available;

  /// The server flag as GET /status reports it.
  bool enabled;

  final String? presenceToken;
  final String challengeId;
  final String nonce;
  bool failResolve;

  /// The session the next resolve returns. Null = nothing placed the member.
  PresenceSession? session;

  /// The consent version GET /status reports.
  final int consentVersion;

  /// When true, a challenge without discovery consent is refused with
  /// CONSENT_REQUIRED, as the server does. Off by default so the older
  /// scan-only tests keep their simple setup.
  final bool enforceConsent;

  /// When set, the next challenge is refused with this code.
  String? challengeRefusal;

  /// Resolve requests actually issued — proves binding and throttle tests.
  final List<Map<String, dynamic>> resolveRequests = <Map<String, dynamic>>[];
  int statusCalls = 0;
  int challengeCalls = 0;
  int resolveCalls = 0;
  int meCalls = 0;
  int endCalls = 0;
  final List<PresenceEventBatch> submittedBatches = <PresenceEventBatch>[];
  final List<ServerPresencePreferences> savedPreferences =
      <ServerPresencePreferences>[];

  ServerPresencePreferences _prefs;
  PresenceSession? _current;

  /// The session the fake currently holds open.
  PresenceSession? get currentSession => _current;

  @override
  bool get isAvailable => available;

  void _requireAvailable() {
    if (!available) {
      throw const PresenceUnavailableException('fake gateway unavailable');
    }
  }

  void _requireEnabled() {
    _requireAvailable();
    if (!enabled) throw const PresenceDisabledException();
  }

  @override
  Future<PresenceStatus> fetchStatus() async {
    _requireAvailable();
    statusCalls += 1;
    return PresenceStatus(enabled: enabled, consentVersion: consentVersion);
  }

  @override
  Future<PresenceChallenge> requestChallenge() async {
    _requireEnabled();
    challengeCalls += 1;
    final refusal = challengeRefusal;
    if (refusal != null) {
      challengeRefusal = null;
      throw PresenceRefusedException(
        refusal,
        statusCode: refusal == 'TOO_MANY_CHALLENGES' ? 429 : 403,
      );
    }
    if (enforceConsent && !_prefs.allowsDiscovery(consentVersion)) {
      throw const PresenceRefusedException('CONSENT_REQUIRED', statusCode: 403);
    }
    return PresenceChallenge(
      challengeId: challengeId,
      nonce: nonce,
      expiresAt: DateTime.now().add(const Duration(minutes: 2)),
    );
  }

  @override
  Future<PresenceResolveResult> resolve({
    bool discoveryOnly = false,
    required String challengeId,
    required String nonce,
    required List<BeaconObservation> observations,
    PresenceGpsCorroboration? gps,
    PresenceTrigger? trigger,
  }) async {
    _requireEnabled();
    resolveCalls += 1;
    resolveRequests.add(
      presenceResolveBody(
        challengeId: challengeId,
        nonce: nonce,
        observations: observations,
        gps: gps,
        trigger: trigger,
      ),
    );
    if (failResolve) {
      throw const PresenceUnavailableException('resolve failed');
    }
    if (discoveryOnly) return PresenceResolveResult(candidates);
    _current = session;
    return PresenceResolveResult(
      candidates,
      presenceToken: presenceToken,
      tokenExpiresAt: presenceToken == null
          ? null
          : DateTime.now().add(const Duration(minutes: 5)),
      session: session,
    );
  }

  @override
  Future<PresenceMe> fetchMe() async {
    _requireEnabled();
    meCalls += 1;
    return PresenceMe(enabled: true, session: _current);
  }

  @override
  Future<int> endPresence() async {
    _requireEnabled();
    endCalls += 1;
    final ended = _current == null ? 0 : 1;
    _current = null;
    return ended;
  }

  @override
  Future<void> submitEvents(PresenceEventBatch batch) async {
    _requireAvailable();
    if (batch.isEmpty) return;
    submittedBatches.add(batch);
  }

  @override
  Future<ServerPresencePreferences> fetchPreferences() async {
    _requireAvailable();
    return _prefs;
  }

  @override
  Future<ServerPresencePreferences> savePreferences(
    ServerPresencePreferences preferences,
  ) async {
    _requireAvailable();
    final enabling =
        preferences.nearbyDiscovery ||
        preferences.notifications ||
        preferences.personalisation ||
        preferences.shareWithVenue;
    if (enabling && preferences.consentVersion < 1) {
      throw const PresenceRefusedException('CONSENT_REQUIRED', statusCode: 400);
    }
    savedPreferences.add(preferences);
    _prefs = ServerPresencePreferences(
      nearbyDiscovery: preferences.nearbyDiscovery,
      notifications: preferences.notifications,
      personalisation: preferences.personalisation,
      shareWithVenue: preferences.shareWithVenue,
      consentVersion: preferences.consentVersion,
      consentedAt: enabling ? DateTime.now() : _prefs.consentedAt,
    );
    if (!preferences.nearbyDiscovery) _current = null;
    return _prefs;
  }
}

final presenceApiGatewayProvider = Provider<PresenceApiGateway>((ref) {
  final client = ref.watch(apiClientProvider);
  return HttpPresenceGateway(client);
});
