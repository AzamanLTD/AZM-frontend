// =============================================================================
// AZAMAN — DEMO: EAT (the kitchen and the floor, one restaurant)
//
// The demo restaurant keeps ONE set of tickets and tables for the session, so
// the two phones agree: a dish the kitchen marks ready shows "Serve now" on
// the waiter's table, serving it clears the ticket, and a dish the waiter keeps
// back leaves the kitchen's work until it is sent again.
//
// Existing server routes answered here (shapes as AZM-backend sends them):
//
//   GET   /business-os/restaurant/kds[?status=READY]   the kitchen board
//   PATCH /business-os/restaurant/kds/:id/status       start / ready
//   POST  /business-os/restaurant/kds/:id/bump         ready -> served
//   PATCH /business-os/restaurant/kds/:id/item-status  one dish
//   GET   /dine-in/floor, /dine-in/floor/tabs/:id      the waiter's tables
//   POST  /dine-in/floor/tabs                          seat a party
//   POST  /dine-in/floor/tabs/:id/served               serve what is ready
//   POST  /dine-in/floor/tabs/:id/lines/:lineId/hold   keep a dish back
//   POST  /dine-in/floor/tabs/:id/lines/:lineId/fire   send it now
//   GET   /business-os/restaurant/kitchen/settings     how orders come in
//   *     /dine-in/bookings/business..., /business-os/restaurant/waitlist...
//                                                      bookings and the queue
//
// A held dish stands on the board as a ticket of its own (status HELD).
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

class _It {
  _It(this.id, this.name, this.qty, this.status, {this.mods = const []});
  final String id;
  final String name;
  final int qty;
  String status;
  final List<String> mods;
  DateTime? heldAt;
}

class _Tk {
  _Tk(
    this.id,
    this.no,
    this.status,
    this.minutesAgo,
    this.items, {
    this.table,
    this.customer,
  }) : sentAt = DateTime.now().subtract(Duration(minutes: minutesAgo));
  final String id;
  final int no;
  final String? table;
  final String? customer;
  String status;
  final int minutesAgo;
  final DateTime sentAt;
  DateTime? readyAt;
  final List<_It> items;
}

class _Ln {
  _Ln(this.id, this.itemId, this.price);
  final String id;
  final String itemId;
  final double price;
}

class _Tb {
  _Tb(this.id, this.label, this.seats, {this.mine = true, this.waiter});
  final String id;
  final String label;
  final int seats;
  bool mine;
  String? waiter;
  String? tabId;
  int guests = 0;
  String? guest;
  DateTime? openedAt;
  bool billAsked = false;
  List<_Ln> lines = [];
}

class _Eat {
  final tickets = <_Tk>[];
  final tables = <_Tb>[];
  int nextTicket = 415;
  int nextLine = 100;

  _It? item(String id) {
    for (final t in tickets) {
      for (final i in t.items) {
        if (i.id == id) return i;
      }
    }
    return null;
  }

  _Tk? ticketOf(String itemId) {
    for (final t in tickets) {
      if (t.items.any((i) => i.id == itemId)) return t;
    }
    return null;
  }
}

