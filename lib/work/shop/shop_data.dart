// lib/work/shop/shop_data.dart
// =============================================================================
// THE PHONE TILL, THE STOCK LIST AND THE COUNT (Work mode, Shop).
//
// Existing server routes used: GET /business/:bizId/products (the public shelf,
// for the tiles), GET /business-os/retail/products/lookup (a barcode or SKU),
// GET /business-os/retail/low-stock, GET /business-os/retail/stock-movements,
// PATCH /business-os/retail/products/:id/
// barcode (stockQty), and POST /business-os/pos/order (a cash sale).
//
// PROPOSED, not in the backend (the mocks' README lists them as missing): a
// staff-started Mobile Money prompt or Azaman-code sale
// (POST /business-os/pos/payment-intents and its status, cancel and resend) and
// a count sent to a manager (POST /business-os/retail/count-requests). Against
// a server without them the till says so in words and takes cash instead.
//
// Rules this file keeps: cedis only; an unknown price or stock is "—", never 0;
// a sale is "paid" only after the server says so; one idempotency key per
// logical sale, so a retry never double-charges.
// =============================================================================

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';

/// A cedi amount in pesewas (integers, so the till never rounds a double).
int? pesewasOf(String? ghs2dp) {
  if (ghs2dp == null) return null;
  final m = RegExp(r'^(\d+)\.(\d{2})$').firstMatch(ghs2dp.trim());
  if (m == null) return null;
  return int.parse(m.group(1)!) * 100 + int.parse(m.group(2)!);
}

/// "GH₵ 52.50" from pesewas; "—" when unknown.
String ghsText(int? pesewas) {
  if (pesewas == null) return '—';
  final whole = (pesewas ~/ 100).toString();
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return 'GH₵ $grouped.${(pesewas % 100).toString().padLeft(2, '0')}';
}

class TillProduct {
  const TillProduct({
    required this.id,
    required this.name,
    required this.pesewas,
    required this.soldOut,
    this.left,
  });
  final String id;
  final String name;

  /// Null when the shelf sent no cedi price: the tile shows "—" and cannot be
  /// sold.
  final int? pesewas;
  final bool soldOut;

  /// Units left, only when the server says the product is low.
  final int? left;

  bool get sellable => pesewas != null && !soldOut;

  factory TillProduct.fromJson(Map<String, dynamic> j) => TillProduct(
    id: '${j['id']}',
    name: '${j['name'] ?? ''}',
    pesewas: pesewasOf(
      j['priceGhs'] is String ? j['priceGhs'] as String : null,
    ),
    soldOut: j['soldOut'] == true || '${j['stockState']}' == 'SOLD_OUT',
    left: j['stockLeft'] is num ? (j['stockLeft'] as num).toInt() : null,
  );
}

class TillLine {
  const TillLine(this.product, this.qty);
  final TillProduct product;
  final int qty;
  int get pesewas => (product.pesewas ?? 0) * qty;
}

class TillCartState {
  const TillCartState({this.lines = const [], this.saleKey = ''});
  final List<TillLine> lines;

  /// One key per logical sale. It changes whenever the basket changes, so a
  /// retry of the same sale is the same sale and a different basket is not.
  final String saleKey;

  int get count => lines.fold(0, (n, l) => n + l.qty);
  int get pesewas => lines.fold(0, (n, l) => n + l.pesewas);
  bool get isEmpty => lines.isEmpty;
}

class TillCart extends StateNotifier<TillCartState> {
  TillCart() : super(const TillCartState());

  int _n = 0;
  String _key() => 'till-${DateTime.now().microsecondsSinceEpoch}-${_n++}';

  /// Adds one. Returns false (and adds nothing) when the product cannot be
  /// sold or the basket would pass what the shelf says is left.
  bool add(TillProduct p) {
    if (!p.sellable) return false;
    final i = state.lines.indexWhere((l) => l.product.id == p.id);
    final have = i < 0 ? 0 : state.lines[i].qty;
    if (have >= 50) return false;
    if (p.left != null && have + 1 > p.left!) return false;
    final lines = [...state.lines];
    if (i < 0) {
      lines.add(TillLine(p, 1));
    } else {
      lines[i] = TillLine(p, have + 1);
    }
    state = TillCartState(lines: lines, saleKey: _key());
    return true;
  }

