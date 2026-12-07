// lib/services/second_factor_gate.dart
// =============================================================================
// The one place the app answers the server's second factor for money that
// leaves an account. [ApiClient.post] and [ApiClient.put] run every request
// through [SecondFactorGate.send]; no screen collects a password or an
// authenticator code for these flows itself.
//
// The server asks in one of two ways, and the gate answers both:
//
//   1. require2FA (STEP_UP_ENFORCEMENT off, the live setting). A request
//      without a factor is refused before anything runs, with 401
//      PASSWORD_REQUIRED or 401 2FA_REQUIRED. The gate asks for that factor
//      once and sends the SAME request again (same endpoint, same
//      Idempotency-Key) with `password` or `totpToken` added to a copy of
//      the body.
//
//   2. Action-bound step-up (STEP_UP_ENFORCEMENT on). The request is refused
//      with 401 STEP_UP_REQUIRED and the server's own description of the
//      action. The gate forwards that description, verbatim, to
//      POST /step-up/grant. The grant endpoint asks for the factor the same
//      way require2FA does; the gate asks once, earns a grant, checks that
//      the grant is for this action (its digest), and sends the SAME request
//      again with only the `x-step-up-grant` header added.
//
// Both refusals happen before the server claims the Idempotency-Key or moves
// money, so the retry is the same operation, never a second one.
//
// Every stop before money moves is told truthfully:
//   * a wrong password or code asks again, with the reason;
//   * a spent authenticator code (TOTP_REPLAYED) asks for the next one;
//   * a closed prompt throws [SecondFactorCancelled]: nothing was sent;
//   * a grant that is missing or for another action throws
//     [SecondFactorNotVerified]: the money request was never sent again;
//   * a verification outage is the server's own 503: nothing ran.
//
// The gate stays out of the way when no prompt is installed (tests, and code
// that runs before the app is up) and when the request already carries a
// factor (the marketplace flows that ask first with [withSecondFactor]).
//
// The factor and the grant live only for the request. They are never logged
// (toString hides them) and never persisted: the durable operation journal
// scrubs `password` and `totpToken`, and the grant travels in a header.
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpException, SocketException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/services/api_client.dart';

enum SecondFactorKind { password, authenticator }

@immutable
class SecondFactor {
  const SecondFactor.password(this.value) : kind = SecondFactorKind.password;
  const SecondFactor.authenticator(this.value)
    : kind = SecondFactorKind.authenticator;

  final SecondFactorKind kind;
  final String value;

  /// The request fields require2FA (and the grant endpoint) read.
  Map<String, String> toWire() => kind == SecondFactorKind.password
      ? {'password': value}
      : {'totpToken': value};

  @override
  String toString() => 'SecondFactor(${kind.name}, ••••)';
}

/// The server's codes for this step, in one place.
abstract final class SecondFactorCodes {
  static const passwordRequired = 'PASSWORD_REQUIRED';
  static const authenticatorRequired = '2FA_REQUIRED';
  static const stepUpRequired = 'STEP_UP_REQUIRED';
  static const totpReplayed = 'TOTP_REPLAYED';
  static const totpUnavailable = 'TOTP_CLAIM_STORE_UNAVAILABLE';
  static const stepUpRejected = 'STEP_UP_REJECTED';
  static const stepUpUnavailable = 'STEP_UP_UNAVAILABLE';
  static const stepUpActionInvalid = 'STEP_UP_ACTION_INVALID';

  /// The grant endpoint, relative to the API base (which already ends in
  /// `/api`).
  static const grantPath = '/step-up/grant';

  /// The only header the grant travels in.
  static const grantHeader = 'x-step-up-grant';
}

/// The factor the server asked for, when [error] is a require2FA challenge
/// (from a money route or from the grant endpoint).
SecondFactorKind? secondFactorChallenge(Object error) {
  if (error is ApiException && error.statusCode == 401) {
    if (error.code == SecondFactorCodes.authenticatorRequired) {
      return SecondFactorKind.authenticator;
    }
    if (error.code == SecondFactorCodes.passwordRequired) {
      return SecondFactorKind.password;
    }
  }
  return null;
}

/// A wrong password or code: require2FA's plain 401 (not a challenge, not an
/// expired session, which the API client refreshes itself).
bool isSecondFactorRefused(Object error) =>
    error is ApiException &&
    error.statusCode == 401 &&
    error.code != 'TOKEN_EXPIRED' &&
    secondFactorChallenge(error) == null;

/// True when [body] already carries a factor, so its sender asked for it.
bool carriesSecondFactor(Map<String, dynamic> body) =>
    body.containsKey('password') || body.containsKey('totpToken');

/// What the prompt is asked to show.
@immutable
class SecondFactorAsk {
  const SecondFactorAsk({
    required this.kind,
    required this.title,
    required this.actionLabel,
    this.errorText,
  });

