// =============================================================================
// AZAMAN — DEMO: STAY (guest requests for the front desk and housekeeping)
//
// The backend has NO guest request model or route (the Work mode mocks'
// README lists this as missing entirely). This file is the PROPOSED contract,
// answered by the demo only:
//
//   GET  /business-os/hotel/guest-requests              the open requests
//   POST /business-os/hotel/guest-requests/:id/take     claim one (409 TAKEN)
//   POST /business-os/hotel/guest-requests/:id/escalate tell the engineer
//   POST /business-os/hotel/guest-requests/:id/done     finish one
//   POST /business-os/hotel/guest-requests/:id/decision {decision: APPROVE|DECLINE}
//                                                       late check-out and the like
//
// A request carries guestSeenAt, which stays empty until the guest's app has
// shown them the reply. The front desk says "Reply sent. Guest has not seen it
// yet." until then. A real server answers 404 and the screen says so.
//
// The arrivals, check-in with ID match, walk-in and move-room routes already
// exist and are answered by work_handlers.dart.
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

class _Rq {
  _Rq(
    this.id,
    this.kind,
    this.title,
    this.room,
    this.askedMinutesAgo, {
    this.guest,
    this.status = 'NEW',
    this.priority = 'NORMAL',
    this.takenBy,
    this.extraCost,
    this.nextArrival,
    this.detail,
  }) : askedAt = DateTime.now().subtract(Duration(minutes: askedMinutesAgo));
  final String id;
  final String kind;
  final String title;
  final String room;
  final int askedMinutesAgo;
  final DateTime askedAt;
  final String? guest;
  String status;
  final String priority;
  String? takenBy;
  final String? extraCost;
  final String? nextArrival;
  final String? detail;
  DateTime? decidedAt;
  String? decision;
}

/// How long the demo guest takes to see a reply.
Duration demoGuestSeesAfter = const Duration(seconds: 15);

List<_Rq> _model(DemoState s) {
  final b = s.bucket('stay-requests');
  final existing = b['model'];
  if (existing is List<_Rq>) return existing;
  final m = <_Rq>[
    _Rq('gr1', 'HOUSEKEEPING', 'Extra towels', 'Room 204', 6, guest: 'Ama K.'),
    _Rq(
      'gr2',
      'MAINTENANCE',
      'AC not cooling',
      'Room 311',
      22,
      guest: 'Kojo M.',
      priority: 'URGENT',
    ),
    _Rq(
      'gr3',
      'LATE_CHECKOUT',
      'Late check-out to 14:00',
      'Room 118',
      60,
      guest: 'Nana Adjei',
      status: 'NEEDS_APPROVAL',
      extraCost: '150.00',
      nextArrival: '15:30 · Room 118',
      detail: 'Deluxe king · departs today 11:00',
    ),
    _Rq(
      'gr4',
      'FOOD',
      'Breakfast to room',
      'Room 207',
      35,
      guest: 'Kwabena T.',
      status: 'IN_PROGRESS',
      takenBy: 'Fiifi',
    ),
  ];
  b['model'] = m;
  return m;
}

Map<String, dynamic> _json(_Rq r) => {
  'id': r.id,
  'kind': r.kind,
  'title': r.title,
  'room': r.room,
  if (r.guest != null) 'guest': r.guest,
  'status': r.status,
  'priority': r.priority,
  'askedAt': r.askedAt.toUtc().toIso8601String(),
  if (r.takenBy != null) 'takenBy': r.takenBy,
  if (r.extraCost != null) 'extraCost': r.extraCost,
  if (r.nextArrival != null) 'nextArrival': r.nextArrival,
  if (r.detail != null) 'detail': r.detail,
  if (r.decision != null) 'decision': r.decision,
  if (r.decidedAt != null &&
      DateTime.now().difference(r.decidedAt!) >= demoGuestSeesAfter)
    'guestSeenAt': r.decidedAt!
        .add(demoGuestSeesAfter)
        .toUtc()
        .toIso8601String(),
};

/// End-of-shift items for the front desk, derived from the live requests.
List<String> workStayOpenItems(DemoState s) {
  final open = _model(s).where((r) => r.status != 'DONE').length;
  return [
    'Room 204: check-out not settled',
    if (open > 0) '$open guest request${open == 1 ? '' : 's'} still open',
  ];
}

DemoReply? workStayHandler(DemoCall call) {
  final path = call.path;
  if (!path.startsWith('/business-os/hotel/guest-requests')) return null;
  final s = DemoState.instance;
  if (!s.workMode) return null;
  final m = _model(s);

  if (call.method == 'GET' && path == '/business-os/hotel/guest-requests') {
    final open = m.where((r) => r.status != 'DONE').toList()
      ..sort((a, b) {
        int w(_Rq r) => r.priority == 'URGENT' ? 0 : 1;
        final c = w(a).compareTo(w(b));
        return c != 0 ? c : a.askedAt.compareTo(b.askedAt);
      });
    return DemoReply.ok({
      'success': true,
      'requests': [for (final r in open) _json(r)],
    });
  }

  final hit = RegExp(
    r'^/business-os/hotel/guest-requests/([^/]+)/(take|escalate|done|decision)$',
  ).firstMatch(path);
  if (hit == null || call.method != 'POST') return null;
  final r = m.where((x) => x.id == hit.group(1)).firstOrNull;
  if (r == null) {
    return DemoReply.error(404, 'That request is gone.', code: 'NOT_FOUND');
  }
  switch (hit.group(2)) {
    case 'take':
      if (r.takenBy != null && r.takenBy != 'kofi') {
        return DemoReply.error(
          409,
          '${r.takenBy} already has it.',
          code: 'TAKEN',
        );
      }
      r.status = 'IN_PROGRESS';
      r.takenBy = 'kofi';
    case 'escalate':
      if (r.kind != 'MAINTENANCE') {
        return DemoReply.error(
          409,
          'Only repairs go to the engineer.',
          code: 'NOT_REPAIR',
        );
      }
      r.status = 'ENGINEER_TOLD';
      r.takenBy = 'kofi';
    case 'done':
      if (r.status != 'IN_PROGRESS' && r.status != 'ENGINEER_TOLD') {
        return DemoReply.error(409, 'Take it first.', code: 'NOT_TAKEN');
      }
      r.status = 'DONE';
    case 'decision':
      if (r.status != 'NEEDS_APPROVAL') {
        return DemoReply.error(
          409,
          'That was already decided.',
          code: 'DECIDED',
        );
      }
      final d = '${call.body['decision']}'.toUpperCase();
      if (d != 'APPROVE' && d != 'DECLINE') {
        return DemoReply.error(
          400,
          'Approve or decline.',
          code: 'BAD_DECISION',
        );
      }
      r.decision = d;
      r.decidedAt = DateTime.now();
      r.status = d == 'APPROVE' ? 'APPROVED' : 'DECLINED';
  }
  s.poke();
  return DemoReply.ok({'success': true, 'request': _json(r)});
}
