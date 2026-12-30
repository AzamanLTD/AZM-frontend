// =============================================================================
// AZAMAN — DEMO: SHOP (the till, the stock room and the pickup shelf)
//
// One demo store (Madina Mart) keeps one set of products and stock counts for
// the session, so the phone till, the stock tab and the shelf agree: a sale
// takes units off the count, a count raises it, and a payment prompt only turns
// "Paid" when the demo customer has approved it.
//
// Existing server routes answered here (shapes as AZM-backend sends them):
//
//   GET   /business/:bizId/products                     the public shelf
//   GET   /business-os/pos/products                     the till's tiles
//   GET   /business-os/retail/products/lookup           ?barcode= or ?sku=
//   GET   /business-os/retail/low-stock                 low products
//   PATCH /business-os/retail/products/:id/barcode      stockQty (retail.manage)
//   POST  /business-os/pos/order                        a cash sale (orders.manage)
//
// PROPOSED, not in the backend yet (the mocks' README lists a staff-started
// payment seam as missing; the backend has no Mobile Money or Azaman-code
// collection for a counter sale). Demo only:
//
//   POST  /business-os/pos/payment-intents              start a MoMo prompt or an
//                                                       Azaman code sale
//   GET   /business-os/pos/payment-intents/:id          WAITING / PAID / CANCELLED
//   POST  /business-os/pos/payment-intents/:id/cancel
//   POST  /business-os/pos/payment-intents/:id/resend
//   POST  /business-os/retail/count-requests            a count sent to a manager
//
// A real server answers 404 for those, and the till says so in words.
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/orders_handlers.dart';

class _P {
  _P(
    this.id,
    this.name,
    this.pesewas,
    this.barcode,
    this.sku,
    this.stock,
    this.threshold,
  );
  final String id;
  final String name;
  final int pesewas;
  final String barcode;
  final String sku;

  /// Units counted, or null for "not counted yet".
  int? stock;
  final int threshold;
}

class _Intent {
  _Intent(this.id, this.method, this.pesewas, this.lines, this.label)
    : createdAt = DateTime.now();
  final String id;
  final String method;
  final int pesewas;
  final List<(String, int)> lines;
  final String label;
  final DateTime createdAt;
  String status = 'WAITING';
  String? orderRef;
}

class _Shop {
  final products = <_P>[];
  final intents = <_Intent>[];
  final sales = <String, Map<String, dynamic>>{};
  final countRequests = <Map<String, dynamic>>[];
  int cashPesewas = 0;
  int seq = 4500;
  _P? byId(String id) => products.where((p) => p.id == id).firstOrNull;
}

/// How long the demo customer takes to approve a prompt.
Duration demoApproveAfter = const Duration(seconds: 7);

_Shop _model(DemoState s) {
  final b = s.bucket('shop-till');
  final existing = b['model'];
  if (existing is _Shop) return existing;
  final m = _Shop();
  void add(String n, int p, String bc, int? st, [int th = 5]) => m.products.add(
    _P('sp${m.products.length + 1}', n, p, bc, 'MM-$bc', st, th),
  );
  add('Bottled water 75cl', 500, '6001001', 48);
  add('Gari 1kg', 1800, '6001002', 4, 10);
  add('Milo 400g', 4250, '6001003', 24);
  add('Coke 50cl', 700, '6001004', 6, 12);
  add('Tin tomato', 900, '6001005', null);
  add('Rice 5kg', 12800, '6001006', 15);
  add('Sugar 1kg', 1400, '6001007', 30);
  add('Cooking oil 1l', 3200, '6001008', 9, 10);
  add('Biscuits', 600, '6001009', 60);
  add('Soap bar', 450, '6001010', 80);
  add('Eggs, tray of 30', 4500, '6001011', 12);
  add('Bread', 1200, '6001012', 0);
  _seedPickups();
  b['model'] = m;
  return m;
}

