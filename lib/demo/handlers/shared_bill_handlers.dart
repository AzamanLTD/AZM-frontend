// =============================================================================
// AZAMAN — DEMO: THE TABLE'S BILL (SPLIT IT, PAY YOUR PART, PAY FOR A FRIEND)
//
// The routes the dine-in bill uses:
//
//   GET  /shared-bills/dine-in/:tab               the bill, lines and shares
//   PUT  /shared-bills/dine-in/:tab/split         BY_ITEM, EVEN or CUSTOM
//   PUT  /shared-bills/dine-in/:tab/lines/:line   CLAIM, UNCLAIM or SHARE
//   POST /shared-bills/dine-in/:tab/pay           my part
//   POST /shared-bills/dine-in/:tab/pay-rest      "I'll get this"
//   POST /shared-bills/dine-in/:tab/ask-friend    a friend is asked to pay mine
//   DELETE /shared-bills/dine-in/:tab/guests/:id
//   GET  /shared-bills/requests/:id   POST .../pay  .../decline  .../cancel
//   GET  /shared-bills/payments/:id/receipt
//
// Nothing moves before the answer. The wallet is charged only when a pay call is
// answered, for exactly the part the server computes; if the part changed since
// the screen drew it (a line was claimed meanwhile) the answer is 409
// SHARE_CHANGED and nothing is charged. Once a part is paid the split is locked.
// Friends answer on their own clock: Bella and Lamar pay what they are asked,
// Ibrah declines, and Lamar settles his own part a little after the bill opens.
// A request Bella sent the member waits to be paid or declined.
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/demo_wallet.dart';

const String _meId = '1';

const Map<String, String> _names = {
  '1': 'Pyrax',
  '2': 'Bella',
  '3': 'Lamar',
  '4': 'Ibrah',
};

/// How long a friend takes to answer, and when Lamar settles his own part.
class DemoBillClock {
  static Duration friendAnswers = const Duration(seconds: 12);
  static Duration lamarPays = const Duration(seconds: 30);
}

Map<String, dynamic> _person(String id, {String? role, bool? paid}) => {
  'id': id,
  'username': _names[id] ?? 'Friend',
  if (role != null) 'role': role,
  if (paid != null) 'paid': paid,
};

int _p(Object? amount) {
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$')
      .firstMatch('${amount ?? ''}'.trim());
  if (m == null) return -1;
  return int.parse(m.group(1)!) * 100 +
      int.parse((m.group(2) ?? '0').padRight(2, '0'));
}

String _c(int pesewas) =>
    '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}';

class _Line {
  _Line(this.id, this.name, this.pesewas, this.orderedBy);
  final String id;
  final String name;
  final int pesewas;
  String orderedBy;
  bool shared = false;
}

class _Payment {
  _Payment({
    required this.id,
    required this.ref,
    required this.pesewas,
    required this.paidBy,
    required this.paidFor,
    required this.at,
  });
  final String id;
  final String ref;
  final int pesewas;
  final String paidBy;
  final String paidFor;
  final DateTime at;
  bool get onBehalf => paidBy != paidFor;
}

class DemoPayAsk {
  DemoPayAsk({
    required this.id,
    required this.tabId,
    required this.requester,
    required this.payer,
    required this.pesewas,
    required this.createdAt,
    this.forShare,
  });

  final String id;
  final String tabId;
  final String requester;
  final String payer;
  final int pesewas;
  final DateTime createdAt;

  /// The person whose part this is.
  final String? forShare;
  String status = 'PENDING';
  String? paymentId;
}

class DemoTableBill {
  DemoTableBill(this.tabId) {
    final now = DateTime.now();
    openedAt = now;
    lines.addAll([
      _Line('di-1', 'Jollof Rice', 1200, '1'),
      _Line('di-2', 'Sobolo', 300, '1'),
      _Line('di-3', 'Grilled Tilapia', 4500, '2'),
      _Line('di-4', 'Waakye', 2800, '3'),
      _Line('di-5', 'Fried Plantain', 1000, '1')..shared = true,
    ]);
  }

