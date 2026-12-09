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

  static Map<String, dynamic> _data(String raw) {
    final decoded = raw.isEmpty ? null : jsonDecode(raw);
    if (decoded is! Map) return const {};
    final data = decoded['data'];
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  }

  Future<RoomBill> bill(String reservationId) async {
    final res = await _api.get(
      '/stays/${Uri.encodeComponent(reservationId)}/bill',
    );
    return RoomBill.fromJson(_data(res.body));
  }

  /// The guest who booked adds an Azaman friend staying with them.
  Future<RoomBill> addCompanion(String reservationId, String userId) async {
    final res = await _api.post(
      '/stays/${Uri.encodeComponent(reservationId)}/companions',
      {'userId': int.tryParse(userId) ?? userId},
    );
    return RoomBill.fromJson(_data(res.body));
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