  void change(TillProduct p, int by) {
    final i = state.lines.indexWhere((l) => l.product.id == p.id);
    if (i < 0) return;
    final q = state.lines[i].qty + by;
    final lines = [...state.lines];
    if (q <= 0) {
      lines.removeAt(i);
    } else if (q <= 50 && (p.left == null || q <= p.left!)) {
      lines[i] = TillLine(p, q);
    } else {
      return;
    }
    state = TillCartState(lines: lines, saleKey: lines.isEmpty ? '' : _key());
  }

  void clear() => state = const TillCartState();
}

/// One basket per store: a basket never follows the cashier to another store.
final tillCartProvider = StateNotifierProvider.autoDispose
    .family<TillCart, TillCartState, String?>((ref, workplaceId) => TillCart());

/// All applicable lines on the till's settlement response. The service rounds
/// each line to eight decimal places, then to pesewas, both half up.
int? tillTaxPesewas(int subtotal, Object? rules) {
  if (subtotal < 0 || rules is! List) return null;
  var total = BigInt.zero;
  for (final rule in rules) {
    if (rule is! Map || rule['value'] is! String) return null;
    final m = RegExp(
      r'^(\d{1,16})(?:\.(\d{1,8}))?$',
    ).firstMatch(rule['value'] as String);
    if (m == null) return null;
    final value = BigInt.parse(m[1]! + (m[2] ?? '').padRight(8, '0'));
    final scaled = switch (rule['type']) {
      'FLAT' => value,
      'PERCENTAGE' =>
        (BigInt.from(subtotal) * value + BigInt.from(5000)) ~/
            BigInt.from(10000),
      _ => null,
    };
    if (scaled == null) return null;
    total += (scaled + BigInt.from(500000)) ~/ BigInt.from(1000000);
  }
  if (total + BigInt.from(subtotal) > BigInt.from(9007199254740991)) {
    return null;
  }
  return total.toInt();
}

class TillReceipt {
  const TillReceipt({
    required this.orderRef,
    required this.pesewas,
    required this.method,
    required this.lines,
    this.cashGiven,
    this.tax,
    this.change,
  });
  final String orderRef;
  final int? pesewas;
  final String method;
  final List<TillLine> lines;
  final int? cashGiven;
  final int? tax;
  final int? change;
}

class PaymentIntent {
  const PaymentIntent({
    required this.id,
    required this.method,
    required this.status,
    required this.pesewas,
    required this.customerLabel,
    this.orderRef,
  });
  final String id;
  final String method;

  /// WAITING, PAID or CANCELLED. Only PAID is a sale.
  final String status;
  final int? pesewas;
  final String customerLabel;
  final String? orderRef;

  bool get paid => status == 'PAID';
  bool get waiting => status == 'WAITING';

  factory PaymentIntent.fromJson(Map<String, dynamic> j) => PaymentIntent(
    id: '${j['id']}',
    method: '${j['method']}',
    status: '${j['status']}',
    pesewas: pesewasOf(j['amount']?.toString()),
    customerLabel: '${j['customerLabel'] ?? ''}',
    orderRef: j['orderRef']?.toString(),
  );
}

class StockItem {
  const StockItem({
    required this.id,
    required this.name,
    this.stock,
    this.reserved,
    this.threshold,
    this.sku,
    this.photoUrl,
  });
  final String id;
  final String name;

  /// Null means not counted yet: the row shows "—".
  final int? stock;
  // The server already deducts these units when an app order is placed.
  final int? reserved;
  String get reservationLabel =>
      'Set aside for orders: ${reserved ?? '\u2014'}';
  final int? threshold;
  final String? sku;

  /// The product's first picture; null when it has none or none was sent.
  final String? photoUrl;

  bool get low => stock != null && stock! <= (threshold ?? 5);