  final String tabId;
  late final DateTime openedAt;
  final List<String> people = ['1', '2', '3'];
  final List<_Line> lines = [];
  String mode = 'BY_ITEM';
  Map<String, int> custom = {};
  final Map<String, _Payment> paidShares = {};
  final List<_Payment> payments = [];
  final Map<String, String> pendingAsk = {};
  int _seq = 0;

  int get total => lines.fold(0, (a, l) => a + l.pesewas);
  bool get locked => paidShares.isNotEmpty;

  String nextPayment() => 'pay-sb-${++_seq}';

  Map<String, int> shares() {
    final out = {for (final p in people) p: 0};
    switch (mode) {
      case 'EVEN':
        final base = total ~/ people.length;
        var extra = total - base * people.length;
        for (final p in people) {
          out[p] = base + (extra-- > 0 ? 1 : 0);
        }
      case 'CUSTOM':
        for (final p in people) {
          out[p] = custom[p] ?? 0;
        }
      default:
        for (final l in lines) {
          if (l.shared) {
            final base = l.pesewas ~/ people.length;
            var extra = l.pesewas - base * people.length;
            for (final p in people) {
              out[p] = out[p]! + base + (extra-- > 0 ? 1 : 0);
            }
          } else {
            out[l.orderedBy] = (out[l.orderedBy] ?? 0) + l.pesewas;
          }
        }
    }
    // A paid part never changes.
    for (final e in paidShares.entries) {
      out[e.key] = e.value.pesewas;
    }
    return out;
  }

  int get paid => paidShares.values.fold(0, (a, p) => a + p.pesewas);
  int get rest => total - paid;

  void settleFriends() {
    if (DateTime.now().isBefore(openedAt.add(DemoBillClock.lamarPays))) return;
    if (!people.contains('3') || paidShares.containsKey('3')) return;
    // Lamar settles his own part once the bill has been open a while.
    if (mode == 'CUSTOM') return;
    final amount = shares()['3']!;
    if (amount > 0) _record('3', '3', amount, DateTime.now());
  }

  _Payment _record(String by, String forWho, int amount, DateTime at) {
    final id = nextPayment();
    final p = _Payment(
      id: id,
      ref: 'SB-${2600 + _seq}',
      pesewas: amount,
      paidBy: by,
      paidFor: forWho,
      at: at,
    );
    paidShares[forWho] = p;
    payments.add(p);
    return p;
  }

  Map<String, dynamic> _paymentJson(_Payment p) => {
    'id': p.id,
    'receiptRef': p.ref,
    'amountGhs': _c(p.pesewas),
    'paidBy': _person(p.paidBy),
    'paidFor': _person(p.paidFor),
    'onBehalf': p.onBehalf,
    'createdAt': p.at.toUtc().toIso8601String(),
  };

  List<Map<String, dynamic>> _breakdown(String id) {
    if (mode != 'BY_ITEM') return const [];
    return [
      for (final l in lines)
        if (l.shared || l.orderedBy == id)
          {
            'name': l.name,
            'amountGhs': _c(
              l.shared ? (l.pesewas ~/ people.length) : l.pesewas,
            ),
            if (l.shared) 'sharedWith': people.length,
          },
    ];
  }

