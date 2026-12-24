// =============================================================================
// AZAMAN — SIGNING IN WITH THE PIN
//
//   POST /auth/pin-signin           this phone is known: its secret and the PIN
//   POST /auth/pin-signin/forget    this phone is not known any more
//   POST /auth/new-phone            another phone: email and PIN ask for an email
//   POST /auth/new-phone/confirm    the code in that email (its link carries it)
//
// Never a text. The answer to asking is the same whether or not the email and
// the PIN are right, so the app claims nothing more. The code works only
// together with the request it answers, which is kept on this phone: the link
// still works when the phone closed Azaman while the person read their email.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/known_phone.dart';
import 'package:azaman/services/sign_in_answer.dart';
import 'package:azaman/utils/plain_error.dart';

/// The code of a new-phone link that opened the app. The router takes it out of
/// the address and leaves it here, in memory, until a page has used it.
final ValueNotifier<String?> newPhoneCode = ValueNotifier(null);

/// The code after the # of such a link, or null when it is not one.
String? newPhoneCodeIn(Uri uri) =>
    RegExp(r'^\d{8}$').hasMatch(uri.fragment) ? uri.fragment : null;

/// This phone asked to be let in and waits for the code.
@immutable
class NewPhoneRequest {
  const NewPhoneRequest({
    required this.id,
    required this.until,
    this.said = '',
  });

  static const codeLength = 8;

  final String id;
  final DateTime until;

  /// The server's own words about what it did.
  final String said;
}

class PinSignIn {
  const PinSignIn(this._api, this._phones, this._open);

  final ApiClient _api;
  final KnownPhones _phones;

  /// Turns the account of an answer into a session of the app.
  final Future<AuthStatus> Function(User user) _open;

  static const _storage = FlutterSecureStorage();
  static const _key = 'new_phone_request';

  /// Returns normally only when the app is signed in.
  Future<void> onKnownPhone(KnownPhone phone, String pin) async {
    try {
      final answer = await _api.post('/auth/pin-signin', {
        'device': phone.secret,
        'pin': pin,
      }, requireAuth: false);
      await _signedIn(answer.body);
    } on ApiException catch (e) {
      // The PIN will never open anything from here again.
      if (pinNoLongerOpens(e)) await _phones.forget();
      rethrow;
    }
  }

  /// The person's own choice: it holds here at once, and the server is told.
  Future<void> forget(KnownPhone phone) async {
    await _phones.forget();
    try {
      await _api.post('/auth/pin-signin/forget', {
        'device': phone.secret,
      }, requireAuth: false);
    } catch (e) {
      debugPrint('[PIN sign-in] the server was not told: ${e.runtimeType}');
    }
  }

  Future<NewPhoneRequest> askForNewPhone(String email, String pin) async {
    final answer = await _api.post('/auth/new-phone', {
      'email': email,
      'pin': pin,
    }, requireAuth: false);
    final body = jsonDecode(answer.body);
    final id = body is Map ? body['requestId'] : null;
    if (id is! String || id.isEmpty) {
      throw const IncompleteSignIn('That did not work. Try again.');
    }
    final minutes = body['minutes'];
    final request = NewPhoneRequest(
      id: id,
      until: DateTime.now().add(
        Duration(minutes: minutes is int ? minutes : 10),
      ),
      said: body['message']?.toString() ?? '',
    );
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode({
          'id': request.id,
          'until': request.until.toIso8601String(),
          'said': request.said,
        }),
      );
    } catch (e) {
      debugPrint('[PIN sign-in] request not kept: ${e.runtimeType}');
    }
    return request;
  }

  /// What this phone is still waiting for, or null.
  Future<NewPhoneRequest?> waiting() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) return null;
      final kept = jsonDecode(raw);
      final until = DateTime.tryParse('${kept['until']}');
      if (kept['id'] is String && until != null) {
        if (DateTime.now().isBefore(until)) {
          return NewPhoneRequest(
            id: kept['id'] as String,
            until: until,
            said: kept['said']?.toString() ?? '',
          );
        }
      }
    } catch (e) {
      debugPrint('[PIN sign-in] request not read: ${e.runtimeType}');
      return null;
    }
    await stopWaiting();
    return null;
  }

  Future<void> stopWaiting() async {
    try {
      await _storage.delete(key: _key);
    } catch (e) {
      debugPrint('[PIN sign-in] request not removed: ${e.runtimeType}');
    }
  }

  /// Returns normally only when the app is signed in. [authenticatorCode] when
  /// the server asked for one (SSO_TOTP_REQUIRED); a backup code will do.
  Future<void> confirmNewPhone(
    NewPhoneRequest request,
    String code, {
    String authenticatorCode = '',
  }) async {
    final answer = await _api.post('/auth/new-phone/confirm', {
      'requestId': request.id,
      'code': code,
      if (authenticatorCode.isNotEmpty) 'totpToken': authenticatorCode,
    }, requireAuth: false);
    await stopWaiting();
    await _signedIn(answer.body);
  }

  Future<void> _signedIn(String body) async {
    final user = await keepSignIn(jsonDecode(body), _phones);
    if (await _open(user) != AuthStatus.authenticated) {
      throw const IncompleteSignIn(
        'Could not load your profile. Please try again.',
      );
    }
  }
}

/// The server ended PIN sign-in for this phone: only a full sign-in will do.
bool pinNoLongerOpens(Object error) =>
    error is ApiException &&
    const {'DEVICE_NOT_TRUSTED', 'FULL_SIGN_IN_REQUIRED'}.contains(error.code);

/// Why it did not work, in words the person can act on.
String pinSignInWords(Object error) {
  if (error is! ApiException) return plainError(error);
  final left = error.body?['attemptsLeft'];
  return switch (error.code) {
    'PIN_INVALID' when left is int && left > 0 =>
      'That PIN is not right. ${left == 1 ? '1 try' : '$left tries'} left.',
    'EMAIL_UNAVAILABLE' =>
      'Azaman cannot send emails right now. Sign in with Google or Apple '
          'instead.',
    'APP_UNLOCK_STATE_UNAVAILABLE' =>
      'We cannot check your PIN right now. Try again in a moment.',
    // A server from before these routes.
    _ when error.statusCode == 404 =>
      'Azaman cannot do this yet. Sign in with Google or Apple.',
    _ => plainError(error),
  };
}

final pinSignInProvider = Provider<PinSignIn>(
  (ref) => PinSignIn(
    ref.read(apiClientProvider),
    ref.read(knownPhonesProvider),
    (user) => ref.read(authProvider).setSessionFromLogin(user),
  ),
);
