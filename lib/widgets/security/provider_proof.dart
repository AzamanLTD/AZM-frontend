import 'package:flutter/material.dart';

import 'package:azaman/services/account_deletion_service.dart';
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/sso_service.dart';

/// A fresh Google or Apple sign-in, for an account without a password. Null
/// when the person closed the question.
Future<({String provider, String idToken})?> askProviderProof(
  BuildContext context,
  SignInMethods methods, {
  SsoGateway? gateway,
  String title = 'Confirm it is you',
}) async {
  final provider = methods.google && methods.apple
      ? await _pickProvider(context, title)
      : methods.apple
      ? SsoProvider.apple
      : SsoProvider.google;
  if (provider == null) return null;
  final from = gateway ?? FirebaseSsoGateway();
  final idToken = provider == SsoProvider.google
      ? await from.acquireGoogleIdToken()
      : await from.acquireAppleIdToken();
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
