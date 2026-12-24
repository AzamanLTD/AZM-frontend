// A new PIN for someone who forgot theirs. Never by text.
//
//   GET  /auth/pin-reset/options   what the server can do now
//   POST /auth/pin-reset           a link by email
//   POST /auth/pin-reset/confirm   the link's token and the new PIN
//   POST /security/pin/reset       signed in: a fresh Google or Apple sign-in
//                                  and the new PIN
//
// The answer to asking is the same whether or not there is an account, so the
// app repeats it and claims nothing more.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/sso_service.dart' show SsoProvider;
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/utils/support_contact.dart';

/// The secret of a PIN link that opened the app. The router takes it out of the
/// address (which is kept for restoring the app) and leaves it here, in memory,
/// until the page has used it.
final ValueNotifier<String?> pinResetSecret = ValueNotifier(null);

/// How an account can get a new PIN.
@immutable
class PinResetWays {
  const PinResetWays({
    required this.email,
    required this.google,
    required this.apple,
  });

  static const none = PinResetWays(email: false, google: false, apple: false);

  final bool email;
  final bool google;
  final bool apple;

  bool get any => email || google || apple;

  static PinResetWays? maybeFromJson(Object? json) => json is Map
      ? PinResetWays(
          email: json['email'] == true,
          google: json['google'] == true,
          apple: json['apple'] == true,
        )
      : null;
}

/// What proves the account is the person's.
@immutable
class PinResetProof {
  const PinResetProof.link(String this.token) : provider = null, idToken = null;
  const PinResetProof.provider(SsoProvider this.provider, String this.idToken)
    : token = null;

  final String? token;
  final SsoProvider? provider;
  final String? idToken;
  bool get byLink => token != null;
}

class PinReset {
  const PinReset(this._api);
  final ApiClient _api;

  /// A server without the route can do nothing here.
  Future<PinResetWays> ways() async {
    try {
      final body = jsonDecode(
        (await _api.get('/auth/pin-reset/options', requireAuth: false)).body,
      );
      return PinResetWays.maybeFromJson(body) ?? PinResetWays.none;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return PinResetWays.none;
      rethrow;
    }
  }

  /// The server's own words about what it did.
  Future<String> askByEmail(String email) async {
    final answer = await _api.post('/auth/pin-reset', {
      'email': email,
    }, requireAuth: false);
    final body = jsonDecode(answer.body);
    return body is Map ? body['message']?.toString() ?? '' : '';
  }

  /// Returns normally only when the server stored the PIN. [authenticatorCode]
  /// when it asked for one (RESET_TOTP_REQUIRED); a backup code will do.
  Future<void> confirm(
    PinResetProof proof, {
    required String newPin,
    String authenticatorCode = '',
  }) {
    final rest = {
      'newPin': newPin,
      if (authenticatorCode.isNotEmpty) 'totpToken': authenticatorCode,
    };
    return proof.byLink
        ? _api.post('/auth/pin-reset/confirm', {
            'token': proof.token,
            ...rest,
          }, requireAuth: false)
        : _api.post('/security/pin/reset', {
            'provider': proof.provider!.wire,
            'idToken': proof.idToken,
            ...rest,
          });
  }
}

/// Why it did not work, in words the person can act on.
String pinResetWords(Object error) =>
    switch (error is ApiException ? error.code : null) {
      'RESET_CHANNEL_UNAVAILABLE' =>
        'Azaman cannot send emails right now. Use Google or Apple, or write '
            'to $kSupportEmail.',
      'REAUTH_UNAVAILABLE' =>
        'Google and Apple cannot be checked right now. Nothing was changed.',
      'REAUTH_FAILED' =>
        'That is not the Google or Apple account joined to this Azaman '
            'account.',
      'REAUTH_STALE' || 'REAUTH_REQUIRED' =>
        'That took too long. Confirm with Google or Apple again.',
      'APP_UNLOCK_STATE_UNAVAILABLE' =>
        'We cannot check that right now. Nothing was changed. Try again.',
      _ => plainError(error),
    };

final pinResetProvider = Provider<PinReset>(
  (ref) => PinReset(ref.read(apiClientProvider)),
);