  final SecondFactorKind kind;
  final String title;
  final String actionLabel;

  /// Why the previous answer was not accepted, or null on the first ask.
  final String? errorText;
}

/// Shows the prompt; null when the person closes it.
typedef SecondFactorPrompter = Future<SecondFactor?> Function(SecondFactorAsk);

/// The second-factor step stopped before any money moved. [message] is the
/// sentence to show; it never claims a failure the server did not report.
///
/// The stop is about THIS attempt. When the attempt resumed an operation
/// that had been sent before (its answer lost), [onResumedOperation] says so:
/// that earlier attempt may have gone through.
abstract class SecondFactorStop implements Exception {
  const SecondFactorStop(this.message);
  final String message;

  /// The same stop, told for a resumed operation.
  SecondFactorStop onResumedOperation();

  @override
  String toString() => message;
}

const _earlierAttemptUnconfirmed =
    'An earlier attempt of the same action is still unconfirmed: check your '
    'history before trying again.';

/// The person closed the prompt. The request was refused before anything
/// ran and was not sent again.
class SecondFactorCancelled extends SecondFactorStop {
  const SecondFactorCancelled({this.resumed = false})
    : super(
        resumed
            ? 'Not confirmed, so this retry was not sent. '
                  '$_earlierAttemptUnconfirmed'
            : 'Not confirmed, so nothing was sent.',
      );

  final bool resumed;

  @override
  SecondFactorCancelled onResumedOperation() =>
      const SecondFactorCancelled(resumed: true);
}

/// The action could not be confirmed: too many wrong answers, or a grant
/// that is missing or bound to a different action. The money request was not
/// sent again.
class SecondFactorNotVerified extends SecondFactorStop {
  const SecondFactorNotVerified(super.message);

  @override
  SecondFactorNotVerified onResumedOperation() =>
      SecondFactorNotVerified('$message $_earlierAttemptUnconfirmed');
}

/// The server's STEP_UP_REQUIRED body: the exact action a grant must be for.
@immutable
class StepUpChallenge {
  const StepUpChallenge({
    required this.actionDigest,
    required this.action,
    this.actionType,
  });

  final String actionDigest;

  /// Forwarded to the grant endpoint exactly as received; the app never
  /// rebuilds it from screen state.
  final Map<String, dynamic> action;
  final String? actionType;

  static StepUpChallenge? fromBody(Map<String, dynamic>? body) {
    if (body == null) return null;
    final digest = body['actionDigest'];
    final action = body['action'];
    if (digest is! String || digest.isEmpty || action is! Map) return null;
    final type = body['actionType'];
    return StepUpChallenge(
      actionDigest: digest,
      action: Map<String, dynamic>.from(action),
      actionType: type is String ? type : null,
    );
  }

  @override
  String toString() => 'StepUpChallenge(${actionType ?? '?'}, $actionDigest)';
}

/// A single-use grant bound to [actionDigest].
@immutable
class StepUpGrant {
  const StepUpGrant(this.token, this.actionDigest);

  final String token;
  final String actionDigest;

  static StepUpGrant? fromBody(Map<String, dynamic>? body) {
    if (body == null) return null;
    final token = body['stepUpGrant'];
    final digest = body['actionDigest'];
    if (token is! String || token.isEmpty) return null;
    if (digest is! String || digest.isEmpty) return null;
    return StepUpGrant(token, digest);
  }

  @override
  String toString() => 'StepUpGrant($actionDigest, ••••)';
}

/// Title and button for the prompt, from the route being confirmed.
@visibleForTesting
({String title, String actionLabel}) secondFactorPurposeFor(String endpoint) {
  final path = endpoint.split('?').first;
  if (path.startsWith('/withdraw/') || path == '/wallet/withdraw') {
    return (title: 'Confirm your withdrawal', actionLabel: 'Withdraw');
  }
  if (path.startsWith('/savings/') && path.endsWith('/withdraw')) {
    return (title: 'Confirm your withdrawal', actionLabel: 'Withdraw');
  }
  if (path == '/wallet/internal-transfer') {
    return (title: 'Confirm this transfer', actionLabel: 'Move funds');
  }
  if (path.startsWith('/friends/transfer')) {
    return (title: 'Confirm this transfer', actionLabel: 'Send');
  }
  if (path == '/escrow/fund') {
    return (title: 'Confirm this payment', actionLabel: 'Pay into escrow');
  }
  if (path == '/escrow/satisfy' || path == '/p2p/complete') {
    return (title: 'Confirm the release', actionLabel: 'Release funds');
  }
  if (path.startsWith('/trades/')) {
    return (title: 'Confirm this trade', actionLabel: 'Confirm');
  }
  if (path.startsWith('/vaults/') && path.endsWith('/break')) {
    return (title: 'Confirm breaking this vault', actionLabel: 'Break vault');
  }
  return (title: 'Confirm it is you', actionLabel: 'Confirm');
}

