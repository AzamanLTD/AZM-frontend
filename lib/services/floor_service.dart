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
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/work/eat/service_place.dart';

/// Why a table wants someone from the floor.
enum FloorAlertKind { arrival, bill, ready, order, estimate }

class FloorAlert {
  const FloorAlert({
    required this.tabId,
    required this.tableName,
    required this.kind,
    required this.mine,
    this.ticketId,
    this.ticketNumber,
    this.readyBy,
    this.dishSummary,
  });

  final String tabId;

  /// Null when the server has no table name for the tab.
  final String? tableName;
  final FloorAlertKind kind;
  final bool mine;
  final String? ticketId;
  final int? ticketNumber;
  final DateTime? readyBy;
  final String? dishSummary;

  // An older or partial response must not hide the confirmed time. Counting
  // the remaining lines avoids confusing the quantity with the dish count.
  static String? _summarize(Object? dishes) {
    if (dishes is! List || dishes.isEmpty) return null;
    final summary = <String>[];
    for (final dish in dishes) {
      if (dish is! Map) return null;
      final count = dish['quantity'];
      final name = dish['name'];
      if (count is! int ||
          count < 1 ||
          name is! String ||
          name.trim().isEmpty) {
        return null;
      }
      if (summary.length < 2) {
        summary.add('$count × ${name.trim().replaceAll(RegExp(r'\s+'), ' ')}');
      }
    }
    if (dishes.length > 2) summary.add('+${dishes.length - 2} more');
    return summary.join(' · ');
  }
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
      final ticketId = row['ticketId'];
      alerts.add(
        FloorAlert(
          tabId: tabId,
          tableName: name,
          kind: known,
          mine: mine,
          ticketId: ticketId is String ? ticketId : null,
        ),
      );
    }
    // Keep a malformed or older estimate from hiding urgent table alerts.
    final estimates = json['estimates'];
    if (onDuty && estimates is List) {
      for (final row in estimates) {
        if (row is! Map) continue;
        final tab = row['tabId'];
        final name = row['tableName'];
        final ticket = row['ticketId'];
        final number = row['ticketNumber'];
        final raw = row['readyBy'];
        final time = raw is String ? DateTime.tryParse(raw) : null;
        if (tab is! String ||
            tab.isEmpty ||
            name is! String? ||
            ticket is! String ||
            ticket.isEmpty ||
            time == null ||
            !time.isUtc) {
          continue;
        }
        alerts.add(
          FloorAlert(
            tabId: tab,
            tableName: name,
            kind: FloorAlertKind.estimate,
            mine: true,
            ticketId: ticket,
            ticketNumber: number is int && number > 0 ? number : null,
            readyBy: time,
            dishSummary: FloorAlert._summarize(row['dishes']),
          ),
        );
      }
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

  static String _at(String? locationId) => locationId == null
      ? ''
      : '?locationId=${Uri.encodeQueryComponent(locationId)}';

  Future<FloorSnapshot> floor({String? locationId}) async {
    final res = await _api.get(
      '/dine-in/floor${_at(locationId)}',
      headers: _headers,
    );
    return FloorSnapshot.fromJson(_map(_body(res.body)['floor']));
  }

  Future<FloorAttention> attention() async {
    final res = await _api.get('/dine-in/floor/attention', headers: _headers);
    return FloorAttention.fromJson(_body(res.body));
  }

  Future<FloorMenu> menu({String? locationId}) async {
    final res = await _api.get(
      '/dine-in/floor/menu${_at(locationId)}',
      headers: _headers,
    );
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
    if (guestCount != null) body['partySize'] = guestCount;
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
  Future<FloorTable> assign(
    String tabId,
    int? waiterUserId, {
    required int? expectedWaiterUserId,
  }) => _post('/dine-in/floor/tabs/$tabId/assign', {
    'waiterUserId': waiterUserId,
    'expectedWaiterUserId': expectedWaiterUserId,
  });

  /// [selection] names what was chosen ({"size": "Large"}); [note] is for the
  /// kitchen.
  Future<FloorTable> addDish(
    String tabId,
    String productId, {
    int quantity = 1,
    Map<String, String> selection = const {},
    String? note,
  }) => _post('/dine-in/floor/tabs/$tabId/items', {
    'productId': productId,
    'quantity': quantity,
    if (selection.isNotEmpty) 'selection': selection,
    if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
  });

  /// Take a wrong dish off the bill. Once it is cooking the server asks for a
  /// manager.
  Future<FloorTable> takeOff(String tabId, String lineId, String reason) =>
      _post('/dine-in/floor/tabs/$tabId/lines/$lineId/remove', {
        'reason': reason,
      });

  /// Confirm the table's waiting dishes to the kitchen (all, or [orderIds]).
  Future<FloorTable> confirm(String tabId, {List<String>? orderIds}) => _post(
    '/dine-in/floor/tabs/$tabId/confirm',
    orderIds == null ? {} : {'orderIds': orderIds},
  );

  Future<FloorTable> decline(String tabId, String orderId) =>
      _post('/dine-in/floor/tabs/$tabId/tickets/$orderId/decline');

  /// Keep one dish back until the table is ready for it. The kitchen does not
  /// see it as work until it is sent again ([fireCourse]).
  Future<FloorTable> holdCourse(String tabId, String lineId) =>
      _post('/dine-in/floor/tabs/$tabId/lines/$lineId/hold');

  Future<FloorTable> fireCourse(String tabId, String lineId) =>
      _post('/dine-in/floor/tabs/$tabId/lines/$lineId/fire');

  /// Mark dishes served: [items] as given, or every ready dish of the table.
  Future<FloorTable> serve(String tabId, {List<FloorReadyItem>? items}) =>
      _post(
        '/dine-in/floor/tabs/$tabId/served',
        items == null ? {} : {'items': items.map((i) => i.toRef()).toList()},
      );

  /// The bill goes to the guest's phone (restaurant.dinein.manage).
  Future<void> sendBill(String tabId) =>
      _api.post('/dine-in/tabs/$tabId/finalize', const {}, headers: _headers);

  /// Notes in the waiter's hand (orders.manage). [once] makes a second try the
  /// same payment. Answers what the server recorded.
  Future<({String total, String change})> takeCash(
    String tabId, {
    required String received,
    required String once,
  }) async {
    final res = await _api.post('/business-os/pos/cash-close-tab', {
      'tabId': tabId,
      'cashReceived': received,
      'currency': 'GHS',
      'idempotencyKey': once,
    }, headers: _headers);
    final body = _body(res.body);
    final total = num.tryParse('${body['grandTotal']}');
    final change = num.tryParse('${body['change']}');
    if (body['success'] != true || total == null || change == null) {
      throw const FormatException('The server did not confirm this.');
    }
    return (total: total.toStringAsFixed(2), change: change.toStringAsFixed(2));
  }

  /// The table is clean (restaurant.tables.manage).
  Future<void> cleaned(String tableId) => _api.patch(
    '/business-os/restaurant/tables/$tableId/status',
    headers: _headers,
    body: {'status': 'OPEN'},
  );
}

final floorServiceProvider = Provider<FloorService>(
  (ref) => FloorService(
    ref.watch(apiClientProvider),
    workplaceId: ref.watch(serviceBusinessProvider),
  ),
);

/// What a refusal means to a waiter, in their words.
String floorErrorText(Object error) {
  if (error is ApiException) {
    switch (error.code) {
      case 'TABLE_ASSIGNMENT_CHANGED':
        return 'The waiter changed. Check the table before assigning it again.';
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
      case 'ALREADY_PAID':
      case 'TAB_ALREADY_CLOSED':
        return 'This bill is paid or closed already.';
      case 'SHARED_BILL_PART_PAID':
      case 'PAID_BY_SHARES':
        return 'Guests have started to pay their parts. Look at Payments.';
      case 'PAYMENT_BEING_CHECKED':
      case 'PART_PAID_DIRECTLY':
        return 'A payment for this bill is waiting. Look at Payments first.';
      case 'BILL_NOT_PAID':
        return 'There is still something to pay on this table.';
      case 'TAB_NOT_OPEN':
        return 'This table has been closed.';
      case 'TAB_NOT_FOUND':
      case 'TABLE_NOT_FOUND':
        return 'This table is no longer open.';
      case 'TABLE_NOT_CLEARED':
        return 'This table still has an open bill.';
      case 'NOT_A_WAITER':
        return 'That person does not wait tables here.';
      case 'MANAGER_NEEDED':
        return 'The kitchen has started on it. Ask a manager to take it off.';
      case 'COOKING':
        return 'The kitchen has started on it already.';
      case 'SHARED_TICKET':
        return 'The kitchen has it together with other dishes. Tell them.';
      case 'LINE_NOT_FOUND':
        return 'That dish is not on this table any more.';
      case 'BILL_SENT':
        return 'The guest already has the bill.';
      case 'INSUFFICIENT_CASH':
        return 'That is less than the bill.';
      case 'WALK_IN_CASH_ONLY':
        return 'This guest is not in the app. Take cash.';
    }
    if (error.statusCode == 403) return 'You do not have waiter rights here.';
    return error.message;
  }
  return 'The floor could not be reached. Check your connection and try again.';
}
