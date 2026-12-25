// =============================================================================
// ACCOUNT DELETION — what the app asks the server.
//
//   GET  /users/me/deletion-request?blockers=1   where it stands, what is in the way
//   POST /users/me/deletion-request              ask (with proof it is the owner)
//   POST /users/me/deletion-request/cancel
//   POST /users/me/deletion-request/acknowledge-forfeit
//   GET  /security/sign-in-methods               which proof the account can give
//
// Nothing here reports a request, or a cancellation, before the server has
// stored it. A server without the process, or with it switched off, answers
// "not available": the page says so and gives the support address.
// =============================================================================

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';

/// Why someone leaves. The server stores the code only, never a person's words.
enum DeletionReason {
  notUsing('NOT_USING', 'I do not use it'),
  privacy('PRIVACY', 'Privacy'),
  notifications('TOO_MANY_NOTIFICATIONS', 'Too many notifications'),
  alternative('FOUND_ALTERNATIVE', 'I found something else'),
  duplicate('DUPLICATE_ACCOUNT', 'I have another account'),
  other('OTHER', 'Something else');

  const DeletionReason(this.wire, this.label);
  final String wire;
  final String label;
}

/// One thing that stops a deletion, in the server's words.
@immutable
class DeletionBlocker {
  const DeletionBlocker(this.code, this.message);

  final String code;
  final String message;

  static List<DeletionBlocker> listFrom(Object? json) => [
    if (json is List)
      for (final b in json)
        if (b is Map && b['message'] is String)
          DeletionBlocker('${b['code'] ?? ''}', b['message'] as String),
  ];
}

/// Points and discount credit: they cannot be withdrawn, so they are lost.
@immutable
class DeletionForfeits {
  const DeletionForfeits({this.points, this.discountCredit});

  final String? points;
  final String? discountCredit;

  static DeletionForfeits? from(Object? json) {
    if (json is! Map) return null;
    final points = json['azmPoints']?.toString();
    final credit = json['discountCredit']?.toString();
    if (points == null && credit == null) return null;
    return DeletionForfeits(points: points, discountCredit: credit);
  }

  /// "120 points and 5 discount credit".
  String get words => [
    if (points != null) '$points points',
    if (discountCredit != null) '$discountCredit discount credit',
  ].join(' and ');
}

/// A request the server has stored and not finished.
@immutable
class DeletionRequest {
  const DeletionRequest({
    required this.requestedAt,
    required this.scheduledFor,
    required this.canCancel,
    required this.waitingOn,
  });

  final DateTime? requestedAt;
  final DateTime? scheduledFor;

  /// False once the deletion itself has started.
  final bool canCancel;

  /// What held the deletion back the last time the server tried.
  final List<DeletionBlocker> waitingOn;

  /// Null for no request, or for one that was cancelled or completed.
  static DeletionRequest? openFrom(Object? json) {
    if (json is! Map) return null;
    if (json['status'] != 'PENDING' && json['status'] != 'PROCESSING') {
      return null;
    }
    DateTime? at(String key) => DateTime.tryParse('${json[key]}')?.toLocal();
    return DeletionRequest(
      requestedAt: at('requestedAt'),
      scheduledFor: at('scheduledFor'),
      canCancel: json['canCancel'] == true,
      waitingOn: DeletionBlocker.listFrom(json['blockers']),
    );
  }
}

@immutable
class DeletionStatus {
  const DeletionStatus({
    required this.available,
    this.erasureActive = false,
    this.graceDays,
    this.request,
    this.blockers = const [],
    this.forfeits,
  });

  /// Whether the server takes new requests.
  final bool available;

  /// False while requests are only recorded: no account is deleted yet, so no
  /// date may be promised.
  final bool erasureActive;
  final int? graceDays;
  final DeletionRequest? request;

  /// What stands in the way right now.
  final List<DeletionBlocker> blockers;
  final DeletionForfeits? forfeits;

  static DeletionStatus fromJson(Map<String, dynamic> json) => DeletionStatus(
    available: json['enabled'] == true,
    erasureActive: json['erasureActive'] == true,
    graceDays: json['graceDays'] is int ? json['graceDays'] as int : null,
    request: DeletionRequest.openFrom(json['request']),
    blockers: DeletionBlocker.listFrom(json['blockers']),
    forfeits: DeletionForfeits.from(json['forfeits']),
  );
}

/// How this account can prove who is asking.
@immutable
class SignInMethods {
  const SignInMethods({
    required this.hasPassword,
    this.google = false,
    this.apple = false,
    this.canSetPassword = false,
    this.assumed = false,
  });

  final bool hasPassword;
  final bool google;
  final bool apple;

  /// There is no password and the server would take a first one.
  final bool canSetPassword;

  /// The server is from before this question: nothing here is its answer.
  final bool assumed;
}

class AccountDeletionService {
  const AccountDeletionService(this._api);

  final ApiClient _api;

  static const _path = '/users/me/deletion-request';

  /// The answers that mean "this server does not delete accounts from the app".
  static bool isUnavailable(Object error) =>
      error is ApiException &&
      (error.statusCode == 404 && error.code != 'NO_OPEN_REQUEST' ||
          error.code == 'NOT_INSTALLED' ||
          error.code == 'DELETION_NOT_ENABLED');

  Future<DeletionStatus> status() async {
    try {
      final res = await _api.get('$_path?blockers=1');
      return DeletionStatus.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>,
      );
    } on ApiException catch (e) {
      if (isUnavailable(e)) return const DeletionStatus(available: false);
      rethrow;
    }
  }

  Future<SignInMethods> signInMethods() async {
    try {
      final res = await _api.get('/security/sign-in-methods');
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return SignInMethods(
        hasPassword: json['hasPassword'] == true,
        google: json['google'] == true,
        apple: json['apple'] == true,
        canSetPassword: json['canSetPassword'] == true,
      );
    } on ApiException catch (e) {
      // A server from before this route: ask for the password, and let the
      // server say if the account has none.
      if (e.statusCode == 404) {
        return const SignInMethods(hasPassword: true, assumed: true);
      }
      rethrow;
    }
  }

  /// Sends the request once. [code] is always on the wire, empty when it has
  /// not been asked for: both proofs may be needed together, which the shared
  /// second-factor prompt (one factor per request) cannot do, and a body that
  /// carries the field keeps that prompt out of the way.
  Future<void> request({
    DeletionReason? reason,
    bool acknowledgeForfeit = false,
    String? password,
    ({String provider, String idToken})? providerProof,
    String code = '',
  }) => _api.post(_path, {
    if (reason != null) 'reasonCode': reason.wire,
    if (acknowledgeForfeit) 'acknowledgeForfeit': true,
    if (password != null) 'password': password,
    if (providerProof != null) ...{
      'ssoProvider': providerProof.provider,
      'ssoIdToken': providerProof.idToken,
    },
    'totpToken': code,
  });

  Future<void> cancel() => _api.post('$_path/cancel', const {});

  Future<void> acknowledgeForfeit() => _api.post(
    '$_path/acknowledge-forfeit',
    const {'acknowledgeForfeit': true},
  );
}

final accountDeletionServiceProvider = Provider<AccountDeletionService>(
  (ref) => AccountDeletionService(ref.watch(apiClientProvider)),
);
