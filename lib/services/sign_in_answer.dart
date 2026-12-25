// What every way of signing in ends with: an answer with the account and its
// tokens. This reads it, keeps the tokens where the ApiClient looks for them,
// and remembers the phone when the server did.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/known_phone.dart';

/// The server said yes without what a session needs. Nobody is signed in.
class IncompleteSignIn implements Exception {
  const IncompleteSignIn(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Nothing is kept unless the answer is complete.
Future<User> keepSignIn(Object? answer, KnownPhones phones) async {
  const storage = FlutterSecureStorage();
  final data = answer is Map ? answer : const {};
  final nested = data['data'] is Map ? data['data'] as Map : const {};
  final u = data['user'] ?? nested['user'];
  if (u is! Map<String, dynamic>) {
    throw const IncompleteSignIn('Missing account details.');
  }
  final token =
      data['token'] ?? data['accessToken'] ?? nested['token'] ?? u['token'];
  final id = u['id'];
  if (token is! String ||
      token.trim().isEmpty ||
      !(id is int || id is String && id.trim().isNotEmpty && id != 'null')) {
    throw const IncompleteSignIn(
      'Incomplete sign-in response. Please try again.',
    );
  }
  final user = User.fromJson({...u, 'token': token});
  final refreshToken = data['refreshToken'] ?? nested['refreshToken'];
  ApiClient.sessionChanged();
  await storage.delete(key: 'refresh_token');
  await storage.write(key: 'auth_token', value: user.token);
  if (refreshToken is String && refreshToken.trim().isNotEmpty) {
    await storage.write(key: 'refresh_token', value: refreshToken);
  }
  await storage.write(key: 'user_id', value: user.id);
  await storage.write(key: 'user_role', value: user.role.toLowerCase());
  await phones.signedIn(user, data['deviceToken'] ?? nested['deviceToken']);
  return user;
}
