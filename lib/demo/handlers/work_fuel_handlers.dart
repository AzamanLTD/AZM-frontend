// =============================================================================
// AZAMAN — DEMO: FUEL (the pump attendant's phone)
//
// Tema Fuel Stop, four pumps: petrol at GH₵ 15.40, diesel at GH₵ 16.80 and
// premium with NO price (so it shows "—" and cannot be sold). One stateful
// model keeps the pumps, the customer's pump request, walk-in sales and the
// shift's meter readings in step.
//
// EVERYTHING BELOW IS PROPOSED AND DEMO ONLY. The backend has no fuel
// permission keys, no FuelSale state machine and no station routes (see the
// 13 Dec fuel note and the mocks' README); the owner decides whether to build
// them. The attendant right is proposed as fuel.pumps.attend, closing a shift
// as fuel.shifts.manage and approving a close as fuel.reconcile.
//
//   GET  /business-os/fuel/station            prices per litre and the pumps
//   GET  /business-os/fuel/requests/:id       a customer's pump request; its
//                                             payment starts being watched
//                                             when the attendant opens it
//   POST /business-os/fuel/requests/:id/authorise   409 PAYMENT_NOT_CONFIRMED
//                                             until the provider has confirmed
//   POST /business-os/fuel/requests/:id/decline     409 once it is paid
//   POST /business-os/fuel/sales              walk-in {pump, grade, amount,
//                                             method CASH|MOMO, phone,
//                                             idempotencyKey}; 409 NO_PRICE
//   GET  /business-os/fuel/sales/:id          WAITING, PAID or CANCELLED
//   POST /business-os/fuel/sales/:id/cancel
//   GET  /business-os/fuel/shift              sales, MoMo, cash, meter readings
//   POST /business-os/fuel/shift/readings     {pump, closing}
//   POST /business-os/fuel/shift/close        sent for approval, CLOSED only
//                                             after a supervisor approves
//
// Cash is recorded and reported; Azaman never holds it. A sale is PAID only
// after the (demo) provider confirms.
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';

/// How long the demo provider takes to confirm a MoMo payment.
Duration demoFuelPaidAfter = const Duration(seconds: 6);

/// How long the demo supervisor takes to approve a shift close.
Duration demoFuelApproveAfter = const Duration(seconds: 8);

const _prices = <String, int?>{'PETROL': 1540, 'DIESEL': 1680, 'PREMIUM': null};

class _Pump {
  _Pump(this.n, this.grade, this.state, {this.mine = true});
  final int n;
  String grade;
  String state; // IDLE, ASKING, PUMPING, NOT_MINE
  bool mine;
  String? customer, lastSale, preset, attendant, requestId;
  int? amount;
}

class _Req {
  _Req({
    required this.id,
    required this.pump,
    required this.grade,
    required this.customer,
    required this.vehicle,
    required this.amount,
  });
  final String id, customer, vehicle, grade;
  final int pump, amount;
  DateTime? viewedAt;
  String status = 'OPEN'; // OPEN, AUTHORISED, DECLINED
}

class _Sale {
  _Sale(this.id, this.pump, this.grade, this.amount, this.method, this.phone)
    : createdAt = DateTime.now();
  final String id, grade, method, phone;
  final int pump, amount;
  final DateTime createdAt;
  String status = 'WAITING';
}

class _Fuel {
  final pumps = [
    _Pump(1, 'PETROL', 'ASKING')
      ..requestId = 'rq1'
      ..customer = 'Ama K.'
      ..amount = 20000,
    _Pump(2, 'DIESEL', 'IDLE')..lastSale = '10:31',
    _Pump(3, 'PETROL', 'PUMPING')
      ..customer = 'Fiifi B.'
      ..preset = '150.00'
      ..amount = 15000,
    _Pump(4, 'PETROL', 'NOT_MINE', mine: false)..attendant = 'Yaw',
  ];
  final req = _Req(
    id: 'rq1',
    pump: 1,
    grade: 'PETROL',
    customer: 'Ama K.',
    vehicle: 'Toyota Corolla · GR 2210-23',
    amount: 20000,
  );
  final sales = <_Sale>[];
  final keys = <String, _Sale>{};
  int seq = 0;
  int count = 38;
  int momo = 498000;
  int cash = 144000;

