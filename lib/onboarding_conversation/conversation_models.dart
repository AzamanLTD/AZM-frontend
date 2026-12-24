// =============================================================================
// AZAMAN — CONVERSATIONAL ONBOARDING: PLAIN DATA
//
// Shapes shared by the repository, the controller and the screen. Nothing here
// talks to the network or to Flutter widgets.
//
// Design note: AZM-Planning/design-notes/2026-12-14_onboarding-conversation.md
// =============================================================================

import 'package:flutter/foundation.dart';

/// The questions of the conversation, in order. Each is one "screen" of the
/// flow; all of them live in one thread.
enum ConvStep {
  handle,
  signIn,
  celebration,
  access,
  source,
  referral,
  interests,
  city,
  permNotifications,
  permContacts,
  kyc,
  done;

  /// A short snake_case id for analytics: never a handle or an answer.
  String get id => switch (this) {
    ConvStep.handle => 'handle',
    ConvStep.signIn => 'sign_in',
    ConvStep.celebration => 'celebration',
    ConvStep.access => 'access',
    ConvStep.source => 'source',
    ConvStep.referral => 'referral',
    ConvStep.interests => 'interests',
    ConvStep.city => 'city',
    ConvStep.permNotifications => 'perm_notifications',
    ConvStep.permContacts => 'perm_contacts',
    ConvStep.kyc => 'kyc',
    ConvStep.done => 'done',
  };

  /// The chapter (1 to 5 in the note, 0-based here) the step belongs to. Used
  /// to play the chapter transition once per change of chapter.
  int get chapter => switch (this) {
    ConvStep.handle || ConvStep.signIn => 0,
    ConvStep.celebration || ConvStep.access => 1,
    ConvStep.source ||
    ConvStep.referral ||
    ConvStep.interests ||
    ConvStep.city => 2,
    ConvStep.permNotifications || ConvStep.permContacts || ConvStep.kyc => 3,
    ConvStep.done => 4,
  };
}

/// Where the sign-in step is.
enum SignInStage { choose, emailAddress, emailPassword }

// ── Handles ─────────────────────────────────────────────────────────────────

/// Why a handle cannot be used. Advisory on the phone, authoritative on the
/// server.
enum HandleProblem {
  tooShort,
  tooLong,
  badCharacter,
  hasSpace,
  reserved,
  lookalike;

  String get message => switch (this) {
    HandleProblem.tooShort => 'Use at least 3 characters.',
    HandleProblem.tooLong => 'Use 30 characters or fewer.',
    HandleProblem.badCharacter => 'Use letters, numbers and underscores.',
    HandleProblem.hasSpace => 'No spaces, but underscores work.',
    HandleProblem.reserved => 'That name is not available.',
    HandleProblem.lookalike => 'That looks too much like another name.',
  };
}

/// The handle rules the phone can check without the server: letters, digits
/// and underscore, 3 to 30 characters. No dots (owner decision, 14 Dec 2026).
/// Case is folded to lower; the server stays the authority.
abstract final class HandleRules {
  static final RegExp _allowed = RegExp(r'^[a-z0-9_]+$');

  /// What the person typed, folded the way the server will see it: a leading
  /// `@` dropped, lower case, surrounding space trimmed.
  static String normalise(String raw) {
    var t = raw.trim();
    if (t.startsWith('@')) t = t.substring(1);
    return t.toLowerCase();
  }

  /// The problem with [handle] (already normalised), or null when it passes
  /// the phone's checks. An empty draft has no problem yet, only no answer.
  static HandleProblem? problemWith(String handle) {
    if (handle.isEmpty) return null;
    if (handle.contains(RegExp(r'\s'))) return HandleProblem.hasSpace;
    if (!_allowed.hasMatch(handle)) return HandleProblem.badCharacter;
    if (handle.length < 3) return HandleProblem.tooShort;
    if (handle.length > 30) return HandleProblem.tooLong;
    return null;
  }
}

/// What the server said about one handle. Carries the text it checked so a
/// slow answer for older text can never enable the wrong name.
@immutable
sealed class HandleCheck {
  const HandleCheck(this.handle);
  final String handle;
}

class HandleFree extends HandleCheck {
  const HandleFree(super.handle);
}

class HandleTaken extends HandleCheck {
  const HandleTaken(super.handle, {this.suggestions = const []});

  /// Up to three free names the server suggests.
  final List<String> suggestions;
}

class HandleInvalid extends HandleCheck {
  const HandleInvalid(super.handle, this.problem);
  final HandleProblem problem;
}

/// A ten-minute server hold on a handle. The phone never treats "free" as
/// "mine"; only a hold the server returned counts.
@immutable
class HandleHold {
  const HandleHold({
    required this.handle,
    required this.holdId,
    required this.expiresAt,
  });

  final String handle;
  final String holdId;
  final DateTime expiresAt;