/// See the file header.
abstract final class SecondFactorGate {
  static SecondFactorPrompter? _prompter;
  static Future<void>? _showing;

  /// Most answers one action may take before the gate stops asking.
  static const maxPrompts = 5;

  /// Installs the one prompt. The app does this at start-up; tests install
  /// a fake and call [uninstall] when done.
  static void install(SecondFactorPrompter prompter) => _prompter = prompter;

  static void uninstall() {
    _prompter = null;
    _showing = null;
  }

  static bool get isInstalled => _prompter != null;

  /// Sends [body] through [attempt] and answers a second-factor refusal.
  ///
  /// [attempt] sends ONE request to the original endpoint with the original
  /// Idempotency-Key, using the body and extra headers it is given.
  /// [requestGrant] sends ONE POST to [SecondFactorCodes.grantPath].
  static Future<http.Response> send({
    required String endpoint,
    required Map<String, dynamic> body,
    required Future<http.Response> Function(
      Map<String, dynamic> body,
      Map<String, String> extraHeaders,
    )
    attempt,
    required Future<http.Response> Function(Map<String, dynamic> grantBody)
    requestGrant,
  }) async {
    final prompter = _prompter;
    if (prompter == null || carriesSecondFactor(body)) {
      return attempt(body, const {});
    }
    try {
      return await attempt(body, const {});
    } on ApiException catch (refusal) {
      final purpose = secondFactorPurposeFor(endpoint);
      if (refusal.code == SecondFactorCodes.stepUpRequired) {
        final challenge = StepUpChallenge.fromBody(refusal.body);
        // A challenge the app cannot read is the server's refusal, verbatim:
        // nothing is invented in its place.
        if (challenge == null) rethrow;
        final grant = await _earnGrant(
          prompter,
          purpose,
          challenge,
          requestGrant,
        );
        return attempt(body, {SecondFactorCodes.grantHeader: grant.token});
      }
      final kind = secondFactorChallenge(refusal);
      if (kind == null) rethrow;
      return _askUntilAccepted(
        prompter,
        purpose,
        kind,
        (factor) => attempt({...body, ...factor.toWire()}, const {}),
      );
    }
  }

  static Future<StepUpGrant> _earnGrant(
    SecondFactorPrompter prompter,
    ({String title, String actionLabel}) purpose,
    StepUpChallenge challenge,
    Future<http.Response> Function(Map<String, dynamic>) requestGrant,
  ) async {
    Future<StepUpGrant> earn(SecondFactor? factor) async {
      final response = await requestGrant({
        'action': challenge.action,
        ...?factor?.toWire(),
      });
      final grant = StepUpGrant.fromBody(_decode(response.body));
      if (grant == null) {
        throw const SecondFactorNotVerified(
          'Verification sent back no approval, so this was not sent. '
          'Please try again.',
        );
      }
      return grant;
    }

    StepUpGrant grant;
    try {
      // First without a factor: the grant endpoint names the one it wants
      // (or grants at once when the action needs none).
      grant = await earn(null);
    } on ApiException catch (e) {
      final kind = secondFactorChallenge(e);
      if (kind == null) rethrow;
      grant = await _askUntilAccepted(prompter, purpose, kind, earn);
    }
    if (grant.actionDigest != challenge.actionDigest) {
      throw const SecondFactorNotVerified(
        'The approval did not match this action, so this was not sent. '
        'Please try again.',
      );
    }
    return grant;
  }

  /// Asks for [first], then follows the server: the other factor when it
  /// asks for that one, the same factor again (with the reason) when the
  /// answer was wrong or already used. Anything else is the caller's.
  static Future<T> _askUntilAccepted<T>(
    SecondFactorPrompter prompter,
    ({String title, String actionLabel}) purpose,
    SecondFactorKind first,
    Future<T> Function(SecondFactor factor) answer,
  ) async {
    var kind = first;
    String? errorText;
    for (var i = 0; i < maxPrompts; i++) {
      final ask = SecondFactorAsk(
        kind: kind,
        title: purpose.title,
        actionLabel: purpose.actionLabel,
        errorText: errorText,
      );
      final factor = await _one(() => prompter(ask));
      if (factor == null) throw const SecondFactorCancelled();
      try {
        return await answer(factor);
      } on ApiException catch (e) {
        final asked = secondFactorChallenge(e);
        if (asked != null && asked != kind) {
          kind = asked;
          errorText = asked == SecondFactorKind.authenticator
              ? 'Your account uses an authenticator. Enter its current code.'
              : 'Confirm with your password instead.';
          continue;
        }
        if (e.code == SecondFactorCodes.totpReplayed) {
          errorText =
              'That code was already used. Wait for the next code, then '
              'enter it.';
          continue;
        }
        if (asked != null || _isWrongAnswer(e)) {
          errorText = kind == SecondFactorKind.password
              ? 'That password did not match. Try again.'
              : 'That code did not work. Enter the current one.';
          continue;
        }
        rethrow;
      }
    }
    throw SecondFactorNotVerified(
      kind == SecondFactorKind.password
          ? 'That password did not match, so this was not sent.'
          : 'That code did not work, so this was not sent.',
    );
  }

