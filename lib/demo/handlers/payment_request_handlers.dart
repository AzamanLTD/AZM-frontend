// =============================================================================
// AZAMAN — DEMO: PAYMENT REQUESTS
//
// The same contract the real server keeps for the standalone requests:
//
//   GET  /payment-requests?direction=INCOMING|OUTGOING   the member's lists
//   POST /payment-requests                               DIRECT or LINK, 201
//   POST /payment-requests/:id/cancel                    requester only
//   POST /payment-requests/:id/decline                   recipient only, DIRECT
//   GET  /payment-requests/public/:token                 the public link page
//
// There is no pay call and no PAID status in the real contract (cedi payment
// of a request is still owed on the server), so the demo has none either: a
// request moves only by a cancel or a decline the "server" has answered, and
// an old pending one reads EXPIRED.
//
// A list row is changed only after the answer. An unknown request is 404, the
// wrong party is 403, a request that already ended is 409 (the same action
// repeated is answered 200 again, the way an idempotent call is).
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

/// The friends a DIRECT request can go to (the ids the seeded friends use).
const Map<String, String> _people = {'2': 'Bella', '3': 'Lamar', '4': 'Ibrah'};

const String _me = 'Pyrax';

class DemoPaymentRequest {
  DemoPaymentRequest({
    required this.id,
    required this.amount,
    required this.direct,
    required this.mine,
    required this.other,
    required this.createdAt,
    this.token,
    this.status = 'PENDING',
  }) : expiresAt = createdAt.add(const Duration(days: 7));

  final String id;
  final String amount;

  /// DIRECT to a named person, or a LINK anyone can open.
  final bool direct;

  /// True when the member asked for the money (OUTGOING).
  final bool mine;

  /// The other person's name; null for a link.
  final String? other;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String? token;
  String status;

  String get liveStatus =>
      status == 'PENDING' && DateTime.now().isAfter(expiresAt)
      ? 'EXPIRED'
      : status;

  Map<String, dynamic> toJson() => {
    'id': id,
    'amount': amount,
    'currency': 'GHS',
    'status': liveStatus,
    'mode': direct ? 'DIRECT' : 'LINK',
    'createdAt': createdAt.toUtc().toIso8601String(),
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    'requester': {'displayName': mine ? _me : other},
    if (direct) 'recipient': {'displayName': mine ? other : _me},
    if (direct) (mine ? 'recipientDisplayName' : 'requesterDisplayName'): other,
  };

  Map<String, dynamic> toPublic() => {
    'id': id,
    'amount': amount,
    'currency': 'GHS',
    'status': liveStatus,
    'mode': direct ? 'DIRECT' : 'LINK',
    'createdAt': createdAt.toUtc().toIso8601String(),
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    'requester': {'displayName': mine ? _me : other},
  };
}

class DemoPaymentRequests {
  DemoPaymentRequests() {
    final now = DateTime.now();
    final seeds = [
      DemoPaymentRequest(
        id: 'req-demo-1',
        amount: '85.00',
        direct: true,
        mine: false,
        other: 'Bella',
        createdAt: now.subtract(const Duration(hours: 3)),
      ),
      DemoPaymentRequest(
        id: 'req-demo-2',
        amount: '40.00',
        direct: true,
        mine: false,
        other: 'Lamar',
        createdAt: now.subtract(const Duration(days: 1)),
      ),
      DemoPaymentRequest(
        id: 'req-demo-3',
        amount: '120.00',
        direct: true,
        mine: true,
        other: 'Ibrah',
        createdAt: now.subtract(const Duration(days: 2)),
      ),
      DemoPaymentRequest(
        id: 'req-demo-4',
        amount: '25.00',
        direct: false,
        mine: true,
        other: null,
        token: 'demo-request-1',
        createdAt: now.subtract(const Duration(hours: 20)),
      ),
      DemoPaymentRequest(
        id: 'req-demo-5',
        amount: '60.00',
        direct: true,
        mine: false,
        other: 'Bella',
        status: 'DECLINED',
        createdAt: now.subtract(const Duration(days: 4)),
      ),
    ];
    for (final r in seeds) {
      byId[r.id] = r;
    }
  }

  static DemoPaymentRequests get current {
    final b = DemoState.instance.bucket('payment_requests');
    return (b['all'] ??= DemoPaymentRequests()) as DemoPaymentRequests;
  }

  final Map<String, DemoPaymentRequest> byId = {};
  int _seq = 5;

