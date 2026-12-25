// A stand-in for the shop's side of AZM-backend routes/outsidePaymentRoutes.js:
// it answers in the server's own shapes, checks `version` as the server does,
// and keeps what was asked, so a test sees exactly what went over the wire.

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/services/api_client.dart';

typedef Json = Map<String, dynamic>;

const _open = ['CONFIRM', 'PROBLEM'];

Json proofJson({
  int number = 1,
  String? amount = '320.00',
  String? due = '320.00',
  String? transactionId = '74183291415',
  List<int> pictures = const [],
  String sentAt = '2026-12-25T09:12:00.000Z',
  String status = 'WAITING',
  Json? reviewedBy,
  Json? problem,
  Json? paidTo = const {
    'channel': 'MOMO',
    'provider': 'MTN MoMo',
    'accountName': 'CHEF ABBY KITCHEN',
    'accountNumber': '0245550142',
    'inUse': true,
  },
  List<Json> usedBefore = const [],
  bool old = false,
}) => {
  'number': number,
  'proof': pictures.isEmpty ? 'DETAILS' : 'PICTURE',
  'status': status,
  'sentAt': sentAt,
  'due': due,
  'amount': amount,
  'transactionId': transactionId,
  'reference': null,
  'senderName': 'AKOSUA ASANTE',
  'senderNumber': '024****266',
  'paidAt': '2026-12-25T09:09:00.000Z',
  'typed': <String>[],
  'incomplete': false,
  'missing': <String>[],
  'pictures': [
    for (final n in pictures) {'number': n, 'sha256': 'sha-$n'},
  ],
  'paidToOldDetails': old,
  'paidTo': paidTo,
  'method': 'MOMO',
  'usedBefore': usedBefore,
  'reviewedAt': reviewedBy == null ? null : '2026-12-25T09:30:00.000Z',
  'reviewedBy': reviewedBy,
  'received': null,
  'problem': problem,
};

Json paymentJson({
  String kind = 'INVOICE',
  String id = 'inv-1',
  String reference = 'INV-261225-52AB',
  String? title = 'Invoice',
  String customer = 'Akosua Asante',
  String amount = '320.00',
  String received = '0.00',
  String state = 'WAITING',
  int version = 1,
  List<String> next = _open,
  List<String> then = const [],
  String? closed,
  String canGiveBack = '0.00',
  Json? refund,
  List<Json>? attempts,
}) => {
  'kind': kind,
  'id': id,
  'reference': reference,
  'title': title,
  'business': {
    'id': 'biz-1',
    'bizId': 'BIZ-1',
    'name': 'Chef Abby Kitchen',
    'logoUrl': null,
    'accentColor': '#14513F',
  },
  'currency': 'GHS',
  'amount': amount,
  'received': received,
  'due': amount,
  'state': state,
  'closed': closed == null ? null : {'reason': closed},
  'version': version,
  'test': false,
  'role': 'BUSINESS',
  'customer': {
    'id': 305,
    'username': 'akosua.asante',
    'displayName': customer,
    'profilePictureUrl': null,
  },
  'direct': null,
  'refund': refund,
  'attempts': attempts ?? [proofJson(amount: amount, due: amount)],
  'expected': amount,
  'then': then,
  'next': next,
  'canGiveBack': canGiveBack,
};

/// One that came, and that can go back.
Json cameJson({String id = 'inv-1', String amount = '320.00'}) => paymentJson(
  id: id,
  amount: amount,
  received: amount,
  state: 'PAID',
  version: 2,
  next: const ['GIVE_BACK'],
  canGiveBack: amount,
  attempts: [
    proofJson(
      amount: amount,
      due: amount,
      status: 'CONFIRMED',
      reviewedBy: const {'id': 20, 'name': 'Abena'},
    ),
  ],
);

class ShopPaymentsServer {
  ShopPaymentsServer(List<Json> rows)
    : rows = {for (final r in rows) '${r['kind']}:${r['id']}': r};

  final Map<String, Json> rows;
  final asked = <Uri>[];
  final said = <Json>[];

