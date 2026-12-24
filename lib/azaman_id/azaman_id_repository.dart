// What the Azaman ID reads from the server, and nothing else.
//
//   GET /users/profile       name, handle, photo, Azaman number, member since,
//                            and whether the phone number may be used to find
//                            the person (`discoverable`)
//   GET /kyc/status          the Seal: UNVERIFIED, PENDING, VERIFIED, REJECTED
//   PUT /users/discoverable  { enabled }
//   GET /users/lookup/:id    the scan result (name, photo, number only)
//
// `/users/profile` also sends the person's money fields. They are never read
// here, so no balance, spend or trade volume can reach the card.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/azaman_id/azaman_id_config.dart';
import 'package:azaman/kyc/kyc_repository.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/team_badge.dart';

/// Where the person's identity check stands, as the server said it.
enum AzamanIdSeal { unverified, pending, verified, rejected }

AzamanIdSeal sealFromPhase(KycPhase phase) => switch (phase) {
  KycPhase.unverified => AzamanIdSeal.unverified,
  KycPhase.pending => AzamanIdSeal.pending,
  KycPhase.verified => AzamanIdSeal.verified,
  KycPhase.rejected => AzamanIdSeal.rejected,
};

/// The person's own card. Every field the server did not send is null.
class AzamanIdData {
  const AzamanIdData({
    this.displayName,
    this.username,
    this.avatarUrl,
    this.azamanNumber,
    this.memberSince,
    this.discoverable,
    this.seal,
  });

  final String? displayName;
  final String? username;
  final String? avatarUrl;
  final String? azamanNumber;
  final DateTime? memberSince;

  /// Whether people may find this person by phone number; null when the
  /// server did not say.
  final bool? discoverable;

  /// Null when the check status could not be read: the card then says it
  /// cannot tell, and guesses nothing.
  final AzamanIdSeal? seal;

  /// The name to show: the display name, else the handle, else null.
  String? get name {
    final d = displayName?.trim();
    if (d != null && d.isNotEmpty) return d;
    final u = username?.trim();
    return (u != null && u.isNotEmpty) ? u : null;
  }

  AzamanIdData copyWith({bool? discoverable}) => AzamanIdData(
    displayName: displayName,
    username: username,
    avatarUrl: avatarUrl,
    azamanNumber: azamanNumber,
    memberSince: memberSince,
    discoverable: discoverable ?? this.discoverable,
    seal: seal,
  );
}

/// What a scan of someone's code found.
class AzamanIdScanned {
  const AzamanIdScanned({
    required this.number,
    this.name,
    this.avatarUrl,
    this.badge,
  });
  final String number;
  final String? name;
  final String? avatarUrl;
  final TeamBadge? badge;
}

enum AzamanIdScanFailure { notFound, self, malformed, offline }

class AzamanIdScanError implements Exception {
  const AzamanIdScanError(this.reason);
  final AzamanIdScanFailure reason;
}

/// The phone could not reach the server, or it refused.
class AzamanIdLoadError implements Exception {
  const AzamanIdLoadError([this.message]);
  final String? message;
}

abstract class AzamanIdRepository {
  Future<AzamanIdData> load();
  Future<bool> setDiscoverable(bool enabled);
  Future<AzamanIdScanned> lookup(String number);
}

String? _text(Object? v) {
  final s = v?.toString().trim();
  return (s == null || s.isEmpty) ? null : s;
}

/// Reads `{data:{...}}`, `{user:{...}}` or a bare object.
Map<String, dynamic> _unwrap(Object? body, {String? key}) {
  if (body is! Map) return const <String, dynamic>{};
  final inner = body['data'];
  final base = inner is Map ? inner : body;
  if (key != null && base[key] is Map) {
    return Map<String, dynamic>.from(base[key] as Map);
  }
  return Map<String, dynamic>.from(base);
}

/// Parses a `/users/profile` body. Reads only the card's own fields.
AzamanIdData parseAzamanIdProfile(Object? body, {AzamanIdSeal? seal}) {
  final p = _unwrap(body, key: 'user');
  final since = DateTime.tryParse(
    _text(p['memberSince'] ?? p['createdAt']) ?? '',
  );
  final d = p['discoverable'];
  return AzamanIdData(
    displayName: _text(p['displayName']),
    username: _text(p['username']),
    avatarUrl: _text(p['profilePictureUrl'] ?? p['avatarUrl']),
    azamanNumber: _text(p['azamanId']),
    memberSince: since,
    discoverable: d is bool ? d : null,
    seal: seal,
  );
}

