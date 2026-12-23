// lib/work/eat/kitchen_data.dart
// =============================================================================
// THE KITCHEN QUEUE on a staff phone (Work mode, Eat).
//
// Reads the kitchen board the business portal already uses
// (GET /business-os/restaurant/kds, rights restaurant.kitchen.view) and moves a
// ticket with the calls that exist (PATCH .../status, POST .../bump,
// PATCH .../item-status, right restaurant.kitchen.manage).
//
// The server is the kitchen's source of truth. A button never changes what is
// on screen by itself: it shows a spinner, sends the call, then reads the board
// again and draws what the server says. A refusal or no network is said on the
// ticket in words, and the ticket stays as it was.
//
// PROPOSED (not in the backend yet): a HELD dish state for item-status, and a
// `holdRequestedAt` field on a dish when a waiter asked the kitchen to hold it.
// A server without them simply never reports a held dish.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/workplace_headers.dart';

enum TicketAge { fresh, slowing, late, unknown }

class KitchenItem {
  const KitchenItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.status,
    this.modifiers = const [],
    this.holdRequestedAt,
    this.heldAt,
    this.heldBy,
    this.holdReason,
  });

  final String id;
  final String name;
  final int quantity;

  /// NEW, PREPARING, READY, SERVED, or the proposed HELD.
  final String status;
  final List<String> modifiers;
  final DateTime? holdRequestedAt;
  final DateTime? heldAt;
  final String? heldBy;
  final String? holdReason;

  bool get isHeld => status == 'HELD';
  bool get holdAsked => holdRequestedAt != null && !isHeld;
  bool get isDone => status == 'READY' || status == 'SERVED';

  factory KitchenItem.fromJson(Map<String, dynamic> j) => KitchenItem(
    id: _s(j['id']) ?? '',
    name: _s(j['name']) ?? 'Dish',
    quantity: (j['quantity'] is num) ? (j['quantity'] as num).toInt() : 1,
    status: (_s(j['status']) ?? 'NEW').toUpperCase(),
    modifiers: [
      if (j['modifiers'] is List)
        for (final m in j['modifiers'] as List) m.toString(),
    ],
    holdRequestedAt: _d(j['holdRequestedAt']),
    heldAt: _d(j['heldAt']),
    heldBy: _s(j['heldBy']),
    holdReason: _s(j['holdReason']),
  );
}

class KitchenTicket {
  const KitchenTicket({
    required this.id,
    required this.number,
    required this.status,
    required this.items,
    this.table,
    this.customer,
    this.sentAt,
    this.isRush = false,
    this.allergies = const [],
    this.note,
  });

  final String id;
  final int? number;

  /// NEW, PREPARING, READY, SERVED.
  final String status;
  final List<KitchenItem> items;
  final String? table;
  final String? customer;
  final DateTime? sentAt;
  final bool isRush;
  final List<String> allergies;
  final String? note;

  factory KitchenTicket.fromJson(Map<String, dynamic> j) {
    final order = j['businessOrder'] is Map
        ? Map<String, dynamic>.from(j['businessOrder'] as Map)
        : null;
    final cust = order?['customer'] is Map
        ? Map<String, dynamic>.from(order!['customer'] as Map)
        : null;
    return KitchenTicket(
      id: _s(j['id']) ?? '',
      number: (j['ticketNumber'] is num)
          ? (j['ticketNumber'] as num).toInt()
          : null,
      status: (_s(j['status']) ?? 'NEW').toUpperCase(),
      table: _s(j['tableNumber']),
      customer: _s(cust?['username']) ?? _s(cust?['firstName']),
      sentAt: _d(j['sentAt']),
      isRush: j['isRush'] == true,
      allergies: [
        if (j['allergyAlerts'] is List)
          for (final a in j['allergyAlerts'] as List) a.toString(),
      ],
      note: _s(j['specialInstructions']),
      items: [
        if (j['items'] is List)
          for (final i in j['items'] as List)
            if (i is Map) KitchenItem.fromJson(Map<String, dynamic>.from(i)),
      ],
    );
  }