_Eat _model(DemoState s) {
  final b = s.bucket('eat');
  final existing = b['model'];
  if (existing is _Eat) return existing;
  final m = _Eat();

  _Tb table(String id, String label, int seats, {bool mine = true, String? w}) {
    final t = _Tb(
      id,
      label,
      seats,
      mine: mine,
      waiter: w ?? (mine ? 'kofi' : null),
    );
    m.tables.add(t);
    return t;
  }

  void sit(_Tb t, int guests, int minutesAgo, [String? guest]) {
    t.tabId = 'tab-${t.id}';
    t.guests = guests;
    t.guest = guest;
    t.openedAt = DateTime.now().subtract(Duration(minutes: minutesAgo));
  }

  void line(_Tb t, _It i, double price) =>
      t.lines.add(_Ln('l-${i.id}', i.id, price));

  // Tickets: New 2, Cooking 3, Ready 1, as in the approved mock.
  final i1 = _It('i1', 'Jollof and chicken', 2, 'READY');
  final i2 = _It('i2', 'Banku and tilapia', 1, 'READY');
  final i3 = _It('i3', 'Fufu light soup', 1, 'PREPARING');
  final t409 = _Tk('k409', 409, 'PREPARING', 19, [
    i1,
    i2,
    i3,
  ], table: 'Table 4');
  final i4 = _It('i4', 'Waakye plate', 3, 'PREPARING');
  final i5 = _It('i5', 'Sobolo', 1, 'PREPARING');
  final t411 = _Tk('k411', 411, 'PREPARING', 9, [i4, i5], customer: 'Yaw');
  final i6 = _It('i6', 'Kelewele', 1, 'NEW');
  final i7 = _It('i7', 'Red red', 2, 'NEW', mods: ['EXTRA PLANTAIN']);
  final t412 = _Tk('k412', 412, 'NEW', 2, [i6, i7], table: 'Table 7');
  final i8 = _It('i8', 'Light soup and fufu', 1, 'PREPARING');
  final t413 = _Tk('k413', 413, 'PREPARING', 6, [i8], table: 'Table 8');
  final i9 = _It('i9', 'Banku and okro stew', 2, 'NEW');
  final t414 = _Tk('k414', 414, 'NEW', 1, [i9], table: 'Table 9');
  final i10 = _It('i10', 'Jollof rice', 2, 'READY');
  final t410 = _Tk('k410', 410, 'READY', 4, [i10], customer: 'Efua');
  final i11 = _It('i11', 'Fried rice and chicken', 1, 'HELD')
    ..heldAt = DateTime.now().subtract(const Duration(minutes: 11));
  final i12 = _It('i12', 'Starter salad', 1, 'SERVED');
  final t408 = _Tk('k408', 408, 'SERVED', 22, [i11, i12], table: 'Table 5');
  final i13 = _It('i13', 'Grilled tilapia', 2, 'SERVED');
  final t407 = _Tk('k407', 407, 'SERVED', 40, [i13], table: 'Table 6');
  m.tickets.addAll([t409, t411, t412, t413, t414, t410, t408, t407]);

  final t1 = table('t1', 'Table 1', 2);
  final t2 = table('t2', 'Table 2', 4)..mine = true;
  final t3 = table('t3', 'Table 3', 2);
  final t4 = table('t4', 'Table 4', 4);
  final t5 = table('t5', 'Table 5', 4);
  final t6 = table('t6', 'Table 6', 6);
  final t7 = table('t7', 'Table 7', 4);
  final t8 = table('t8', 'Table 8', 4, mine: false, w: 'fiifi');
  final t9 = table('t9', 'Table 9', 6, mine: false, w: 'fiifi');
  // Free tables have no tab: 1 and 3.
  t1.waiter = null;
  t3.waiter = null;
  sit(t2, 3, 4, 'Ama party');
  t2.waiter = 'kofi';
  sit(t4, 3, 47, 'ama.k');
  line(t4, i1, 120);
  line(t4, i2, 38);
  line(t4, i3, 28);
  sit(t5, 4, 30);
  line(t5, i11, 52);
  line(t5, i12, 18);
  sit(t6, 2, 70);
  line(t6, i13, 120);
  t6.billAsked = true;
  sit(t7, 3, 5);
  line(t7, i6, 20);
  line(t7, i7, 66);
  sit(t8, 2, 9);
  line(t8, i8, 70);
  sit(t9, 3, 2);
  line(t9, i9, 80);

  b['model'] = m;
  return m;
}

// ── Wire shapes ─────────────────────────────────────────────────────────────

// A held dish still reads SENT to the bill; the hold itself is heldAt.
String _floorState(_It i) {
  switch (i.status) {
    case 'NEW':
    case 'HELD':
      return 'SENT';
    default:
      return i.status;
  }
}

String _ghs(double v) => v.toStringAsFixed(2);

double _total(_Eat m, _Tb t) => t.lines.fold(0.0, (n, l) => n + l.price);

