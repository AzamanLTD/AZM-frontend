// Identity check against the routes the server really has.
//
//   GET  /kyc/status      -> { success, kyc: { status, legalName, idType,
//                              idNumber (masked), canReinitialize } }
//   POST /kyc/initialize  -> { success, widgetUrl?, referenceId, provider,
//                              expiresAt, kycStatus? }  (400 + message on refusal)
//
// Statuses on the server: UNVERIFIED, PENDING, VERIFIED, REJECTED. The app
// treats nothing as verified until GET /kyc/status says so; the status that
// `initialize` echoes is never used to show success.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/services/api_client.dart';

enum KycPhase { unverified, pending, verified, rejected }

/// The ID kinds the server's lookup accepts (wire value, label).
enum KycIdType {
  ssnit('ssnit', 'SSNIT number'),
  voter('voter', 'Voter ID'),
  dl('dl', "Driver's licence"),
  passport('passport', 'Passport');

  const KycIdType(this.wire, this.label);
  final String wire;
  final String label;
}

class KycStatusInfo {
  const KycStatusInfo({
    required this.phase,
    this.legalName,
    this.idType,
    this.maskedIdNumber,
    this.canReinitialize = false,
    this.reason,
  });

  final KycPhase phase;
  final String? legalName;
  final String? idType;
  final String? maskedIdNumber;
  final bool canReinitialize;

  /// The server's own words for a refusal; null when it sent none.
  final String? reason;
}

class KycStart {
  const KycStart({this.widgetUrl, this.message});

  /// Hosted check to open, when the provider has one. The live Ghana lookup
  /// answers on the spot and sends none.
  final String? widgetUrl;
  final String? message;
}

/// The phone could not reach the server.
class KycOffline implements Exception {
  const KycOffline();
}

/// The server answered with a failure; [message] is safe to show.
class KycFailure implements Exception {
  const KycFailure(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
}

abstract class KycRepository {
  Future<KycStatusInfo> status();

  Future<KycStart> initialize({
    required String firstName,
    required String lastName,
    required KycIdType idType,
    required String idNumber,
    required String dob,
  });
}

class ApiKycRepository implements KycRepository {
  ApiKycRepository(this._api);
  final ApiClient _api;

  @override
  Future<KycStatusInfo> status() async {
    final d = await _run(() => _api.get('/kyc/status'));
    final kyc = d['kyc'];
    if (kyc is! Map) {
      throw const KycFailure('The server did not say where the check stands.');
    }
    final phase = _phaseFromWire(kyc['status']?.toString());
    if (phase == null) {
      throw const KycFailure('The server did not say where the check stands.');
    }
    String? text(Object? v) {
      final s = v?.toString().trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    return KycStatusInfo(
      phase: phase,
      legalName: text(kyc['legalName']),
      idType: text(kyc['idType']),
      maskedIdNumber: text(kyc['idNumber']),
      canReinitialize: kyc['canReinitialize'] == true,
      reason: text(kyc['reason'] ?? kyc['rejectionReason']),
    );
  }

  @override
  Future<KycStart> initialize({
    required String firstName,
    required String lastName,
    required KycIdType idType,
    required String idNumber,
    required String dob,
  }) async {
    final d = await _run(
      () => _api.post('/kyc/initialize', {
        'firstName': firstName,
        'lastName': lastName,
        'idType': idType.wire,
        'idNumber': idNumber,
        'dob': dob,
      }),
    );
    final url = d['widgetUrl']?.toString();
    return KycStart(
      widgetUrl: (url == null || url.isEmpty) ? null : url,
      message: d['message']?.toString(),
    );
  }

  static KycPhase? _phaseFromWire(String? raw) => switch (raw?.toUpperCase()) {
    'VERIFIED' => KycPhase.verified,
    'PENDING' => KycPhase.pending,
    'REJECTED' => KycPhase.rejected,
    'UNVERIFIED' => KycPhase.unverified,
    _ => null,
  };

  Future<Map<String, dynamic>> _run(
    Future<http.Response> Function() call,
  ) async {
    try {
      final res = await call();
      try {
        final d = jsonDecode(res.body);
        return d is Map<String, dynamic> ? d : <String, dynamic>{};
      } on FormatException {
        return <String, dynamic>{};
      }
    } on ApiException catch (e) {
      throw KycFailure(e.message, statusCode: e.statusCode);
    } on SocketException {
      throw const KycOffline();
    } on http.ClientException {
      throw const KycOffline();
    } on TimeoutException {
      throw const KycOffline();
    }
  }
}

final kycRepositoryProvider = Provider<KycRepository>(
  (ref) => ApiKycRepository(ref.watch(apiClientProvider)),
);

/// Opens a hosted check page. Returns false when nothing could open it.
typedef KycUrlOpener = Future<bool> Function(Uri url);

final kycUrlOpenerProvider = Provider<KycUrlOpener>(
  (ref) =>
      (url) => launchUrl(url, mode: LaunchMode.externalApplication),
);