/// Five pickup orders at the shelf, so the Pickups tab can be walked: three
/// ready to hand over, one being packed and one new. Each has a fixed code the
/// "customer" reads out (482915, 271830, 903357). Paid orders only move when
/// the store moves them (their paid time is set so the demo clock does not).
void _seedPickups() {
  final orders = DemoOrders.current;
  final now = DateTime.now();
  void put(
    String ref,
    List<(String, int)> items,
    double total, {
    String? code,
    required int staffIdx,
    required bool ready,
    bool done = false,
  }) {
    final o =
        DemoOrder(
            id: 'ord-mm-${ref.toLowerCase()}',
            ref: ref,
            profileId: 'retail-001',
            businessName: 'Madina Mart',
            items: [
              for (final (n, q) in items)
                {'productId': n, 'name': n, 'quantity': q},
            ],
            subtotal: total,
            status: done ? 'COMPLETED' : 'PAID',
            escrowStatus: done ? 'SETTLED' : 'HELD',
            createdAt: now.subtract(Duration(minutes: done ? 300 : 40)),
          )
          ..fulfilment = 'PICKUP'
          ..paidAt = ready || done
              ? now.subtract(const Duration(hours: 1))
              : now.add(const Duration(days: 1))
          ..pickupCode = code
          ..staffIdx = staffIdx
          ..satisfied = done;
    orders.byId[o.id] = o;
  }

  put(
    'MM-2217',
    [('Milo 400g', 2), ('Gari 1kg', 1), ('Sugar 1kg', 1)],
    117.00,
    code: '482915',
    staffIdx: 3,
    ready: true,
  );
  put(
    'MM-2219',
    [('Cooking oil 1l', 2)],
    64.00,
    code: '271830',
    staffIdx: 3,
    ready: true,
  );
  put(
    'MM-2221',
    [('Eggs, tray of 30', 1)],
    45.00,
    code: '903357',
    staffIdx: 3,
    ready: true,
  );
  put(
    'MM-2222',
    [('Biscuits', 3), ('Soap bar', 1)],
    22.50,
    code: '615204',
    staffIdx: 1,
    ready: false,
  );
  put(
    'MM-2223',
    [('Coke 50cl', 2)],
    14.00,
    code: '338841',
    staffIdx: 0,
    ready: false,
  );
  put(
    'MM-2210',
    [('Rice 5kg', 1)],
    128.00,
    done: true,
    staffIdx: 4,
    ready: true,
  );
}

String _ghs(int pesewas) =>
    '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}';

int? _parsePesewas(Object? v) {
  if (v == null) return null;
  final d = double.tryParse('$v');
  return d == null ? null : (d * 100).round();
}

String _stockState(_P p) {
  final st = p.stock;
  if (st == null) return 'UNTRACKED';
  if (st <= 0) return 'SOLD_OUT';
  if (st <= p.threshold) return 'LOW';
  return 'IN_STOCK';
}

Map<String, dynamic> _publicJson(_P p) => {
  'id': p.id,
  'businessProfileId': 'bp-shop',
  'name': p.name,
  'slug': p.id,
  'priceGhs': _ghs(p.pesewas),
  'isActive': true,
  'soldOut': p.stock != null && p.stock! <= 0,
  'stockState': _stockState(p),
  if (_stockState(p) == 'LOW') 'stockLeft': p.stock,
};

Map<String, dynamic> _staffJson(_P p) => {
  'id': p.id,
  'name': p.name,
  'priceUsdc': _ghs(p.pesewas),
  'sku': p.sku,
  'barcode': p.barcode,
  'stockQty': p.stock,
  'lowStockThreshold': p.threshold,
  'isActive': true,
  'isAvailable': p.stock == null || p.stock! > 0,
};

Map<String, dynamic> _intentJson(_Intent i) => {
  'id': i.id,
  'method': i.method,
  'status': i.status,
  'amount': _ghs(i.pesewas),
  'customerLabel': i.label,
  'createdAt': i.createdAt.toIso8601String(),
  if (i.orderRef != null) 'orderRef': i.orderRef,
};

/// Settles a waiting prompt once the demo customer has had time to approve.
void _settle(_Shop m, _Intent i) {
  if (i.status != 'WAITING') return;
  if (DateTime.now().difference(i.createdAt) < demoApproveAfter) return;
  i.status = 'PAID';
  i.orderRef = 'POS-${(m.seq++).toRadixString(36).toUpperCase()}';
  for (final (id, q) in i.lines) {
    final p = m.byId(id);
    if (p?.stock != null) p!.stock = (p.stock! - q).clamp(0, 1 << 30);
  }
}

/// End-of-shift items for the Shop till, derived from the live model.
List<String> workShopOpenItems(DemoState s) {
  final m = _model(s);
  final out = <String>[];
  if (m.cashPesewas > 0) {
    out.add('Till drawer not counted: GH₵ ${_ghs(m.cashPesewas)} cash taken');
  }
  final waiting = m.intents.where((i) => i.status == 'WAITING').length;
  if (waiting > 0) {
    out.add(
      '$waiting payment prompt${waiting == 1 ? '' : 's'} still waiting for the customer',
    );
  }
  final open = DemoOrders.current.byId.values
      .where(
        (o) =>
            o.businessName == 'Madina Mart' &&
            o.status == 'PAID' &&
            !o.satisfied,
      )
      .length;
  if (open > 0) {
    out.add('$open pickup order${open == 1 ? '' : 's'} not handed over yet');
  }
  return out;
}