  // Meter readings in tenths of a litre, so no floating point.
  final opening = {1: 1842204, 3: 917708 - 3802};
  final closing = <int, int?>{1: null, 3: 917708};
  // Litres sold on each pump today, tenths.
  final sold = {1: 4100, 3: 3802};
  DateTime? closeSentAt;
  bool closed = false;
}

_Fuel _m(DemoState s) {
  final b = s.bucket('fuel-work');
  final e = b['model'];
  if (e is _Fuel) return e;
  final m = _Fuel();
  b['model'] = m;
  return m;
}

String _ghs(int p) => '${p ~/ 100}.${(p % 100).toString().padLeft(2, '0')}';

String _litres(int amountPesewas, int pricePesewas) {
  final hundredths = (amountPesewas * 100 / pricePesewas).round();
  return '${hundredths ~/ 100}.${(hundredths % 100).toString().padLeft(2, '0')}';
}

String _tenths(int t) => '${t ~/ 10}.${t % 10}';

bool _reqPaid(_Req r) =>
    r.viewedAt != null &&
    DateTime.now().difference(r.viewedAt!) >= demoFuelPaidAfter;

void _settleSale(_Fuel m, _Sale s) {
  if (s.status != 'WAITING') return;
  if (DateTime.now().difference(s.createdAt) < demoFuelPaidAfter) return;
  _paySale(m, s);
}

void _paySale(_Fuel m, _Sale s) {
  s.status = 'PAID';
  m.count += 1;
  if (s.method == 'CASH') {
    m.cash += s.amount;
  } else {
    m.momo += s.amount;
  }
  final price = _prices[s.grade]!;
  m.sold[s.pump] = (m.sold[s.pump] ?? 0) + (s.amount * 10 / price).round();
  final p = m.pumps.firstWhere((x) => x.n == s.pump);
  p.lastSale =
      '${DateTime.now().hour.toString().padLeft(2, '0')}:'
      '${DateTime.now().minute.toString().padLeft(2, '0')}';
}

void _settleClose(_Fuel m) {
  final t = m.closeSentAt;
  if (!m.closed &&
      t != null &&
      DateTime.now().difference(t) >= demoFuelApproveAfter) {
    m.closed = true;
  }
}

/// End-of-shift items for the pump attendant.
List<String> workFuelOpenItems(DemoState s) {
  final m = _m(s);
  _settleClose(m);
  final out = <String>[];
  if (m.req.status == 'OPEN') {
    out.add('Pump ${m.req.pump}: a customer is waiting for you');
  }
  if (!m.closed) {
    out.add(
      m.closeSentAt == null
          ? 'Shift not closed: closing meter readings needed'
          : 'Shift close waiting for a supervisor',
    );
  }
  final w = m.sales.where((x) => x.status == 'WAITING').length;
  if (w > 0) out.add('$w MoMo payment${w == 1 ? '' : 's'} still waiting');
  return out;
}

Map<String, dynamic> _pumpJson(_Fuel m, _Pump p) {
  final open = p.requestId != null && m.req.status == 'OPEN';
  final state = p.state == 'ASKING' && !open ? 'IDLE' : p.state;
  return {
    'n': p.n,
    'grade': p.grade,
    'state': state,
    'mine': p.mine,
    if (p.customer != null) 'customer': p.customer,
    if (p.amount != null) 'amount': _ghs(p.amount!),
    if (p.preset != null) 'preset': p.preset,
    if (p.lastSale != null) 'lastSale': p.lastSale,
    if (p.attendant != null) 'attendant': p.attendant,
    if (open) 'requestId': p.requestId,
  };
}

Map<String, dynamic> _saleJson(_Sale s) {
  final price = _prices[s.grade]!;
  return {
    'id': s.id,
    'status': s.status,
    'method': s.method,
    'pump': s.pump,
    'grade': s.grade,
    'amount': _ghs(s.amount),
    'litres': _litres(s.amount, price),
  };
}