  /// "#0409 · Table 4", "#0411 · Takeaway · Yaw".
  String get title {
    final n = number == null ? '#—' : '#${number.toString().padLeft(4, '0')}';
    if (table != null) return '$n · $table';
    if (customer != null) return '$n · Takeaway · $customer';
    return '$n · Takeaway';
  }

  /// Whole minutes since the kitchen got it; null when the server did not say.
  int? minutes(DateTime now) =>
      sentAt == null ? null : now.difference(sentAt!).inMinutes.clamp(0, 9999);

  /// Green under 8 minutes, amber to 15, red after (the approved mock).
  TicketAge age(DateTime now) {
    final m = minutes(now);
    if (m == null) return TicketAge.unknown;
    if (m < 8) return TicketAge.fresh;
    if (m < 15) return TicketAge.slowing;
    return TicketAge.late;
  }

  Iterable<KitchenItem> get held => items.where((i) => i.isHeld);
  Iterable<KitchenItem> get asked => items.where((i) => i.holdAsked);
  bool get anyOpen => items.any((i) => !i.isDone && !i.isHeld);
}

String? _s(Object? v) {
  final t = v?.toString().trim();
  return (t == null || t.isEmpty) ? null : t;
}

DateTime? _d(Object? v) => v == null ? null : DateTime.tryParse(v.toString());

class KitchenService {
  KitchenService(this._api, {String? workplaceId})
    : _headers = workplaceHeaders(workplaceId);
  final Map<String, String>? _headers;
  final ApiClient _api;

  static const _base = '/business-os/restaurant/kds';

  Future<List<KitchenTicket>> _board(String query) async {
    final res = await _api.get('$_base$query', headers: _headers);
    final body = jsonDecode(res.body);
    final board = body is Map ? body['board'] : null;
    final all = board is Map ? board['allOrders'] : null;
    return [
      if (all is List)
        for (final o in all)
          if (o is Map) KitchenTicket.fromJson(Map<String, dynamic>.from(o)),
    ];
  }

  /// Older boards omitted READY. Merge their separate queue by ticket ID.
  Future<List<KitchenTicket>> board() async {
    final active = await _board('');
    final ready = await _board('?status=READY');
    final seen = <String>{};
    return [
      for (final t in [...active, ...ready])
        if (seen.add(t.id)) t,
    ];
  }

  Future<void> setStatus(String id, String status) async {
    await _api.patch(
      '$_base/$id/status',
      headers: _headers,
      body: {'status': status},
    );
  }

  Future<void> serve(String id) async {
    await _api.post('$_base/$id/bump', const {}, headers: _headers);
  }

  Future<void> setItem(String id, String itemId, String status) async {
    await _api.patch(
      '$_base/$id/item-status',
      headers: _headers,
      body: {'itemId': itemId, 'status': status},
    );
  }
}

final kitchenServiceProvider = Provider<KitchenService>(
  (ref) => KitchenService(
    ref.watch(apiClientProvider),
    workplaceId: ref.watch(activeWorkplaceProvider),
  ),
);

class KitchenBoardState {
  const KitchenBoardState({
    this.tickets = const AsyncValue.loading(),
    this.busy = const {},
    this.problems = const {},
    this.readAt,
  });

  final AsyncValue<List<KitchenTicket>> tickets;

  /// Ticket ids with a call in flight.
  final Set<String> busy;

  /// Ticket id -> what went wrong, in words.
  final Map<String, String> problems;
  final DateTime? readAt;

  KitchenBoardState copyWith({
    AsyncValue<List<KitchenTicket>>? tickets,
    Set<String>? busy,
    Map<String, String>? problems,
    DateTime? readAt,
  }) => KitchenBoardState(
    tickets: tickets ?? this.tickets,
    busy: busy ?? this.busy,
    problems: problems ?? this.problems,
    readAt: readAt ?? this.readAt,
  );