  factory StockItem.fromJson(Map<String, dynamic> j) => StockItem(
    id: '${j['id']}',
    name: '${j['name'] ?? ''}',
    stock: j['stockQty'] is num ? (j['stockQty'] as num).toInt() : null,
    reserved: switch ((j['stockQty'], j['reservedQty'])) {
      (int stock, int held) when held >= 0 && stock >= 0 => held,
      _ => null,
    },
    threshold: j['lowStockThreshold'] is num
        ? (j['lowStockThreshold'] as num).toInt()
        : null,
    sku: j['sku']?.toString(),
    photoUrl: _httpsUrl(
      j['imageUrls'] is List
          ? (j['imageUrls'] as List).whereType<String>().firstOrNull
          : null,
    ),
  );
}

String? _httpsUrl(Object? value) =>
    value is String && value.startsWith('https://') ? value : null;

int? _whole(Object? value) => value is num ? value.toInt() : null;

/// What the history can be narrowed to, in the server's words.
enum StockHistoryKind {
  all('All', null),
  sales('Sales', 'SALE'),
  received('Received', 'RECEIPT'),
  counts('Counts', 'COUNT');

  const StockHistoryKind(this.label, this.type);
  final String label;
  final String? type;
}

/// One product in a movement.
class StockMovementLine {
  const StockMovementLine({
    required this.effect,
    this.name,
    this.photoUrl,
    this.change,
    this.before,
    this.after,
    this.packs,
  });
  final String? packs;
  final String? name;
  final String? photoUrl;

  /// Single units in (+) or out (−); null when the server does not know.
  final int? change;

  /// The product's own figure around the movement, when it was recorded.
  final int? before;
  final int? after;

  /// APPLIED, NOT_TRACKED, NOT_LINKED or UNKNOWN: what the server can prove
  /// about the product's figure.
  final String effect;

  factory StockMovementLine.fromJson(Map<String, dynamic> j) =>
      StockMovementLine(
        name: j['name']?.toString(),
        photoUrl: _httpsUrl(j['photoUrl']),
        change: _whole(j['change']),
        before: _whole(j['before']),
        after: _whole(j['after']),
        effect: '${j['effect'] ?? 'UNKNOWN'}',
        packs: switch (j['packs']) {
          {'count': int count, 'size': int size} when count > 0 && size > 1 =>
            '$count ${count == 1 ? 'pack' : 'packs'} of $size',
          _ => null,
        },
      );
}

/// A sale, an ended order, a delivery, a count or a correction.
class StockMovement {
  const StockMovement({
    required this.id,
    required this.kind,
    required this.held,
    required this.lines,
    required this.lineCount,
    this.at,
    this.ref,
    this.supplier,
    this.by,
  });
  final String id;
  final String kind;
  final DateTime? at;
  final String? ref;
  final String? supplier;
  final String? by;

  /// An app order not paid yet: its units are set aside, not sold.
  final bool held;
  final List<StockMovementLine> lines;

  /// Every line of the document; a long one sends only the first of them.
  final int lineCount;

  factory StockMovement.fromJson(Map<String, dynamic> j) {
    final lines = [
      for (final l in (j['lines'] as List? ?? const []))
        if (l is Map) StockMovementLine.fromJson(Map<String, dynamic>.from(l)),
    ];
    return StockMovement(
      id: '${j['id']}',
      kind: '${j['kind']}',
      at: DateTime.tryParse('${j['at']}'),
      ref: j['ref']?.toString(),
      supplier: j['supplier']?.toString(),
      by: j['by']?.toString(),
      held: j['held'] == true,
      lines: lines,
      lineCount: _whole(j['lineCount']) ?? lines.length,
    );
  }
}

class StockMovementPage {
  const StockMovementPage(this.movements, this.nextCursor);
  final List<StockMovement> movements;

  /// Null when this is the end.
  final String? nextCursor;
}

/// What to tell the person at the counter when a call failed.
String tillErrorText(
  Object e, {
  String fallback = 'The till could not do that.',
}) {
  if (e is ApiException) {
    if (e.statusCode == 404 && (e.code == null || e.code == 'NOT_FOUND')) {
      return 'This store’s server does not do that yet. Nothing was charged.';
    }
    final m = e.message.trim();
    return m.isEmpty ? fallback : m;
  }
  return 'Not reachable. Nothing was charged.';
}

