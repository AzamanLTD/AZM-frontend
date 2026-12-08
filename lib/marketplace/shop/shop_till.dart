/// THE COUNTER TILL: the phone as a till for shop staff, and paying a till's
/// Azaman QR as a customer.
///
/// The backend (shop stage 5):
///   * how the till can take payment: GET /business-os/pos/settlement
///     ({available, currency, methods: ['CASH'?, 'AZAMAN_QR'?], why});
///   * the store's own till switches: GET/PATCH /business-os/pos/settings
///     ({settings:{cash,qr}, allowed:{cash,qr}});
///   * a scanned code: GET /business-os/retail/products/lookup?barcode=|?sku=;
///   * the shelf, for adding by name: GET /business/:bizId/products;
///   * a cash sale: POST /business-os/pos/order (one idempotency key per sale);
///   * an Azaman QR sale: POST /business-os/pos/qr-sale, GET .../:id (polled),
///     POST .../:id/cancel;
///   * the customer: GET /till-pay/:token, POST /till-pay/:token/pay.
///
/// Money is cedis only: exact 2-decimal strings, summed in pesewas and shown
/// through AzMoney.ghsExact. The till never shows USDC.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:azaman/marketplace/store_price.dart'
    show cediPesewas, pesewasToGhsString;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/az_money.dart';

/// The text in a till's QR: `azaman-till:v1:<token>`.
const tillQrPrefix = 'azaman-till:v1:';

/// The token in a till QR, or null when [raw] is not one.
String? tillPayToken(String raw) {
  final text = raw.trim();
  if (!text.startsWith(tillQrPrefix)) return null;
  final token = text.substring(tillQrPrefix.length);
  // URL-safe characters only: the token goes into a path.
  if (!RegExp(r'^[A-Za-z0-9_\-]{16,256}$').hasMatch(token)) return null;
  return token;
}

/// "GH₵ 12.50", or a dash when the server sent nothing usable.
String cediLabel(String? amount) => AzMoney.ghsExact(amount) ?? '—';

/// An exact cedi string from pesewas ("12.50").
String cediString(int pesewas) => pesewasToGhsString(pesewas) ?? '0.00';

String? _exactCedi(Object? value) {
  final p = cediPesewas(value);
  return p == null || p < 0 ? null : pesewasToGhsString(p);
}

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty || text == 'null' ? null : text;
}

int? _int(Object? value) =>
    value is num ? value.toInt() : int.tryParse('${value ?? ''}');

// ── HOW THE TILL TAKES PAYMENT ───────────────────────────────────────────────

class TillSettlement {
  const TillSettlement({
    required this.available,
    required this.methods,
    this.whyCash,
    this.whyQr,
  });

  final bool available;
  final List<String> methods;

  /// Why a method is off: OFF_PLATFORM, OFF_ADMIN (cash only) or
  /// OFF_BUSINESS. Null when it is on, or when the server did not say.
  final String? whyCash;
  final String? whyQr;

  bool get cash => methods.contains('CASH');
  bool get qr => methods.contains('AZAMAN_QR');

  factory TillSettlement.fromJson(Map<String, dynamic> json) {
    final why = json['why'] is Map ? json['why'] as Map : const {};
    return TillSettlement(
      available: json['available'] == true,
      methods: [
        for (final m in json['methods'] as List? ?? const [])
          m.toString().toUpperCase(),
      ],
      whyCash: _text(why['cash']),
      whyQr: _text(why['qr']),
    );
  }

  /// The plain words for a method that is off.
  String offWords({required bool cash}) {
    final why = cash ? whyCash : whyQr;
    final what = cash ? 'Cash' : 'Azaman QR';
    return switch (why) {
      'OFF_PLATFORM' => '$what at the till is not switched on by Azaman yet.',
      'OFF_ADMIN' => 'Azaman has turned $what off for this store.',
      'OFF_BUSINESS' => '$what is turned off in this store’s till settings.',
      _ => '$what is not available at this till.',
    };
  }
}

/// The store's own switches, and what Azaman lets it turn on.
class TillSettings {
  const TillSettings({
    required this.cash,
    required this.qr,
    required this.cashAllowed,
    required this.qrAllowed,
  });

  final bool cash;
  final bool qr;
  final bool cashAllowed;
  final bool qrAllowed;

  factory TillSettings.fromJson(Map<String, dynamic> json) {
    final settings = json['settings'] is Map
        ? json['settings'] as Map
        : const {};
    final allowed = json['allowed'] is Map ? json['allowed'] as Map : const {};
    return TillSettings(
      cash: settings['cash'] != false,
      qr: settings['qr'] != false,
      cashAllowed: allowed['cash'] == true,
      qrAllowed: allowed['qr'] == true,
    );
  }
}

