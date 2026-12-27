// Takes away what two retired features left on phones that tried them: the lock
// in front of the whole app, and signing in with the PIN. It also forgets which
// unlock was used last, because the finger or the face now always comes first.

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

@visibleForTesting
const retiredChoices = [
  'az_app_lock.',
  'az_app_lock_after.',
  'azm.money_unlock.preferred.',
  // Let any finger the phone knew open whichever account was signed in.
  'az_money_biometrics',
];

/// Each held a secret that signed this phone in.
@visibleForTesting
const retiredSecrets = ['known_phone', 'new_phone_request'];

Future<void> cleanRetiredLocks({
  FlutterSecureStorage secrets = const FlutterSecureStorage(),
}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().toList()) {
      if (retiredChoices.any(key.startsWith)) await prefs.remove(key);
    }
  } catch (_) {
    // Nothing reads them any more. The next start tries again.
  }
  for (final key in retiredSecrets) {
    try {
      await secrets.delete(key: key);
    } catch (_) {
      // As above.
    }
  }
}
