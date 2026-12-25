// =============================================================================
// PROOF THAT THE OWNER IS HERE
//
// For a change a thief with an unlocked phone would make. The server says what
// it needs (AZM-backend middleware/requireDeletionReauth.js):
//   * the password, for an account that has one;
//   * a fresh Google or Apple sign-in, for one that has none;
//   * and the authenticator code, when that is switched on.
// Each is asked for in turn, and nothing is kept.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/services/account_deletion_service.dart'
    show SignInMethods;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/second_factor_gate.dart';
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/widgets/security/second_factor.dart';

/// What the person gave. One of [password] and [provider], and [code] once the
/// server asked for it.
@immutable
class OwnerProof {
  const OwnerProof({this.password, this.provider, this.code = ''});

  final String? password;
  final ({String provider, String idToken})? provider;
  final String code;

  /// The code is always there, empty when it was not asked for: a body that
  /// carries the field keeps the shared second-factor prompt out of the way,
  /// which can give only one of the two.
  Map<String, String> toWire() => {
    if (password case final password?) 'password': password,
    if (provider case final p?) ...{
      'ssoProvider': p.provider,
      'ssoIdToken': p.idToken,
    },
    'totpToken': code,
  };

  @override
  String toString() => 'OwnerProof(••••)';
}

/// Asks for proof and hands it to [send], again until the server takes it.
/// False when the person closed a prompt: nothing was sent, or it was refused.
/// Any other refusal is thrown on.
Future<bool> proveOwner(
  BuildContext context, {
  required SignInMethods methods,
  required String title,
  required String actionLabel,
  required String notProved,
  required Future<void> Function(OwnerProof proof) send,
  SsoGateway? ssoGateway,
}) async {
  Future<String?> factor(SecondFactorKind kind, {String? why}) async =>
      (await showSecondFactorSheet(
        context,
        kind: kind,
        title: title,
        actionLabel: actionLabel,
        errorText: why,
      ))?.value;

  String? password;
  ({String provider, String idToken})? provider;
  if (methods.hasPassword) {
    password = await factor(SecondFactorKind.password);
    if (password == null) return false;
  } else {
    provider = await _providerProof(context, methods, title, ssoGateway);
    if (provider == null) return false;
  }

  var code = '';
  for (var i = 0; i < SecondFactorGate.maxPrompts; i++) {
    final SecondFactorKind next;
    final String? why;
    try {
      await send(
        OwnerProof(password: password, provider: provider, code: code),
      );
      return true;
    } on ApiException catch (e) {
      if (e.code == 'PASSWORD_INVALID') {
        (next, why) = (
          SecondFactorKind.password,
          'That password did not match. Try again.',
        );
      } else if (e.code == SecondFactorCodes.authenticatorRequired) {
        (next, why) = (SecondFactorKind.authenticator, null);
      } else if (e.code == SecondFactorCodes.totpReplayed) {
        (next, why) = (
          SecondFactorKind.authenticator,
          'That code was already used. Wait for the next one.',
        );
      } else if (e.statusCode == 401 && e.code == null && code.isNotEmpty) {
        (next, why) = (
          SecondFactorKind.authenticator,
          'That code did not work. Enter the current one.',
        );
      } else {
        rethrow;
      }
    }
    if (!context.mounted) return false;
    final answer = await factor(next, why: why);
    if (answer == null) return false;
    if (next == SecondFactorKind.password) {
      password = answer;
    } else {
      code = answer;
    }
  }
  throw SecondFactorNotVerified(notProved);
}

/// A fresh Google or Apple sign-in, for an account without a password.
Future<({String provider, String idToken})?> _providerProof(
  BuildContext context,
  SignInMethods methods,
  String title,
  SsoGateway? ssoGateway,
) async {
  final provider = methods.google && methods.apple
      ? await _pickProvider(context, title)
      : methods.apple
      ? SsoProvider.apple
      : SsoProvider.google;
  if (provider == null) return null;
  final gateway = ssoGateway ?? FirebaseSsoGateway();
  final idToken = provider == SsoProvider.google
      ? await gateway.acquireGoogleIdToken()
      : await gateway.acquireAppleIdToken();
  return (provider: provider.wire, idToken: idToken);
}

Future<SsoProvider?> _pickProvider(BuildContext context, String title) =>
    showDialog<SsoProvider>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          SimpleDialogOption(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            onPressed: () => Navigator.pop(ctx, SsoProvider.google),
            child: const Text('Sign in with Google'),
          ),
          SimpleDialogOption(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            onPressed: () => Navigator.pop(ctx, SsoProvider.apple),
            child: const Text('Sign in with Apple'),
          ),
        ],
      ),
    );