class TillService {
  TillService(this._api, {this.workplaceId});
  final ApiClient _api;

  /// The store this till sells for. Named on every staff call; the shelf is a
  /// public read of the store its path names.
  final String? workplaceId;

  /// Read inside each call, so a malformed id fails that call and is never
  /// sent as "no store named".
  Map<String, String>? get _headers => workplaceHeaders(workplaceId);

  Map<String, dynamic> _map(String body) {
    final d = jsonDecode(body);
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  Future<List<TillProduct>> shelf(String bizId) async {
    // The public catalogue caps each page at fifty products. A partial list
    // would make a barcode look unknown and hide dishes from menu searches.
    final products = <String, TillProduct>{};
    final cursors = <String>{};
    String? cursor;
    while (true) {
      final path = Uri(
        pathSegments: ['', 'business', bizId, 'products'],
        queryParameters: {'limit': '50', if (cursor != null) 'cursor': cursor},
      );
      final res = await _api.get(path.toString());
      final page = _map(res.body);
      final rows = page['products'];
      if (res.statusCode != 200 ||
          page['success'] == false ||
          rows is! List ||
          (page.containsKey('hasMore') && page['hasMore'] is! bool)) {
        throw const FormatException('The catalogue could not be read.');
      }
      final before = products.length;
      for (final row in rows) {
        if (row is! Map<String, dynamic> ||
            row['id'] is! String ||
            (row['id'] as String).trim().isEmpty) {
          throw const FormatException('Missing product identifier.');
        }
        final item = TillProduct.fromJson(row);
        products[item.id] = item;
      }
      if (page['hasMore'] != true) {
        return products.values.toList(growable: false);
      }
      final next = page['nextCursor'];
      if (next is! String ||
          next.trim().isEmpty ||
          next.length > 200 ||
          !cursors.add(next) ||
          before == products.length) {
        throw const FormatException('The catalogue page did not advance.');
      }
      cursor = next;
    }
  }

  Future<({bool available, int? tax})> cashTerms(int subtotal) async {
    final res = await _api.get(
      '/business-os/pos/settlement?includeTax=1',
      headers: _headers,
    );
    final data = _map(res.body);
    final methods = data['methods'];
    final available =
        data['success'] == true &&
        data['available'] == true &&
        data['currency'] == 'GHS' &&
        methods is List &&
        methods.contains('CASH');
    return (
      available: available,
      tax: available ? tillTaxPesewas(subtotal, data['taxRules']) : null,
    );
  }

  /// A barcode or SKU. Returns the product id, or null when none matches.
  Future<StockItem?> lookup(String code) async {
    try {
      final res = await _api.get(
        '/business-os/retail/products/lookup?barcode=${Uri.encodeQueryComponent(code)}',
        headers: _headers,
      );
      return StockItem.fromJson(_map(res.body));
    } on ApiException catch (e) {
      if (e.statusCode == 404) {
        try {
          final res = await _api.get(
            '/business-os/retail/products/lookup?sku=${Uri.encodeQueryComponent(code)}',
            headers: _headers,
          );
          return StockItem.fromJson(_map(res.body));
        } on ApiException catch (e2) {
          if (e2.statusCode == 404) return null;
          rethrow;
        }
      }
      rethrow;
    }
  }

  Future<List<StockItem>> lowStock() async {
    final res = await _api.get(
      '/business-os/retail/low-stock',
      headers: _headers,
    );
    return [
      for (final p in (_map(res.body)['items'] as List? ?? const []))
        if (p is Map) StockItem.fromJson(Map<String, dynamic>.from(p)),
    ];
  }

  /// What moved at this store, newest first, a page at a time.
  Future<StockMovementPage> stockMovements({
    StockHistoryKind kind = StockHistoryKind.all,
    String? cursor,
  }) async {
    final query = {'type': ?kind.type, 'cursor': ?cursor};
    final res = await _api.get(
      Uri(
        path: '/business-os/retail/stock-movements',
        queryParameters: query.isEmpty ? null : query,
      ).toString(),
      headers: _headers,
    );
    final body = _map(res.body);
    // An answer that is not a history is a failure, never "nothing moved".
    final rows = body['movements'];
    if (body['success'] != true || rows is! List) {
      throw const FormatException('The stock history could not be read.');
    }
    return StockMovementPage([
      for (final m in rows)
        if (m is Map) StockMovement.fromJson(Map<String, dynamic>.from(m)),
    ], body['nextCursor']?.toString());
  }

  Future<StockItem> setCount(
    String productId,
    int count, {
    required int? expectedStockQty,
  }) async {
    final res = await _api.patch(
      '/business-os/retail/products/$productId/barcode',
      body: {'stockQty': count, 'expectedStockQty': expectedStockQty},
      headers: _headers,
    );
    final result = _map(res.body);
    final product = result['product'];
    if (res.statusCode != 200 ||
        result['success'] != true ||
        product is! Map<String, dynamic> ||
        product['id'] != productId ||
        product['stockQty'] != count) {
      throw const FormatException('Stock update unconfirmed.');
    }
    return StockItem.fromJson(product);
  }

  /// PROPOSED: a count a cashier cannot apply, sent to a manager.
  Future<void> sendCount(String productId, int count) async {
    await _api.post('/business-os/retail/count-requests', {
      'productId': productId,
      'counted': count,
    }, headers: _headers);
  }

  List<Map<String, Object>> _items(List<TillLine> lines) => [
    for (final l in lines) {'productId': l.product.id, 'qty': l.qty},
  ];

  String _money(int pesewas) =>
      '${pesewas ~/ 100}.${(pesewas % 100).toString().padLeft(2, '0')}';

  Future<TillReceipt> cash({
    required List<TillLine> lines,
    required int given,
    required String key,
  }) async {
    final res = await _api.post('/business-os/pos/order', {
      'items': _items(lines),
      'paymentMethod': 'CASH',
      'cashGiven': _money(given),
      'idempotencyKey': key,
    }, headers: _headers);
    final b = _map(res.body);
    final order = b['order'] is Map ? b['order'] as Map : const {};
    final ref = order['orderRef'];
    final total = pesewasOf(b['computedGrand']?.toString());
    final change = pesewasOf(b['change']?.toString());
    if (b['success'] != true ||
        b['currency'] != 'GHS' ||
        order['status'] != 'COMPLETED' ||
        ref is! String ||
        ref.trim().isEmpty ||
        total == null ||
        change == null ||
        (b['duplicate'] != true && total + change != given)) {
      throw const FormatException('The till did not confirm the sale.');
    }
    return TillReceipt(
      orderRef: ref,
      pesewas: total,
      method: 'CASH',
      lines: lines,
      cashGiven: total + change,
      tax: pesewasOf(b['computedTax']?.toString()),
      change: change,
    );
  }

  /// PROPOSED: a Mobile Money prompt or an Azaman code sale.
  Future<PaymentIntent> startIntent({
    required List<TillLine> lines,
    required String method,
    String? phone,
    required String key,
  }) async {
    final res = await _api.post('/business-os/pos/payment-intents', {
      'items': _items(lines),
      'method': method,
      if (phone != null) 'phone': phone,
      'idempotencyKey': key,
    }, headers: _headers);
    return PaymentIntent.fromJson(
      Map<String, dynamic>.from(_map(res.body)['intent'] as Map),
    );
  }

  Future<PaymentIntent> intent(String id) async {
    final res = await _api.get(
      '/business-os/pos/payment-intents/$id',
      headers: _headers,
    );
    return PaymentIntent.fromJson(
      Map<String, dynamic>.from(_map(res.body)['intent'] as Map),
    );
  }

  Future<void> cancelIntent(String id) async {
    await _api.post(
      '/business-os/pos/payment-intents/$id/cancel',
      const <String, dynamic>{},
      headers: _headers,
    );
  }

  Future<void> resendIntent(String id) async {
    await _api.post(
      '/business-os/pos/payment-intents/$id/resend',
      const <String, dynamic>{},
      headers: _headers,
    );
  }
}

/// The till of one store, by BusinessProfile.id (null: the server's default).
final tillServiceProvider = Provider.autoDispose.family<TillService, String?>(
  (ref, workplaceId) =>
      TillService(ref.watch(apiClientProvider), workplaceId: workplaceId),
);