// ── PRODUCTS AND THE SALE ────────────────────────────────────────────────────

class TillProduct {
  const TillProduct({
    required this.id,
    required this.name,
    this.priceGhs,
    this.stockQty,
    this.isAvailable = true,
    this.barcode,
    this.sku,
    this.imageUrl,
  });

  final String id;
  final String name;

  /// The cedi price the till charges ("1850.00"); null when the item has
  /// no confirmed cedi price (the server refuses to sell it).
  final String? priceGhs;

  /// Tracked stock; null when the store does not count it.
  final int? stockQty;
  final bool isAvailable;
  final String? barcode;
  final String? sku;
  final String? imageUrl;

  bool get outOfStock => stockQty != null && stockQty! <= 0;

  /// The lookup's answer (flat, or wrapped in `product`).
  factory TillProduct.fromJson(Map<String, dynamic> json) {
    final images = json['imageUrls'];
    return TillProduct(
      id: '${json['id'] ?? ''}',
      name: _text(json['name']) ?? 'Item',
      priceGhs: _exactCedi(json['priceGhs']),
      stockQty: _int(json['stockQty']),
      isAvailable: json['isAvailable'] != false && json['isActive'] != false,
      barcode: _text(json['barcode']),
      sku: _text(json['sku']),
      imageUrl: images is List && images.isNotEmpty
          ? _text(images.first)
          : null,
    );
  }

  /// A product from the store's shelf (the public list: no stock count, a
  /// sold-out flag instead).
  factory TillProduct.fromShelf(BusinessProduct p) => TillProduct(
    id: p.id,
    name: p.name,
    priceGhs: _exactCedi(p.priceGhs),
    stockQty: p.soldOut ? 0 : null,
    isAvailable: p.isActive,
    imageUrl: p.imageUrls.isEmpty ? null : p.imageUrls.first,
  );

  /// Whether [code] is this product's barcode or SKU.
  bool answers(String code) => code == barcode || code == sku;
}

class TillLine {
  const TillLine(this.product, this.quantity);
  final TillProduct product;
  final int quantity;

  int get totalPesewas => (cediPesewas(product.priceGhs) ?? 0) * quantity;
}

/// The highest quantity of one item on a sale (the server's limit).
const tillMaxQuantity = 50;

/// Why an item could not go on the sale, in plain words; null when it can.
String? tillCannotAdd(TillProduct product, {int already = 0}) {
  if (!product.isAvailable) return '${product.name} is not on sale right now.';
  if (product.priceGhs == null) {
    return '${product.name} has no cedi price yet, so the till cannot sell it.';
  }
  if (product.outOfStock) return '${product.name} is out of stock.';
  final stock = product.stockQty;
  if (stock != null && already + 1 > stock) {
    return stock == 1
        ? 'Only 1 ${product.name} is in stock.'
        : 'Only $stock of ${product.name} are in stock.';
  }
  if (already + 1 > tillMaxQuantity) {
    return 'One sale can carry up to $tillMaxQuantity of an item.';
  }
  return null;
}

/// The sale being rung up. Immutable: every change gives a new cart.
class TillCart {
  const TillCart([this.lines = const []]);
  final List<TillLine> lines;

  bool get isEmpty => lines.isEmpty;
  int get itemCount => lines.fold(0, (n, l) => n + l.quantity);
  int get totalPesewas => lines.fold(0, (n, l) => n + l.totalPesewas);
  String get totalGhs => cediString(totalPesewas);

  int quantityOf(String productId) =>
      lines.where((l) => l.product.id == productId).firstOrNull?.quantity ?? 0;

  TillLine? lineForCode(String code) =>
      lines.where((l) => l.product.answers(code)).firstOrNull;

  /// One more of [product]: a new line at the bottom, or +1 on its line.
  TillCart add(TillProduct product) {
    final i = lines.indexWhere((l) => l.product.id == product.id);
    if (i < 0) return TillCart([...lines, TillLine(product, 1)]);
    return setQuantity(product.id, lines[i].quantity + 1);
  }

  TillCart setQuantity(String productId, int quantity) {
    if (quantity <= 0) return remove(productId);
    return TillCart([
      for (final l in lines)
        l.product.id == productId ? TillLine(l.product, quantity) : l,
    ]);
  }

  TillCart remove(String productId) => TillCart([
    for (final l in lines)
      if (l.product.id != productId) l,
  ]);

  /// What the server prices: product and quantity, nothing else.
  List<Map<String, Object>> get wireItems => [
    for (final l in lines) {'productId': l.product.id, 'quantity': l.quantity},
  ];

