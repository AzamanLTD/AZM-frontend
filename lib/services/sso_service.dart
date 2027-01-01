// =============================================================================
// AZAMAN — SSO SERVICE  (Phase F)
//
// Backend contract (verified against azaman-backend-main):
//
//   POST /api/auth/sso
//   body: { idToken: string, provider: 'google' | 'apple', referredByCode? }
//
//   The backend verifies the idToken via firebase-admin
//   (`admin.auth().verifyIdToken`) and either auto-creates the user or
//   links the provider to an existing email-matched account, returning
//   the standard `{ token, user }` payload.
//
// WHAT IS LIVE NOW
//
//   Real provider sign-in. `FirebaseSsoGateway` (lib/services/sso_gateway.dart)
//   runs the native Google / Apple flows and exchanges the provider credential
//   through FirebaseAuth into a FIREBASE id token, which is the exact thing
//   this service posts. There is no longer a "not configured" stub on the
//   happy path: the only ways to reach SsoNotConfiguredException are a genuine
//   missing native client (owner-only config, reported with a specific reason)
//   or a platform that cannot do the provider at all.
//
// WHAT THIS SERVICE OWNS
//
//   1. Token acquisition through the injected [SsoGateway].
//   2. The backend contract: POST /api/auth/sso { idToken, provider,
//      referredByCode? } — verified against azaman-backend.
//   3. Credential persistence (auth_token / refresh_token / user_id /
//      user_role) and AuthProvider hydration, identical to email login.
//
// OUTCOMES ARE TYPED, NEVER SILENT
//
//   SsoCancelledException   the user dismissed the provider sheet — the login
//                           screen just resets, no error banner.
//   SsoNotConfiguredException  this build/platform cannot do the provider;
//                           carries a human reason for the dialog.
//   SsoException            anything else (network, backend rejection,
//                           unverifiable token) with a user-facing message.
//
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:azaman/services/account_setup_check.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/sso_gateway.dart';

/// Identifies the SSO provider the user picked.
enum SsoProvider {
  google,
  apple;

  /// Backend wire format. The /api/auth/sso endpoint expects exactly
  /// the lowercase strings 'google' or 'apple'.
  String get wire => name;
}

/// The result of a successful SSO round-trip.
class SsoResult {
  final User user;
  final bool isNewUser;
  final String message;

  /// Whether a sent referral code counted (null when none was sent).
  final bool? referralApplied;

  /// What happened to a sent referral code, in words for the person.
  final String? referralNote;

  /// How many backup codes are left, when one of them was used to sign in.
  final int? backupCodesLeft;

  const SsoResult({
    required this.user,
    required this.isNewUser,
    required this.message,
    this.referralApplied,
    this.referralNote,
    this.backupCodesLeft,
  });

  /// The sign-in message with what happened to the referral code and which
  /// backup code was used, if any.
  String get fullMessage => [
    message,
    ?referralNote,
    if (backupCodesLeft case final left?)
      left > 3
          ? 'You used a backup code. $left left.'
          : 'You used a backup code. ${left == 0 ? 'None' : 'Only $left'} '
                'left: make new ones in Settings, under Security.',
  ].join(' ');
}

/// The backend's answer about a sent referral code, as a sentence. The app
/// never claims a code counted unless the backend says it did.
@visibleForTesting
({bool applied, String note})? describeReferral(Object? referral) {
  if (referral is! Map) return null;
  final code = (referral['code'] ?? '').toString();
  if (referral['applied'] == true) {
    return (applied: true, note: 'Referral code $code applied.');
  }
  final note = referral['reason'] == 'EXISTING_ACCOUNT'
      ? 'Referral codes count only when you create an account, so $code was not applied.'
      : 'Referral code $code was not recognised and was not applied.';
  return (applied: false, note: note);
}

/// Thrown when this BUILD (or platform) genuinely cannot complete the
/// provider flow: no OAuth client for the app's signing key, provider disabled
/// in the Firebase project, Apple not enabled for the App ID, or a platform
/// that has no Apple flow. Carries a specific, user-explainable [reason] —
/// never a generic "something went wrong" and never a fake success.
class SsoNotConfiguredException implements Exception {
  final SsoProvider provider;

  /// One plain sentence a user can act on (or hand to support verbatim).
  final String reason;

  const SsoNotConfiguredException(
    this.provider, {
    this.reason = 'Sign-in with this provider is not available in this build.',
  });

