/// SHOP FULFILMENT: pickup or delivery, the order's steps, the pickup code.
///
/// The backend (routes/shopFulfilmentRoutes.js):
///   * the customer's saved addresses: GET/POST/PATCH/DELETE /me/addresses;
///   * a store's own options: GET /storefront/:id/fulfilment-options;
///   * the customer's store order with its steps and, while it is open, the
///     pickup code and QR: GET /me/shop-orders/:id;
///   * staff: GET /business-os/shop/orders, POST .../:id/stage,
///     POST .../:id/handover and POST .../handover (the QR names the order).
///
/// The pickup code is the customer's: staff reads never carry it. Money is
/// cedis only for staff; an order kept in USDC shows no amount to them.
///
/// The staff calls name the store they act for (x-azaman-business), because
/// one person may work at several. The customer calls never do.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/utils/az_money.dart';

/// A saved delivery address, or the copy an order keeps.
class SavedAddress {
  const SavedAddress({
    required this.id,
    required this.line1,
    this.label,
    this.area,
    this.city,
    this.landmark,
    this.phone,
    this.isDefault = false,
  });

  final String id;
  final String? label;
  final String line1;
  final String? area;
  final String? city;
  final String? landmark;
  final String? phone;
  final bool isDefault;

  factory SavedAddress.fromJson(Map<String, dynamic> json) => SavedAddress(
    id: (json['id'] ?? json['addressId'] ?? '').toString(),
    label: _text(json['label']),
    line1: _text(json['line1']) ?? '',
    area: _text(json['area']),
    city: _text(json['city']),
    landmark: _text(json['landmark']),
    phone: _text(json['phone']),
    isDefault: json['isDefault'] == true,
  );

  /// "12 Oxford St, Osu, Accra".
  String get oneLine => [
    line1,
    area,
    city,
  ].whereType<String>().where((s) => s.isNotEmpty).join(', ');

  String get title => label ?? line1;
}

/// What a store offers. Both unless it turned one off.
class ShopFulfilmentOptions {
  const ShopFulfilmentOptions({this.pickup = true, this.delivery = true});
  final bool pickup;
  final bool delivery;

  factory ShopFulfilmentOptions.fromJson(Map<String, dynamic> json) =>
      ShopFulfilmentOptions(
        pickup: json['pickup'] != false,
        delivery: json['delivery'] != false,
      );
}

class ShopStep {
  const ShopStep(this.stage, this.done);
  final String stage;
  final bool done;
}

class ShopOrderLine {
  const ShopOrderLine(this.name, this.quantity);
  final String name;
  final int quantity;
}

/// One store order, as the customer or staff read it.
class ShopOrderView {
  const ShopOrderView({
    required this.id,
    required this.orderRef,
    required this.status,
    required this.payment,
    required this.fulfilment,
    required this.stage,
    required this.steps,
    required this.nextStages,
    required this.canHandOver,
    required this.lines,
    this.deliveryAddress,
    this.currency,
    this.amount,
    this.customerName,
    this.storeName,
    this.storeId,
    this.pickupCode,
    this.pickupQr,
    this.pickupLocked = false,
    this.createdAt,
    this.isTesting = false,
  });

  final String id;
  final String orderRef;
  final String status;

  /// PAID (held by Azaman), AT_STORE or WAITING.
  final String payment;

  /// PICKUP or DELIVERY.
  final String fulfilment;
  final String? stage;
  final List<ShopStep> steps;
  final List<String> nextStages;
  final bool canHandOver;
  final List<ShopOrderLine> lines;
  final SavedAddress? deliveryAddress;
  final String? currency;
  final String? amount;
  final String? customerName;
  final String? storeName;
  final String? storeId;
  final String? pickupCode;
  final String? pickupQr;

  /// Five wrong codes were tried at the counter: the handover is locked
  /// until the customer gets a new code.
  final bool pickupLocked;
  final DateTime? createdAt;

  /// The store is one of Azaman's own testing businesses (shown with its tag).
  final bool isTesting;

  bool get isDelivery => fulfilment == 'DELIVERY';
  bool get handedOver => stage == 'HANDED_OVER';

  /// Cedis only, through the app's one money formatter.
  String? get moneyLabel =>
      currency == 'GHS' && amount != null ? AzMoney.ghsExact(amount) : null;

  String? get nextStage => nextStages.isEmpty ? null : nextStages.first;

  String get itemsLine => lines.isEmpty
      ? orderRef
      : lines.map((l) => '${l.quantity} × ${l.name}').join(', ');

