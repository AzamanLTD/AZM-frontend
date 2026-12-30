// lib/work/eat/kitchen_data.dart
// =============================================================================
// THE KITCHEN QUEUE on a staff phone (Work mode, Eat).
//
// Reads the kitchen board the business portal already uses
// (GET /business-os/restaurant/kds, rights restaurant.kitchen.view) and moves a
// ticket with the calls that exist (PATCH .../status,
// PATCH .../item-status, right restaurant.kitchen.manage).
//
// The server is the kitchen's source of truth. A button never changes what is
// on screen by itself: it shows a spinner, sends the call, then reads the board
// again and draws what the server says. A refusal or no network is said on the
// ticket in words, and the ticket stays as it was.
//
// A dish a waiter keeps back for a later course is a ticket of its own that
// waits (HELD with courseHeldAt); only the floor sends it to the kitchen.
// =============================================================================

import 'dart:async';
import 'dart:convert';

import 'package:azaman/utils/person_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/models/floor_models.dart' show FloorBranch;
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/work/eat/service_place.dart';

enum TicketAge { fresh, slowing, late, unknown }

class KitchenItem {
  const KitchenItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.status,
    this.modifiers = const [],
    this.note,
    this.station,
  });

  final String id;
  final String name;
  final int quantity;

  /// NEW, PREPARING, READY, SERVED, or CANCELLED when it ran out.
  final String status;
  final List<String> modifiers;

  /// What the guest asked for: "no pepper".
  final String? note;

  /// Which part of the kitchen makes it: GRILL, DRINKS.
  final String? station;

  /// The server writes the note as the last of what was chosen.
  static const _noteMark = 'Note:';

  bool get isOut => status == 'CANCELLED';
  bool get isDone => status == 'READY' || status == 'SERVED';

  factory KitchenItem.fromJson(Map<String, dynamic> j) => KitchenItem(
    id: _s(j['id']) ?? '',
    name: _s(j['name']) ?? 'Dish',
    quantity: (j['quantity'] is num) ? (j['quantity'] as num).toInt() : 1,
    status: (_s(j['status']) ?? 'NEW').toUpperCase(),
    modifiers: [
      for (final m in _words(j['modifiers']))
        if (!m.startsWith(_noteMark)) m,
    ],
    note: [
      for (final m in _words(j['modifiers']))
        if (m.startsWith(_noteMark)) m.substring(_noteMark.length).trim(),
    ].firstOrNull,
    station: _s(j['station']),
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
    this.readyAt,
    this.updatedAt,
    this.locationId,
    this.openTab = false,
    this.instructionWorkplace,
    this.needsInstructionReview = false,
    this.estimatedReadyAt,
    this.targetPrepMinutes,
    this.isRush = false,
    this.allergies = const [],
    this.note,
    this.station,
    this.courseHeld = false,
    this.queuedFor,
  });

  final String id;
  final int? number;

  /// PENDING, HELD, NEW, PREPARING, READY, SERVED.
  final String status;
  final List<KitchenItem> items;
  final String? table;
  final String? customer;
  final DateTime? sentAt;
  final DateTime? readyAt;
  final DateTime? updatedAt;
  final String? locationId;
  final bool openTab;
  final String? instructionWorkplace;
  final bool needsInstructionReview;
  final DateTime? estimatedReadyAt;
  final int? targetPrepMinutes;
  final bool isRush;
  final List<String> allergies;
  final String? note;
  final String? station;

  /// Kept back by a waiter, not by a paused kitchen.
  final bool courseHeld;

  /// Present only when the kitchen (not a waiter) held this ticket and the
  /// server supplied the workplace, explicit outlet and exact revision.
  final String? queuedFor;

  factory KitchenTicket.fromJson(
    Map<String, dynamic> j, {
    bool reviewedRelease = false,
    bool instructionReview = false,
  }) {
    final order = j['businessOrder'] is Map
        ? Map<String, dynamic>.from(j['businessOrder'] as Map)
        : null;
    final cust = order?['customer'] is Map
        ? Map<String, dynamic>.from(order!['customer'] as Map)
        : null;
    final target = int.tryParse(
      '${j['targetPrepMinutes'] ?? j['prepTimeMinutes']}',
    );
    final tab = j['dineInTab'];
    final sent = _d(j['sentAt']);
    final prep = j['prepTimeMinutes'];
    final updated = _d(j['updatedAt']);
    // Older servers ignore the reviewed revision and can release a course
    // just held by the waiter. Keep those queues read-only on this phone.
    final queued =
        reviewedRelease &&
        j['status'] == 'HELD' &&
        _scopeId(j['id']) &&
        _scopeId(j['businessProfileId']) &&
        j.containsKey('locationId') &&
        (j['locationId'] == null || _scopeId(j['locationId'])) &&
        j.containsKey('courseHeldAt') &&
        j['courseHeldAt'] == null &&
        updated != null &&
        updated.toUtc().toIso8601String() == j['updatedAt'] &&
        (j['dineInTabId'] == null && tab == null ||
            tab is Map &&
                tab['status'] == 'OPEN' &&
                _scopeId(tab['id']) &&
                (j['dineInTabId'] == null || j['dineInTabId'] == tab['id']));
    final supportsNotes =
        instructionReview &&
        j['needsInstructionReview'] is bool &&
        _scopeId(j['id']) &&
        _scopeId(j['businessProfileId']) &&
        j.containsKey('locationId') &&
        (j['locationId'] == null || _scopeId(j['locationId'])) &&
        j['businessOrderId'] == null &&
        order == null &&
        tab is Map &&
        tab['id'] == j['dineInTabId'] &&
        _scopeId(tab['id']) &&
        j['specialInstructions'] is String? &&
        const {'NEW', 'PREPARING'}.contains(j['status']) &&
        j['items'] is List &&
        (j['items'] as List).every(
          (i) =>
              i is Map &&
              const {'NEW', 'PREPARING', 'CANCELLED'}.contains(i['status']),
        );
    return KitchenTicket(
      needsInstructionReview: j['needsInstructionReview'] == true,
      instructionWorkplace: supportsNotes
          ? j['businessProfileId'] as String
          : null,
      id: _s(j['id']) ?? '',
      number: (j['ticketNumber'] is num)
          ? (j['ticketNumber'] as num).toInt()
          : null,
      status: (_s(j['status']) ?? 'NEW').toUpperCase(),
      table: _s(j['tableNumber']),
      customer: _s(PersonName.of(cust)) ?? _s(cust?['firstName']),
      sentAt: sent,
      readyAt: _d(j['readyAt']),
      updatedAt: updated,
      queuedFor: queued ? j['businessProfileId'] as String : null,
      locationId: _s(j['locationId']),
      openTab: tab is Map && tab['status'] == 'OPEN' && _s(tab['id']) != null,
      estimatedReadyAt: prep is int && prep > 0
          ? sent?.add(Duration(minutes: prep))
          : null,
      targetPrepMinutes: target != null && target > 0 ? target : null,
      isRush: j['isRush'] == true,
      allergies: [
        if (j['allergyAlerts'] is List)
          for (final a in j['allergyAlerts'] as List) a.toString(),
      ],
      note: _s(j['specialInstructions']),
      station: _s(j['station']),
      courseHeld: j['courseHeldAt'] != null,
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

  /// After cooking, show the wait at the pass rather than the entire prep time.
  int? minutes(DateTime now) {
    final since = status == 'READY' ? readyAt : sentAt;
    return since == null
        ? null
        : now.difference(since).inMinutes.clamp(0, 9999);
  }

  int? get cookingTarget =>
      status == 'NEW' || status == 'PREPARING' ? targetPrepMinutes : null;

  bool get canReviewInstructions =>
      instructionWorkplace != null &&
      openTab &&
      updatedAt != null &&
      items.any((item) => !item.isOut && !item.isDone) &&
      (!needsInstructionReview || note != null);

  bool get canEstimate =>
      !needsInstructionReview &&
      openTab &&
      id.isNotEmpty &&
      sentAt != null &&
      updatedAt != null &&
      (status == 'NEW' || status == 'PREPARING');

  /// Only the restaurant's actual prep target can make a ticket due.
  int? minutesOverdue(DateTime now) {
    final target = cookingTarget;
    final sent = sentAt;
    if (target == null || target <= 0 || sent == null) return null;
    final elapsed = now.difference(sent).inMinutes;
    return elapsed >= target ? elapsed - target : null;
  }

  /// Follow the restaurant's target, using the existing age colours for
  /// tickets without a target. Never label those tickets overdue.
  TicketAge age(DateTime now) {
    final m = minutes(now);
    if (m == null) return TicketAge.unknown;
    final target = cookingTarget;
    if (target != null) {
      if (m >= target) return TicketAge.late;
      return m * 2 >= target ? TicketAge.slowing : TicketAge.fresh;
    }
    if (m < 8) return TicketAge.fresh;
    if (m < 15) return TicketAge.slowing;
    return TicketAge.late;
  }

  String stationOf(KitchenItem i) => i.station ?? station ?? 'HOT';

  /// Every dish, or only those one part of the kitchen makes.
  List<KitchenItem> at(String? place) => place == null
      ? items
      : items.where((i) => stationOf(i) == place).toList();
}

bool _scopeId(Object? value) =>
    value is String && RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(value);

String? _s(Object? v) {
  final t = v?.toString().trim();
  return (t == null || t.isEmpty) ? null : t;
}

List<String> _words(Object? v) => [
  if (v is List)
    for (final one in v) one.toString(),
];

DateTime? _d(Object? v) => v == null ? null : DateTime.tryParse(v.toString());

/// How the kitchen takes orders right now.
class KitchenRules {
  const KitchenRules({
    this.waiterChecks = false,
    this.paused = false,
    this.everywhere = true,
    this.waiting = 0,
    this.branches = const [],
  });

  /// A waiter looks at what guests order from their phones first.
  final bool waiterChecks;
  final bool paused;

  /// The pause is for every branch, not only the one shown.
  final bool everywhere;

  /// Tickets a paused kitchen keeps.
  final int waiting;
  final List<FloorBranch> branches;

  factory KitchenRules.fromJson(Map<String, dynamic> body) {
    final s = body['settings'] is Map ? body['settings'] as Map : const {};
    final hold = s['hold'] is Map ? s['hold'] as Map : const {};
    return KitchenRules(
      waiterChecks: s['kitchenRouting'] == 'CONFIRM',
      paused: hold['holdActive'] == true,
      everywhere: hold['locationId'] == null || hold['businessWide'] == true,
      waiting: s['queuedCount'] is num ? (s['queuedCount'] as num).toInt() : 0,
      branches: [
        if (body['branches'] is List)
          for (final b in body['branches'] as List)
            if (b is Map && _s(b['id']) != null)
              (id: _s(b['id'])!, name: _s(b['label']) ?? 'Branch'),
      ],
    );
  }
}

class KitchenService {
  KitchenService(this._api, {String? workplaceId, this.branch})
    : _headers = workplaceHeaders(workplaceId);
  final Map<String, String>? _headers;
  final ApiClient _api;

  /// Only this branch's kitchen, or all.
  final String? branch;

  static const _base = '/business-os/restaurant/kds';

  static String _query(Map<String, String?> named) {
    final said = {
      for (final e in named.entries)
        if (e.value != null) e.key: e.value!,
    };
    return said.isEmpty ? '' : '?${Uri(queryParameters: said).query}';
  }

  Future<({List<KitchenTicket> tickets, bool includesReady})> _board([
    String? status,
  ]) async {
    final res = await _api.get(
      '$_base${_query({'status': status, 'locationId': branch})}',
      headers: _headers,
    );
    final body = jsonDecode(res.body);
    final board = body is Map ? body['board'] : null;
    final all = board is Map ? board['allOrders'] : null;
    if (all is! List || body['success'] == false) {
      throw const FormatException('The kitchen board could not be read.');
    }
    final counts = board is Map ? board['counts'] : null;
    return (
      tickets: [
        for (final row in all)
          KitchenTicket.fromJson(
            Map<String, dynamic>.from(row as Map),
            instructionReview:
                board is Map && board['instructionReview'] == true,
            reviewedRelease: board is Map && board['reviewedRelease'] == true,
          ),
      ],
      includesReady: counts is Map && counts['READY'] is int,
    );
  }

  /// Older boards omitted READY. Merge their separate queue by ticket ID.
  Future<List<KitchenTicket>> board() async {
    final active = await _board();
    // Current boards already include READY and exclude cancelled purchases.
    // Never add those purchases back by reading the unfiltered status queue.
    if (active.includesReady) return active.tickets;
    final ready = await _board('READY');
    final seen = <String>{};
    return [
      for (final t in [...ready.tickets, ...active.tickets])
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

  Future<void> instructions(KitchenTicket ticket, {String? addition}) async {
    const error = FormatException(
      'Refresh the ticket and check the instructions.',
    );
    final workplace = _headers?['x-azaman-business'];
    final acknowledging = addition == null;
    if (!ticket.canReviewInstructions ||
        ticket.needsInstructionReview != acknowledging ||
        (workplace != null && ticket.instructionWorkplace != workplace) ||
        (branch != null && branch != ticket.locationId)) {
      throw error;
    }
    final prior = ticket.note?.trim() ?? '';
    if (addition != null &&
        (addition.trim().isEmpty ||
            RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]').hasMatch(addition))) {
      throw error;
    }
    final expected = [
      if (prior.isNotEmpty) prior,
      if (addition != null) addition.trim(),
    ].join('\n');
    if (expected.isEmpty || expected.length > 500) throw error;
    final suffix = acknowledging ? '/acknowledge' : '';
    final response = await _api.patch(
      '$_base/${Uri.encodeComponent(ticket.id)}/instructions$suffix',
      headers: _headers,
      body: {
        'locationId': ticket.locationId,
        'expectedUpdatedAt': ticket.updatedAt!.toUtc().toIso8601String(),
        if (addition != null) 'note': addition.trim(),
      },
    );
    final body = jsonDecode(response.body);
    final saved = body is Map ? body['order'] : null;
    if (saved is! Map ||
        body['success'] != true ||
        saved['id'] != ticket.id ||
        saved['specialInstructions'] != expected ||
        saved['needsInstructionReview'] != !acknowledging) {
      throw error;
    }
    final stamp = _d(saved['updatedAt']);
    if (stamp == null ||
        stamp.toUtc().toIso8601String() != saved['updatedAt'] ||
        !stamp.isAfter(ticket.updatedAt!)) {
      throw error;
    }
  }

  Future<void> reviseEstimate(KitchenTicket ticket, int minutes) async {
    if (!ticket.canEstimate || minutes < 1 || minutes > 180) {
      throw const FormatException('Check the ticket and estimate.');
    }
    final res = await _api.patch(
      '$_base/${Uri.encodeComponent(ticket.id)}/estimate',
      headers: _headers,
      body: {
        'locationId': ticket.locationId,
        'expectedUpdatedAt': ticket.updatedAt!.toUtc().toIso8601String(),
        'minutesFromNow': minutes,
      },
    );
    final body = jsonDecode(res.body);
    final order = body is Map ? body['order'] : null;
    if (order is! Map || body['success'] != true || order['id'] != ticket.id) {
      throw const FormatException('The estimate could not be confirmed.');
    }
  }

  // A stale serve tap may never advance another stage of cooking.
  Future<void> serve(String id) => setStatus(id, 'SERVED');

  Future<void> setItem(String id, String itemId, String status) async {
    await _api.patch(
      '$_base/$id/item-status',
      headers: _headers,
      body: {'itemId': itemId, 'status': status},
    );
  }

  /// There is no more of it: it leaves this ticket and the menu.
  Future<void> ranOut(String id, String itemId) async {
    await _api.post(
      '$_base/$id/items/$itemId/out',
      const {},
      headers: _headers,
    );
  }

  static const _kitchen = '/business-os/restaurant/kitchen';

  bool canRelease(KitchenTicket ticket) {
    final workplace = _headers?['x-azaman-business'];
    return ticket.status == 'HELD' &&
        !ticket.courseHeld &&
        _scopeId(ticket.id) &&
        _scopeId(ticket.queuedFor) &&
        ticket.updatedAt != null &&
        (ticket.locationId == null || _scopeId(ticket.locationId)) &&
        (workplace == null || ticket.queuedFor == workplace) &&
        (branch == null || ticket.locationId == branch);
  }

  /// Older servers may release the whole queue for an empty list. Always
  /// name one ticket and require the server to identify that same ticket.
  Future<void> releaseQueued(KitchenTicket ticket) async {
    if (!canRelease(ticket)) {
      throw const FormatException('Review the queued ticket again.');
    }
    final response = await _api.post('$_kitchen/release', {
      'orderIds': [ticket.id],
      'locationId': ticket.locationId,
      'expectedUpdatedAt': ticket.updatedAt!.toUtc().toIso8601String(),
    }, headers: workplaceHeaders(ticket.queuedFor));
    final body = jsonDecode(response.body);
    final rows = body is Map ? body['released'] : null;
    final row = rows is List && rows.length == 1 ? rows.single : null;
    if (response.statusCode != 200 ||
        body is! Map ||
        body['success'] != true ||
        body['skipped'] != 0 ||
        row is! Map ||
        row['id'] != ticket.id ||
        row['businessProfileId'] != ticket.queuedFor ||
        !row.containsKey('locationId') ||
        row['locationId'] != ticket.locationId ||
        row['status'] != 'NEW' ||
        !row.containsKey('courseHeldAt') ||
        row['courseHeldAt'] != null) {
      throw const FormatException('The kitchen did not confirm release.');
    }
  }

  Future<KitchenRules> rules() async {
    final res = await _api.get(
      '$_kitchen/settings${_query({'locationId': branch})}',
      headers: _headers,
    );
    final body = jsonDecode(res.body);
    if (body is! Map || body['settings'] is! Map) {
      throw const FormatException('The kitchen settings could not be read.');
    }
    return KitchenRules.fromJson(Map<String, dynamic>.from(body));
  }

  /// restaurant.kitchen.manage. Starting again lets every waiting ticket in.
  Future<void> pause(bool on, {bool everywhere = false}) async {
    await _api.post('$_kitchen/hold', {
      'on': on,
      if (branch != null && !everywhere) 'locationId': branch,
      if (!on) 'releaseQueued': true,
    }, headers: _headers);
  }

  /// settings.manage.
  Future<void> waiterChecks(bool on) async {
    await _api.put('$_kitchen/settings', {
      'kitchenRouting': on ? 'CONFIRM' : 'AUTO',
    }, headers: _headers);
  }
}

final kitchenServiceProvider = Provider<KitchenService>((ref) {
  // Two staff accounts can work in the same restaurant and branch.
  ref.watch(authProvider.select((auth) => auth.user?.id));
  return KitchenService(
    ref.watch(apiClientProvider),
    workplaceId: ref.watch(serviceBusinessProvider),
    branch: ref.watch(serviceBranchProvider),
  );
});

/// Read again after every change; an error on an older server.
final kitchenRulesProvider = FutureProvider.autoDispose<KitchenRules>(
  (ref) => ref.watch(kitchenServiceProvider).rules(),
);

class KitchenBoardState {
  const KitchenBoardState({
    this.tickets = const AsyncValue.loading(),
    this.busy = const {},
    this.problems = const {},
    this.readAt,
    this.stale = false,
  });

  final AsyncValue<List<KitchenTicket>> tickets;

  /// Ticket ids with a call in flight.
  final Set<String> busy;

  /// Ticket id -> what went wrong, in words.
  final Map<String, String> problems;
  final DateTime? readAt;
  final bool stale;

  KitchenBoardState copyWith({
    AsyncValue<List<KitchenTicket>>? tickets,
    Set<String>? busy,
    Map<String, String>? problems,
    DateTime? readAt,
    bool? stale,
  }) => KitchenBoardState(
    tickets: tickets ?? this.tickets,
    busy: busy ?? this.busy,
    problems: problems ?? this.problems,
    readAt: readAt ?? this.readAt,
    stale: stale ?? this.stale,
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

  /// The same ticket stays here when cooking starts. Each station sees it
  /// only while that station still has a dish to make.
  List<KitchenTicket> dueForPrep(DateTime now, {String? place}) {
    final due = <({KitchenTicket ticket, int overdue})>[];
    for (final ticket in tickets.valueOrNull ?? const <KitchenTicket>[]) {
      final overdue = ticket.minutesOverdue(now);
      if (overdue == null) continue;
      if (!ticket.at(place).any((item) => !item.isDone && !item.isOut)) {
        continue;
      }
      due.add((ticket: ticket, overdue: overdue));
    }
    due.sort((a, b) {
      if (a.ticket.isRush != b.ticket.isRush) return a.ticket.isRush ? -1 : 1;
      final delay = b.overdue.compareTo(a.overdue);
      if (delay != 0) return delay;
      return a.ticket.sentAt!.compareTo(b.ticket.sentAt!);
    });
    return [for (final entry in due) entry.ticket];
  }
}

String kitchenErrorText(Object e) {
  if (e is ApiException) {
    final m = e.message.trim();
    return m.isEmpty ? 'The kitchen refused that.' : m;
  }
  return 'No confirmation. Refresh the kitchen before trying again.';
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
  int _readId = 0;
  int _access = 0;

  Future<void> refresh() async {
    if (!mounted || _reading) return;
    final read = ++_readId;
    _reading = true;
    try {
      final list = await _service.board();
      if (mounted && read == _readId) {
        state = state.copyWith(
          tickets: AsyncValue.data(list),
          readAt: DateTime.now(),
          stale: false,
        );
      }
    } catch (e, st) {
      if (!mounted || read != _readId) return;
      // An outage can keep the last good board. A denied read cannot.
      if (_denied(e)) {
        _forget(e, st);
      } else if (!state.tickets.hasValue) {
        state = state.copyWith(tickets: AsyncValue.error(e, st));
      } else {
        state = state.copyWith(stale: true);
      }
    } finally {
      if (read == _readId) _reading = false;
    }
  }

  bool _denied(Object e) =>
      e is ApiException && const {401, 403, 410}.contains(e.statusCode);

  void _forget(Object e, StackTrace st) {
    _access++;
    _readId++;
    _reading = false;
    state = KitchenBoardState(tickets: AsyncValue.error(e, st));
  }

  Future<void> _act(
    String id,
    Future<void> Function() call, {
    bool rereadOnError = false,
    KitchenTicket? reviewing,
  }) async {
    if (!mounted || !state.tickets.hasValue || state.busy.contains(id)) return;
    // A dish sheet may still be open when another cook updates the ticket.
    final current = state.tickets.requireValue
        .where((t) => t.id == id)
        .firstOrNull;
    if (current == null) return;
    if (reviewing != null) {
      if (current.updatedAt != reviewing.updatedAt ||
          current.instructionWorkplace != reviewing.instructionWorkplace ||
          current.locationId != reviewing.locationId ||
          current.needsInstructionReview != reviewing.needsInstructionReview ||
          current.note != reviewing.note ||
          !current.canReviewInstructions) {
        state = state.copyWith(
          problems: {
            ...state.problems,
            id: 'This ticket changed. Check the latest instructions.',
          },
        );
        return;
      }
    } else if (current.needsInstructionReview) {
      return;
    }
    final access = _access;
    state = state.copyWith(
      busy: {...state.busy, id},
      problems: {...state.problems}..remove(id),
    );
    try {
      await call();
      if (!mounted || access != _access) return;
      _reading = false;
      await refresh();
    } catch (e, st) {
      if (!mounted || access != _access) return;
      if (_denied(e)) {
        _forget(e, st);
        return;
      }
      state = state.copyWith(
        problems: {...state.problems, id: kitchenErrorText(e)},
      );
      if (rereadOnError || (e is ApiException && e.statusCode == 409)) {
        _reading = false;
        await refresh();
      }
    } finally {
      if (mounted && access == _access) {
        state = state.copyWith(busy: {...state.busy}..remove(id));
      }
    }
  }

  bool canRelease(KitchenTicket ticket) =>
      mounted &&
      !state.stale &&
      _service.canRelease(ticket) &&
      state.tickets.valueOrNull?.contains(ticket) == true;

  Future<void> releaseQueued(KitchenTicket ticket) async {
    if (!canRelease(ticket)) return;
    await _act(
      ticket.id,
      () => _service.releaseQueued(ticket),
      rereadOnError: true,
    );
  }

  Future<void> start(KitchenTicket t) =>
      _act(t.id, () => _service.setStatus(t.id, 'PREPARING'));

  Future<void> instructions(KitchenTicket ticket, {String? addition}) async {
    if (!mounted || state.stale || !ticket.canReviewInstructions) return;
    await _act(
      ticket.id,
      () => _service.instructions(ticket, addition: addition),
      rereadOnError: true,
      reviewing: ticket,
    );
  }

  Future<void> reviseEstimate(KitchenTicket ticket, int minutes) async {
    if (!mounted || state.stale || !ticket.canEstimate) return;
    await _act(ticket.id, () => _service.reviseEstimate(ticket, minutes));
  }

  /// The whole ticket, or only what one part of the kitchen makes.
  Future<void> ready(KitchenTicket t, {String? place}) => _act(t.id, () async {
    if (place == null) return _service.setStatus(t.id, 'READY');
    final access = _access;
    for (final i in t.at(place)) {
      if (!mounted || access != _access) return;
      await _oneReady(t.id, i);
    }
  });
  Future<void> served(KitchenTicket t) =>
      _act(t.id, () => _service.serve(t.id));

  Future<void> itemReady(KitchenTicket t, KitchenItem i) =>
      _act(t.id, () => _oneReady(t.id, i));
  Future<void> ranOut(KitchenTicket t, KitchenItem i) =>
      _act(t.id, () => _service.ranOut(t.id, i.id));

  /// The server moves a dish one step at a time.
  Future<void> _oneReady(String id, KitchenItem i) async {
    if (i.isDone || i.isOut) return;
    if (i.status == 'NEW') {
      final access = _access;
      await _service.setItem(id, i.id, 'PREPARING');
      if (!mounted || access != _access) return;
    }
    await _service.setItem(id, i.id, 'READY');
  }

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
