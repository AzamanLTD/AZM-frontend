import 'dart:convert';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String? confirmedParcelMember(AuthProvider auth) =>
    auth.sessionUnconfirmed ? null : auth.user?.id;

const parcelDeclineReasons = {
  'SIZE': 'Parcel too large',
  'WEIGHT': 'Parcel too heavy',
  'CONTENTS': 'Contents not allowed',
  'CAPACITY': 'No space on this trip',
  'OTHER': 'Other reason',
};

/// A request is separate from custody. Only intake creates a waybill.
class ParcelRequest {
  ParcelRequest.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      transitTripId = json['transitTripId'] as String,
      origin = json['origin'] as String,
      destination = json['destination'] as String,
      departureAt = DateTime.parse(json['departureAt'] as String).toUtc(),
      senderName = json['senderName'] as String,
      senderPhone = json['senderPhone'] as String,
      receiverName = json['receiverName'] as String,
      receiverPhone = json['receiverPhone'] as String,
      description = json['description'] as String,
      size = json['size'] as String,
      weightKg = (json['weightKg'] as num).toDouble(),
      fragile = json['fragile'] as bool,
      declineReason = json['declineReason'] as String?,
      status = json['status'] as String {
    if (id.isEmpty ||
        transitTripId.isEmpty ||
        !weightKg.isFinite ||
        weightKg <= 0) {
      throw const FormatException('Incomplete parcel request');
    }
  }
  final String id,
      transitTripId,
      origin,
      destination,
      senderName,
      senderPhone,
      receiverName,
      receiverPhone,
      description,
      size,
      status;
  final String? declineReason;
  final DateTime departureAt;
  final double weightKg;
  final bool fragile;
}

class ParcelPage<T> {
  const ParcelPage(this.rows, this.nextCursor);

  final List<T> rows;
  final String? nextCursor;
}

class ParcelRequestPage extends ParcelPage<ParcelRequest> {
  const ParcelRequestPage(super.rows, super.nextCursor);

  factory ParcelRequestPage.read(Map<String, dynamic> data) {
    final cursor = data['nextCursor'] as String?;
    if (cursor != null && cursor.trim().isEmpty) throw const FormatException();
    return ParcelRequestPage([
      for (final row in data['requests'] as List)
        ParcelRequest.fromJson(row as Map<String, dynamic>),
    ], cursor);
  }
}

// The station saves an international number. Accept formatted local input,
// but never discard extra digits or a second number to make a reply match.
String? parcelCollectorPhone(String raw) {
  final text = raw.trim();
  if (!RegExp(r'^\+?[0-9 ().-]{9,30}$').hasMatch(text)) return null;
  var digits = text.replaceAll(RegExp(r'\D'), '');
  if (RegExp(r'^0\d{9}$').hasMatch(digits) && !text.startsWith('+')) {
    digits = '233${digits.substring(1)}';
  } else if (!text.startsWith('+') && !digits.startsWith('233')) {
    return null;
  }
  if (RegExp(r'^2330\d{9}$').hasMatch(digits)) {
    digits = '233${digits.substring(4)}';
  }
  if (digits.startsWith('233') &&
      !RegExp(r'^233[235]\d{8}$').hasMatch(digits)) {
    return null;
  }
  return RegExp(r'^[1-9]\d{8,14}$').hasMatch(digits) ? '+$digits' : null;
}

class ParcelRequestApi {
  const ParcelRequestApi(this._api);
  final ApiClient _api;
  static const path = '/marketplace/transit/parcel-requests';

  Map<String, dynamic> _confirmed(String body) {
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic> || data['success'] != true) {
      throw const FormatException();
    }
    return data;
  }

  Future<ParcelRequestPage> mine([String? cursor]) async {
    final query = cursor == null
        ? ''
        : '?cursor=${Uri.encodeQueryComponent(cursor)}';
    final response = await _api.get('$path$query');
    return ParcelRequestPage.read(_confirmed(response.body));
  }

  Future<ParcelRequest> send(Map<String, dynamic> fields) async {
    final collector = parcelCollectorPhone(fields['receiverPhone'] as String);
    if (collector == null) throw const FormatException();
    final response = await _api.post(path, fields);
    final saved = ParcelRequest.fromJson(_confirmed(response.body)['request']);
    // Several requests can share a departure. A different parcel must not
    // take this customer out of review, even after an interrupted send.
    if (saved.transitTripId != fields['transitTripId'] ||
        saved.receiverName != fields['receiverName'] ||
        parcelCollectorPhone(saved.receiverPhone) != collector ||
        saved.description != fields['description'] ||
        saved.size != fields['size'] ||
        saved.weightKg != fields['weightKg'] ||
        saved.fragile != fields['fragile']) {
      throw const FormatException();
    }
    return saved;
  }

  Future<void> cancel(String id) async {
    final response = await _api.delete('$path/${Uri.encodeComponent(id)}');
    final saved = ParcelRequest.fromJson(_confirmed(response.body)['request']);
    if (saved.id != id || saved.status != 'CANCELLED') {
      throw const FormatException();
    }
  }
}

final parcelRequestApiProvider = Provider(
  (ref) => ParcelRequestApi(ref.watch(apiClientProvider)),
);
final myParcelRequestsProvider = FutureProvider.autoDispose<ParcelRequestPage>((
  ref,
) {
  final user = ref.watch(authProvider.select(confirmedParcelMember));
  if (user == null) return const ParcelRequestPage([], null);
  return ref.watch(parcelRequestApiProvider).mine();
});