  factory ShopOrderView.fromJson(Map<String, dynamic> json) {
    final store = json['store'] is Map
        ? Map<String, dynamic>.from(json['store'] as Map)
        : null;
    final customer = json['customer'] is Map
        ? Map<String, dynamic>.from(json['customer'] as Map)
        : null;
    return ShopOrderView(
      id: json['id'].toString(),
      orderRef:
          _text(json['orderRef']) ??
          '#${json['id'].toString().substring(0, 8)}',
      status: _text(json['status']) ?? '',
      payment: _text(json['payment']) ?? 'WAITING',
      fulfilment: json['fulfilment'] == 'DELIVERY' ? 'DELIVERY' : 'PICKUP',
      stage: _text(json['stage']),
      steps: (json['steps'] as List? ?? const [])
          .whereType<Map>()
          .map((s) => ShopStep(s['stage'].toString(), s['done'] == true))
          .toList(growable: false),
      nextStages: (json['nextStages'] as List? ?? const [])
          .map((s) => s.toString())
          .toList(growable: false),
      canHandOver: json['canHandOver'] == true,
      lines: (json['items'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (i) => ShopOrderLine(
              i['name']?.toString() ?? '',
              (i['quantity'] as num?)?.toInt() ?? 1,
            ),
          )
          .toList(growable: false),
      deliveryAddress: json['deliveryAddress'] is Map
          ? SavedAddress.fromJson(
              Map<String, dynamic>.from(json['deliveryAddress'] as Map),
            )
          : null,
      currency: _text(json['currency']),
      amount: _text(json['amount']),
      customerName: _text(customer?['displayName']),
      storeName: _text(store?['name']),
      storeId: _text(store?['id']),
      isTesting: store?['isTesting'] == true,
      pickupCode: _text(json['pickupCode']),
      pickupQr: _text(json['pickupQr']),
      pickupLocked: json['pickupLocked'] == true,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
    );
  }
}

/// The words a customer and staff read for each step.
String shopStageWord(String? stage) => switch (stage) {
  null => 'Placed',
  'PLACED' => 'Placed',
  'ACCEPTED' => 'Accepted',
  'PACKED' => 'Packed',
  'READY' => 'Ready for pickup',
  'OUT_FOR_DELIVERY' => 'Out for delivery',
  'HANDED_OVER' => 'Handed over',
  _ => stage,
};

/// The button that moves an order to [stage].
String shopActionWord(String stage) => switch (stage) {
  'ACCEPTED' => 'Accept',
  'PACKED' => 'Mark packed',
  'READY' => 'Ready for pickup',
  'OUT_FOR_DELIVERY' => 'Send out',
  _ => stage,
};

/// A typed six-digit code, or the text in a customer's QR.
({String text, String? orderId})? readPickupInput(String raw) {
  final text = raw.trim();
  const prefix = 'azaman-pickup:v1:';
  if (text.startsWith(prefix)) {
    final cut = text.lastIndexOf(':');
    final orderId = text.substring(prefix.length, cut);
    final code = text.substring(cut + 1);
    if (orderId.isEmpty || !RegExp(r'^\d{6}$').hasMatch(code)) return null;
    return (text: text, orderId: orderId);
  }
  final digits = text.replaceAll(RegExp(r'\s+'), '');
  return RegExp(r'^\d{6}$').hasMatch(digits)
      ? (text: digits, orderId: null)
      : null;
}

/// What a refusal says to the person at the counter.
String handoverRefusal(Object error) {
  final code = error is ApiException ? error.code : null;
  return switch (code) {
    'PICKUP_CODE_MISMATCH' =>
      'That code does not match this order. Ask the customer to show it again.',
    'PICKUP_CODE_WRONG_ORDER' => 'That QR is for a different order.',
    'PICKUP_CODE_REQUIRED' =>
      'Enter the six-digit code or scan the customer’s QR.',
    'PAYMENT_NOT_COLLECTED' =>
      'This order is paid at the store. Take the payment, then confirm.',
    'PICKUP_LOCKED' =>
      'Too many wrong codes. Ask the customer to get a new code in the app.',
    'ALREADY_HANDED_OVER' => 'This order was already handed over.',
    'ORDER_NOT_PAID' => 'This order is not paid yet.',
    'ORDER_CHANGED' => 'This order just changed. Try again.',
    _ =>
      error is ApiException
          ? error.message
          : 'The order could not be handed over.',
  };
}

class ShopFulfilmentApi {
  ShopFulfilmentApi(this._client, {this.workplaceId});
  final ApiClient _client;

  /// The store the staff calls act for (BusinessProfile.id). Null names none:
  /// the server then uses the caller's own default store.
  final String? workplaceId;

  /// This API acting for one store. The customer calls are unchanged.
  ShopFulfilmentApi forWorkplace(String? id) =>
      id == workplaceId ? this : ShopFulfilmentApi(_client, workplaceId: id);

  /// Read inside each staff call, so a malformed id fails that call and is
  /// never sent as "no store named".
  Map<String, String>? get _staffHeaders => workplaceHeaders(workplaceId);

  Future<List<SavedAddress>> addresses() async {
    final data = _body(await _client.get('/me/addresses'));
    return (data['addresses'] as List? ?? const [])
        .whereType<Map>()
        .map((a) => SavedAddress.fromJson(Map<String, dynamic>.from(a)))
        .toList(growable: false);
  }

