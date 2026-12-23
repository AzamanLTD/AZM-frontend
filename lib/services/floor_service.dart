// lib/services/floor_service.dart
// =============================================================================
// The waiter's phone: /api/dine-in/floor (AZM-backend
// controllers/dineInFloorController.js).
//
// Every call answers what the server now holds (the floor, or the table after
// the change). A refusal is an ApiException carrying the server's code
// (TAB_HAS_WAITER, NOT_YOUR_TABLE, NOTHING_READY, NOT_READY,
// GHS_PRICE_UNAVAILABLE, ...); the screen never assumes a change it was not
// told about.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/floor_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/workplace_headers.dart';

/// Why a table wants someone from the floor.
enum FloorAlertKind { arrival, bill, ready, order }

class FloorAlert {
  const FloorAlert({
    required this.tabId,
    required this.tableName,
    required this.kind,
    required this.mine,
  });

  final String tabId;

  /// Null when the server has no table name for the tab.
  final String? tableName;
  final FloorAlertKind kind;
  final bool mine;
}

/// GET /dine-in/floor/attention: the server picks the employee and the tables.
class FloorAttention {
  const FloorAttention({required this.onDuty, required this.alerts});

  final bool onDuty;
  final List<FloorAlert> alerts;

  /// An answer that does not match the contract throws, so it is never read as
  /// "nothing needs you". A kind this app does not know yet is left out.
  factory FloorAttention.fromJson(Map<String, dynamic> json) {
    const unreadable = FormatException('Table alerts could not be read.');
    final onDuty = json['onDuty'];
    final rows = json['alerts'];
    if (json['success'] != true || onDuty is! bool || rows is! List) {
      throw unreadable;
    }
    final alerts = <FloorAlert>[];
    for (final row in rows) {
      if (row is! Map) throw unreadable;
      final tabId = row['tabId'];
      final name = row['tableName'];
      final kind = row['kind'];
      final mine = row['mine'];
      if (tabId is! String ||
          tabId.isEmpty ||
          name is! String? ||
          kind is! String ||
          mine is! bool) {
        throw unreadable;
      }
      final known = switch (kind) {
        'ARRIVAL' => FloorAlertKind.arrival,
        'BILL' => FloorAlertKind.bill,
        'READY' => FloorAlertKind.ready,
        'ORDER' => FloorAlertKind.order,
        _ => null,
      };
      if (known == null) continue;
      alerts.add(
        FloorAlert(tabId: tabId, tableName: name, kind: known, mine: mine),
      );
    }
    return FloorAttention(onDuty: onDuty, alerts: alerts);
  }
}

class FloorService {
  FloorService(this._api, {String? workplaceId})
    : _headers = workplaceHeaders(workplaceId);
  final Map<String, String>? _headers;
  final ApiClient _api;

  static Map<String, dynamic> _body(String raw) {
    final decoded = raw.isEmpty ? null : jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
  }