DemoReply? workShopHandler(DemoCall call) {
  final path = call.path;
  final s = DemoState.instance;
  if (!s.workMode) return null;
  if (path == '/business-os/shop/orders' && call.method == 'GET') {
    _model(s); // seeds the pickup orders, then the shared orders read answers
    return null;
  }
  final isShelf =
      path == '/business-os/pos/products' ||
      RegExp(r'^/business/AZB-SHOP01/products$').hasMatch(path);
  final isOs =
      path.startsWith('/business-os/retail/') ||
      path.startsWith('/business-os/pos/');
  if (!isShelf && !isOs) return null;
  final m = _model(s);

  if (isShelf && call.method == 'GET') {
    return DemoReply.ok({
      'success': true,
      'products': [for (final p in m.products) _publicJson(p)],
      'hasMore': false,
    });
  }

  if (call.method == 'GET' && path == '/business-os/retail/products/lookup') {
    final code = call.query['barcode'] ?? call.query['sku'];
    if (code == null || code.isEmpty) {
      return const DemoReply(400, {
        'error': 'Provide barcode or sku query param',
      });
    }
    final matches = m.products.where(
      (p) =>
          call.query.containsKey('barcode') ? p.barcode == code : p.sku == code,
    );
    if (matches.length > 1) {
      return const DemoReply(409, {
        'code': 'AMBIGUOUS_BARCODE',
        'message': 'Several items share this barcode. Enter the exact SKU.',
      });
    }
    final p = matches.firstOrNull;
    if (p == null) {
      return const DemoReply(404, {
        'error': 'No product matches that barcode/SKU',
      });
    }
    return DemoReply.ok({
      ..._staffJson(p),
      'isLowStock': p.stock != null && p.stock! <= p.threshold,
    });
  }

  if (call.method == 'GET' && path == '/business-os/retail/low-stock') {
    return DemoReply.ok({
      'success': true,
      'items': [
        for (final p in m.products)
          if (p.stock != null && p.stock! <= p.threshold) _staffJson(p),
      ],
    });
  }

  final patch = RegExp(
    r'^/business-os/retail/products/([^/]+)/barcode$',
  ).firstMatch(path);
  if (patch != null && call.method == 'PATCH') {
    final p = m.byId(patch.group(1)!);
    if (p == null) {
      return DemoReply.error(404, 'Product not found.', code: 'NOT_FOUND');
    }
    final q = call.body['stockQty'];
    if (q is num && q >= 0) p.stock = q.toInt();
    return DemoReply.ok({'success': true, 'product': _staffJson(p)});
  }

  if (call.method == 'POST' && path == '/business-os/retail/count-requests') {
    final p = m.byId('${call.body['productId']}');
    final counted = call.body['counted'];
    if (p == null || counted is! num || counted < 0) {
      return DemoReply.error(
        400,
        'Send the product and the count.',
        code: 'BAD_COUNT',
      );
    }
    m.countRequests.add({'productId': p.id, 'counted': counted.toInt()});
    return DemoReply.created({
      'success': true,
      'requestId': 'cr-${m.countRequests.length}',
    });
  }

  if (call.method == 'POST' && path == '/business-os/pos/order') {
    return _cashSale(m, call);
  }

  if (call.method == 'POST' && path == '/business-os/pos/payment-intents') {
    final lines = _lines(m, call.body['items']);
    if (lines == null) {
      return DemoReply.error(400, 'Items are required.', code: 'BAD_ITEMS');
    }
    final bad = _stockProblem(m, lines);
    if (bad != null) return bad;
    final method = '${call.body['method']}'.toUpperCase();
    if (method != 'MOMO' && method != 'AZAMAN_CODE') {
      return DemoReply.error(
        400,
        'Choose MoMo or an Azaman code.',
        code: 'BAD_METHOD',
      );
    }
    final phone = '${call.body['phone'] ?? ''}'.replaceAll(RegExp(r'\s'), '');
    if (method == 'MOMO' && !RegExp(r'^0\d{9}$').hasMatch(phone)) {
      return DemoReply.error(
        400,
        'Enter the customer’s ten-digit Mobile Money number.',
        code: 'BAD_PHONE',
      );
    }
    final key = '${call.body['idempotencyKey'] ?? ''}';
    final existing = m.intents
        .where((i) => key.isNotEmpty && i.id == 'pi-$key')
        .firstOrNull;
    if (existing != null) {
      return DemoReply.ok({'success': true, 'intent': _intentJson(existing)});
    }
    final total = lines.fold<int>(0, (n, l) => n + l.$1.pesewas * l.$2);
    final i = _Intent(
      key.isEmpty ? 'pi-${m.intents.length + 1}' : 'pi-$key',
      method,
      total,
      [for (final l in lines) (l.$1.id, l.$2)],
      method == 'MOMO'
          ? 'Mobile Money ${phone.substring(0, 3)} *** ${phone.substring(6)}'
          : 'Azaman code',
    );
    m.intents.add(i);
    return DemoReply.created({'success': true, 'intent': _intentJson(i)});
  }

  final intent = RegExp(
    r'^/business-os/pos/payment-intents/([^/]+)(?:/(cancel|resend))?$',
  ).firstMatch(path);
  if (intent != null) {
    final i = m.intents.where((x) => x.id == intent.group(1)).firstOrNull;
    if (i == null) {
      return DemoReply.error(
        404,
        'We could not find that payment.',
        code: 'NOT_FOUND',
      );
    }
    _settle(m, i);
    final act = intent.group(2);
    if (call.method == 'GET' && act == null) {
      return DemoReply.ok({'success': true, 'intent': _intentJson(i)});
    }
    if (call.method == 'POST' && act == 'cancel') {
      if (i.status == 'PAID') {
        return DemoReply.error(
          409,
          'The customer already paid.',
          code: 'ALREADY_PAID',
        );
      }
      i.status = 'CANCELLED';
      return DemoReply.ok({'success': true, 'intent': _intentJson(i)});
    }
    if (call.method == 'POST' && act == 'resend') {
      if (i.status != 'WAITING') {
        return DemoReply.error(
          409,
          'This payment is no longer waiting.',
          code: 'NOT_WAITING',
        );
      }
      return DemoReply.ok({'success': true, 'intent': _intentJson(i)});
    }
  }
  return null;
}