  /// Identifies the sale's content, so a changed sale gets a new key.
  String get signature =>
      lines.map((l) => '${l.product.id}x${l.quantity}').join(',');
}

/// One idempotency key per logical sale: the same sale (same lines, same
/// cash) keeps its key across retries; a changed sale gets a new one.
class TillSaleKey {
  TillSaleKey({String Function()? mint})
    : _mint = mint ?? (() => const Uuid().v4());
  final String Function() _mint;
  String? _key;
  String? _for;

  String keyFor(String signature) {
    if (_key == null || _for != signature) {
      _key = _mint();
      _for = signature;
    }
    return _key!;
  }

  /// After a finished sale (or a definitive refusal): the next is new.
  void reset() {
    _key = null;
    _for = null;
  }
}

class TillReceiptLine {
  const TillReceiptLine({
    required this.name,
    required this.quantity,
    this.unitPriceGhs,
    this.lineTotalGhs,
  });
  final String name;
  final int quantity;
  final String? unitPriceGhs;
  final String? lineTotalGhs;

  factory TillReceiptLine.fromJson(Map<String, dynamic> json) =>
      TillReceiptLine(
        name: _text(json['name']) ?? 'Item',
        quantity: _int(json['quantity'] ?? json['qty']) ?? 1,
        unitPriceGhs: _exactCedi(json['unitPriceGhs'] ?? json['unitPrice']),
        lineTotalGhs: _exactCedi(json['lineTotalGhs'] ?? json['lineTotal']),
      );

  static List<TillReceiptLine> listFrom(Object? raw) => [
    for (final l in raw as List? ?? const [])
      if (l is Map) TillReceiptLine.fromJson(Map<String, dynamic>.from(l)),
  ];
}

/// A finished sale, as the receipt shows it.
class TillReceipt {
  const TillReceipt({
    required this.orderRef,
    required this.lines,
    required this.totalGhs,
    this.taxGhs,
    this.cashGivenGhs,
    this.changeGhs,
    this.paidBy,
  });

  final String orderRef;
  final List<TillReceiptLine> lines;
  final String totalGhs;
  final String? taxGhs;

  /// Cash: what the customer handed over, and the change.
  final String? cashGivenGhs;
  final String? changeGhs;

  /// Azaman QR: the payer's name.
  final String? paidBy;

  bool get isCash => cashGivenGhs != null;

  /// The answer to POST /pos/order.
  factory TillReceipt.fromCashSale(
    Map<String, dynamic> json, {
    required String cashGivenGhs,
  }) {
    final order = json['order'] is Map
        ? Map<String, dynamic>.from(json['order'] as Map)
        : const <String, dynamic>{};
    final tax = _exactCedi(json['computedTax']);
    return TillReceipt(
      orderRef: _text(order['orderRef']) ?? _text(order['id']) ?? 'Sale',
      lines: TillReceiptLine.listFrom(json['lines']),
      totalGhs:
          _exactCedi(json['computedGrand'] ?? order['amountGhs']) ?? '0.00',
      taxGhs: tax == '0.00' ? null : tax,
      cashGivenGhs: cashGivenGhs,
      changeGhs: _exactCedi(json['change']) ?? '0.00',
    );
  }

  factory TillReceipt.fromQrSale(TillQrSale sale) => TillReceipt(
    orderRef: sale.orderRef,
    lines: sale.lines,
    totalGhs: sale.amountGhs,
    taxGhs: sale.taxGhs == '0.00' ? null : sale.taxGhs,
    paidBy: sale.customerName,
  );
}

/// A sale waiting to be paid by a customer's Azaman QR scan.
class TillQrSale {
  const TillQrSale({
    required this.id,
    required this.orderRef,
    required this.status,
    required this.amountGhs,
    required this.lines,
    this.taxGhs,
    this.expiresAt,
    this.qrText,
    this.paidAt,
    this.customerName,
  });

  final String id;
  final String orderRef;

  /// WAITING, PAID, EXPIRED or CANCELLED.
  final String status;
  final String amountGhs;
  final List<TillReceiptLine> lines;
  final String? taxGhs;
  final DateTime? expiresAt;

  /// Only on the answer that created it: `azaman-till:v1:<token>`.
  final String? qrText;
  final DateTime? paidAt;
  final String? customerName;

  bool get isWaiting => status == 'WAITING';
  bool get isPaid => status == 'PAID';
  bool get isExpired => status == 'EXPIRED';
  bool get isCancelled => status == 'CANCELLED';

