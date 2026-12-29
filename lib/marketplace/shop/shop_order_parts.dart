// lib/marketplace/shop/shop_order_parts.dart
// =============================================================================
// WHAT A STORE ORDER HOLDS beside its steps: a branch, what happened and who
// did it, how it was cancelled, and "Something is wrong" with the shop's
// answer. Read by the shop's pages and by the customer's.
// =============================================================================

import 'package:azaman/business_kit/business_api.dart';

typedef ShopCourier = ({String kind, String? name});

ShopCourier? readShopCourier(dynamic value) {
  if (value is! Map) return null;
  if (value['kind'] == 'IN_HOUSE') return (kind: 'IN_HOUSE', name: null);
  final name = value['name'];
  if (value['kind'] == 'COURIER' && name is String && name.trim().isNotEmpty) {
    return (kind: 'COURIER', name: name);
  }
  return null;
}

class ShopBranch {
  const ShopBranch({
    required this.id,
    required this.label,
    this.address,
    this.phone,
  });

  final String id;
  final String label;
  final String? address;
  final String? phone;

  static ShopBranch? maybe(Object? v) =>
      v is Map ? ShopBranch.fromJson(readMap(v)) : null;

  factory ShopBranch.fromJson(Json j) => ShopBranch(
    id: '${j['id']}',
    label: readText(j['label']) ?? readText(j['address']) ?? 'Branch',
    address: readText(j['address']),
    phone: readText(j['phone']),
  );
}

/// One thing that happened to an order, as the shop reads it.
class ShopOrderEvent {
  const ShopOrderEvent({
    required this.step,
    this.backTo,
    this.at,
    this.by,
    this.courier,
  });

  final ShopCourier? courier;

  /// A step, or TAKEN_BACK, or CANCELLED.
  final String step;
  final String? backTo;
  final DateTime? at;
  final String? by;

  factory ShopOrderEvent.fromJson(Json j) => ShopOrderEvent(
    step: '${j['step']}',
    courier: j['step'] == 'OUT_FOR_DELIVERY'
        ? readShopCourier(j['courier'])
        : null,
    backTo: readText(j['backTo']),
    at: readTime(j['at']),
    by: readText(readMap(j['by'])['name']),
  );
}

class ShopCancelled {
  const ShopCancelled({required this.by, this.at, this.reason});

  /// SHOP, CUSTOMER or AZAMAN.
  final String by;
  final DateTime? at;
  final String? reason;

  static ShopCancelled? maybe(Object? v) {
    if (v is! Map) return null;
    final j = readMap(v);
    return ShopCancelled(
      by: readText(j['by']) ?? 'AZAMAN',
      at: readTime(j['at']),
      reason: readText(j['reason']),
    );
  }
}

/// What a customer can say is wrong, in the server's order.
enum ProblemWhat {
  damaged('DAMAGED', 'It is damaged'),
  wrongItem('WRONG_ITEM', 'It is the wrong item'),
  missing('MISSING_ITEM', 'Something is missing'),
  notAsShown('NOT_AS_DESCRIBED', 'It is not as described'),
  notHere('NOT_RECEIVED', 'It did not arrive'),
  other('OTHER', 'Something else');

  const ProblemWhat(this.wire, this.words);
  final String wire;
  final String words;

  static ProblemWhat of(Object? wire) =>
      values.where((w) => w.wire == wire).firstOrNull ?? other;
}

/// How many of one thing, by its line in the order.
class ProblemLine {
  const ProblemLine({
    required this.itemId,
    required this.name,
    required this.quantity,
  });
  final String itemId;
  final String name;
  final int quantity;

  factory ProblemLine.fromJson(Json j) => ProblemLine(
    itemId: '${j['itemId'] ?? j['productId'] ?? ''}',
    name: [readText(j['name']) ?? 'An item', ?readText(j['size'])].join(', '),
    quantity: readInt(j['quantity']) ?? 1,
  );

  String get words => quantity == 1 ? name : '$quantity × $name';
}

class ShopProblem {
  const ShopProblem({
    required this.id,
    required this.what,
    required this.wantsMoney,
    required this.status,
    this.note,
    this.createdAt,
    this.lines = const [],
    this.answerNote,
    this.amountGhs,
    this.goodsBooked = false,
    this.back = const [],
    this.given = const [],
    this.orderId,
    this.orderRef,
    this.customerName,
  });

  final String id;
  final ProblemWhat what;

  /// Their money back; otherwise another one.
  final bool wantsMoney;