List<(_P, int)>? _lines(_Shop m, Object? raw) {
  if (raw is! List || raw.isEmpty) return null;
  final out = <(_P, int)>[];
  for (final r in raw) {
    if (r is! Map) return null;
    final p = m.byId('${r['productId']}');
    final q = int.tryParse('${r['qty'] ?? r['quantity'] ?? 1}');
    if (p == null || q == null || q < 1 || q > 50) return null;
    out.add((p, q));
  }
  return out;
}

DemoReply? _stockProblem(_Shop m, List<(_P, int)> lines) {
  for (final (p, q) in lines) {
    final left = p.stock;
    if (left != null && q > left) {
      return DemoReply.error(
        409,
        left <= 0 ? '${p.name} is sold out.' : 'Only $left ${p.name} left.',
        code: 'POS_INSUFFICIENT_STOCK',
      );
    }
  }
  return null;
}

DemoReply _cashSale(_Shop m, DemoCall call) {
  final key = '${call.body['idempotencyKey'] ?? ''}';
  if (key.isNotEmpty && m.sales.containsKey(key)) {
    return DemoReply.ok({...m.sales[key]!, 'duplicate': true});
  }
  final lines = _lines(m, call.body['items']);
  if (lines == null) {
    return DemoReply.error(
      400,
      'Each item requires a valid productId and integer quantity from 1 to 50.',
      code: 'BAD_ITEMS',
    );
  }
  final bad = _stockProblem(m, lines);
  if (bad != null) return bad;
  final total = lines.fold<int>(0, (n, l) => n + l.$1.pesewas * l.$2);
  final given = _parsePesewas(call.body['cashGiven']) ?? 0;
  if (given < total) {
    return DemoReply.error(
      400,
      'Insufficient cash received.',
      code: 'POS_CASH_SHORT',
    );
  }
  for (final (p, q) in lines) {
    if (p.stock != null) p.stock = p.stock! - q;
  }
  m.cashPesewas += total;
  final ref = 'POS-${(m.seq++).toRadixString(36).toUpperCase()}';
  final reply = {
    'success': true,
    'order': {'id': 'o-$ref', 'orderRef': ref, 'status': 'COMPLETED'},
    'duplicate': false,
    'currency': 'GHS',
    'computedSubtotal': _ghs(total),
    'computedTax': '0.00',
    'computedGrand': _ghs(total),
    'change': _ghs(given - total),
  };
  if (key.isNotEmpty) m.sales[key] = reply;
  return DemoReply.created(reply);
}