/// Parses a `/users/lookup/:id` body (`{success, data: {user}}`, or `{user}`).
/// Reads the public projection only: number, display name, photo and badge.
AzamanIdScanned parseAzamanIdLookup(Object? body) {
  final u = _unwrap(body, key: 'user');
  final got = normalizeAzamanNumber(_text(u['azamanId']));
  if (got == null) {
    throw const AzamanIdScanError(AzamanIdScanFailure.notFound);
  }
  return AzamanIdScanned(
    number: got,
    name: _text(u['displayName']),
    avatarUrl: _text(u['avatar'] ?? u['profilePictureUrl']),
    badge: TeamBadge.parse(u['teamBadge']),
  );
}

class ApiAzamanIdRepository implements AzamanIdRepository {
  ApiAzamanIdRepository(this._api, this._kyc);
  final ApiClient _api;
  final KycRepository _kyc;

  @override
  Future<AzamanIdData> load() async {
    final profileFuture = _getProfile();
    AzamanIdSeal? seal;
    try {
      seal = sealFromPhase((await _kyc.status()).phase);
    } catch (_) {
      seal = null; // unknown, shown as unknown
    }
    final body = await profileFuture;
    return parseAzamanIdProfile(body, seal: seal);
  }

  Future<Object?> _getProfile() async {
    try {
      final res = await _api.get('/users/profile');
      return jsonDecode(res.body);
    } on ApiException catch (e) {
      throw AzamanIdLoadError(e.message);
    } on FormatException {
      throw const AzamanIdLoadError();
    } on SocketException {
      throw const AzamanIdLoadError();
    } on http.ClientException {
      throw const AzamanIdLoadError();
    } on TimeoutException {
      throw const AzamanIdLoadError();
    }
  }

  @override
  Future<bool> setDiscoverable(bool enabled) async {
    try {
      final res = await _api.put('/users/discoverable', {'enabled': enabled});
      final d = _unwrap(jsonDecode(res.body));
      final v = d['discoverable'];
      // The server's answer is the value. No answer is no change.
      if (v is bool) return v;
      throw const AzamanIdLoadError();
    } on ApiException catch (e) {
      throw AzamanIdLoadError(e.message);
    } on FormatException {
      throw const AzamanIdLoadError();
    } on SocketException {
      throw const AzamanIdLoadError();
    } on http.ClientException {
      throw const AzamanIdLoadError();
    } on TimeoutException {
      throw const AzamanIdLoadError();
    }
  }

  @override
  Future<AzamanIdScanned> lookup(String number) async {
    final n = normalizeAzamanNumber(number);
    if (n == null) {
      throw const AzamanIdScanError(AzamanIdScanFailure.malformed);
    }
    try {
      final res = await _api.get('/users/lookup/${Uri.encodeComponent(n)}');
      return parseAzamanIdLookup(jsonDecode(res.body));
    } on AzamanIdScanError {
      rethrow;
    } on ApiException catch (e) {
      if (e.code == 'AZAMAN_ID_SELF') {
        throw const AzamanIdScanError(AzamanIdScanFailure.self);
      }
      if (e.statusCode == 400 || e.statusCode == 404) {
        throw const AzamanIdScanError(AzamanIdScanFailure.notFound);
      }
      throw const AzamanIdScanError(AzamanIdScanFailure.offline);
    } catch (_) {
      throw const AzamanIdScanError(AzamanIdScanFailure.offline);
    }
  }
}

final azamanIdRepositoryProvider = Provider<AzamanIdRepository>(
  (ref) => ApiAzamanIdRepository(
    ref.watch(apiClientProvider),
    ref.watch(kycRepositoryProvider),
  ),
);

/// The person's card, loaded from the server each time the screen opens.
final azamanIdProvider = FutureProvider.autoDispose<AzamanIdData>(
  (ref) => ref.watch(azamanIdRepositoryProvider).load(),
);
