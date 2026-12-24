// A new password without signing in.
//
//   GET  /auth/password-reset/options   what the server can send now
//   POST /auth/password-reset           a link by email, or a code by text
//   POST /auth/password-reset/confirm   the link's token or the code, and the
//                                       new password
//
// The answer to asking is the same whether or not there is an account, so the
// screen repeats it and claims nothing more.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';

/// The secret of a reset link that opened the app. The router takes it out of
/// the address (which is kept for restoring the app) and leaves it here, in
/// memory, until the screen has used it.
final ValueNotifier<String?> passwordResetSecret = ValueNotifier(null);

/// The secret after the # of a reset link, or null when it is not one.
String? passwordResetSecretIn(Uri uri) =>
    RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(uri.fragment) ? uri.fragment : null;

/// What this server can really send.
typedef ResetOptions = ({bool email, bool text});

/// What proves the account is the person's: the secret of a link, or the
/// request a texted code belongs to.
@immutable
class ResetProof {
  const ResetProof.link(String this.token) : requestId = null;
  const ResetProof.text(String this.requestId) : token = null;

  final String? token;
  final String? requestId;
  bool get texted => requestId != null;
}

/// The server's answer to asking: its words, and the request a texted code
/// belongs to.
typedef ResetSent = ({String message, String? requestId});

class PasswordReset {
  const PasswordReset(this._api);
  final ApiClient _api;

  /// A server without the route can send neither.
  Future<ResetOptions> options() async {
    try {
      final body = _map(
        await _api.get(
          '/auth/password-reset/options?place=app',
          requireAuth: false,
        ),
      );
      return (email: body['email'] == true, text: body['text'] == true);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return (email: false, text: false);
      rethrow;
    }
  }

  Future<ResetSent> askByEmail(String email) =>
      _ask({'channel': 'email', 'email': email});

  Future<ResetSent> askByText(String phoneNumber) =>
      _ask({'channel': 'text', 'phoneNumber': phoneNumber});

  Future<ResetSent> _ask(Map<String, dynamic> body) async {
    final answer = _map(
      await _api.post('/auth/password-reset', {
        ...body,
        'place': 'app',
      }, requireAuth: false),
    );
    return (
      message: answer['message']?.toString() ?? '',
      requestId: answer['requestId']?.toString(),
    );
  }

  /// Sets the password. [authenticatorCode] when the server asked for it
  /// (RESET_TOTP_REQUIRED); a backup code will do.
  Future<void> confirm(
    ResetProof proof, {
    required String newPassword,
    String code = '',
    String authenticatorCode = '',
  }) => _api.post('/auth/password-reset/confirm', {
    if (proof.token != null) 'token': proof.token,
    if (proof.requestId != null) ...{
      'requestId': proof.requestId,
      'code': code,
    },
    'newPassword': newPassword,
    if (authenticatorCode.isNotEmpty) 'totpToken': authenticatorCode,
  }, requireAuth: false);

  static Map<String, dynamic> _map(dynamic response) {
    final body = jsonDecode(response.body as String);
    if (body is Map<String, dynamic>) return body;
    throw const FormatException('Not an answer');
  }
}

final passwordResetProvider = Provider<PasswordReset>(
  (ref) => PasswordReset(ref.read(apiClientProvider)),
);