  Future<SavedAddress> addAddress(Map<String, dynamic> fields) async {
    final data = _body(await _client.post('/me/addresses', fields));
    return SavedAddress.fromJson(
      Map<String, dynamic>.from(data['address'] as Map),
    );
  }

  Future<void> deleteAddress(String id) async {
    _body(await _client.delete('/me/addresses/${Uri.encodeComponent(id)}'));
  }

  Future<ShopFulfilmentOptions> storeOptions(String businessProfileId) async {
    final data = _body(
      await _client.get(
        '/storefront/$businessProfileId/fulfilment-options',
        requireAuth: false,
      ),
    );
    return ShopFulfilmentOptions.fromJson(
      Map<String, dynamic>.from(data['options'] as Map? ?? const {}),
    );
  }

  Future<ShopOrderView> myOrder(String orderId) async {
    final data = _body(
      await _client.get('/me/shop-orders/${Uri.encodeComponent(orderId)}'),
    );
    return ShopOrderView.fromJson(
      Map<String, dynamic>.from(data['order'] as Map),
    );
  }

  /// A new pickup code for the customer's own order: the old code stops
  /// working, and a handover locked after wrong codes opens again.
  Future<ShopOrderView> newPickupCode(String orderId) async {
    final data = _body(
      await _client.post(
        '/me/shop-orders/${Uri.encodeComponent(orderId)}/pickup-code',
        const <String, dynamic>{},
      ),
    );
    return ShopOrderView.fromJson(
      Map<String, dynamic>.from(data['order'] as Map),
    );
  }

  Future<List<ShopOrderView>> staffOrders({bool done = false}) async {
    final data = _body(
      await _client.get(
        '/business-os/shop/orders?view=${done ? 'done' : 'open'}',
        headers: _staffHeaders,
      ),
    );
    return (data['orders'] as List? ?? const [])
        .whereType<Map>()
        .map((o) => ShopOrderView.fromJson(Map<String, dynamic>.from(o)))
        .toList(growable: false);
  }

  Future<ShopOrderView> moveStage(String orderId, String stage) async {
    final data = _body(
      await _client.post(
        '/business-os/shop/orders/${Uri.encodeComponent(orderId)}/stage',
        {'stage': stage},
        headers: _staffHeaders,
      ),
    );
    return ShopOrderView.fromJson(
      Map<String, dynamic>.from(data['order'] as Map),
    );
  }

  Future<ShopOrderView> handOver({
    String? orderId,
    required String code,
    bool collected = false,
  }) async {
    final path = orderId == null
        ? '/business-os/shop/orders/handover'
        : '/business-os/shop/orders/${Uri.encodeComponent(orderId)}/handover';
    final data = _body(
      await _client.post(path, {
        'code': code,
        'collected': collected,
      }, headers: _staffHeaders),
    );
    return ShopOrderView.fromJson(
      Map<String, dynamic>.from(data['order'] as Map),
    );
  }

  static Map<String, dynamic> _body(dynamic response) {
    final decoded = jsonDecode(response.body as String);
    if (decoded is! Map) throw const FormatException('Malformed response');
    return Map<String, dynamic>.from(decoded);
  }
}

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty || text == 'null' ? null : text;
}

final shopFulfilmentApiProvider = Provider<ShopFulfilmentApi>(
  (ref) => ShopFulfilmentApi(ref.read(apiClientProvider)),
);

final savedAddressesProvider = FutureProvider.autoDispose<List<SavedAddress>>(
  (ref) => ref.read(shopFulfilmentApiProvider).addresses(),
);

/// A store's options; both on when they could not be read (the server
/// refuses a choice the store turned off, with a plain message).
final storeFulfilmentOptionsProvider = FutureProvider.autoDispose
    .family<ShopFulfilmentOptions, String>((ref, businessProfileId) async {
      try {
        return await ref
            .read(shopFulfilmentApiProvider)
            .storeOptions(businessProfileId);
      } catch (_) {
        return const ShopFulfilmentOptions();
      }
    });

final myShopOrderProvider = FutureProvider.autoDispose
    .family<ShopOrderView, String>(
      (ref, orderId) => ref.read(shopFulfilmentApiProvider).myOrder(orderId),
    );

/// The staff side for one store, by BusinessProfile.id. Keyed by store, so
/// changing store never shows or acts on the last one's orders.
final staffShopApiProvider = Provider.autoDispose
    .family<ShopFulfilmentApi, String?>(
      (ref, workplaceId) =>
          ref.watch(shopFulfilmentApiProvider).forWorkplace(workplaceId),
    );

final staffShopOrdersProvider = FutureProvider.autoDispose
    .family<List<ShopOrderView>, String?>(
      (ref, workplaceId) =>
          ref.watch(staffShopApiProvider(workplaceId)).staffOrders(),
    );

final staffDoneShopOrdersProvider = FutureProvider.autoDispose
    .family<List<ShopOrderView>, String?>(
      (ref, workplaceId) =>
          ref.watch(staffShopApiProvider(workplaceId)).staffOrders(done: true),
    );