  String nextId() => 'req-demo-${++_seq}';

  List<DemoPaymentRequest> listFor({required bool mine}) =>
      byId.values.where((r) => r.mine == mine).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  DemoPaymentRequest? byToken(String token) {
    for (final r in byId.values) {
      if (r.token == token) return r;
    }
    return null;
  }
}

DemoReply? paymentRequestHandler(DemoCall call) {
  final path = call.path;
  if (path != '/payment-requests' && !path.startsWith('/payment-requests/')) {
    return null;
  }
  final all = DemoPaymentRequests.current;

  if (call.method == 'GET' && path == '/payment-requests') {
    final outgoing = call.query['direction'] == 'OUTGOING';
    return DemoReply.ok({
      'success': true,
      'data': {
        'requests': [for (final r in all.listFor(mine: outgoing)) r.toJson()],
      },
    });
  }

  final publicMatch = RegExp(
    r'^/payment-requests/public/([^/]+)$',
  ).firstMatch(path);
  if (call.method == 'GET' && publicMatch != null) {
    final r = all.byToken(Uri.decodeComponent(publicMatch.group(1)!));
    if (r == null) {
      return DemoReply.error(
        404,
        'This payment request could not be found or is no longer available.',
        code: 'REQUEST_NOT_FOUND',
      );
    }
    return DemoReply.ok({
      'success': true,
      'data': {'request': r.toPublic()},
    });
  }

  if (call.method == 'POST' && path == '/payment-requests') {
    final amount = double.tryParse('${call.body['amount']}');
    if (amount == null || amount <= 0) {
      return DemoReply.error(
        400,
        'Enter an amount greater than zero.',
        code: 'INVALID_AMOUNT',
      );
    }
    if (amount > 50000) {
      return DemoReply.error(
        400,
        'That is more than one request can ask for.',
        code: 'AMOUNT_TOO_LARGE',
      );
    }
    final direct = '${call.body['requestMode']}'.toUpperCase() != 'LINK';
    String? person;
    if (direct) {
      final id = '${call.body['recipientUserId'] ?? ''}';
      person = _people[id];
      if (person == null) {
        return DemoReply.error(
          404,
          'We could not find that person on Azaman.',
          code: 'RECIPIENT_NOT_FOUND',
        );
      }
    }
    final id = all.nextId();
    final r = DemoPaymentRequest(
      id: id,
      amount: amount.toStringAsFixed(2),
      direct: direct,
      mine: true,
      other: person,
      token: direct ? null : 'demo-link-$id',
      createdAt: DateTime.now(),
    );
    all.byId[id] = r;
    return DemoReply.created({
      'success': true,
      'data': {
        'request': {
          ...r.toJson(),
          if (!direct) 'shareUrl': 'https://azaman.tech/request/${r.token}',
        },
      },
    });
  }

  final action = RegExp(
    r'^/payment-requests/([^/]+)/(cancel|decline)$',
  ).firstMatch(path);
  if (call.method == 'POST' && action != null) {
    final r = all.byId[Uri.decodeComponent(action.group(1)!)];
    if (r == null) {
      return DemoReply.error(
        404,
        'That request could not be found.',
        code: 'REQUEST_NOT_FOUND',
      );
    }
    final cancel = action.group(2) == 'cancel';
    if (cancel && !r.mine) {
      return DemoReply.error(
        403,
        'Only the person who asked can cancel a request.',
        code: 'NOT_REQUESTER',
      );
    }
    if (!cancel && (r.mine || !r.direct)) {
      return DemoReply.error(
        403,
        'Only the person who was asked can decline a request.',
        code: 'NOT_RECIPIENT',
      );
    }
    final target = cancel ? 'CANCELLED' : 'DECLINED';
    if (r.liveStatus == target) {
      return DemoReply.ok({
        'success': true,
        'message': cancel
            ? 'This request was already cancelled.'
            : 'This request was already declined.',
        'data': {'request': r.toJson()},
      });
    }
    if (r.liveStatus != 'PENDING') {
      return DemoReply.error(
        409,
        'This request has already ended, so it cannot be changed.',
        code: 'REQUEST_NOT_PENDING',
      );
    }
    r.status = target;
    return DemoReply.ok({
      'success': true,
      'message': cancel ? 'Request cancelled.' : 'Request declined.',
      'data': {'request': r.toJson()},
    });
  }

  return null;
}