  bool isExpired(DateTime now) => !now.isBefore(expiresAt);
}

/// The client's view of the live handle check, for the status chip.
enum HandleCheckPhase {
  idle,
  checking,
  free,
  taken,
  invalid,
  offline,
  rateLimited,
  unavailable,
  failed,
}

// ── Account ─────────────────────────────────────────────────────────────────

/// A session the server created. Tokens never go into screen state; they go
/// straight to the session starter.
@immutable
class OnboardingAccount {
  const OnboardingAccount({
    required this.userJson,
    required this.token,
    this.refreshToken,
  });

  final Map<String, dynamic> userJson;
  final String token;
  final String? refreshToken;

  /// The handle the server holds for this account, or null when unknown.
  String? get handle {
    final u = userJson['username']?.toString();
    return (u == null || u.isEmpty) ? null : u;
  }
}

// ── Answers ─────────────────────────────────────────────────────────────────

/// How the person heard about Azaman. Wire values are an enum, never free
/// text (note section 5, step 5).
enum HeardAbout {
  friend('FRIEND_OR_FAMILY', 'A friend or family member'),
  creator('CREATOR', 'A creator or influencer'),
  business('BUSINESS', 'A shop or restaurant I use'),
  socialAd('SOCIAL_AD', 'An ad on social media'),
  media('MEDIA_OR_EVENT', 'Radio, TV or an event'),
  other('OTHER', 'Something else'),
  noAnswer('NO_ANSWER', 'I would rather not say');

  const HeardAbout(this.wire, this.label);
  final String wire;
  final String label;

  /// Only a recommendation leads to the referral code question.
  bool get asksForReferralCode =>
      this == HeardAbout.friend || this == HeardAbout.creator;
}

/// The five verticals, and only these (Real Estate is out).
enum Vertical {
  eat('eat', 'Eat'),
  shop('shop', 'Shop'),
  stay('stay', 'Stay'),
  ride('ride', 'Ride'),
  fuel('fuel', 'Fuel');

  const Vertical(this.wire, this.label);
  final String wire;

  /// The server's enum spelling (EAT, SHOP, STAY, RIDE, FUEL).
  String get server => wire.toUpperCase();
  final String label;
}

/// Cities offered as chips. A server list will replace this so it can grow
/// without an app release; until then "—" is never invented, the chips are a
/// fixed, honest set.
const List<String> kOnboardingCities = [
  'Accra',
  'Kumasi',
  'Takoradi',
  'Tamale',
  'Cape Coast',
  'Somewhere else',
];

// ── Referral ────────────────────────────────────────────────────────────────

enum ReferralOutcome { accepted, unknown, cannotUse, tooManyTries }

@immutable
class ReferralResult {
  const ReferralResult(this.outcome, {this.code, this.referrerHandle});
  final ReferralOutcome outcome;

  /// The accepted code as its owner spells it.
  final String? code;

  /// Shown only after the code is accepted; null shows as "—".
  final String? referrerHandle;
}

// ── What the server holds (resume) ──────────────────────────────────────────

/// What `GET /users/onboarding` says the server kept. Null fields mean the
/// server holds no answer ("—"), never a guess.
@immutable
class ServerOnboarding {
  const ServerOnboarding({
    required this.completed,
    this.howHeard,
    this.interests,
  });

  final bool completed;
  final HeardAbout? howHeard;
  final List<Vertical>? interests;
}

// ── KYC ─────────────────────────────────────────────────────────────────────

enum KycPhase { unknown, unverified, pending, verified, rejected }

KycPhase kycPhaseFromWire(String? raw) => switch (raw?.toUpperCase()) {
  'VERIFIED' || 'APPROVED' => KycPhase.verified,
  'PENDING' || 'IN_REVIEW' => KycPhase.pending,
  'REJECTED' || 'FAILED' => KycPhase.rejected,
  'UNVERIFIED' || 'NOT_STARTED' => KycPhase.unverified,
  _ => KycPhase.unknown,
};

// ── Errors ──────────────────────────────────────────────────────────────────

/// The phone could not reach the server (no connection, DNS, timeout).
class OnboardingOffline implements Exception {
  const OnboardingOffline();
}

/// The server answered with a failure the person can act on.
class OnboardingServerError implements Exception {
  const OnboardingServerError(this.message, {this.code, this.statusCode});
  final String message;
  final String? code;
  final int? statusCode;

  @override
  String toString() => message;
}

/// The server asked the phone to slow down (HTTP 429).
class OnboardingRateLimited implements Exception {
  const OnboardingRateLimited();
}

/// This route does not exist on the server yet. The conversation says so
/// plainly and saves nothing.
class OnboardingUnavailable implements Exception {
  const OnboardingUnavailable(this.what);
  final String what;
}

/// The handle hold ran out or someone else took the name.
class HandleLost implements Exception {
  const HandleLost();
}
