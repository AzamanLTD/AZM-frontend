// =============================================================================
// AZAMAN — DEMO: BOOKING A TABLE AND THE WAITLIST
//
//   GET  /dine-in/bookings/slots?bizId&date&partySize   the day's times
//   POST /dine-in/bookings                              book one
//   GET  /dine-in/bookings/me                           the member's bookings
//   POST /dine-in/bookings/:id/cancel
//   POST /dine-in/bookings/waitlist | GET .../waitlist/me | POST .../:id/leave
//
// Six tables (two for two, two for four, one for six, one for eight), open
// 12:00 to 21:30 in half-hour steps, 90 minutes a booking. Some evenings are
// already full so the "that time is gone" and waitlist paths can be tried. The
// waitlist moves up by itself and calls the party after a minute.
// =============================================================================

import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

const List<int> _tables = [2, 2, 4, 4, 6, 8];
const int _minutes = 90;

String? _nameOf(String bizId) {
  try {
    final b = DemoMarketplaceSeed.getBusinessByBizId(bizId)['business'] as Map;
    return '${b['businessName']}';
  } catch (_) {
    return null;
  }
}

class DemoTableBooking {
  DemoTableBooking(
    this.id,
    this.ref,
    this.bizId,
    this.table,
    this.party,
    this.startsAt,
    this.note,
  );
  final String id;
  final String ref;
  final String bizId;
  final int table;
  final int party;
  final DateTime startsAt;
  final String? note;
  String status = 'BOOKED';

  DateTime get endsAt => startsAt.add(const Duration(minutes: _minutes));

  Map<String, dynamic> toJson() => {
    'id': id,
    'ref': ref,
    'status': status,
    'partySize': party,
    'startsAt': startsAt.toIso8601String(),
    'endsAt': endsAt.toIso8601String(),
    'note': note,
    'businessProfileId': bizId,
    'business': {'id': bizId, 'name': _nameOf(bizId)},
    'table': {'label': 'Table ${table + 1}'},
  };
}

class DemoWaitEntry {
  DemoWaitEntry(this.id, this.bizId, this.party) : joined = DateTime.now();
  final String id;
  final String bizId;
  final int party;
  final DateTime joined;
  bool left = false;

  Map<String, dynamic> toJson() {
    final s = DateTime.now().difference(joined).inSeconds;
    final called = s >= 60;
    return {
      'id': id,
      'status': left ? 'LEFT' : 'WAITING',
      'partySize': party,
      'business': {'id': bizId, 'name': _nameOf(bizId)},
      'position': called ? 1 : (3 - s ~/ 25).clamp(1, 3),
      'quotedWaitMinutes': called ? 0 : 25,
      if (called && !left)
        'notifiedAt': joined
            .add(const Duration(seconds: 60))
            .toUtc()
            .toIso8601String(),
    };
  }
}

class DemoTables {
  DemoTables._();
  final List<DemoTableBooking> bookings = [];
  final List<DemoWaitEntry> waits = [];

  static DemoTables get current {
    final b = DemoState.instance.bucket('tables');
    return (b['tables'] ??= DemoTables._()) as DemoTables;
  }

  /// A table that seats [party] and is free for the window, or null. Evenings
  /// from 19:00 to 20:30 are pre-filled for the big tables so a party of five
  /// or more meets a full room on some days.
  int? freeTable(String bizId, DateTime start, int party) {
    final hour = start.hour + start.minute / 60;
    final end = start.add(const Duration(minutes: _minutes));
    for (var t = 0; t < _tables.length; t++) {
      if (_tables[t] < party) continue;
      if (_tables[t] >= 6 && hour >= 19 && hour <= 20.5 && start.day.isEven) {
        continue;
      }
      final clash = bookings.any(
        (b) =>
            b.bizId == bizId &&
            b.table == t &&
            b.status == 'BOOKED' &&
            start.isBefore(b.endsAt) &&
            end.isAfter(b.startsAt),
      );
      if (!clash) return t;
    }
    return null;
  }
}

