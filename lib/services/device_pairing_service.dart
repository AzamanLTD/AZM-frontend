// lib/services/device_pairing_service.dart
// =============================================================================
// This phone as the business portal's companion: /api/devices (AZM-backend
// services/devicePairingService.js).
//
// The portal shows a code (`azaman://pair/<token>`); a staff member scans it
// here and the phone is paired to that portal session for the shift. While
// paired, what the phone scans (a barcode, a customer's QR code) is sent to
// the open portal page. The server decides who may pair (staff of that
// business) and for how long; the app shows what it was told.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';

const String kPairPrefix = 'azaman://pair/';

/// Whether a scanned text is a portal pairing code (the link, or the token).
bool isPairingCode(String raw) {
  final t = raw.trim();
  final token = t.startsWith(kPairPrefix) ? t.substring(kPairPrefix.length) : t;
  return RegExp(r'^[A-Za-z0-9_-]{32,64}$').hasMatch(token);
}

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;

class PortalPairing {
  const PortalPairing({
    required this.id,
    required this.label,
    required this.status,
    this.businessName,
    this.deviceName,
    this.endsAt,
    this.scanCount = 0,
  });

  final String id;

  /// The portal's own name ("Front counter").
  final String label;

  /// PAIRED | ENDED
  final String status;
  final String? businessName;
  final String? deviceName;
  final DateTime? endsAt;
  final int scanCount;

  bool get live => status == 'PAIRED';

  factory PortalPairing.fromJson(
    Map<String, dynamic> j, {
    Map<String, dynamic>? business,
  }) {
    final biz =
        business ??
        (j['business'] is Map
            ? Map<String, dynamic>.from(j['business'] as Map)
            : null);
    return PortalPairing(
      id: j['id']?.toString() ?? '',
      label: j['label']?.toString() ?? 'Portal',
      status: j['status']?.toString() ?? 'ENDED',
      businessName: biz?['name']?.toString(),
      deviceName: j['deviceName']?.toString(),
      endsAt: _date(j['endsAt']),
      scanCount: j['scanCount'] is num ? (j['scanCount'] as num).toInt() : 0,
    );
  }
}

class DevicePairingService {
  DevicePairingService(this._api);
  final ApiClient _api;

  static Map<String, dynamic> _body(String raw) {
    final decoded = raw.isEmpty ? null : jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
  }

  static Map<String, dynamic>? _map(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : null;

  Future<PortalPairing> claim(String code, {String? deviceName}) async {
    final res = await _api.post('/devices/pairings/claim', {
      'code': code.trim(),
      'deviceName': ?deviceName,
    });
    final body = _body(res.body);
    final paired = PortalPairing.fromJson(
      _map(body['pairing']) ?? const {},
      business: _map(body['business']),
    );
    if (body['success'] != true ||
        paired.status != 'PAIRED' ||
        paired.id.trim().isEmpty) {
      throw const FormatException('Unconfirmed pairing');
    }
    return paired;
  }

  Future<PortalPairing?> mine() async {
    final res = await _api.get('/devices/pairings/me');
    final body = _body(res.body);
    if (body['success'] != true || !body.containsKey('pairing')) {
      throw const FormatException('Unconfirmed pairing');
    }
    if (body['pairing'] == null) return null;
    final p = _map(body['pairing']);
    if (p?['status'] == 'ENDED') return null;
    if (p == null ||
        p['status'] != 'PAIRED' ||
        p['id'] is! String ||
        (p['id'] as String).trim().isEmpty) {
      throw const FormatException('Unconfirmed pairing');
    }
    return PortalPairing.fromJson(p);
  }

  Future<void> leave(String id) async {
    final res = await _api.post('/devices/pairings/$id/leave', const {});
    final body = _body(res.body);
    final p = _map(body['pairing']);
    if (body['success'] != true || p?['id'] != id || p?['status'] != 'ENDED') {
      throw const FormatException('Unconfirmed pairing end');
    }
  }

  /// [kind] is BARCODE or QR.
  Future<void> scan(
    String id, {
    required String kind,
    required String value,
  }) async {
    final res = await _api.post('/devices/pairings/$id/scan', {
      'kind': kind,
      'value': value,
      'requireReceipt': true,
    });
    final body = _body(res.body);
    if (body['success'] != true ||
        body['delivered'] != true ||
        body['receivedByPortal'] != true) {
      throw const FormatException('Unconfirmed scan');
    }
  }
}

final devicePairingServiceProvider = Provider<DevicePairingService>(
  (ref) => DevicePairingService(ref.read(apiClientProvider)),
);

/// What a refusal means to the staff member.
String pairingErrorText(Object error) {
  if (error is ApiException) {
    switch (error.code) {
      case 'SCAN_UNCONFIRMED':
        return 'Check the portal before scanning again. It may already have the item.';
      case 'NOT_A_PAIRING_CODE':
        return 'That is not a portal pairing code. On the portal, open Settings, Paired phones.';
      case 'PAIRING_EXPIRED':
      case 'PAIRING_NOT_FOUND':
        return 'That code has expired or was already used. Show a new code on the portal.';
      case 'NOT_STAFF_HERE':
        return 'Only staff of this business can pair with its portal.';
      case 'PAIRING_ENDED':
        return 'This phone is no longer paired. Pair it again from the portal.';
    }
    return error.message;
  }
  return 'The portal could not be reached. Check your connection and try again.';
}
