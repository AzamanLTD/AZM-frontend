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

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart' show readList, readTime;
import 'package:azaman/marketplace/shop/shop_order_parts.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/workplace_headers.dart';
import 'package:azaman/utils/az_money.dart';

export 'package:azaman/marketplace/shop/shop_order_parts.dart'
    show ShopCourier, DeliveryFee;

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
  const ShopFulfilmentOptions({
    this.pickup = true,
    this.delivery = true,
    this.askBranch = false,
    this.branches = const [],
  });
  final bool pickup;
  final bool delivery;

  /// The shop has several branches: the basket asks which one.
  final bool askBranch;
  final List<ShopBranch> branches;

  /// The whole answer: the switches, and beside them the branches.
  factory ShopFulfilmentOptions.fromJson(Map<String, dynamic> json) {
    final own = json['options'] is Map ? json['options'] as Map : json;
    return ShopFulfilmentOptions(
      pickup: own['pickup'] != false,
      delivery: own['delivery'] != false,
      askBranch: json['askBranch'] == true,
      branches: readList(json['branches'], ShopBranch.fromJson),
    );
  }
}

class ShopStep {
  const ShopStep(this.stage, this.done, [this.at]);
  final String stage;
  final bool done;
  final DateTime? at;
}

class ShopOrderLine {
  const ShopOrderLine(
    this.name,
    this.quantity, {
    this.id = '',
    this.productId,
    this.imageUrl,
    this.choices = const [],
    this.totalGhs,
  });
  final String name;
  final int quantity;

  /// Names this line to the server.
  final String id;
  final String? productId;
  final String? imageUrl;

  /// What was chosen: ("Size", "M").
  final List<(String, String)> choices;

  /// Only the customer's own order says it.
  final String? totalGhs;

  /// "Size M, Red".
  String? get choicesLine => choices.isEmpty
      ? null
      : choices
            .map((c) => c.$1.toLowerCase() == 'size' ? '${c.$1} ${c.$2}' : c.$2)
            .join(', ');

  factory ShopOrderLine.fromJson(Map<String, dynamic> j) => ShopOrderLine(
    j['name']?.toString() ?? '',
    (j['quantity'] as num?)?.toInt() ?? 1,
    id: _text(j['id']) ?? '',
    productId: _text(j['productId']),
    imageUrl: _text(j['imageUrl']),
    choices: readList(
      j['options'],
      (o) => ('${o['name'] ?? ''}', '${o['value'] ?? ''}'),
    ),
    totalGhs: _text(j['lineTotalGhs']),
  );
}

