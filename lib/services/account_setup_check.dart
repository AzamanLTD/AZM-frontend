import 'dart:convert';

import 'package:azaman/services/api_client.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keep only the server's setup flags in route restoration data. Neither the
/// telephone number nor a code belongs in navigation history.
typedef AccountSetup = Map<String, bool>;

/// A local routing hint only. The server still authorizes every operation.
/// Save before credentials so a restart during sign-in cannot skip the gate.
class PendingIdentity {
  static const _store = FlutterSecureStorage();
  static String _key(String owner) => 'identity_setup_v1_$owner';

  static Future<void> remember(String owner, Map flags) async {
    if (owner.isEmpty) return;
    await _store.write(
      key: _key(owner),
      value: jsonEncode({
        'handleChosen': flags['handleChosen'] == true,
        'phoneVerified': flags['phoneVerified'] == true,
      }),
    );
  }

  static Future<void> clear(String owner) => _store.delete(key: _key(owner));

  static Future<AccountSetup?> read(String? owner) async {
    if (owner == null || owner.isEmpty) return null;
    try {
      final raw = await _store.read(key: _key(owner));
      if (raw == null) return null;
      final flags = jsonDecode(raw);
      return {
        'identityRequired': true,
        'handleChosen': flags['handleChosen'] == true,
        'phoneVerified': flags['phoneVerified'] == true,
      };
    } catch (_) {
      return null;
    }
  }
}

/// Null means no setup page. Legacy users retain the optional onboarding
/// flow. A fresh SSO must still collect identity if the progress read fails.
Future<AccountSetup?> pendingAccountSetup(
  ApiClient api, {
  bool fresh = false,
  String? owner,
  Duration limit = const Duration(seconds: 6),
}) async {
  try {
    final response = await api.get('/users/onboarding').timeout(limit);
    final body = jsonDecode(response.body);
    final data = body is Map ? body['data'] : null;
    if (response.statusCode == 200 &&
        body is Map &&
        body['success'] != false &&
        data is Map) {
      if (data['completed'] == true) {
        if (owner != null) await PendingIdentity.clear(owner);
        return null;
      }
      if (data['completed'] == false || data['identityRequired'] == true) {
        // During a rolling upgrade an older server can report incomplete
        // onboarding without the identity fields. Keep the local requirement.
        if (!fresh && data['identityRequired'] == null) {
          final pending = await PendingIdentity.read(owner);
          if (pending != null) return pending;
        }
        if (owner != null && (fresh || data['identityRequired'] == true)) {
          await PendingIdentity.remember(owner, data);
        }
        return {
          'identityRequired': fresh || data['identityRequired'] == true,
          'handleChosen': data['handleChosen'] == true,
          'phoneVerified': data['phoneVerified'] == true,
        };
      }
    }
  } catch (_) {
    // A returning member may be working offline.
  }
  final pending = await PendingIdentity.read(owner);
  return pending ?? (fresh ? const {'identityRequired': true} : null);
}