  List<KitchenTicket> inStatus(String status) {
    final list = (tickets.valueOrNull ?? const <KitchenTicket>[])
        .where((t) => t.status == status)
        .toList();
    list.sort((a, b) {
      // Follow the kitchen board's rush priority, then oldest first.
      if (a.isRush != b.isRush) return a.isRush ? -1 : 1;
      final x = a.sentAt, y = b.sentAt;
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return x.compareTo(y);
    });
    return list;
  }
}

String kitchenErrorText(Object e) {
  if (e is ApiException) {
    final m = e.message.trim();
    return m.isEmpty ? 'The kitchen refused that.' : m;
  }
  return 'Kitchen not reachable. Nothing changed.';
}

class KitchenBoard extends StateNotifier<KitchenBoardState> {
  KitchenBoard(this._service, {Duration? every})
    : super(const KitchenBoardState()) {
    _timer = Timer.periodic(
      every ?? const Duration(seconds: 20),
      (_) => refresh(),
    );
    refresh();
  }

  final KitchenService _service;
  Timer? _timer;
  bool _reading = false;

  Future<void> refresh() async {
    if (_reading) return;
    _reading = true;
    try {
      final list = await _service.board();
      if (mounted) {
        state = state.copyWith(
          tickets: AsyncValue.data(list),
          readAt: DateTime.now(),
        );
      }
    } catch (e, st) {
      // Keep the last good board; say so only when there is none.
      if (mounted && !state.tickets.hasValue) {
        state = state.copyWith(tickets: AsyncValue.error(e, st));
      }
    } finally {
      _reading = false;
    }
  }

  Future<void> _act(String id, Future<void> Function() call) async {
    if (state.busy.contains(id)) return;
    state = state.copyWith(
      busy: {...state.busy, id},
      problems: {...state.problems}..remove(id),
    );
    try {
      await call();
      _reading = false;
      await refresh();
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        problems: {...state.problems, id: kitchenErrorText(e)},
      );
    } finally {
      if (mounted) state = state.copyWith(busy: {...state.busy}..remove(id));
    }
  }

  Future<void> start(KitchenTicket t) =>
      _act(t.id, () => _service.setStatus(t.id, 'PREPARING'));
  Future<void> ready(KitchenTicket t) =>
      _act(t.id, () => _service.setStatus(t.id, 'READY'));
  Future<void> served(KitchenTicket t) =>
      _act(t.id, () => _service.serve(t.id));

  /// Hold what a waiter asked to hold; with no ask, hold every dish that is
  /// not made yet.
  Future<void> hold(KitchenTicket t) => _act(t.id, () async {
    final target = t.asked.isNotEmpty
        ? t.asked.toList()
        : t.items.where((i) => !i.isDone && !i.isHeld).toList();
    for (final i in target) {
      await _service.setItem(t.id, i.id, 'HELD');
    }
  });

  /// Fire every held dish of the ticket again.
  Future<void> fire(KitchenTicket t) => _act(t.id, () async {
    for (final i in t.held) {
      await _service.setItem(t.id, i.id, 'PREPARING');
    }
  });

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final kitchenBoardProvider =
    StateNotifierProvider.autoDispose<KitchenBoard, KitchenBoardState>(
      (ref) => KitchenBoard(ref.watch(kitchenServiceProvider)),
    );

/// The three age colours, one place (also used by the tests).
Color ticketAgeColor(TicketAge a) {
  switch (a) {
    case TicketAge.fresh:
      return const Color(0xFF1E8E5A);
    case TicketAge.slowing:
      return const Color(0xFFC98A0B);
    case TicketAge.late:
      return const Color(0xFFC0392B);
    case TicketAge.unknown:
      return const Color(0xFF7A8699);
  }
}