  /// Runs before a request is answered. A response here is the answer.
  Future<http.Response?> Function(http.Request request)? before;

  /// Pictures, by number.
  List<int> picture = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhg'
    'GAWjR9awAAAABJRU5ErkJggg==',
  );

  late final client = ApiClient(client: MockClient(_answer));

  static http.Response json(int status, Json body) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json'},
  );
  static http.Response refuse(int status, String code, String message) =>
      json(status, {'success': false, 'code': code, 'message': message});

  Iterable<Json> _in(String? status) => rows.values.where(
    (r) => switch (status) {
      'WAITING' => r['state'] == 'WAITING',
      'REFUND' => r['refund'] != null && r['refund']['state'] != 'RECEIVED',
      _ => r['state'] != 'WAITING',
    },
  );

  Json get counts => {
    'waiting': _in('WAITING').length,
    'refundsOwed': _in('REFUND').where((r) {
      return r['refund']['state'] == 'OWED';
    }).length,
  };

  Future<http.Response> _answer(http.Request request) async {
    asked.add(request.url);
    if (await before?.call(request) case final instead?) return instead;
    final path = request.url.path.split('/external-payments/bills/').last;
    final parts = path.split('/');
    if (parts.first == 'business') {
      if (parts.last == 'counts') return json(200, {'counts': counts});
      final query = request.url.queryParameters;
      final found = _in(query['status']).toList();
      final page = int.parse(query['page'] ?? '0');
      return json(200, {
        'success': true,
        'payments': found.skip(page * 20).take(20).toList(),
        'more': found.length > (page + 1) * 20,
        'counts': counts,
      });
    }
    final key = '${parts[0]}:${parts[1]}';
    final row = rows[key];
    if (row == null) return refuse(404, 'NOT_FOUND', 'Not found.');
    if (parts.contains('pictures')) {
      return http.Response.bytes(
        picture,
        200,
        headers: {'content-type': 'image/png'},
      );
    }
    if (request.method == 'GET') return json(200, {'payment': row});
    final body = jsonDecode(request.body) as Json;
    said.add(body);
    if (body['version'] != row['version']) {
      return refuse(409, 'STALE_RECORD', 'This payment changed.');
    }
    rows[key] = parts.last == 'review' ? _review(row, body) : _sent(row, body);
    return json(200, {'success': true, 'payment': rows[key]});
  }

  static Json _review(Json row, Json body) {
    final came = body['type'] == 'CONFIRM';
    final last = {
      ...(row['attempts'] as List).last as Json,
      'status': came ? 'CONFIRMED' : 'PROBLEM',
      'reviewedAt': '2026-12-25T09:30:00.000Z',
      'reviewedBy': {'id': 20, 'name': 'Abena'},
      'received': body['received'],
      'problem': came
          ? null
          : {
              'reason': body['reason'],
              'received': body['received'],
              'note': body['note'],
            },
    };
    return {
      ...row,
      'version': (row['version'] as int) + 1,
      'state': came ? 'PAID' : 'PROBLEM',
      'received': came ? body['received'] : row['received'],
      'next': came ? ['GIVE_BACK'] : _open,
      'canGiveBack': came ? body['received'] : '0.00',
      'attempts': [...(row['attempts'] as List).take(0), last],
    };
  }

  static Json _sent(Json row, Json body) {
    final amount =
        body['amount'] ??
        ((row['refund'] as Json)['sent'] as List).last['amount'];
    return {
      ...row,
      'version': (row['version'] as int) + 1,
      'state': amount == row['received'] ? 'REFUND' : row['state'],
      'next': ['REFUND_SENT'],
      'canGiveBack': '0.00',
      'refund': {
        'state': 'SENT',
        'amount': amount,
        'left': '0.00',
        'missing': false,
        'sent': [
          {
            'number': 1,
            'amount': amount,
            'state': 'SENT',
            'method': body['method'],
            'sentOn': body['sentOn'],
            'reference': body['reference'],
          },
        ],
      },
    };
  }
}