  static Map<String, dynamic> _map(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : const <String, dynamic>{};

  Future<FloorSnapshot> floor() async {
    final res = await _api.get('/dine-in/floor', headers: _headers);
    return FloorSnapshot.fromJson(_map(_body(res.body)['floor']));
  }

  Future<FloorAttention> attention() async {
    final res = await _api.get('/dine-in/floor/attention', headers: _headers);
    return FloorAttention.fromJson(_body(res.body));
  }

  Future<FloorMenu> menu({String? locationId}) async {
    final q = locationId == null
        ? ''
        : '?locationId=${Uri.encodeQueryComponent(locationId)}';
    final res = await _api.get('/dine-in/floor/menu$q', headers: _headers);
    return FloorMenu.fromJson(_map(_body(res.body)['menu']));
  }

  Future<FloorTable> table(String tabId) async {
    final res = await _api.get('/dine-in/floor/tabs/$tabId', headers: _headers);
    return FloorTable.fromJson(_map(_body(res.body)['table']));
  }

  Future<FloorTable> _post(
    String path, [
    Map<String, dynamic> body = const {},
  ]) async {
    final res = await _api.post(path, body, headers: _headers);
    return FloorTable.fromJson(_map(_body(res.body)['table']));
  }

  /// Seat guests: a cedi tab at [tableId] (or a walk-in named [guestLabel]),
  /// with this waiter looking after it.
  Future<FloorTable> seat({
    String? tableId,
    String? guestLabel,
    String? customerAzamanId,
    int? guestCount,
  }) {
    final body = <String, dynamic>{};
    // PROPOSED field: how many guests sit. An older server ignores it.
    if (guestCount != null) body['guestCount'] = guestCount;
    if (tableId != null) body['tableId'] = tableId;
    if (customerAzamanId != null && customerAzamanId.trim().isNotEmpty) {
      body['customerAzamanId'] = customerAzamanId.trim().toUpperCase();
    } else {
      body['walkIn'] = true;
      if (guestLabel != null && guestLabel.trim().isNotEmpty) {
        body['guestLabel'] = guestLabel.trim();
      }
    }
    return _post('/dine-in/floor/tabs', body);
  }

  Future<FloorTable> claim(String tabId) =>
      _post('/dine-in/floor/tabs/$tabId/claim');
  Future<FloorTable> release(String tabId) =>
      _post('/dine-in/floor/tabs/$tabId/release');

  /// restaurant.floor.assign: give the table to [waiterUserId], or to nobody.
  Future<FloorTable> assign(String tabId, int? waiterUserId) => _post(
    '/dine-in/floor/tabs/$tabId/assign',
    {'waiterUserId': waiterUserId},
  );

  Future<FloorTable> addDish(
    String tabId,
    String productId, {
    int quantity = 1,
  }) => _post('/dine-in/floor/tabs/$tabId/items', {
    'productId': productId,
    'quantity': quantity,
  });

  /// Confirm the table's waiting dishes to the kitchen (all, or [orderIds]).
  Future<FloorTable> confirm(String tabId, {List<String>? orderIds}) => _post(
    '/dine-in/floor/tabs/$tabId/confirm',
    orderIds == null ? {} : {'orderIds': orderIds},
  );

  Future<FloorTable> decline(String tabId, String orderId) =>
      _post('/dine-in/floor/tabs/$tabId/tickets/$orderId/decline');

  /// PROPOSED (Work mode, Eat): ask the kitchen to hold one dish of the table
  /// until the table is ready. The kitchen confirms; until it does the dish
  /// carries holdAskedAt. [cancel] withdraws the ask.
  Future<FloorTable> holdCourse(
    String tabId,
    String lineId, {
    String? reason,
    bool cancel = false,
  }) => _post('/dine-in/floor/tabs/$tabId/lines/$lineId/hold', {
    if (reason != null) 'reason': reason,
    if (cancel) 'cancel': true,
  });

  /// PROPOSED: fire a held dish again.
  Future<FloorTable> fireCourse(String tabId, String lineId) =>
      _post('/dine-in/floor/tabs/$tabId/lines/$lineId/fire');

  /// Mark dishes served: [items] as given, or every ready dish of the table.
  Future<FloorTable> serve(String tabId, {List<FloorReadyItem>? items}) =>
      _post(
        '/dine-in/floor/tabs/$tabId/served',
        items == null ? {} : {'items': items.map((i) => i.toRef()).toList()},
      );
}

final floorServiceProvider = Provider<FloorService>(
  (ref) => FloorService(
    ref.watch(apiClientProvider),
    workplaceId: ref.watch(activeWorkplaceProvider),
  ),
);

/// What a refusal means to a waiter, in their words.
String floorErrorText(Object error) {
  if (error is ApiException) {
    switch (error.code) {
      case 'TAB_HAS_WAITER':
        final w = error.body?['waiter'];
        final name = w is Map ? w['username']?.toString() : null;
        return name == null
            ? 'Another waiter has this table.'
            : '$name has this table.';
      case 'NOT_YOUR_TABLE':
        return 'This table is not yours to give back.';
      case 'NOTHING_READY':
        return 'Nothing on this table is ready on the pass yet.';
      case 'NOT_READY':
        return 'Only dishes ready on the pass can be served.';
      case 'GHS_PRICE_UNAVAILABLE':
      case 'GHS_OPTION_PRICE_UNAVAILABLE':
        return 'This dish has no cedi price yet. Ask the manager to set one.';
      case 'TAB_NOT_OPEN':
        return 'This table has been closed.';
      case 'TAB_NOT_FOUND':
      case 'TABLE_NOT_FOUND':
        return 'This table is no longer open.';
      case 'TABLE_NOT_CLEARED':
        return 'This table still has an open bill.';
      case 'NOT_A_WAITER':
        return 'That person does not wait tables here.';
    }
    if (error.statusCode == 403) return 'You do not have waiter rights here.';
    return error.message;
  }
  return 'The floor could not be reached. Check your connection and try again.';
}
