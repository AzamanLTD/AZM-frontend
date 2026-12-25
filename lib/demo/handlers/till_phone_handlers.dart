// =============================================================================
// AZAMAN — DEMO: THE CUSTOMER'S SIDE OF A TILL
//
//   POST   /me/shopping-code                 the code to show
//   GET    /me/till-baskets                  what is being rung up now
//   GET    /me/till-baskets/:id
//   POST   /me/till-baskets/:id/not-mine
//   GET    /me/till-receipts                 what they keep, newest first
//   GET    /me/till-receipts/:orderId
//   DELETE /me/till-receipts/:orderId        off their list
//   GET    /public/receipts/:token           a receipt somebody was shown
//   POST   /me/till-receipts/keep
//
// A cashier takes the code a few seconds after it is shown, rings up four
// things one after another, takes one off again and is given the cash. It all
// follows the clock, so asking twice at one moment gives one answer.
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

const _shop = {
  'id': 'demo-osu-mart',
  'name': 'Osu Mart',
  'logoUrl': null,
  'category': 'RETAIL',
};
const _branch = {
  'label': 'Osu',
  'address': 'Oxford Street, Accra',
  'phone': null,
};

/// (seconds after the code was shown, what, how many, pesewas)
const _rung = [
  (9, 'Butter bread', 1, 1800),
  (12, 'Fresh milk, 1 l', 2, 4900),
  (15, 'Bath soap', 1, 950),
  (18, 'Eggs, tray of 30', 1, 6200),
];

/// When the cashier takes it, takes the soap off again, and is paid.
const _takes = 6, _takesOff = 22, _paid = 30;

String _c(int pesewas) =>
    '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}';

/// The demo's cashier follows the clock; a test may move it on.
class DemoTillClock {
  static Duration ahead = Duration.zero;
  static DateTime get now => DateTime.now().add(ahead);
}

class _Sale {
  _Sale(this.shown, this.nth);
  final DateTime shown;
  final int nth;
  bool refused = false;

  String get basketId => 'demo-basket-$nth';
  String get orderId => 'demo-sale-$nth';
  int get _after => DemoTillClock.now.difference(shown).inSeconds;
  bool get taken => _after >= _takes;
  bool get done => !refused && _after >= _paid;
  bool get open => taken && !done && !refused;

  List<(int, String, int, int)> get _there => [
    for (final line in _rung)
      if (line.$1 <= _after && !(line.$2 == 'Bath soap' && _after >= _takesOff))
        line,
  ];

  List<Map<String, dynamic>> get lines => [
    for (final (_, name, n, sum) in _there)
      {'name': name, 'quantity': n, 'lineTotal': _c(sum)},
  ];
  int get total => _there.fold(0, (sum, line) => sum + line.$4);

  Map<String, dynamic> get basket => {
    'id': basketId,
    'status': refused
        ? 'CLOSED'
        : done
        ? 'DONE'
        : 'LIVE',
    'closedBy': refused ? 'CUSTOMER' : null,
    'revision': _after.clamp(0, _paid),
    'connectedBy': 'CODE',
    'shop': _shop,
    'branch': _branch['label'],
    'lines': lines,
    'takenOff': [
      if (_after >= _takesOff) {'name': 'Bath soap', 'quantity': 1},
    ],
    'taxLines': const <Object>[],
    'totalGhs': _c(total),
    'orderId': done ? orderId : null,
  };
}

/// A receipt as it is kept: the sum of its lines, paid in cash.
Map<String, dynamic> _receipt(
  String orderId,
  int nth,
  DateTime at,
  List<Map<String, dynamic>> lines,
  int total, {
  bool kept = true,
}) {
  final given = (total / 5000).ceil() * 5000;
  final day =
      '${at.year}${'${at.month}'.padLeft(2, '0')}${'${at.day}'.padLeft(2, '0')}';
  return {
    'orderId': orderId,
    'number': 'AZM-$day-${'${418200 + nth}'.padLeft(9, '0')}',
    'status': 'PAID',
    'at': at.toIso8601String(),
    'shop': _shop,
    'branch': _branch,
    'currency': 'GHS',
    'lines': lines,
    'taxLines': const <Object>[],
    'subtotal': _c(total),
    'total': _c(total),
    'cashGiven': _c(given),
    'change': _c(given - total),
    'takenBack': null,
    'url': null,
    'kept': kept,
  };
}