  Map<String, dynamic> toJson(DemoPayAsks asks) {
    settleFriends();
    final s = shares();
    return {
      'tabId': tabId,
      'status': 'FINALIZED',
      'business': {'businessName': "Chef Abby's"},
      'table': {'label': 'Table 12'},
      'viewer': {
        'id': _meId,
        'role': 'HOST',
        'canChangeSplit': !locked,
        'canPayRest': rest > 0,
      },
      'people': [
        for (final p in people)
          _person(
            p,
            role: p == '1' ? 'HOST' : 'GUEST',
            paid: paidShares.containsKey(p),
          ),
      ],
      'items': [
        for (final l in lines)
          {
            'id': l.id,
            'name': l.name,
            'quantity': 1,
            'lineTotalGhs': _c(l.pesewas),
            'orderedBy': _person(l.orderedBy),
            'sharedByTable': l.shared,
            'locked': locked || mode != 'BY_ITEM',
            'mine': !l.shared && l.orderedBy == _meId,
            'canClaim':
                !locked &&
                mode == 'BY_ITEM' &&
                !l.shared &&
                l.orderedBy != _meId,
            'canUnclaim':
                !locked &&
                mode == 'BY_ITEM' &&
                !l.shared &&
                l.orderedBy == _meId,
            'canShare': !locked && mode == 'BY_ITEM' && !l.shared,
          },
      ],
      'totals': {
        'subtotalGhs': _c(total),
        'taxTotalGhs': '0.00',
        'totalGhs': _c(total),
      },
      'bill': {
        'id': 'bill-$tabId',
        'splitMode': mode,
        'status': rest <= 0 ? 'PAID' : 'OPEN',
        'owner': _person('1'),
        'totalGhs': _c(total),
        'paidGhs': _c(paid),
        'remainingGhs': _c(rest),
        'locked': locked,
        'shares': [
          for (final p in people)
            {
              'id': 'sh-$p',
              'person': _person(p),
              'amountGhs': _c(s[p]!),
              'status': paidShares.containsKey(p) ? 'PAID' : 'UNPAID',
              if (paidShares[p] != null) ...{
                'paidBy': _person(paidShares[p]!.paidBy),
                'paidByFriend': paidShares[p]!.onBehalf,
                'paidAt': paidShares[p]!.at.toUtc().toIso8601String(),
                'paymentId': paidShares[p]!.id,
                'receiptRef': paidShares[p]!.ref,
              },
              if (pendingAsk[p] != null)
                'pendingRequest': {
                  'id': pendingAsk[p],
                  'payer': _person(asks.byId[pendingAsk[p]]!.payer),
                },
              'breakdown': _breakdown(p),
            },
        ],
      },
      'preview': {
        'byItem': _preview(_withMode('BY_ITEM')),
        'even': _preview(_withMode('EVEN')),
      },
      'payments': [for (final p in payments) _paymentJson(p)],
      'split': {
        'mode': mode,
        'locked': locked,
        'linesOpen': !locked && mode == 'BY_ITEM',
      },
    };
  }

  Map<String, int> _withMode(String m) {
    final keep = mode;
    mode = m;
    final out = shares();
    mode = keep;
    return out;
  }

  List<Map<String, dynamic>> _preview(Map<String, int> s) => [
    for (final e in s.entries) {'userId': e.key, 'amountGhs': _c(e.value)},
  ];

  Map<String, dynamic> receiptJson(_Payment p) => {
    'paymentId': p.id,
    'receiptRef': p.ref,
    'amountGhs': _c(p.pesewas),
    'paidAt': p.at.toUtc().toIso8601String(),
    'paidBy': _person(p.paidBy),
    'paidFor': _person(p.paidFor),
    'onBehalf': p.onBehalf,
    'business': {'businessName': "Chef Abby's"},
    'subject': {'tableLabel': 'Table 12'},
    'bill': {
      'totalGhs': _c(total),
      'paidGhs': _c(paid),
      'remainingGhs': _c(rest),
      'status': rest <= 0 ? 'PAID' : 'OPEN',
    },
    'breakdown': _breakdown(p.paidFor),
  };
}

class DemoPayAsks {
  DemoPayAsks() {
    // Bella sent the member her part of a bill at another table.
    byId['sbr-demo-in'] = DemoPayAsk(
      id: 'sbr-demo-in',
      tabId: 'tab-other',
      requester: '2',
      payer: _meId,
      pesewas: 2400,
      createdAt: DateTime.now().subtract(const Duration(minutes: 20)),
    );
  }

  static DemoPayAsks get current {
    final b = DemoState.instance.bucket('shared_bills');
    return (b['asks'] ??= DemoPayAsks()) as DemoPayAsks;
  }

  static DemoTableBill table(String tabId) {
    final b = DemoState.instance.bucket('shared_bills');
    final tables =
        (b['tables'] ??= <String, DemoTableBill>{})
            as Map<String, DemoTableBill>;
    return tables.putIfAbsent(tabId, () => DemoTableBill(tabId));
  }