DemoReply? tableHandler(DemoCall call) {
  final path = call.path;
  final m = call.method;
  final t = DemoTables.current;

  if (m == 'GET' && path == '/dine-in/bookings/slots') {
    final q = call.query;
    final bizId = q['bizId'] ?? '';
    if (_nameOf(bizId) == null) return null;
    final day = DateTime.tryParse(q['date'] ?? '');
    final party = int.tryParse(q['partySize'] ?? '2') ?? 2;
    if (day == null) {
      return DemoReply.error(400, 'Pick a day.', code: 'INVALID_DATE');
    }
    final slots = <Map<String, dynamic>>[];
    final soon = DateTime.now().toUtc().add(const Duration(minutes: 45));
    for (var h = 12 * 2; h <= 21 * 2 + 1; h++) {
      final start = DateTime.utc(
        day.year,
        day.month,
        day.day,
        h ~/ 2,
        (h % 2) * 30,
      );
      final free =
          party <= 8 &&
          start.isAfter(soon) &&
          t.freeTable(bizId, start, party) != null;
      slots.add({
        'startsAt': start.toIso8601String(),
        'endsAt': start
            .add(const Duration(minutes: _minutes))
            .toIso8601String(),
        'available': free,
      });
    }
    return DemoReply.ok({
      'success': true,
      'date': q['date'],
      'partySize': party,
      'bookingMinutes': _minutes,
      'largestTable': 8,
      'tooLarge': party > 8,
      'defaultHours': false,
      'slots': slots,
    });
  }

  if (m == 'POST' && path == '/dine-in/bookings') {
    final bizId = '${call.body['bizId']}';
    if (_nameOf(bizId) == null) return null;
    final start = DateTime.tryParse('${call.body['startsAt']}')?.toUtc();
    final party = (call.body['partySize'] as num?)?.toInt() ?? 2;
    if (start == null) {
      return DemoReply.error(400, 'Pick a time.', code: 'INVALID_DATE');
    }
    if (start.isBefore(
      DateTime.now().toUtc().add(const Duration(minutes: 30)),
    )) {
      return DemoReply.error(400, 'That time is too soon.', code: 'TOO_SOON');
    }
    if (start.hour < 12 || start.hour > 21) {
      return DemoReply.error(
        400,
        'That time is outside the opening hours.',
        code: 'OUTSIDE_HOURS',
      );
    }
    final active = t.bookings.where(
      (b) => b.bizId == bizId && b.status == 'BOOKED',
    );
    if (active.length >= 3) {
      return DemoReply.error(
        409,
        'You already have three bookings here.',
        code: 'TOO_MANY_BOOKINGS',
      );
    }
    final table = t.freeTable(bizId, start, party);
    if (table == null) {
      return DemoReply.error(409, 'No table at that time.', code: 'NO_TABLE');
    }
    final n = t.bookings.length + 1;
    final b = DemoTableBooking(
      'tb-demo-$n',
      'TBL-${3000 + n}',
      bizId,
      table,
      party,
      start,
      call.body['note'] as String?,
    );
    t.bookings.insert(0, b);
    DemoState.instance.poke();
    return DemoReply.created({'success': true, 'booking': b.toJson()});
  }

  if (m == 'GET' && path == '/dine-in/bookings/me') {
    return DemoReply.ok({
      'success': true,
      'bookings': [for (final b in t.bookings) b.toJson()],
    });
  }

  final cancel = RegExp(r'^/dine-in/bookings/([^/]+)/cancel$').firstMatch(path);
  if (m == 'POST' && cancel != null) {
    final b = t.bookings.where((x) => x.id == cancel.group(1)).firstOrNull;
    if (b == null) return null;
    if (b.status != 'BOOKED') {
      return DemoReply.error(
        409,
        'This booking has already changed.',
        code: 'BOOKING_NOT_OPEN',
      );
    }
    b.status = 'CANCELLED';
    DemoState.instance.poke();
    return DemoReply.ok({'success': true, 'booking': b.toJson()});
  }

  if (m == 'POST' && path == '/dine-in/bookings/waitlist') {
    final bizId = '${call.body['bizId']}';
    if (_nameOf(bizId) == null) return null;
    final e = DemoWaitEntry(
      'wl-demo-${t.waits.length + 1}',
      bizId,
      (call.body['partySize'] as num?)?.toInt() ?? 2,
    );
    t.waits.insert(0, e);
    DemoState.instance.poke();
    return DemoReply.created({'success': true, 'entry': e.toJson()});
  }

  if (m == 'GET' && path == '/dine-in/bookings/waitlist/me') {
    return DemoReply.ok({
      'success': true,
      'entries': [
        for (final e in t.waits)
          if (!e.left) e.toJson(),
      ],
    });
  }

  final leave = RegExp(
    r'^/dine-in/bookings/waitlist/([^/]+)/leave$',
  ).firstMatch(path);
  if (m == 'POST' && leave != null) {
    final e = t.waits.where((x) => x.id == leave.group(1)).firstOrNull;
    if (e == null) return null;
    e.left = true;
    DemoState.instance.poke();
    return DemoReply.ok({'success': true, 'entry': e.toJson()});
  }

  return null;
}