class _Till {
  final sales = <_Sale>[];
  final away = <String>{};
  bool linkKept = false;

  static _Till get now =>
      DemoState.instance.bucket('till_phone').putIfAbsent('till', _Till.new)
          as _Till;

  /// Begins a sale unless one is still going on.
  void show() {
    final last = sales.lastOrNull;
    if (last == null || last.done || last.refused) {
      sales.add(_Sale(DemoTillClock.now, sales.length + 1));
    }
  }

  /// One from before today, so the list is not empty on a first look.
  Map<String, dynamic> get older => _receipt(
    'demo-sale-0',
    0,
    DateTime.now().subtract(const Duration(days: 6)),
    const [
      {'name': 'Rice, 5 kg', 'quantity': 1, 'lineTotal': '95.00'},
      {'name': 'Tomato paste', 'quantity': 3, 'lineTotal': '21.00'},
    ],
    11600,
  );

  /// The one behind the link in the demo.
  Map<String, dynamic> get linked => _receipt(
    'demo-sale-link',
    90,
    DateTime.now().subtract(const Duration(minutes: 3)),
    const [
      {'name': 'Phone charger', 'quantity': 1, 'lineTotal': '45.00'},
    ],
    4500,
    kept: linkKept,
  );

  List<Map<String, dynamic>> get receipts => [
    for (final s in sales.reversed)
      if (s.done)
        _receipt(
          s.orderId,
          s.nth,
          s.shown.add(const Duration(seconds: _paid)),
          s.lines,
          s.total,
        ),
    if (linkKept) linked,
    older,
  ].where((r) => !away.contains(r['orderId'])).toList();
}

DemoReply _none(String message) =>
    DemoReply.error(404, message, code: 'NOT_FOUND');

DemoReply? tillPhoneHandler(DemoCall call) {
  final path = call.path, read = call.method == 'GET';
  if (path.startsWith('/public/receipts/') && read) {
    return DemoReply.ok({'success': true, 'receipt': _Till.now.linked});
  }
  if (!path.startsWith('/me/')) return null;
  final parts = path.substring(4).split('/');
  if (!const {
    'shopping-code',
    'till-baskets',
    'till-receipts',
  }.contains(parts.first)) {
    return null;
  }
  final till = _Till.now;
  switch (parts) {
    case ['shopping-code'] when call.method == 'POST':
      till.show();
      return DemoReply.ok({
        'success': true,
        'code': '482067',
        'qr': 'azaman://shop/${'d' * 32}',
      });
    case ['till-baskets'] when read:
      return DemoReply.ok({
        'success': true,
        'baskets': [
          for (final s in till.sales)
            if (s.open) s.basket,
        ],
        'codes': true,
      });
    case ['till-baskets', final id, ...]:
      // Opened from the demo's own list, before any code was shown.
      if (till.sales.isEmpty) till.show();
      final sale = till.sales.where((s) => s.basketId == id).firstOrNull;
      if (sale == null) return _none('This basket is not here any more.');
      if (parts.last == 'not-mine') {
        if (sale.done) {
          return DemoReply.error(
            409,
            'This was paid a moment ago.',
            code: 'BASKET_DONE',
            extra: {'basket': sale.basket},
          );
        }
        sale.refused = true;
      }
      return DemoReply.ok({'success': true, 'basket': sale.basket});
    case ['till-receipts'] when read:
      final words = (call.query['q'] ?? '').toLowerCase();
      return DemoReply.ok({
        'success': true,
        'receipts': [
          for (final r in till.receipts)
            if ('${_shop['name']} ${r['number']}'.toLowerCase().contains(words))
              r,
        ],
        'next': null,
      });
    case ['till-receipts', 'keep']:
      till.linkKept = true;
      till.away.remove('demo-sale-link');
      return DemoReply.ok({'success': true, 'receipt': till.linked});
    case ['till-receipts', final id]:
      final r = till.receipts.where((r) => r['orderId'] == id).firstOrNull;
      if (r == null) return _none('This receipt is not on your account.');
      if (call.method == 'DELETE') {
        till.away.add(id);
        return DemoReply.ok({'success': true});
      }
      return DemoReply.ok({'success': true, 'receipt': r});
  }
  return null;
}