  final Map<String, DemoPayAsk> byId = {};
  int _seq = 0;
  String nextId() => 'sbr-demo-${++_seq}';

  /// A friend answers the ask on their own clock.
  void settle(DemoPayAsk a) {
    if (a.status != 'PENDING' || a.payer == _meId) return;
    if (DateTime.now().isBefore(a.createdAt.add(DemoBillClock.friendAnswers))) {
      return;
    }
    final t = table(a.tabId);
    final share = a.forShare;
    if (a.payer == '4') {
      a.status = 'DECLINED';
      if (share != null) t.pendingAsk.remove(share);
      return;
    }
    if (share != null && !t.paidShares.containsKey(share)) {
      final p = t._record(a.payer, share, a.pesewas, DateTime.now());
      a.paymentId = p.id;
    }
    a.status = 'PAID';
    if (share != null) t.pendingAsk.remove(share);
  }

  Map<String, dynamic> toJson(DemoPayAsk a) {
    settle(a);
    final canPay = a.status == 'PENDING' && a.payer == _meId;
    return {
      'id': a.id,
      'status': a.status,
      'amountGhs': _c(a.pesewas),
      'business': {'businessName': "Chef Abby's"},
      'tableLabel': 'Table 12',
      'requester': _person(a.requester),
      'payer': _person(a.payer),
      'wholeBill': false,
      'canPay': canPay,
      if (a.paymentId != null)
        'payment': {'id': a.paymentId, 'paidBy': _person(a.payer)},
    };
  }
}

DemoReply _err(int status, String message, String code) =>
    DemoReply.error(status, message, code: code);

/// Takes [pesewas] of cedi from the wallet, or null when it is not enough.
bool _charge(int pesewas, String what) {
  final w = DemoWallet.current;
  final cost = double.parse(
    (pesewas / 100 / DemoWallet.rate).toStringAsFixed(2),
  );
  if (cost > w.balance) return false;
  w.balance = double.parse((w.balance - cost).toStringAsFixed(2));
  w.add({
    'id': w.nextId('bill'),
    'type': 'BILL_PAYMENT',
    'amount': pesewas / 100,
    'currency': 'GHS',
    'status': 'COMPLETED',
    'createdAt': DateTime.now().toUtc().toIso8601String(),
    'description': what,
  });
  return true;
}