DemoReply? workFuelHandler(DemoCall call) {
  final path = call.path;
  if (!path.startsWith('/business-os/fuel/')) return null;
  final s = DemoState.instance;
  if (!s.workMode) return null;
  final m = _m(s);

  if (call.method == 'GET' && path == '/business-os/fuel/station') {
    return DemoReply.ok({
      'success': true,
      'station': {
        'name': 'Tema Fuel Stop',
        'prices': {
          for (final e in _prices.entries)
            e.key: e.value == null ? null : _ghs(e.value!),
        },
        'pumps': [for (final p in m.pumps) _pumpJson(m, p)],
      },
    });
  }

  final rq = RegExp(
    r'^/business-os/fuel/requests/([^/]+)(?:/(authorise|decline))?$',
  ).firstMatch(path);
  if (rq != null) {
    final r = m.req;
    if (rq.group(1) != r.id) {
      return DemoReply.error(404, 'That request is gone.', code: 'NOT_FOUND');
    }
    final price = _prices[r.grade]!;
    if (call.method == 'GET' && rq.group(2) == null) {
      r.viewedAt ??= DateTime.now();
      return DemoReply.ok({
        'success': true,
        'request': {
          'id': r.id,
          'status': r.status,
          'pump': r.pump,
          'grade': r.grade,
          'customer': r.customer,
          'vehicle': r.vehicle,
          'amount': _ghs(r.amount),
          'pricePerLitre': _ghs(price),
          'litres': _litres(r.amount, price),
          'payment': {
            'method': 'MOMO',
            'status': _reqPaid(r) ? 'PAID' : 'WAITING',
          },
        },
      });
    }
    if (call.method == 'POST' && rq.group(2) == 'authorise') {
      if (r.status != 'OPEN') {
        return DemoReply.error(
          409,
          'This request is already ${r.status.toLowerCase()}.',
          code: 'DECIDED',
        );
      }
      if (!_reqPaid(r)) {
        return DemoReply.error(
          409,
          'Payment not confirmed. Do not start the pump yet.',
          code: 'PAYMENT_NOT_CONFIRMED',
        );
      }
      r.status = 'AUTHORISED';
      m.count += 1;
      m.momo += r.amount;
      final p = m.pumps.firstWhere((x) => x.n == r.pump);
      p.state = 'PUMPING';
      p.preset = _ghs(r.amount);
      p.requestId = null;
      m.sold[r.pump] = (m.sold[r.pump] ?? 0) + (r.amount * 10 / price).round();
      s.poke();
      return DemoReply.ok({'success': true});
    }
    if (call.method == 'POST' && rq.group(2) == 'decline') {
      if (r.status != 'OPEN') {
        return DemoReply.error(
          409,
          'This request is already ${r.status.toLowerCase()}.',
          code: 'DECIDED',
        );
      }
      if (_reqPaid(r)) {
        return DemoReply.error(
          409,
          'Already paid. Authorise the pump, or ask a manager to refund.',
          code: 'PAID_REFUND_NEEDED',
        );
      }
      r.status = 'DECLINED';
      s.poke();
      return DemoReply.ok({'success': true});
    }
  }

  if (call.method == 'POST' && path == '/business-os/fuel/sales') {
    final key = '${call.body['idempotencyKey'] ?? ''}';
    final dup = m.keys[key];
    if (key.isNotEmpty && dup != null) {
      _settleSale(m, dup);
      return DemoReply.ok({'success': true, 'sale': _saleJson(dup)});
    }
    final pump = (call.body['pump'] as num?)?.toInt() ?? 0;
    final p = m.pumps.where((x) => x.n == pump).firstOrNull;
    if (p == null || !p.mine) {
      return DemoReply.error(
        403,
        'Pump $pump is not yours.',
        code: 'NOT_YOUR_PUMP',
      );
    }
    final grade = '${call.body['grade']}'.toUpperCase();
    if (!_prices.containsKey(grade)) {
      return DemoReply.error(400, 'Pick petrol or diesel.', code: 'BAD_GRADE');
    }
    final price = _prices[grade];
    if (price == null) {
      return DemoReply.error(
        409,
        '${grade[0]}${grade.substring(1).toLowerCase()} has no price set. It cannot be sold.',
        code: 'NO_PRICE',
      );
    }
    final amount = ((double.tryParse('${call.body['amount']}') ?? 0) * 100)
        .round();
    if (amount < 500 || amount > 200000) {
      return DemoReply.error(
        400,
        'Amount must be between GH₵ 5.00 and GH₵ 2,000.00.',
        code: 'BAD_AMOUNT',
      );
    }
    final method = '${call.body['method']}'.toUpperCase();
    final phone = '${call.body['phone'] ?? ''}'.replaceAll(RegExp(r'\s'), '');
    if (method != 'CASH' && method != 'MOMO') {
      return DemoReply.error(400, 'Choose cash or MoMo.', code: 'BAD_METHOD');
    }
    if (method == 'MOMO' && !RegExp(r'^0\d{9}$').hasMatch(phone)) {
      return DemoReply.error(
        400,
        'Mobile Money needs the customer’s ten-digit number.',
        code: 'BAD_PHONE',
      );
    }
    final sale = _Sale('fs-${++m.seq}', pump, grade, amount, method, phone);
    m.sales.add(sale);
    if (key.isNotEmpty) m.keys[key] = sale;
    if (method == 'CASH') _paySale(m, sale);
    s.poke();
    return DemoReply.created({'success': true, 'sale': _saleJson(sale)});
  }

  final one = RegExp(
    r'^/business-os/fuel/sales/([^/]+)(?:/(cancel))?$',
  ).firstMatch(path);
  if (one != null) {
    final sale = m.sales.where((x) => x.id == one.group(1)).firstOrNull;
    if (sale == null) {
      return DemoReply.error(
        404,
        'We could not find that sale.',
        code: 'NOT_FOUND',
      );
    }
    _settleSale(m, sale);
    if (call.method == 'GET' && one.group(2) == null) {
      return DemoReply.ok({'success': true, 'sale': _saleJson(sale)});
    }
    if (call.method == 'POST' && one.group(2) == 'cancel') {
      if (sale.status == 'PAID') {
        return DemoReply.error(
          409,
          'The customer already paid.',
          code: 'ALREADY_PAID',
        );
      }
      sale.status = 'CANCELLED';
      return DemoReply.ok({'success': true, 'sale': _saleJson(sale)});
    }
  }

  if (call.method == 'GET' && path == '/business-os/fuel/shift') {
    for (final x in m.sales) {
      _settleSale(m, x);
    }
    _settleClose(m);
    return DemoReply.ok({
      'success': true,
      'shift': {
        'sales': m.count,
        'pumps': [1, 3],
        'total': _ghs(m.momo + m.cash),
        'momo': _ghs(m.momo),
        'cash': _ghs(m.cash),
        'status': m.closed
            ? 'CLOSED'
            : (m.closeSentAt != null ? 'PENDING_APPROVAL' : 'OPEN'),
        'readings': [
          for (final n in [1, 3])
            {
              'pump': n,
              'opening': _tenths(m.opening[n]!),
              'closing': m.closing[n] == null ? null : _tenths(m.closing[n]!),
              'soldLitres': _tenths(m.sold[n]!),
              if (m.closing[n] != null)
                'difference': () {
                  final d = (m.closing[n]! - m.opening[n]!) - m.sold[n]!;
                  return '${d < 0 ? '-' : (d > 0 ? '+' : '')}${_tenths(d.abs())}';
                }(),
            },
        ],
      },
    });
  }

  if (call.method == 'POST' && path == '/business-os/fuel/shift/readings') {
    if (m.closeSentAt != null) {
      return DemoReply.error(
        409,
        'The close is already sent.',
        code: 'CLOSE_SENT',
      );
    }
    final pump = (call.body['pump'] as num?)?.toInt() ?? 0;
    final tenths = ((double.tryParse('${call.body['closing']}') ?? -1) * 10)
        .round();
    if (!m.opening.containsKey(pump)) {
      return DemoReply.error(
        404,
        'Pump $pump is not on your shift.',
        code: 'NOT_FOUND',
      );
    }
    if (tenths < m.opening[pump]!) {
      return DemoReply.error(
        400,
        'The closing reading is lower than the opening reading.',
        code: 'READING_LOWER',
      );
    }
    m.closing[pump] = tenths;
    s.poke();
    return DemoReply.ok({'success': true});
  }

  if (call.method == 'POST' && path == '/business-os/fuel/shift/close') {
    if (m.closing.values.any((v) => v == null)) {
      return DemoReply.error(
        409,
        'Enter every closing reading first.',
        code: 'READINGS_MISSING',
      );
    }
    m.closeSentAt ??= DateTime.now();
    s.poke();
    return DemoReply.ok({'success': true, 'status': 'PENDING_APPROVAL'});
  }
  return null;
}
