import 'package:flutter/foundation.dart';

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