DemoReply? sharedBillHandler(DemoCall call) {
  final path = call.path;
  if (!path.startsWith('/shared-bills/')) return null;
  final asks = DemoPayAsks.current;

  final tabMatch = RegExp(
    r'^/shared-bills/dine-in/([^/]+)(?:/(split|pay|pay-rest|ask-friend))?$',
  ).firstMatch(path);
  if (tabMatch != null) {
    final t = DemoPayAsks.table(Uri.decodeComponent(tabMatch.group(1)!));
    final tail = tabMatch.group(2);
    t.settleFriends();

    if (call.method == 'GET' && tail == null)
      return DemoReply.ok(t.toJson(asks));

    if (call.method == 'PUT' && tail == 'split') {
      if (t.locked) {
        return _err(
          409,
          'Someone has paid, so the split cannot change now.',
          'SPLIT_LOCKED',
        );
      }
      final mode = '${call.body['mode']}'.toUpperCase();
      if (!const {'BY_ITEM', 'EVEN', 'CUSTOM'}.contains(mode)) {
        return _err(400, 'Choose how to split the bill.', 'INVALID_SPLIT');
      }
      if (mode == 'CUSTOM') {
        final custom = <String, int>{};
        final raw = call.body['amounts'];
        if (raw is List) {
          for (final a in raw) {
            if (a is Map) custom['${a['userId']}'] = _p(a['amountGhs']);
          }
        }
        final sum = t.people.fold<int>(0, (s, p) => s + (custom[p] ?? 0));
        if (custom.values.any((v) => v < 0) || sum != t.total) {
          return _err(
            400,
            'The parts must add up to the whole bill.',
            'SPLIT_TOTAL_MISMATCH',
          );
        }
        t.custom = custom;
      }
      t.mode = mode;
      return DemoReply.ok(t.toJson(asks));
    }

    if (call.method == 'POST' && tail == 'pay') {
      final mine = t.shares()[_meId]!;
      if (t.paidShares.containsKey(_meId)) {
        return _err(409, 'Your part is already paid.', 'ALREADY_PAID');
      }
      final expected = call.body['expectedAmountGhs'];
      if (expected != null && _p(expected) != mine) {
        return _err(
          409,
          'Your part changed. Check the new amount and try again.',
          'SHARE_CHANGED',
        );
      }
      if (!_charge(mine, "Paid my part at Chef Abby's")) {
        return _err(
          400,
          'Not enough in your wallet for this.',
          'INSUFFICIENT_BALANCE',
        );
      }
      final p = t._record(_meId, _meId, mine, DateTime.now());
      return DemoReply.ok({'success': true, 'receipt': t.receiptJson(p)});
    }

    if (call.method == 'POST' && tail == 'pay-rest') {
      final s = t.shares();
      final owed = [
        for (final p in t.people)
          if (!t.paidShares.containsKey(p)) p,
      ];
      final restNow = owed.fold<int>(0, (a, p) => a + s[p]!);
      if (owed.isEmpty) {
        return _err(409, 'The bill is already paid.', 'ALREADY_PAID');
      }
      final expected = call.body['expectedAmountGhs'];
      if (expected != null && _p(expected) != restNow) {
        return _err(
          409,
          'What is left changed. Check the new amount and try again.',
          'SHARE_CHANGED',
        );
      }
      if (!_charge(restNow, "Paid the rest of the bill at Chef Abby's")) {
        return _err(
          400,
          'Not enough in your wallet for this.',
          'INSUFFICIENT_BALANCE',
        );
      }
      final receipts = <Map<String, dynamic>>[];
      for (final p in owed) {
        receipts.add(t.receiptJson(t._record(_meId, p, s[p]!, DateTime.now())));
        t.pendingAsk.remove(p);
      }
      return DemoReply.ok({'success': true, 'receipts': receipts});
    }

    if (call.method == 'POST' && tail == 'ask-friend') {
      final friend = '${call.body['friendUserId']}';
      if (!_names.containsKey(friend) || friend == _meId) {
        return _err(404, 'We could not find that friend.', 'FRIEND_NOT_FOUND');
      }
      if (t.paidShares.containsKey(_meId)) {
        return _err(409, 'Your part is already paid.', 'ALREADY_PAID');
      }
      if (t.pendingAsk.containsKey(_meId)) {
        return _err(
          409,
          'You already asked someone to pay this part.',
          'ALREADY_ASKED',
        );
      }
      final ask = DemoPayAsk(
        id: asks.nextId(),
        tabId: t.tabId,
        requester: _meId,
        payer: friend,
        pesewas: t.shares()[_meId]!,
        createdAt: DateTime.now(),
        forShare: _meId,
      );
      asks.byId[ask.id] = ask;
      t.pendingAsk[_meId] = ask.id;
      return DemoReply.created({'success': true, 'request': asks.toJson(ask)});
    }
    return null;
  }

  final line = RegExp(r'^/shared-bills/dine-in/([^/]+)/lines/([^/]+)$')
      .firstMatch(path);
  if (call.method == 'PUT' && line != null) {
    final t = DemoPayAsks.table(Uri.decodeComponent(line.group(1)!));
    if (t.locked || t.mode != 'BY_ITEM') {
      return _err(409, 'The lines are closed now.', 'LINES_LOCKED');
    }
    final l = t.lines.where((x) => x.id == Uri.decodeComponent(line.group(2)!));
    if (l.isEmpty)
      return _err(404, 'That item is not on the bill.', 'LINE_NOT_FOUND');
    final line0 = l.first;
    switch ('${call.body['action']}'.toUpperCase()) {
      case 'CLAIM':
        line0
          ..orderedBy = _meId
          ..shared = false;
      case 'UNCLAIM':
        line0.orderedBy = '2';
      case 'SHARE':
        line0.shared = true;
      default:
        return _err(
          400,
          'Choose what you want to do with this item.',
          'INVALID_ACTION',
        );
    }
    return DemoReply.ok(t.toJson(asks));
  }

  final guest = RegExp(r'^/shared-bills/dine-in/([^/]+)/guests/([^/]+)$')
      .firstMatch(path);
  if (call.method == 'DELETE' && guest != null) {
    final t = DemoPayAsks.table(Uri.decodeComponent(guest.group(1)!));
    final id = Uri.decodeComponent(guest.group(2)!);
    if (t.paidShares.containsKey(id) || id == _meId) {
      return _err(409, 'This person cannot be removed.', 'CANNOT_REMOVE');
    }
    t.people.remove(id);
    for (final l in t.lines) {
      if (l.orderedBy == id) l.orderedBy = _meId;
    }
    return DemoReply.ok({'success': true});
  }

  final request = RegExp(
    r'^/shared-bills/requests/([^/]+)(?:/(pay|decline|cancel))?$',
  ).firstMatch(path);
  if (request != null) {
    final a = asks.byId[Uri.decodeComponent(request.group(1)!)];
    if (a == null)
      return _err(404, 'We could not find that request.', 'REQUEST_NOT_FOUND');
    asks.settle(a);
    final action = request.group(2);
    if (call.method == 'GET' && action == null) {
      return DemoReply.ok({'success': true, 'request': asks.toJson(a)});
    }
    if (call.method != 'POST' || action == null) return null;
    if (action == 'pay') {
      if (a.payer != _meId) {
        return _err(403, 'This request is not for you.', 'NOT_PAYER');
      }
      if (a.status != 'PENDING') {
        return _err(
          409,
          'This request has already been answered.',
          'REQUEST_NOT_PENDING',
        );
      }
      if (!_charge(
        a.pesewas,
        "Paid ${_names[a.requester]}'s part at Chef Abby's",
      )) {
        return _err(
          400,
          'Not enough in your wallet for this.',
          'INSUFFICIENT_BALANCE',
        );
      }
      final id = DemoPayAsks.table(a.tabId).nextPayment();
      a.status = 'PAID';
      a.paymentId = id;
      final p = _Payment(
        id: id,
        ref: 'SB-${2700 + asks._seq}',
        pesewas: a.pesewas,
        paidBy: _meId,
        paidFor: a.requester,
        at: DateTime.now(),
      );
      final table = DemoPayAsks.table(a.tabId);
      table.payments.add(p);
      return DemoReply.ok({'success': true, 'receipt': table.receiptJson(p)});
    }
    if (a.status != 'PENDING') {
      return a.status == (action == 'decline' ? 'DECLINED' : 'CANCELLED')
          ? DemoReply.ok({'success': true})
          : _err(
              409,
              'This request has already been answered.',
              'REQUEST_NOT_PENDING',
            );
    }
    if (action == 'decline' && a.payer != _meId) {
      return _err(403, 'This request is not for you.', 'NOT_PAYER');
    }
    if (action == 'cancel' && a.requester != _meId) {
      return _err(
        403,
        'Only the person who asked can cancel.',
        'NOT_REQUESTER',
      );
    }
    a.status = action == 'decline' ? 'DECLINED' : 'CANCELLED';
    final share = a.forShare;
    if (share != null) DemoPayAsks.table(a.tabId).pendingAsk.remove(share);
    return DemoReply.ok({'success': true});
  }

  final receipt = RegExp(r'^/shared-bills/payments/([^/]+)/receipt$')
      .firstMatch(path);
  if (call.method == 'GET' && receipt != null) {
    final id = Uri.decodeComponent(receipt.group(1)!);
    final b = DemoState.instance.bucket('shared_bills');
    final tables = (b['tables'] as Map<String, DemoTableBill>?) ?? const {};
    for (final t in tables.values) {
      for (final p in t.payments) {
        if (p.id == id)
          return DemoReply.ok({'success': true, 'receipt': t.receiptJson(p)});
      }
    }
    return _err(404, 'We could not find that receipt.', 'RECEIPT_NOT_FOUND');
  }

  return null;
}
