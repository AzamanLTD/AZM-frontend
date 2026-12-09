// =============================================================================
// What a guest asks the hotel for during a stay: /api/stays/:reservationId/
// requests, extras, extension, late-checkout, early-check-in and front-desk
// (routes/stayRoutes.js). Anything that costs money goes on the room bill at
// the price the guest saw; the server refuses a changed price (409
// PRICE_CHANGED) and sends the new one. Staying on also sends the quote's
// first night: a stay that already moved on (a second tap) is refused with
// STAY_CHANGED and the quote for the nights after it.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/stay_request_models.dart';
import 'package:azaman/services/api_client.dart';

class StayRequestService {
  StayRequestService(this._api);
  final ApiClient _api;

  static Object? _data(String raw) {
    final decoded = raw.isEmpty ? null : jsonDecode(raw);
    return decoded is Map ? decoded['data'] : null;
  }

  static Map _map(String raw) {
    final d = _data(raw);
    return d is Map ? d : const {};
  }

  String _path(String reservationId, String tail) =>
      '/stays/${Uri.encodeComponent(reservationId)}/$tail';

  Future<List<StayRequest>> requests(String reservationId) async {
    final res = await _api.get(_path(reservationId, 'requests'));
    final d = _data(res.body);
    return d is List
        ? d.whereType<Map>().map(StayRequest.fromJson).toList()
        : const [];
  }

  /// Asks the hotel. A second tap for the same thing answers the open one.
  Future<StayRequest> ask(
    String reservationId,
    StayRequestKind kind, {
    String? note,
  }) async {
    final res = await _api.post(_path(reservationId, 'requests'), {
      'kind': kind.wire,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    });
    final d = _map(res.body);
    return StayRequest.fromJson(d['request'] is Map ? d['request'] : const {});
  }

  Future<StayExtras> extras(String reservationId) async {
    final res = await _api.get(_path(reservationId, 'extras'));
    return StayExtras.fromJson(_map(res.body));
  }

  Future<ExtensionQuote> quoteExtension(
    String reservationId,
    int nights,
  ) async {
    final res = await _api.get(
      _path(reservationId, 'extension?nights=$nights'),
    );
    return ExtensionQuote.fromJson(_map(res.body));
  }

  Future<void> extend(String reservationId, ExtensionQuote quote) async {
    await _api.post(_path(reservationId, 'extension'), {
      'nights': quote.nights,
      'from': quote.from,
      'totalGhs': quote.totalGhs,
    });
  }

  Future<void> takeLateCheckout(String reservationId, String priceGhs) async {
    await _api.post(_path(reservationId, 'late-checkout'), {
      'priceGhs': priceGhs,
    });
  }

  Future<void> askEarlyCheckIn(String reservationId, String priceGhs) async {
    await _api.post(_path(reservationId, 'early-check-in'), {
      'priceGhs': priceGhs,
    });
  }

  Future<List<FrontDeskMessage>> frontDesk(String reservationId) async {
    final res = await _api.get(_path(reservationId, 'front-desk'));
    final d = _map(res.body);
    final list = d['messages'];
    return list is List
        ? list.whereType<Map>().map(FrontDeskMessage.fromJson).toList()
        : const [];
  }

  Future<void> messageFrontDesk(String reservationId, String text) async {
    await _api.post(_path(reservationId, 'front-desk'), {'text': text.trim()});
  }
}

final stayRequestServiceProvider = Provider<StayRequestService>(
  (ref) => StayRequestService(ref.watch(apiClientProvider)),
);

final stayRequestsProvider = FutureProvider.autoDispose
    .family<List<StayRequest>, String>(
      (ref, id) => ref.watch(stayRequestServiceProvider).requests(id),
    );

final stayExtrasProvider = FutureProvider.autoDispose
    .family<StayExtras, String>(
      (ref, id) => ref.watch(stayRequestServiceProvider).extras(id),
    );

final frontDeskProvider = FutureProvider.autoDispose
    .family<List<FrontDeskMessage>, String>(
      (ref, id) => ref.watch(stayRequestServiceProvider).frontDesk(id),
    );