  @override
  String toString() => 'SSO unavailable for ${provider.name}: $reason';
}

/// Thrown when the user dismisses the provider sheet. NOT an error: the login
/// screen resets its loading state and shows nothing.
class SsoCancelledException implements Exception {
  final SsoProvider provider;
  const SsoCancelledException(this.provider);

  @override
  String toString() => 'SSO cancelled for ${provider.name}.';
}

/// The email inside an id token, so a person can see which address they are
/// signing in with. Nothing is decided from it: the server checks the token.
@visibleForTesting
String? emailInIdToken(String token) {
  final parts = token.split('.');
  if (parts.length != 3) return null;
  try {
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    final email = claims is Map ? claims['email'] : null;
    return email is String && email.contains('@') ? email : null;
  } on FormatException {
    return null;
  }
}

/// The provider signed the person in, and the server asks for something the
/// Azaman account already has before it opens it: see connect_account_sheet.
class SsoProofRequired implements Exception {
  const SsoProofRequired({
    required this.password,
    required this.authenticator,
    required this.resume,
    this.provider = SsoProvider.google,
    this.email,
  });

  /// Which button the person pressed.
  final SsoProvider provider;

  /// The address the provider signed them in with, to show them and nothing
  /// else. Null when it is not known.
  final String? email;
  final bool password;
  final bool authenticator;
  final Future<SsoResult> Function(String password, String code) resume;
}

/// Generic failure during the SSO exchange (network, server rejection,
/// invalid token, etc.). Carries a user-facing message.
class SsoException implements Exception {
  final String message;
  final int? statusCode;

