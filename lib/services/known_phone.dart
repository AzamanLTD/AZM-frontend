// =============================================================================
// AZAMAN — THE ACCOUNT THIS PHONE KNOWS
//
// After a full sign-in the server gives this phone a secret of its own
// (`deviceToken`). With it, the PIN is enough to come back. It is kept here in
// the phone's secure storage, with the name and picture to greet the person by,
// and it stays when they sign out: that is what it is for.
//
// It goes when the person says so, when another account signs in, and when the
// server says the phone is not known any more. It holds no session, no PIN and
// no balance, and it opens nothing by itself.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:azaman/config.dart';
import 'package:azaman/models/user_model.dart';

@immutable
class KnownPhone {
  const KnownPhone({
    required this.userId,
    required this.secret,
    required this.name,
    required this.username,
    this.email,
    this.picture,
  });

  KnownPhone.of(User user, this.secret)
    : userId = user.id,
      name = user.profileName,
      username = user.username,
      email = user.email,
      picture = user.profilePictureUrl;

  final String userId;

  /// What the server knows this phone by. Never shown and never logged.
  final String secret;
  final String name;
  final String username;
  final String? email;
  final String? picture;

  static KnownPhone? maybeFromJson(Object? json) {
    if (json is! Map) return null;
    final userId = json['userId'];
    final secret = json['secret'];
    if (userId is! String || secret is! String) return null;
    if (userId.isEmpty || secret.isEmpty) return null;
    return KnownPhone(
      userId: userId,
      secret: secret,
      name: json['name']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      email: json['email']?.toString(),
      picture: json['picture']?.toString(),
    );
  }

  Map<String, Object?> toJson() => {
    'userId': userId,
    'secret': secret,
    'name': name,
    'username': username,
    'email': email,
    'picture': picture,
  };
}

class KnownPhones {
  static const _key = 'known_phone';
  static const _storage = FlutterSecureStorage();

  KnownPhone? _current;
  Future<void>? _reading;

  /// Bumped by every change, so a slow first read cannot undo one.
  int _changes = 0;

  /// The account, as far as it has been read. See [load].
  KnownPhone? get current => _current;

  Future<KnownPhone?> load() async {
    await (_reading ??= _read());
    return _current;
  }

  Future<void> _read() async {
    final changes = _changes;
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || changes != _changes) return;
      _current = KnownPhone.maybeFromJson(jsonDecode(raw));
    } catch (e) {
      debugPrint('[Known phone] could not be read: ${e.runtimeType}');
    }
  }

  /// What a request adds to be remembered, or to say which phone it is.
  Future<Map<String, dynamic>> asking() async => {
    'rememberDevice': true,
    'device': ?(await load())?.secret,
  };

  /// Somebody signed in here. [secret] is in the answer when the server gave
  /// this phone a new one; without it, only the same account stays known.
  Future<void> signedIn(User user, Object? secret) async {
    if (AppConfig.demoMode) return;
    await load();
    if (secret is String && secret.isNotEmpty) {
      await _keep(KnownPhone.of(user, secret));
    } else if (_current?.userId == user.id) {
      await follow(user);
    } else {
      await forget();
    }
  }

  /// A newer name or picture of the account.
  Future<void> follow(User user) async {
    if (AppConfig.demoMode) return;
    final known = await load();
    if (known == null || known.userId != user.id) return;
    final now = KnownPhone.of(user, known.secret);
    if (jsonEncode(now.toJson()) != jsonEncode(known.toJson())) {
      await _keep(now);
    }
  }

  Future<void> _keep(KnownPhone phone) async {
    _changes++;
    _current = phone;
    try {
      await _storage.write(key: _key, value: jsonEncode(phone.toJson()));
    } catch (e) {
      debugPrint('[Known phone] could not be kept: ${e.runtimeType}');
    }
  }

  Future<void> forget() async {
    _changes++;
    _current = null;
    try {
      await _storage.delete(key: _key);
    } catch (e) {
      debugPrint('[Known phone] could not be removed: ${e.runtimeType}');
    }
  }
}

final knownPhonesProvider = Provider<KnownPhones>((ref) => KnownPhones());