Map<String, dynamic> _tableJson(_Eat m, _Tb t) {
  final ready = <Map<String, dynamic>>[];
  for (final l in t.lines) {
    final i = m.item(l.itemId)!;
    if (i.status == 'READY') {
      ready.add({
        'orderId': m.ticketOf(i.id)!.id,
        'itemId': i.id,
        'tabItemId': l.id,
        'name': i.name,
        'quantity': i.qty,
      });
    }
  }
  final inKitchen = {
    for (final l in t.lines)
      if (const {'NEW', 'PREPARING'}.contains(m.item(l.itemId)!.status))
        m.ticketOf(l.itemId)!.id,
  }.length;
  return {
    'tabId': t.tabId,
    'status': 'OPEN',
    'table': {'id': t.id, 'label': t.label},
    if (t.guest != null) 'guestLabel': t.guest,
    'walkIn': true,
    'guestCount': t.guests,
    'openedAt': t.openedAt?.toIso8601String(),
    'openedVia': 'WAITER',
    if (t.billAsked)
      'billRequestedAt': DateTime.now()
          .subtract(const Duration(minutes: 3))
          .toIso8601String(),
    'totalGhs': _ghs(_total(m, t)),
    'mine': t.mine,
    if (t.waiter != null)
      'waiter': {
        'id': t.mine ? 1 : 2,
        'username': t.waiter,
        'role': t.mine ? 'MANAGER' : 'WAITER',
      },
    'lines': [
      for (final l in t.lines)
        () {
          final i = m.item(l.itemId)!;
          return {
            'tabItemId': l.id,
            'name': i.name,
            'quantity': i.qty,
            'kitchenState': _floorState(i),
            'lineTotalGhs': _ghs(l.price),
            if (i.heldAt != null) 'heldAt': i.heldAt!.toIso8601String(),
          };
        }(),
    ],
    'tickets': const [],
    'readyItems': ready,
    'counts': {'awaitingConfirmation': 0, 'inKitchen': inKitchen},
  };
}

Map<String, dynamic> _floorJson(_Eat m) => {
  'floor': {
    'me': {'userId': 1},
    'canAssign': true,
    'tables': [
      for (final t in m.tables)
        if (t.tabId != null) _tableJson(m, t),
    ],
    'freeTables': [
      for (final t in m.tables)
        if (t.tabId == null) {'id': t.id, 'label': t.label, 'seats': t.seats},
    ],
    'waiters': [
      {'id': 1, 'username': 'kofi', 'role': 'MANAGER'},
      {'id': 2, 'username': 'fiifi', 'role': 'WAITER'},
    ],
  },
};

/// Everything of a ticket that is not held, or one held dish by itself.
Map<String, dynamic> _ticketJson(_Tk t, {_It? held}) => {
  'id': held == null ? t.id : '${t.id}-${held.id}',
  'ticketNumber': t.no,
  if (t.table != null) 'tableNumber': t.table,
  'serverName': 'Kofi',
  'status': held == null ? t.status : 'HELD',
  if (held != null) 'courseHeldAt': held.heldAt?.toIso8601String(),
  'sentAt': t.sentAt.toIso8601String(),
  if (t.readyAt != null) 'readyAt': t.readyAt!.toIso8601String(),
  'isRush': false,
  'allergyAlerts': const <String>[],
  if (t.customer != null)
    'businessOrder': {
      'customer': {'username': t.customer},
    },
  'items': [
    for (final i in t.items)
      if (held == null ? i.status != 'HELD' : i == held)
        {
          'id': i.id,
          'name': i.name,
          'quantity': i.qty,
          'modifiers': i.mods,
          'status': i.status,
        },
  ],
};

/// What a waiter still owes at the end of a shift, read from the live tables.
List<String> eatOpenItems(DemoState s) {
  final m = _model(s);
  final out = <String>[];
  for (final t in m.tables.where((t) => t.mine && t.tabId != null)) {
    final ready = t.lines
        .where((l) => m.item(l.itemId)!.status == 'READY')
        .fold<int>(0, (n, l) => n + m.item(l.itemId)!.qty);
    if (ready > 0) {
      out.add(
        '${t.label}: $ready dish${ready == 1 ? '' : 'es'} ready, not served',
      );
    }
    if (t.billAsked) {
      out.add('${t.label}: bill GH₵ ${_ghs(_total(m, t))} not paid');
    }
  }
  return out;
}