  /// OPEN, EXCHANGE, MONEY_BACK, REFUSED or WITHDRAWN.
  final String status;
  final String? note;
  final DateTime? createdAt;
  final List<ProblemLine> lines;
  final String? answerNote;
  final String? amountGhs;

  /// Somebody wrote down what went back on the shelf and what was handed out.
  final bool goodsBooked;
  final List<ProblemLine> back;
  final List<ProblemLine> given;

  /// Only in the shop's list of requests.
  final String? orderId;
  final String? orderRef;
  final String? customerName;

  bool get open => status == 'OPEN';
  bool get agreed => status == 'EXCHANGE' || status == 'MONEY_BACK';

  String get wish => wantsMoney ? 'Wants the money back' : 'Wants another one';

  /// The shop's answer in one line; null while there is none.
  String? get answer => switch (status) {
    'EXCHANGE' => 'Another one is given',
    'MONEY_BACK' =>
      amountGhs == null ? 'Money goes back' : '${cedis(amountGhs)} goes back',
    'REFUSED' => 'Not agreed',
    'WITHDRAWN' => 'Taken back by the customer',
    _ => null,
  };

  factory ShopProblem.fromJson(Json j) {
    final answer = readMap(j['answer']);
    final goods = j['goods'] is Map ? readMap(j['goods']) : null;
    final order = readMap(j['order']);
    return ShopProblem(
      id: '${j['id']}',
      what: ProblemWhat.of(j['what']),
      wantsMoney: j['wants'] == 'MONEY_BACK',
      status: readText(j['status']) ?? 'OPEN',
      note: readText(j['note']),
      createdAt: readTime(j['createdAt']),
      lines: readList(j['lines'], ProblemLine.fromJson),
      answerNote: readText(answer['note']),
      amountGhs: readCedis(answer['amountGhs']),
      goodsBooked: goods != null,
      back: readList(goods?['back'], ProblemLine.fromJson),
      given: readList(goods?['given'], ProblemLine.fromJson),
      orderId: readText(order['id']),
      orderRef: readText(order['orderRef']),
      customerName: readText(readMap(j['customer'])['displayName']),
    );
  }
}

/// What the shop still has to do about money after it cancelled.
class ShopCancelResult {
  const ShopCancelResult({
    required this.orderId,
    this.orderRef,
    this.problem,
    this.owedGhs,
    this.paymentToCheck = false,
  });

  final String orderId;
  final String? orderRef;

  /// Why this one was not cancelled, in the server's words.
  final String? problem;
  final String? owedGhs;
  final bool paymentToCheck;

  bool get done => problem == null;

  factory ShopCancelResult.fromJson(Json j) => ShopCancelResult(
    orderId: '${j['orderId'] ?? readMap(j['order'])['id'] ?? ''}',
    orderRef:
        readText(j['orderRef']) ?? readText(readMap(j['order'])['orderRef']),
    problem: j['cancelled'] == false
        ? readText(j['message']) ?? 'This order was not cancelled.'
        : null,
    owedGhs: switch (readCedis(j['moneyOwedGhs'])) {
      null || '0.00' => null,
      final owed => owed,
    },
    paymentToCheck: j['paymentToCheck'] == true,
  );
}

class DeliveryFee {
  const DeliveryFee._(
    this.version,
    this.amount,
    this.courier,
    this.status,
    this.expires,
  );
  final int version;
  final String amount;
  final ShopCourier courier;
  final String status;
  final DateTime expires;

  String get service => courier.name ?? 'Store rider';
  bool get pending => status == 'PENDING' && expires.isAfter(DateTime.now());
  bool get approved => status == 'ACCEPTED';
  String get label => switch (status) {
    'ACCEPTED' => 'Accepted',
    'DECLINED' => 'Declined',
    'REPLACED' => 'Service changed',
    _ => pending ? 'Awaiting approval' : 'Expired',
  };

  static DeliveryFee? parse(Object? value) {
    if (value == null) return null;
    final row = readMap(value);
    final courier = readShopCourier(row['courier']);
    final version = row['version'],
        amount = row['amountGhs'],
        status = row['status'];
    final expires = readTime(row['expiresAt']);
    if (version is! int ||
        version < 1 ||
        courier == null ||
        amount is! String ||
        !RegExp(r'^(0|[1-9]\d{0,5})\.\d\d$').hasMatch(amount) ||
        expires == null ||
        status is! String ||
        !const {
          'PENDING',
          'ACCEPTED',
          'DECLINED',
          'EXPIRED',
          'REPLACED',
        }.contains(status)) {
      throw const FormatException('Check the delivery fee again.');
    }
    return DeliveryFee._(version, amount, courier, status, expires);
  }
}
