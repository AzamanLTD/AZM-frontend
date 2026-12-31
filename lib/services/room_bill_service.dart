// =============================================================================
// The room bill client: GET /api/stays/:reservationId/bill and
// POST /api/stays/:reservationId/companions. Ordering and paying use the
// dine-in and shared-bill services, because the room bill is a dine-in tab.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/room_bill_models.dart';
import 'package:azaman/services/api_client.dart';

class RoomBillService {
  RoomBillService(this._api);
  final ApiClient _api;

  static RoomBill _read(String raw, String reservationId) {
    final decoded = raw.isEmpty ? null : jsonDecode(raw);
    final data = decoded is Map && decoded['success'] == true
        ? decoded['data']
        : null;
    if (data is! Map || data['reservationId'] != reservationId) {
      throw const FormatException('The room bill does not match this stay.');
    }
    return RoomBill.fromJson(data);
  }

  Future<RoomBill> bill(String reservationId) async {
    final res = await _api.get(
      '/stays/${Uri.encodeComponent(reservationId)}/bill',
    );
    return _read(res.body, reservationId);
  }

  /// The guest who booked adds an Azaman friend staying with them.
  Future<RoomBill> addCompanion(String reservationId, String userId) async {
    final res = await _api.post(
      '/stays/${Uri.encodeComponent(reservationId)}/companions',
      {'userId': int.tryParse(userId) ?? userId},
    );
    return _read(res.body, reservationId);
  }
}

final roomBillServiceProvider = Provider<RoomBillService>(
  (ref) => RoomBillService(ref.watch(apiClientProvider)),
);

/// The stay's room bill, by reservation id.
final roomBillProvider = FutureProvider.autoDispose.family<RoomBill, String>(
  (ref, reservationId) =>
      ref.watch(roomBillServiceProvider).bill(reservationId),
);

/// A tab can be entered from Orders or a notification while the Stay page
/// still holds an earlier response. Always ask for current guest rights.
final roomTabReviewProvider = FutureProvider.autoDispose
    .family<RoomBill, String>(
      (ref, reservationId) =>
          ref.watch(roomBillServiceProvider).bill(reservationId),
    );