  factory TillQrSale.fromJson(Map<String, dynamic> json) => TillQrSale(
    id: '${json['id'] ?? ''}',
    orderRef: _text(json['orderRef']) ?? 'Sale',
    status: (_text(json['status']) ?? 'WAITING').toUpperCase(),
    amountGhs: _exactCedi(json['amountGhs']) ?? '0.00',
    lines: TillReceiptLine.listFrom(json['lines']),
    taxGhs: _exactCedi(json['taxGhs']),
    expiresAt: DateTime.tryParse('${json['expiresAt'] ?? ''}')?.toLocal(),
    qrText: _text(json['qrText']),
    paidAt: DateTime.tryParse('${json['paidAt'] ?? ''}')?.toLocal(),
    customerName: _text(json['customerName']),
  );

  /// A later read keeps the QR text the create answer carried.
  TillQrSale withQrText(String? text) => TillQrSale(
    id: id,
    orderRef: orderRef,
    status: status,
    amountGhs: amountGhs,
    lines: lines,
    taxGhs: taxGhs,
    expiresAt: expiresAt,
    qrText: qrText ?? text,
    paidAt: paidAt,
    customerName: customerName,
  );
}

/// The till sale a customer is about to pay.
class TillPaySale {
  const TillPaySale({
    required this.storeName,
    required this.orderRef,
    required this.status,
    required this.amountGhs,
    required this.lines,
    this.storeId,
    this.taxGhs,
    this.expiresAt,
  });

  final String storeName;
  final String? storeId;
  final String orderRef;
  final String status;
  final String amountGhs;
  final List<TillReceiptLine> lines;
  final String? taxGhs;
  final DateTime? expiresAt;

  factory TillPaySale.fromJson(Map<String, dynamic> json) => TillPaySale(
    storeName: _text(json['storeName']) ?? 'the store',
    storeId: _text(json['storeId']),
    orderRef: _text(json['orderRef']) ?? 'Sale',
    status: (_text(json['status']) ?? 'WAITING').toUpperCase(),
    amountGhs: _exactCedi(json['amountGhs']) ?? '0.00',
    lines: TillReceiptLine.listFrom(json['lines']),
    taxGhs: _exactCedi(json['taxGhs']),
    expiresAt: DateTime.tryParse('${json['expiresAt'] ?? ''}')?.toLocal(),
  );
}