// ── Handler ─────────────────────────────────────────────────────────────────

DemoReply? eatHandler(DemoCall call) {
  final path = call.path;
  final isKds = path.startsWith('/business-os/restaurant/kds');
  final isFloor = path.startsWith('/dine-in/floor');
  final s = DemoState.instance;
  if (path == '/business-os/restaurant/kitchen/settings' && s.workMode) {
    return const DemoReply.ok({
      'success': true,
      'settings': {
        'kitchenRouting': 'AUTO',
        'hold': {'holdActive': false},
        'queuedCount': 0,
      },
      'branches': <Object>[],
    });
  }
  if (!isKds && !isFloor) return null;
  if (!s.workMode) return null;
  final m = _model(s);

  // ── Kitchen ──
  if (isKds) {
    if (call.method == 'GET' && path == '/business-os/restaurant/kds') {
      final want = call.query['status'];
      final list = m.tickets
          .where(
            (t) => want != null
                ? t.status == want
                : t.status == 'NEW' || t.status == 'PREPARING',
          )
          .toList();
      return DemoReply.ok({
        'success': true,
        'board': {
          'allOrders': [
            for (final t in list)
              if (t.items.any((i) => i.status != 'HELD')) _ticketJson(t),
            if (want == null)
              for (final t in m.tickets)
                for (final i in t.items)
                  if (i.status == 'HELD') _ticketJson(t, held: i),
          ],
          'totalActive': list.length,
        },
      });
    }
    final m1 = RegExp(
      r'^/business-os/restaurant/kds/([^/]+)/(status|bump|item-status)$',
    ).firstMatch(path);
    if (m1 == null) return null;
    final tk = m.tickets.where((t) => t.id == m1.group(1)).firstOrNull;
    if (tk == null) {
      return DemoReply.error(404, 'Ticket not found.', code: 'NOT_FOUND');
    }
    switch (m1.group(2)) {
      case 'status':
        final to = call.body['status']?.toString();
        const flow = ['NEW', 'PREPARING', 'READY', 'SERVED'];
        final current = flow.indexOf(tk.status);
        if (current < 0 ||
            (tk.status != to &&
                (current + 1 >= flow.length || flow[current + 1] != to))) {
          return DemoReply.error(
            409,
            'Check this ticket again.',
            code: 'BAD_STATUS',
          );
        }
        if (to == 'SERVED') {
          tk.status = 'SERVED';
          for (final i in tk.items.where((i) => i.status == 'READY')) {
            i.status = 'SERVED';
          }
        } else if (to == 'PREPARING') {
          tk.status = 'PREPARING';
          for (final i in tk.items.where((i) => i.status == 'NEW')) {
            i.status = 'PREPARING';
          }
        } else if (to == 'READY') {
          tk.status = 'READY';
          tk.readyAt ??= DateTime.now();
          for (final i in tk.items.where(
            (i) => i.status == 'NEW' || i.status == 'PREPARING',
          )) {
            i.status = 'READY';
          }
        } else {
          return DemoReply.error(400, 'Unknown status.', code: 'BAD_STATUS');
        }
      case 'bump':
        if (tk.status != 'READY') {
          return DemoReply.error(409, 'Not ready yet.', code: 'NOT_READY');
        }
        tk.status = 'SERVED';
        for (final i in tk.items.where((i) => i.status == 'READY')) {
          i.status = 'SERVED';
        }
      case 'item-status':
        final it = tk.items
            .where((i) => i.id == call.body['itemId']?.toString())
            .firstOrNull;
        if (it == null) {
          return DemoReply.error(404, 'Dish not found.', code: 'NOT_FOUND');
        }
        final to = call.body['status']?.toString();
        if (to == 'PREPARING' || to == 'READY') {
          it.status = to!;
          if (tk.items.every(
            (i) => const {'READY', 'SERVED', 'HELD'}.contains(i.status),
          )) {
            tk.status = 'READY';
            tk.readyAt ??= DateTime.now();
          } else if (tk.status == 'NEW') {
            tk.status = 'PREPARING';
          }
        } else {
          return DemoReply.error(400, 'Unknown status.', code: 'BAD_STATUS');
        }
    }
    s.poke();
    return DemoReply.ok({'success': true, 'order': _ticketJson(tk)});
  }

  // ── Floor ──
  if (call.method == 'GET' && path == '/dine-in/floor') {
    return DemoReply.ok({'success': true, ..._floorJson(m)});
  }
  if (call.method == 'GET' && path == '/dine-in/floor/menu') {
    return null; // the shared menu answer in work_handlers
  }
  if (call.method == 'POST' && path == '/dine-in/floor/tabs') {
    final t = m.tables
        .where((t) => t.id == call.body['tableId']?.toString())
        .firstOrNull;
    if (t == null) {
      return DemoReply.error(404, 'Table not found.', code: 'NOT_FOUND');
    }
    if (t.tabId != null) {
      return DemoReply.error(409, 'Table already seated.', code: 'TABLE_TAKEN');
    }
    t.tabId = 'tab-${t.id}';
    t.guests = (call.body['partySize'] as num?)?.toInt() ?? 1;
    t.guest = call.body['guestLabel']?.toString();
    t.openedAt = DateTime.now();
    t.mine = true;
    t.waiter = 'kofi';
    s.poke();
    return DemoReply.created({'success': true, 'table': _tableJson(m, t)});
  }
  final mt = RegExp(
    r'^/dine-in/floor/tabs/([^/]+)(?:/(served)|/lines/([^/]+)/(hold|fire))?$',
  ).firstMatch(path);
  if (mt == null) return null;
  final tb = m.tables.where((t) => t.tabId == mt.group(1)).firstOrNull;
  if (tb == null) {
    return DemoReply.error(404, 'Table not found.', code: 'NOT_FOUND');
  }
  if (call.method == 'GET') {
    return DemoReply.ok({'success': true, 'table': _tableJson(m, tb)});
  }
  if (call.method != 'POST') return null;
  if (!tb.mine) {
    return DemoReply.error(
      403,
      'That is not your table.',
      code: 'NOT_YOUR_TABLE',
    );
  }
  if (mt.group(2) == 'served') {
    final reviewed = call.body['items'];
    var any = false;
    for (final l in tb.lines) {
      final i = m.item(l.itemId)!;
      if (reviewed != null &&
          (reviewed is! List ||
              !reviewed.any(
                (ref) =>
                    ref is Map &&
                    ref['itemId'] == i.id &&
                    ref['orderId'] == m.ticketOf(i.id)?.id,
              ))) {
        continue;
      }
      if (i.status == 'READY') {
        i.status = 'SERVED';
        any = true;
        final tk = m.ticketOf(i.id)!;
        if (tk.items.every((x) => x.status == 'SERVED')) tk.status = 'SERVED';
      }
    }
    if (!any) {
      return DemoReply.error(409, 'Nothing is ready.', code: 'NOTHING_READY');
    }
    s.poke();
    return DemoReply.ok({'success': true, 'table': _tableJson(m, tb)});
  }
  final line = tb.lines.where((l) => l.id == mt.group(3)).firstOrNull;
  if (line == null) {
    return DemoReply.error(404, 'Dish not found.', code: 'NOT_FOUND');
  }
  final it = m.item(line.itemId)!;
  final tk = m.ticketOf(it.id)!;
  if (mt.group(4) == 'hold') {
    if (it.status != 'NEW') {
      return DemoReply.error(
        409,
        'The kitchen has started on it already.',
        code: 'COOKING',
      );
    }
    it.status = 'HELD';
    it.heldAt = DateTime.now();
  } else {
    it.status = 'NEW';
    it.heldAt = null;
    if (tk.status == 'SERVED' || tk.status == 'READY') tk.status = 'NEW';
  }
  s.poke();
  return DemoReply.ok({'success': true, 'table': _tableJson(m, tb)});
}