Map<String, dynamic> _choice(ShopCourier value) => {
  'kind': value.kind,
  if (value.name != null) 'name': value.name,
};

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
    this.dispatchRequired = false,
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
    this.paymentState,
    this.awaitingShop = false,
    this.canStepBack = false,
    this.stageBefore,
    this.history = const [],
    this.cancelled,
    this.branch,
    this.branchNeeded = false,
    this.deliveryFee,
    this.canOfferDeliveryFee = false,
    this.courier,
    this.courierOptions = const [],
    this.customerNotes,
    this.deliveryNotes,
    this.discountGhs,
    this.problems = const [],
  });

  final String id;
  final String orderRef;

  /// Only a server-issued public reference belongs in the store conversation.
  String? get supportReference =>
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{1,63}$').hasMatch(orderRef)
      ? orderRef
      : null;
  final String status;

  /// PAID (held by Azaman), AT_STORE or WAITING.
  final String payment;

  /// PICKUP or DELIVERY.
  final String fulfilment;
  final String? stage;
  final List<ShopStep> steps;
  final List<String> nextStages;
  final bool canHandOver;
  final bool dispatchRequired;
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

  /// NOT_PAID, PROOF_TO_CHECK or CONFIRMED; null from an older server.
  final String? paymentState;
  final bool awaitingShop;

  /// The last step can be taken back, to [stageBefore] (null: just placed).
  final bool canStepBack;
  final String? stageBefore;
  final List<ShopOrderEvent> history;
  final ShopCancelled? cancelled;
  final ShopBranch? branch;

  /// Several branches, and nobody said yet which one packs this.
  final bool branchNeeded;
  final DeliveryFee? deliveryFee;
  final bool canOfferDeliveryFee;
  bool get waitingForFee => deliveryFee != null && !deliveryFee!.approved;
  final ShopCourier? courier;
  final List<ShopCourier> courierOptions;
  final String? customerNotes;
  final String? deliveryNotes;

  /// What an offer took off; [amount] is already without it.
  final String? discountGhs;
  final List<ShopProblem> problems;

  ShopProblem? get openProblem => problems.where((p) => p.open).firstOrNull;

  bool get isCancelled => cancelled != null || status == 'CANCELLED';
  bool get paid =>
      paymentState == null ? payment == 'PAID' : paymentState == 'CONFIRMED';
  bool get proofToCheck => paymentState == 'PROOF_TO_CHECK';

  bool get _closed =>
      isCancelled || status == 'REFUNDED' || status == 'EXPIRED';

  /// Whether the customer pays the shop itself and still has to, or waits for
  /// the shop to look at what they sent.
  bool get paysShop =>
      !awaitingShop &&
      currency == 'GHS' &&
      payment == 'AT_STORE' &&
      !paid &&
      !_closed;

  /// A cancelled order that was paid: the shop sends the money back.
  bool get moneyReturns =>
      isCancelled && currency == 'GHS' && paymentState == 'CONFIRMED';

  /// The customer may still stop it alone: nobody took it on, nothing was
  /// paid or said to be paid.
  bool get mayCancel =>
      stage == null &&
      status == 'AWAITING_PAYMENT' &&
      paymentState == 'NOT_PAID' &&
      !isCancelled;

  /// Whether the server takes "Something is wrong" now: they have it, or it
  /// is paid. It holds money itself on the older orders, which have a page for
  /// this.
  bool get mayAskShop =>
      !_closed &&
      paymentState != null &&
      payment != 'PAID' &&
      openProblem == null &&
      problems.length < 5 &&
      (handedOver ||
          status == 'COMPLETED' ||
          status == 'DELIVERED' ||
          paymentState == 'CONFIRMED');

  /// The payment in one word, for the shop.
  String get paymentWord => proofToCheck
      ? 'Check the payment'
      : paid
      ? 'Paid'
      : awaitingShop
      ? 'Accept before payment'
      : 'Not paid';

  bool get isDelivery => fulfilment == 'DELIVERY';

  /// Older servers may still include a destination in a finished staff order.
  /// The customer can always read their own copy of the receipt.
  bool get staffCanSeeDestination =>
      isDelivery &&
      !handedOver &&
      !isCancelled &&
      (status == 'PAID' ||
          (status == 'AWAITING_PAYMENT' && payment == 'AT_STORE'));

  String? get staffCustomerNotes =>
      isDelivery && !staffCanSeeDestination ? null : customerNotes;

  /// The shop may replace a quote or dispatch the parcel while the buyer
  /// is reading it. The fee itself can still be in the historical response.
  bool get canReviewDeliveryFee =>
      deliveryFee?.pending == true &&
      isDelivery &&
      currency == 'GHS' &&
      payment == 'AT_STORE' &&
      status == 'AWAITING_PAYMENT' &&
      !isCancelled &&
      !awaitingShop &&
      stage != 'OUT_FOR_DELIVERY' &&
      !handedOver &&
      (courier == null || courier == deliveryFee?.courier);

  String? get courierLabel =>
      isDelivery && courier != null ? courier!.name ?? 'Store rider' : null;

  /// Only the order detail returns the current list of services. Staff on
  /// a list must open an unassigned delivery before marking it sent.
  bool get reviewDelivery =>
      isDelivery &&
      nextStage == 'OUT_FOR_DELIVERY' &&
      (courier == null || waitingForFee);

  bool get needsCourier =>
      isDelivery &&
      nextStage == 'OUT_FOR_DELIVERY' &&
      courierOptions.isNotEmpty &&
      !courierOptions.contains(courier);
  bool get handedOver => stage == 'HANDED_OVER';

  // The shop can still pack, progress or cancel an order during a code lock.
  bool get canRelease =>
      canHandOver &&
      !dispatchRequired &&
      !pickupLocked &&
      !_closed &&
      !handedOver &&
      !awaitingShop;

  bool matchesPickup(ShopOrderView reviewed) =>
      id == reviewed.id &&
      orderRef == reviewed.orderRef &&
      storeId == reviewed.storeId &&
      fulfilment == reviewed.fulfilment &&
      currency == reviewed.currency &&
      amount == reviewed.amount;

  bool confirmsPickup(ShopOrderView reviewed) =>
      matchesPickup(reviewed) &&
      handedOver &&
      !_closed &&
      !pickupLocked &&
      !awaitingShop;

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
          '#${json['id'].toString().split('').take(8).join()}',
      status: _text(json['status']) ?? '',
      payment: _text(json['payment']) ?? 'WAITING',
      fulfilment: json['fulfilment'] == 'DELIVERY' ? 'DELIVERY' : 'PICKUP',
      stage: _text(json['stage']),
      steps: (json['steps'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (s) => ShopStep(
              s['stage'].toString(),
              s['done'] == true,
              readTime(s['at']),
            ),
          )
          .toList(growable: false),
      nextStages: (json['nextStages'] as List? ?? const [])
          .map((s) => s.toString())
          .toList(growable: false),
      canHandOver: json['canHandOver'] == true,
      dispatchRequired: json['dispatchRequired'] == true,
      lines: readList(json['items'], ShopOrderLine.fromJson),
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
      paymentState: _text(json['paymentState']),
      awaitingShop:
          json['awaitingShop'] == true && json['status'] == 'AWAITING_PAYMENT',
      canStepBack: json['canStepBack'] == true,
      stageBefore: _text(json['stageBefore']),
      history: readList(json['history'], ShopOrderEvent.fromJson),
      cancelled: ShopCancelled.maybe(json['cancelled']),
      branch: ShopBranch.maybe(json['branch']),
      branchNeeded: json['branchNeeded'] == true,
      deliveryFee: DeliveryFee.parse(json['deliveryFee']),
      canOfferDeliveryFee: json['canOfferDeliveryFee'] == true,
      courier: readShopCourier(json['courier']),
      courierOptions: (json['courierOptions'] as List? ?? const [])
          .map(readShopCourier)
          .whereType<ShopCourier>()
          .toSet()
          .toList(),
      customerNotes: _text(json['customerNotes']),
      deliveryNotes: _text(json['deliveryNotes']),
      discountGhs: _text(json['discountGhs']),
      problems: readList(json['problems'], ShopProblem.fromJson),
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
    if (cut <= prefix.length) return null;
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

const pickupLockedHint =
    'Too many wrong codes. Ask the customer to get a new code in the app.';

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
    'PICKUP_LOCKED' => pickupLockedHint,
    'ALREADY_HANDED_OVER' => 'This order was already handed over.',
    'ORDER_NOT_PAID' => 'This order is not paid yet.',
    'ORDER_CHANGED' =>
      'This order just changed. Check the latest details before trying again.',
    'COURIER_REQUIRED' || 'COURIER_UNAVAILABLE' =>
      'Open the order and choose an available delivery service.',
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

  Future<ShopFulfilmentOptions> confirmedOptions(String id) async {
    final result = await _client.get(
      '/storefront/${Uri.encodeComponent(id)}/fulfilment-options',
      requireAuth: false,
    );
    final data = _body(result);
    final options = data['options'];
    if (result.statusCode != 200 ||
        data['success'] != true ||
        options is! Map ||
        options['pickup'] is! bool ||
        options['delivery'] is! bool) {
      throw const FormatException('Could not verify these fulfilment options.');
    }
    return ShopFulfilmentOptions.fromJson(data);
  }

  Future<ShopFulfilmentOptions> storeOptions(String businessProfileId) async {
    final data = _body(
      await _client.get(
        '/storefront/$businessProfileId/fulfilment-options',
        requireAuth: false,
      ),
    );
    return ShopFulfilmentOptions.fromJson(data);
  }

  Future<ShopOrderView> myOrder(String orderId) async {
    final response = await _client.get(
      '/me/shop-orders/${Uri.encodeComponent(orderId)}',
    );
    final data = _body(response);
    if (response.statusCode != 200 ||
        data['success'] != true ||
        data['order'] is! Map) {
      throw const FormatException('Check the order again.');
    }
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

  Future<ShopOrderView> moveStage(
    String orderId,
    String stage, {
    ShopCourier? expectedCourier,
    DeliveryFee? reviewedFee,
  }) async {
    final sending = stage == 'OUT_FOR_DELIVERY';
    if (sending &&
        reviewedFee != null &&
        (!reviewedFee.approved || reviewedFee.courier != expectedCourier)) {
      throw const FormatException('Check the approved delivery fee and rider.');
    }
    final data = _body(
      await _client.post(
        '/business-os/shop/orders/${Uri.encodeComponent(orderId)}/stage',
        {
          'stage': stage,
          if (sending) 'expectedDeliveryFeeVersion': reviewedFee?.version,
          if (sending)
            'expectedCourier': expectedCourier == null
                ? null
                : _choice(expectedCourier),
        },
        headers: _staffHeaders,
      ),
    );
    final saved = _order(data);
    if (sending &&
        (saved.id != orderId ||
            !saved.isDelivery ||
            saved.stage != stage ||
            saved.courier != expectedCourier ||
            saved.deliveryFee?.version != reviewedFee?.version ||
            saved.deliveryFee?.amount != reviewedFee?.amount ||
            saved.deliveryFee?.courier != reviewedFee?.courier ||
            saved.deliveryFee?.approved != reviewedFee?.approved)) {
      throw const FormatException(
        'Refresh the order and check the delivery service.',
      );
    }
    return saved;
  }

  Future<ShopOrderView> handOver({
    String? orderId,
    required String code,
    bool collected = false,
  }) async {
    final read = readPickupInput(code);
    final expectedId = orderId ?? read?.orderId;
    if (read == null ||
        expectedId == null ||
        (read.orderId != null && read.orderId != expectedId)) {
      throw const FormatException('Check the pickup code and order.');
    }
    final path = orderId == null
        ? '/business-os/shop/orders/handover'
        : '/business-os/shop/orders/${Uri.encodeComponent(orderId)}/handover';
    final data = _body(
      await _client.post(path, {
        'code': code,
        'collected': collected,
      }, headers: _staffHeaders),
    );
    final saved = _order(data);
    if (saved.id != expectedId ||
        !saved.handedOver ||
        saved._closed ||
        saved.pickupLocked ||
        saved.awaitingShop ||
        saved.status.isEmpty ||
        _text(data['order']['orderRef']) == null ||
        (workplaceId != null &&
            saved.storeId != null &&
            saved.storeId != workplaceId)) {
      throw const FormatException(
        'Check this order before releasing the goods.',
      );
    }
    return saved;
  }

  static const _staff = '/business-os/shop';
  static const _mine = '/me/shop-orders';
  static String _in(String id) => Uri.encodeComponent(id);

  static ShopOrderView _order(Map<String, dynamic> body) {
    if (body['success'] != true || body['order'] is! Map) {
      throw const FormatException('Check the order again.');
    }
    return ShopOrderView.fromJson(
      Map<String, dynamic>.from(body['order'] as Map),
    );
  }

  Future<ShopOrderView> _staffAct(
    String path, [
    Map<String, dynamic> body = const {},
  ]) async => _order(
    _body(await _client.post('$_staff$path', body, headers: _staffHeaders)),
  );

  Future<ShopOrderView> staffOrder(String id) async => _order(
    _body(
      await _client.get('$_staff/orders/${_in(id)}', headers: _staffHeaders),
    ),
  );

  /// Takes back [from], the step the person saw. Somebody else's newer step is
  /// never undone by it.
  Future<ShopOrderView> stepBack(String orderId, {required String from}) =>
      _staffAct('/orders/${_in(orderId)}/stage/back', {'from': from});

  Future<void> offerFee(ShopOrderView order, String amount) async {
    if (!order.canOfferDeliveryFee ||
        order.courier == null ||
        order.deliveryFee?.approved == true) {
      throw const FormatException('Choose a delivery service first.');
    }
    await _fee(
      order.id,
      order.courier!,
      amount,
      order.deliveryFee?.version ?? 0,
    );
  }

  Future<void> answerFee(String orderId, DeliveryFee fee, bool accept) async {
    if (!fee.pending) throw const FormatException('This fee has expired.');
    await _fee(
      orderId,
      fee.courier,
      fee.amount,
      fee.version,
      decision: accept ? 'ACCEPTED' : 'DECLINED',
    );
  }

  Future<void> _fee(
    String id,
    ShopCourier courier,
    String amount,
    int version, {
    String? decision,
  }) async {
    final staff = decision == null;
    final path = staff ? '/business-os/shop/orders' : '/me/shop-orders';
    final response = await _client.post('$path/${_in(id)}/delivery-fee', {
      'version': version,
      'courier': _choice(courier),
      'amountGhs': amount,
      if (decision != null) 'decision': decision,
    }, headers: staff ? _staffHeaders : null);
    final body = _body(response);
    final saved = DeliveryFee.parse(body['fee']);
    if (response.statusCode != 200 ||
        body['success'] != true ||
        body['orderId'] != id ||
        saved == null ||
        saved.version != (staff ? version + 1 : version) ||
        saved.courier != courier ||
        saved.amount != amount ||
        saved.status != (decision ?? 'PENDING')) {
      throw const FormatException('The delivery fee was not confirmed.');
    }
  }

  Future<void> chooseCourier(ShopOrderView order, ShopCourier choice) async {
    final saved = await _staffAct('/orders/${_in(order.id)}/courier', {
      'courier': _choice(choice),
      'expectedDeliveryFeeVersion': order.deliveryFee?.version,
      'previous': order.courier == null ? null : _choice(order.courier!),
    });
    if (saved.id != order.id ||
        !saved.isDelivery ||
        saved.courier != choice ||
        saved.deliveryFee?.version != order.deliveryFee?.version ||
        saved.deliveryFee?.amount != order.deliveryFee?.amount ||
        saved.deliveryFee?.courier != order.deliveryFee?.courier ||
        (order.deliveryFee != null &&
            saved.deliveryFee?.status !=
                (order.courier == choice
                    ? order.deliveryFee!.status
                    : 'REPLACED'))) {
      throw const FormatException(
        'Refresh the order and check the delivery service.',
      );
    }
  }

  Future<ShopOrderView> chooseBranch(String orderId, String branchId) =>
      _staffAct('/orders/${_in(orderId)}/branch', {'locationId': branchId});

  /// One answer for every order asked about, done or not.
  Future<List<ShopCancelResult>> cancelOrders(
    List<String> orderIds, {
    required String reason,
  }) async {
    if (orderIds.length == 1) {
      return [
        ShopCancelResult.fromJson(
          _body(
            await _client.post(
              '$_staff/orders/${_in(orderIds.single)}/cancel',
              {'reason': reason},
              headers: _staffHeaders,
            ),
          ),
        ),
      ];
    }
    final data = _body(
      await _client.post('$_staff/orders/cancel', {
        'orderIds': orderIds,
        'reason': reason,
      }, headers: _staffHeaders),
    );
    return readList(data['results'], ShopCancelResult.fromJson);
  }

  /// "Something is wrong", oldest first: what waits for the shop's answer.
  Future<List<ShopProblem>> problems() async => readList(
    _body(
      await _client.get('$_staff/problems?view=open', headers: _staffHeaders),
    )['problems'],
    ShopProblem.fromJson,
  );

  /// EXCHANGE, MONEY_BACK (with [amountGhs]) or REFUSED (with [note]).
  Future<ShopOrderView> answerProblem(
    String problemId, {
    required String answer,
    String? note,
    String? amountGhs,
  }) => _staffAct('/problems/${_in(problemId)}/answer', {
    'answer': answer,
    'note': ?note,
    'amountGhs': ?amountGhs,
  });

  /// What came back on the shelf, by order line, and what was handed out.
  Future<ShopOrderView> bookGoods(
    String problemId, {
    required Map<String, int> back,
    List<Map<String, Object>> given = const [],
  }) => _staffAct('/problems/${_in(problemId)}/goods', {
    'back': [
      for (final e in back.entries) {'itemId': e.key, 'quantity': e.value},
    ],
    if (given.isNotEmpty) 'given': given,
  });

  /// The customer's own: before anybody at the shop accepted it.
  Future<void> cancelMine(String orderId, {String? reason}) async => _body(
    await _client.post('$_mine/${_in(orderId)}/cancel', {'reason': ?reason}),
  );

  Future<void> sayProblem(
    ShopOrderView order, {
    required ProblemWhat what,
    required bool wantsMoney,
    String? note,
    Map<String, int> lines = const {},
  }) async {
    final wants = wantsMoney ? 'MONEY_BACK' : 'EXCHANGE';
    final response = await _client.post('$_mine/${_in(order.id)}/problem', {
      'what': what.wire,
      'wants': wants,
      'note': ?note,
      if (lines.isNotEmpty)
        'lines': [
          for (final e in lines.entries) {'itemId': e.key, 'quantity': e.value},
        ],
    });
    const unconfirmed = FormatException('The shop request was not confirmed.');
    final data = _body(response);
    final saved = data['order'];
    // An existing request can belong to a different set of items or wish.
    if (response.statusCode != 200 ||
        data['success'] != true ||
        data['already'] != false ||
        saved is! Map ||
        saved['id'] != order.id ||
        (order.supportReference != null &&
            saved['orderRef'] != order.orderRef) ||
        saved['store'] is! Map ||
        saved['store']['id'] != order.storeId ||
        saved['problems'] is! List) {
      throw unconfirmed;
    }
    final before = order.problems.map((p) => p.id).toSet();
    final added = (saved['problems'] as List)
        .whereType<Map>()
        .where((p) => !before.contains(p['id']))
        .toList();
    if (added.length != 1) throw unconfirmed;
    final request = added.single;
    if (request['id'] is! String ||
        _text(request['id']) == null ||
        request['status'] != 'OPEN' ||
        request['what'] != what.wire ||
        request['wants'] != wants ||
        request['note'] != note ||
        request['lines'] is! List) {
      throw unconfirmed;
    }
    // An omitted selection means every purchased unit on the server.
    final pending = lines.isEmpty
        ? {for (final item in order.lines) item.id: item.quantity}
        : Map<String, int>.of(lines);
    for (final line in request['lines'] as List) {
      if (line is! Map ||
          line['quantity'] is! int ||
          pending.remove(line['itemId']) != line['quantity']) {
        throw unconfirmed;
      }
    }
    if (pending.isNotEmpty) throw unconfirmed;
  }

  Future<void> takeBackProblem(ShopOrderView order, String problemId) async {
    const unconfirmed = FormatException(
      'Could not confirm the withdrawal. Check the latest order.',
    );
    if (problemId.trim().isEmpty ||
        order.openProblem?.id != problemId ||
        order.storeId?.isNotEmpty != true ||
        order.id.isEmpty) {
      throw unconfirmed;
    }
    final response = await _client.delete(
      '$_mine/${_in(order.id)}/problem?problemId=${_in(problemId)}',
    );
    final data = _body(response);
    final saved = data['order'];
    if (response.statusCode != 200 ||
        data['success'] != true ||
        data['already'] is! bool ||
        saved is! Map ||
        saved['id'] != order.id ||
        (order.supportReference != null &&
            saved['orderRef'] != order.orderRef) ||
        saved['store'] is! Map ||
        saved['store']['id'] != order.storeId ||
        saved['problems'] is! List) {
      throw unconfirmed;
    }
    final matching = (saved['problems'] as List).whereType<Map>().where(
      (p) => p['id'] == problemId,
    );
    if (matching.length != 1 || matching.single['status'] != 'WITHDRAWN') {
      throw unconfirmed;
    }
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

/// The order and the conversation show the same deadline, even when the
/// customer is offline and no new order event arrives.
final deliveryFeeReviewProvider = Provider.autoDispose
    .family<bool, ShopOrderView>((ref, order) {
      if (!order.canReviewDeliveryFee) return false;
      final timer = Timer(
        order.deliveryFee!.expires.difference(DateTime.now()),
        ref.invalidateSelf,
      );
      ref.onDispose(timer.cancel);
      return true;
    });

final myShopOrderProvider = FutureProvider.autoDispose
    .family<ShopOrderView, String>((ref, orderId) async {
      ref.watch(authProvider.select((auth) => auth.user?.id));
      final order = await ref.watch(shopFulfilmentApiProvider).myOrder(orderId);
      if (orderId.trim().isEmpty || order.id != orderId) {
        throw const FormatException('This order did not match.');
      }
      return order;
    });

/// The staff side for one store, by BusinessProfile.id. Keyed by store, so
/// changing store never shows or acts on the last one's orders.
final staffShopApiProvider = Provider.autoDispose
    .family<ShopFulfilmentApi, String?>((ref, workplaceId) {
      ref.watch(authProvider.select((auth) => auth.user?.id));
      return ref.watch(shopFulfilmentApiProvider).forWorkplace(workplaceId);
    });

final staffShopOrdersProvider = FutureProvider.autoDispose
    .family<List<ShopOrderView>, String?>(
      (ref, workplaceId) =>
          ref.watch(staffShopApiProvider(workplaceId)).staffOrders(),
    );

/// One order of the shop, by (its business, the order).
final staffShopOrderProvider = FutureProvider.autoDispose
    .family<ShopOrderView, (String?, String)>(
      (ref, key) => ref.watch(staffShopApiProvider(key.$1)).staffOrder(key.$2),
    );

final staffShopProblemsProvider = FutureProvider.autoDispose
    .family<List<ShopProblem>, String?>(
      (ref, workplaceId) =>
          ref.watch(staffShopApiProvider(workplaceId)).problems(),
    );

final staffDoneShopOrdersProvider = FutureProvider.autoDispose
    .family<List<ShopOrderView>, String?>(
      (ref, workplaceId) =>
          ref.watch(staffShopApiProvider(workplaceId)).staffOrders(done: true),
    );

/// The branches customers can choose from. Unlike the options above, a failed
/// read is a failure.
final shopBranchesProvider = FutureProvider.autoDispose
    .family<List<ShopBranch>, String>(
      (ref, shop) async =>
          (await ref.watch(shopFulfilmentApiProvider).storeOptions(shop))
              .branches,
    );

/// Everything about the orders of [shop] is read again when it is next looked
/// at.
void readOrdersAgain(WidgetRef ref, String? shop) {
  ref.invalidate(staffShopOrdersProvider(shop));
  ref.invalidate(staffDoneShopOrdersProvider(shop));
  ref.invalidate(staffShopProblemsProvider(shop));
  ref.invalidate(staffShopOrderProvider);
}