  const SsoException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class SsoService {
  /// [gateway] is the native provider boundary — the real one by default, a
  /// fake in tests. [client] and [hydrateSession] exist for the same reason:
  /// every external edge of this service is injectable, so the whole
  /// round-trip can be exercised without native plugins or a live backend.
  SsoService({
    SsoGateway? gateway,
    ApiClient? client,
    SessionHydrator? hydrateSession,
  }) : _gateway = gateway ?? FirebaseSsoGateway(),
       _client = client,
       _hydrateSession = hydrateSession;

  final SsoGateway _gateway;
  final ApiClient? _client;
  final SessionHydrator? _hydrateSession;
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  ApiClient get _api => _client ?? apiClient;

  /// Sign in via Google. See file header for the wiring contract and
  /// the future-replacement instructions for the idToken acquisition.
  Future<SsoResult> signInWithGoogle(WidgetRef ref, {String? referredByCode}) {
    return _signIn(ref, SsoProvider.google, referredByCode: referredByCode);
  }

  /// Sign in via Apple. See file header for the wiring contract and
  /// the future-replacement instructions for the idToken acquisition.
  Future<SsoResult> signInWithApple(WidgetRef ref, {String? referredByCode}) {
    return _signIn(ref, SsoProvider.apple, referredByCode: referredByCode);
  }

  // ── Internal flow ─────────────────────────────────────────────────────────

  Future<SsoResult> _signIn(
    WidgetRef ref,
    SsoProvider provider, {
    String? referredByCode,
  }) async {
    // Step 1 — acquire a FIREBASE id token from the chosen provider. The
    // gateway owns the native flow; this service never talks to Google or
    // Apple directly.
    final idToken = provider == SsoProvider.google
        ? await _gateway.acquireGoogleIdToken()
        : await _gateway.acquireAppleIdToken();

    // Step 2 — POST to the backend's single SSO endpoint. The backend
    // verifies the token and returns the standard auth payload.
    final body = <String, dynamic>{
      'idToken': idToken,
      'provider': provider.wire,
    };
    if (referredByCode != null && referredByCode.trim().isNotEmpty) {
      body['referredByCode'] = referredByCode.trim();
    }

    return _exchange(ref, body);
  }

  Future<SsoResult> _exchange(
    WidgetRef ref,
    Map<String, dynamic> body, {
    bool challenged = false,
  }) async {
    late final dynamic data;
    try {
      final response = await _api.post('/auth/sso', body, requireAuth: false);
      data = jsonDecode(response.body);
    } on ApiException catch (e) {
      if (!challenged &&
          const {
            'SSO_LINK_REQUIRED',
            'SSO_TOTP_REQUIRED',
            'SSO_LINK_AND_TOTP_REQUIRED',
          }.contains(e.code)) {
        final password = e.code != 'SSO_TOTP_REQUIRED';
        final authenticator = e.code != 'SSO_LINK_REQUIRED';
        throw SsoProofRequired(
          provider: body['provider'] == SsoProvider.apple.wire
              ? SsoProvider.apple
              : SsoProvider.google,
          email: emailInIdToken('${body['idToken']}'),
          password: password,
          authenticator: authenticator,
          resume: (value, code) => _exchange(ref, {
            ...body,
            if (password) 'password': value,
            if (authenticator) 'totpToken': code.trim(),
          }, challenged: true),
        );
      }
      throw SsoException(e.message, statusCode: e.statusCode);
    } catch (e) {
      throw const SsoException('Could not complete sign-in. Please try again.');
    }

    if (data is! Map<String, dynamic> || data['success'] != true) {
      final message = (data is Map<String, dynamic>)
          ? (data['message']?.toString() ?? 'SSO failed.')
          : 'SSO failed.';
      throw SsoException(message);
    }

    // Step 3 — parse + persist credentials, mirror what login_screen does
    // for email/password so the rest of the app behaves identically.
    final nested = data['data'] is Map ? data['data'] as Map : const {};
    final u = data['user'] ?? nested['user'];
    if (u is! Map<String, dynamic>) {
      throw const SsoException('Missing account details.');
    }
    final token =
        data['token'] ?? data['accessToken'] ?? nested['token'] ?? u['token'];
    final id = u['id'];
    if (token is! String ||
        token.trim().isEmpty ||
        !(id is int || id is String && id.trim().isNotEmpty && id != 'null')) {
      throw const SsoException(
        'Incomplete sign-in response. Please try again.',
      );
    }
    final user = User.fromJson({...u, 'token': token});
    final fresh = (data['isNewUser'] ?? nested['isNewUser']) == true;
    if (u['onboardingCompleted'] == true) {
      await PendingIdentity.clear(user.id);
    } else if (u['identityRequired'] == true || fresh) {
      final progress = await PendingIdentity.read(user.id);
      await PendingIdentity.remember(user.id, {...?progress, ...u});
    }
    final ssoRefreshToken = data['refreshToken'] ?? nested['refreshToken'];
    ApiClient.sessionChanged();
    await _storage.delete(key: 'refresh_token');
    await _storage.write(key: 'auth_token', value: user.token);
    if (ssoRefreshToken is String && ssoRefreshToken.trim().isNotEmpty) {
      await _storage.write(key: 'refresh_token', value: ssoRefreshToken);
    }
    await _storage.write(key: 'user_id', value: user.id);
    await _storage.write(key: 'user_role', value: user.role.toLowerCase());

    // Step 4 — hydrate the auth provider (this calls /auth/me/:id internally
    // and flips status to authenticated). We don't strictly need to await
    // the resulting AuthStatus here because the login screen rebuilds on
    // its own once the provider notifies, but we await so callers can
    // distinguish a successful login from a phantom-user case.
    final authStatus =
        await (_hydrateSession ??
            (WidgetRef r, User u) =>
                r.read(authProvider).setSessionFromLogin(u))(ref, user);

    if (authStatus != AuthStatus.authenticated) {
      throw SsoException(
        ref.read(authProvider).error ??
            'Could not load your profile after SSO. Please try again.',
      );
    }

    final referral = describeReferral(data['referral']);
    return SsoResult(
      user: user,
      isNewUser: fresh,
      referralApplied: referral?.applied,
      referralNote: referral?.note,
      backupCodesLeft: data['backupCodesLeft'] is int
          ? data['backupCodesLeft'] as int
          : null,
      message:
          data['message']?.toString() ??
          (fresh ? 'Account created via SSO.' : 'Login successful.'),
    );
  }
}

/// Turns a parsed [User] into an authenticated session. Defaults to the real
/// AuthProvider hydration; tests supply a deterministic stand-in so the
/// backend exchange and the session step can be asserted independently.
typedef SessionHydrator = Future<AuthStatus> Function(WidgetRef ref, User user);

/// Riverpod handle. Use `ref.read(ssoServiceProvider).signInWithGoogle(ref)`
/// from any ConsumerWidget / ConsumerStatefulWidget.
final ssoServiceProvider = Provider<SsoService>((ref) => SsoService());
