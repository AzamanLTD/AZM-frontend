// lib/work/shop/shop_data.dart
// =============================================================================
// THE PHONE TILL, THE STOCK LIST AND THE COUNT (Work mode, Shop).
//
// Existing server routes used: GET /business/:bizId/products (the public shelf,
// for the tiles), GET /business-os/retail/products/lookup (a barcode or SKU),
// GET /business-os/retail/low-stock, PATCH /business-os/retail/products/:id/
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

class TillReceipt {
  const TillReceipt({
    required this.orderRef,
    required this.pesewas,
    required this.method,
    required this.lines,
    this.cashGiven,
    this.change,
  });
  final String orderRef;
  final int? pesewas;
  final String method;
  final List<TillLine> lines;
  final int? cashGiven;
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
    this.threshold,
    this.sku,
  });
  final String id;
  final String name;

  /// Null means not counted yet: the row shows "—".
  final int? stock;
  final int? threshold;
  final String? sku;

  bool get low => stock != null && stock! <= (threshold ?? 5);

  factory StockItem.fromJson(Map<String, dynamic> j) => StockItem(
    id: '${j['id']}',
    name: '${j['name'] ?? ''}',
    stock: j['stockQty'] is num ? (j['stockQty'] as num).toInt() : null,
    threshold: j['lowStockThreshold'] is num
        ? (j['lowStockThreshold'] as num).toInt()
        : null,
    sku: j['sku']?.toString(),
  );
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
    final res = await _api.get('/business/$bizId/products?limit=100');
    return [
      for (final p in (_map(res.body)['products'] as List? ?? const []))
        if (p is Map) TillProduct.fromJson(Map<String, dynamic>.from(p)),
    ];
  }

  Future<bool> canRecordCash() async {
    final res = await _api.get(
      '/business-os/pos/settlement',
      headers: _headers,
    );
    final data = _map(res.body);
    final methods = data['methods'];
    return data['success'] == true &&
        data['available'] == true &&
        data['currency'] == 'GHS' &&
        methods is List &&
        methods.contains('CASH');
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

  Future<StockItem> setCount(String productId, int count) async {
    final res = await _api.patch(
      '/business-os/retail/products/$productId/barcode',
      body: {'stockQty': count},
      headers: _headers,
    );
    return StockItem.fromJson(
      Map<String, dynamic>.from(_map(res.body)['product'] as Map),
    );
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