/// "9:05" for a countdown.
String tillCountdown(Duration left) {
  if (left.isNegative) return '0:00';
  final m = left.inMinutes;
  final s = (left.inSeconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// What a refusal says, at the till or to the customer.
String tillRefusal(Object error, {String fallback = 'That did not work.'}) {
  if (error is! ApiException) return fallback;
  final name = _text(error.body?['name']);
  return switch (error.code) {
    'POS_CASH_OFF' => 'Cash is turned off for this till.',
    'POS_QR_OFF' => 'Azaman QR is turned off for this till.',
    'POS_INSUFFICIENT_STOCK' =>
      name == null
          ? 'An item on this sale is out of stock. Change the quantity and try again.'
          : 'Not enough $name in stock. Change the quantity and try again.',
    'POS_INSUFFICIENT_CASH' => 'The cash given is less than the total.',
    'GHS_PRICE_UNAVAILABLE' =>
      'An item on this sale has no cedi price yet. Remove it, or ask the owner to set one.',
    'POS_SETTLEMENT_NOT_ENABLED' => 'This till cannot take payment right now.',
    'TILL_SALE_EXPIRED' =>
      'This QR has expired. Ask the cashier for a new one.',
    'TILL_SALE_ALREADY_PAID' => 'This sale is already paid.',
    'TILL_SALE_CANCELLED' => 'The cashier cancelled this sale.',
    _ => error.message.isEmpty ? fallback : error.message,
  };
}

// ── THE API ──────────────────────────────────────────────────────────────────

class ShopTillApi {
  ShopTillApi(this._client);
  final ApiClient _client;

  Future<TillSettlement> settlement() async => TillSettlement.fromJson(
    _body(await _client.get('/business-os/pos/settlement')),
  );

  Future<TillSettings> settings() async => TillSettings.fromJson(
    _body(await _client.get('/business-os/pos/settings')),
  );

  Future<TillSettings> saveSettings({bool? cash, bool? qr}) async =>
      TillSettings.fromJson(
        _body(
          await _client.patch(
            '/business-os/pos/settings',
            body: {if (cash != null) 'cash': cash, if (qr != null) 'qr': qr},
          ),
        ),
      );

  /// A scanned or typed code: the barcode first, then the SKU. Null when
  /// neither names a product of this store.
  Future<TillProduct?> lookup(String code) async {
    for (final field in const ['barcode', 'sku']) {
      try {
        final data = _body(
          await _client.get(
            '/business-os/retail/products/lookup?$field=${Uri.encodeQueryComponent(code)}',
          ),
        );
        final product = data['product'] is Map
            ? Map<String, dynamic>.from(data['product'] as Map)
            : data;
        if (product['id'] == null) continue;
        return TillProduct.fromJson(product);
      } on ApiException catch (e) {
        if (e.statusCode == 404) continue;
        rethrow;
      }
    }
    return null;
  }

  /// The store's shelf, for adding by name: the public list, a few pages.
  Future<List<TillProduct>> products(String bizId) async {
    final out = <TillProduct>[];
    String? cursor;
    for (var page = 0; page < 10; page++) {
      final query = cursor == null
          ? '?limit=100'
          : '?limit=100&cursor=${Uri.encodeQueryComponent(cursor)}';
      final data = _body(
        await _client.get(
          '/business/${Uri.encodeComponent(bizId)}/products$query',
          requireAuth: false,
        ),
      );
      for (final p in data['products'] as List? ?? const []) {
        if (p is Map) {
          out.add(
            TillProduct.fromShelf(
              BusinessProduct.fromJson(Map<String, dynamic>.from(p)),
            ),
          );
        }
      }
      cursor = data['hasMore'] == true ? _text(data['nextCursor']) : null;
      if (cursor == null) break;
    }
    return out;
  }

  /// A walk-in cash sale. [cashGivenGhs] is exact ("200.00").
  Future<TillReceipt> cashSale({
    required List<Map<String, Object>> items,
    required String cashGivenGhs,
    required String idempotencyKey,
  }) async {
    final data = _body(
      await _client.post('/business-os/pos/order', {
        'items': items,
        'paymentMethod': 'CASH',
        'cashGiven': cashGivenGhs,
        'idempotencyKey': idempotencyKey,
      }),
    );
    return TillReceipt.fromCashSale(data, cashGivenGhs: cashGivenGhs);
  }

  Future<TillQrSale> createQrSale({
    required List<Map<String, Object>> items,
    required String idempotencyKey,
  }) async => _sale(
    await _client.post('/business-os/pos/qr-sale', {
      'items': items,
      'idempotencyKey': idempotencyKey,
    }),
  );

  Future<TillQrSale> qrSale(String id) async => _sale(
    await _client.get('/business-os/pos/qr-sale/${Uri.encodeComponent(id)}'),
  );

  Future<TillQrSale> cancelQrSale(String id) async => _sale(
    await _client.post(
      '/business-os/pos/qr-sale/${Uri.encodeComponent(id)}/cancel',
      const {},
    ),
  );

  /// The customer's view of a till QR.
  Future<TillPaySale> tillPaySale(String token) async {
    final data = _body(
      await _client.get('/till-pay/${Uri.encodeComponent(token)}'),
    );
    return TillPaySale.fromJson(
      Map<String, dynamic>.from(data['sale'] as Map? ?? const {}),
    );
  }

  /// Pays it from the customer's cedi wallet, with the second factor in the
  /// body (as cedi store payments send it).
  Future<void> payTillSale(
    String token, {
    String? totpToken,
    String? password,
  }) async {
    _body(
      await _client.post('/till-pay/${Uri.encodeComponent(token)}/pay', {
        if (totpToken != null && totpToken.trim().isNotEmpty)
          'totpToken': totpToken.trim(),
        if (password != null && password.isNotEmpty) 'password': password,
      }),
    );
  }

  static TillQrSale _sale(dynamic response) {
    final data = _body(response);
    return TillQrSale.fromJson(
      Map<String, dynamic>.from(data['sale'] as Map? ?? const {}),
    );
  }

  static Map<String, dynamic> _body(dynamic response) {
    final decoded = jsonDecode(response.body as String);
    if (decoded is! Map) throw const FormatException('Malformed response');
    return Map<String, dynamic>.from(decoded);
  }
}

final shopTillApiProvider = Provider<ShopTillApi>(
  (ref) => ShopTillApi(ref.read(apiClientProvider)),
);

final tillSettlementProvider = FutureProvider.autoDispose<TillSettlement>(
  (ref) => ref.read(shopTillApiProvider).settlement(),
);

final tillSettingsProvider = FutureProvider.autoDispose<TillSettings>(
  (ref) => ref.read(shopTillApiProvider).settings(),
);

/// The shelf of the store with this bizId ("BIZ-…").
final tillProductsProvider = FutureProvider.autoDispose
    .family<List<TillProduct>, String>(
      (ref, bizId) => ref.read(shopTillApiProvider).products(bizId),
    );