  /// require2FA and the grant endpoint answer a wrong factor with a plain
  /// 401, no code and one of two fixed messages (the same on the live and
  /// the current backend). Any other 401 is about the session, not the
  /// person's typing, and is not called a wrong password.
  static bool _isWrongAnswer(ApiException e) =>
      e.statusCode == 401 &&
      e.code == null &&
      (e.message.startsWith('Invalid password') ||
          e.message.startsWith('Invalid 2FA token'));

  /// One prompt on screen at a time: a second refusal waits for the first
  /// prompt to close. Nothing outlives the prompt it guards.
  static Future<T> _one<T>(Future<T> Function() show) async {
    while (_showing != null) {
      await _showing;
    }
    final done = Completer<void>();
    _showing = done.future;
    try {
      return await show();
    } finally {
      _showing = null;
      done.complete();
    }
  }

  static Map<String, dynamic>? _decode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}

/// The truthful sentence for a stop in the second-factor step, or null when
/// [error] is not one. Each is a refusal of THIS attempt before anything ran;
/// none of them speaks for an earlier attempt.
String? secondFactorStopText(Object error) {
  if (error is SecondFactorStop) return error.message;
  if (error is! ApiException) return null;
  return secondFactorCodeText(error.code);
}

/// The truthful sentence for a second-factor refusal [code], or null when
/// [code] is not one. For callers that kept only the server's code.
String? secondFactorCodeText(String? code) {
  switch (code) {
    case SecondFactorCodes.totpUnavailable:
    case SecondFactorCodes.stepUpUnavailable:
      return 'Verification is unavailable right now, so this was refused '
          'before anything ran. Please try again shortly.';
    case SecondFactorCodes.stepUpRejected:
      return 'That confirmation did not match this action or was already '
          'used, so this was refused before anything ran. Please try again.';
    case SecondFactorCodes.stepUpActionInvalid:
      return 'This request could not be confirmed exactly, so it was refused '
          'before anything ran.';
    case SecondFactorCodes.totpReplayed:
      return 'That authenticator code was already used, so this was refused. '
          'Wait for the next code and try again.';
    case SecondFactorCodes.passwordRequired:
      return 'This needs your password, so it was refused before anything '
          'ran.';
    case SecondFactorCodes.authenticatorRequired:
      return 'This needs your authenticator code, so it was refused before '
          'anything ran.';
  }
  return null;
}

/// What to tell the person when a money-out request did not go through.
///
///  * A second-factor stop: what stopped this attempt.
///  * A refusal: the server's own words.
///  * No answer, or an answer that leaves the outcome open (a 5xx that does
///    not say nothing ran, an idempotency conflict, a rate limit): never a
///    failure. [action] names it ("withdrawal"). [sameKeyRetry] is true when
///    the flow's operation key is still armed for exactly these cases, so
///    trying the same action again replays rather than repeats it.
///  * Anything else (the answer could not be read, the request never left):
///    unconfirmed, without that promise.
String moneyOutFailureText(
  Object error, {
  required String action,
  bool sameKeyRetry = true,
}) {
  final stop = secondFactorStopText(error);
  if (stop != null) return stop;
  if (error is ApiException) {
    if (!_outcomeOpen(error)) return error.message;
    return _unconfirmed(action, sameKeyRetry);
  }
  if (error is TimeoutException ||
      error is SocketException ||
      error is HttpException ||
      error is http.ClientException) {
    return _unconfirmed(action, sameKeyRetry);
  }
  return _unconfirmed(action, false);
}

/// An answer that does not settle whether the action ran: a 5xx (on most
/// money routes it may come after the commit) unless the server says
/// nothing ran, a 409 idempotency conflict (in flight), a 429.
bool _outcomeOpen(ApiException e) {
  if (e.statusCode == 429) return true;
  if (e.statusCode == 409) return (e.code ?? '').startsWith('IDEMPOTENCY');
  if (e.statusCode < 500) return false;
  return !RegExp(
    r'\bnothing (was|has been)\b',
    caseSensitive: false,
  ).hasMatch(e.message);
}

String _unconfirmed(String action, bool sameKeyRetry) => sameKeyRetry
    ? 'We could not confirm whether the $action went through. Try the same '
          '$action again to check: it reuses the same safety key, so it '
          'cannot go through twice.'
    : 'We could not confirm whether the $action went through. Check your '
          'history before trying again.';
