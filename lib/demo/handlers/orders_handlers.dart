// =============================================================================
// AZAMAN — DEMO: STORE ORDERS, PAYMENT HELD, DELIVERY, "GOT IT"
//
// The same contract the Eat and Shop checkout uses against the real server:
//
//   POST /storefront/:id/checkout   an order AWAITING_PAYMENT with a DRAFT escrow
//   POST /escrow/fund               the wallet pays; the money is HELD, order PAID
//   (the store works on its own clock: PAID, then FULFILLED, then DELIVERED)
//   POST /escrow/satisfy            "Got it": the store is paid, order COMPLETED
//   POST /escrow/dispute            "Report a problem"
//   GET  /storefront/me/orders[/id] the member's orders
//
// The wallet is charged only when the fund call is answered, and only for what
// the escrow says. A short balance is refused the way the server refuses it.
// =============================================================================

import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_pricing.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/utils/order_expiry.dart';
import 'package:azaman/demo/demo_wallet.dart';
import 'package:azaman/demo/handlers/rewards_handlers.dart';
import 'package:azaman/demo/handlers/shop_handlers.dart';

/// The seeded profile ids the cart may carry, mapped to the business ids.
const Map<String, String> _profileAliases = {
  'restaurant-001': DemoMarketplaceSeed.restaurantBizId,
  'restaurant-002': DemoMarketplaceSeed.restaurant2BizId,
  'hotel-001': DemoMarketplaceSeed.hotelBizId,
  'hotel-002': DemoMarketplaceSeed.hotel2BizId,
  'transit-001': DemoMarketplaceSeed.transitBizId,
  'transit-002': DemoMarketplaceSeed.transit2BizId,
  'retail-001': DemoMarketplaceSeed.retailBizId,
  'retail-002': DemoMarketplaceSeed.retail2BizId,
};

class _Product {
  const _Product(this.id, this.name, this.cedi);
  final String id;
  final String name;
  final double cedi;
}

Map<String, _Product>? _index;

Map<String, _Product> _products() {
  final found = <String, _Product>{};
  void take(Object? list) {
    if (list is! List) return;
    for (final p in list) {
      if (p is Map && p['id'] != null && p['priceUsdc'] is num) {
        found['${p['id']}'] = _Product(
          '${p['id']}',
          '${p['name'] ?? 'Item'}',
          double.parse(demoCediFor(p['priceUsdc'] as num)),
        );
      }
    }
  }

  for (final id in DemoMarketplaceSeed.seededBusinessIds) {
    try {
      take(DemoMarketplaceSeed.getProducts(id)['products']);
    } catch (_) {}
    try {
      final sections = DemoMarketplaceSeed.getMenu(id)['sections'];
      if (sections is List) {
        for (final s in sections) {
          if (s is Map) take(s['products']);
        }
      }
    } catch (_) {}
  }
  return found;
}

String _businessName(String profileId) {
  final id = _profileAliases[profileId] ?? profileId;
  try {
    final b = DemoMarketplaceSeed.getBusinessByBizId(id)['business'] as Map;
    return '${b['businessName']}';
  } catch (_) {
    return 'the store';
  }
}

class DemoOrder {
  DemoOrder({
    required this.id,
    required this.ref,
    required this.profileId,
    required this.businessName,
    required this.items,
    required this.subtotal,
    this.customerNotes,
    this.status = 'AWAITING_PAYMENT',
    this.escrowStatus = 'DRAFT',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  final String ref;
  final String profileId;
  final String businessName;
  final List<Map<String, dynamic>> items;
  final double subtotal;
  final String? customerNotes;
  double discount = 0;
  String? cancelReason;
  String status;
  String escrowStatus;
  final DateTime createdAt;
  DateTime? paidAt;
  bool satisfied = false;

  /// Shop fulfilment: null for an order that has none (a restaurant's).
  String? fulfilment;
  String? addressId;
  String? pickupCode;
  int codeSeq = 0;
  int wrongCodes = 0;
  int staffIdx = 0;
  bool handedOver = false;

  bool get isDelivery => fulfilment == 'DELIVERY';

  /// How long an unpaid order waits for payment in the demo (the proposed
  /// Eat pay-now window is 15 minutes).
  static const payWindow = Duration(minutes: 15);

  DateTime get expiresAt => createdAt.add(payWindow);

  /// Cancels an unpaid order whose time has run out, on the demo clock (which
  /// Developer options can move forward), and tells the member once.
  void sweepExpiry() {
    if (status != 'AWAITING_PAYMENT') return;
    if (orderExpiryNow().isBefore(expiresAt)) return;
    status = 'CANCELLED';
    escrowStatus = 'EXPIRED';
    cancelReason = 'UNPAID_TIMEOUT';
    DemoState.instance.extraNotifications.insert(0, {
      'id': 'n-expired-$id',
      'category': 'STOREFRONT',
      'title': 'Order cancelled',
      'body':
          'Your order $ref from $businessName was cancelled because it was '
          'not paid in time.',
      'isRead': false,
      'actionPayload': {
        'type': kNotifOrderExpired,
        'orderId': id,
        'orderRef': ref,
        'reason': 'UNPAID_TIMEOUT',
        'route': '/my-orders',
      },
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Where a shop order is in its steps: 0 placed, 1 accepted, 2 packed,
  /// 3 ready or out for delivery, 4 handed over. It moves with the store's
  /// clock, or sooner when the store moves it. A delivery arrives on its own.
  int get shopStageIndex {
    if (status == 'COMPLETED') return 4;
    final paid = paidAt;
    if (paid == null) return 0;
    if (handedOver) return 4;
    final age = DateTime.now().difference(paid).inMilliseconds;
    final unit = step.inMilliseconds == 0 ? 1 : step.inMilliseconds;
    if (isDelivery && age >= unit * 5) return 4;
    final byClock = (age ~/ unit).clamp(0, 3);
    return byClock > staffIdx ? byClock : staffIdx;
  }

  /// Test and demo seam: how long the store takes per step.
  static Duration step = const Duration(seconds: 15);

  String get escrowId => 'esc-$id';
  double get total => double.parse((subtotal - discount).toStringAsFixed(2));
  double get fee => double.parse((total * 0.01).toStringAsFixed(2));

  String get _live {
    if (status != 'PAID') return status;
    final paid = paidAt;
    if (paid == null) return status;
    if (fulfilment != null) {
      final idx = shopStageIndex;
      return idx >= 4
          ? 'DELIVERED'
          : idx == 3
          ? 'FULFILLED'
          : 'PAID';
    }
    final age = DateTime.now().difference(paid);
    if (age >= step * 2) return 'DELIVERED';
    if (age >= step) return 'FULFILLED';
    return 'PAID';
  }

  Map<String, dynamic> toJson() {
    sweepExpiry();
    final s = _live;
    final cedi = DemoWallet.rate;
    return {
      'id': id,
      'orderRef': ref,
      'status': s,
      'currency': 'GHS',
      'amountGhs': total.toStringAsFixed(2),
      'amountUsdc': double.parse((total / cedi).toStringAsFixed(6)),
      'title': items.isEmpty ? 'Order' : items.first['name'],
      'items': items,
      if (customerNotes != null) 'customerNotes': customerNotes,
      'businessProfile': {'id': profileId, 'businessName': businessName},
      'createdAt': createdAt.toUtc().toIso8601String(),
      if (s == 'AWAITING_PAYMENT') 'expiresAt': expiresAt.toUtc().toIso8601String(),
      if (s == 'CANCELLED') ...{
        'cancelReason': cancelReason,
        'cancelledAt': expiresAt.toUtc().toIso8601String(),
      },
      if (s == 'DELIVERED')
        'deliveredAt': paidAt!
            .add(step * (fulfilment != null ? 5 : 2))
            .toUtc()
            .toIso8601String(),
      'escrow': {
        'id': escrowId,
        'status': escrowStatus,
        'currency': 'GHS',
        'amountGhs': total.toStringAsFixed(2),
        'feeGhs': fee.toStringAsFixed(2),
        'amountUsdc': double.parse((total / cedi).toStringAsFixed(6)),
        'feeUsdc': double.parse((fee / cedi).toStringAsFixed(6)),
        'payerSatisfied': satisfied,
        'expiresAt': expiresAt.toUtc().toIso8601String(),
      },
    };
  }
}

class DemoOrders {
  DemoOrders() {
    // Two finished orders, so history is not empty on first open.
    for (final (i, name, days, price) in [
      (1, "Chef Abby's", 6, 61.00),
      (2, 'Mr. Price', 15, 85.50),
    ]) {
      final o = DemoOrder(
        id: 'ord-demo-h$i',
        ref: 'AZM-30$i',
        profileId: i == 1 ? 'restaurant-001' : 'retail-001',
        businessName: name,
        items: [
          {
            'productId': i == 1 ? 'dish-jollof' : 'prod-tshirt',
            'name': i == 1 ? 'Jollof Rice' : 'Cotton Crew Tee',
            'quantity': i == 1 ? 2 : 3,
          },
        ],
        subtotal: price,
        status: 'COMPLETED',
        escrowStatus: 'SETTLED',
        createdAt: DateTime.now().subtract(Duration(days: days)),
      )..satisfied = true;
      byId[o.id] = o;
    }
    // Two orders to see the new rule: one unpaid with 12 minutes left, and one
    // that already ran out and was cancelled.
    byId['ord-demo-x2'] = DemoOrder(
      id: 'ord-demo-x2',
      ref: 'AZM-3998',
      profileId: 'restaurant-001',
      businessName: "Chef Abby's",
      items: [
        {'productId': 'dish-jollof', 'name': 'Jollof Rice', 'quantity': 1},
      ],
      subtotal: 32.00,
      createdAt: DateTime.now().subtract(const Duration(minutes: 3)),
    );
    byId['ord-demo-x1'] = DemoOrder(
      id: 'ord-demo-x1',
      ref: 'AZM-3999',
      profileId: 'restaurant-001',
      businessName: "Chef Abby's",
      items: [
        {'productId': 'dish-jollof', 'name': 'Jollof Rice', 'quantity': 2},
      ],
      subtotal: 61.00,
      status: 'CANCELLED',
      escrowStatus: 'EXPIRED',
      createdAt: DateTime.now().subtract(const Duration(minutes: 70)),
    )..cancelReason = 'UNPAID_TIMEOUT';
  }

  static DemoOrders get current {
    final b = DemoState.instance.bucket('orders');
    return (b['store'] ??= DemoOrders()) as DemoOrders;
  }

  final Map<String, DemoOrder> byId = {};
  int _seq = 0;

  DemoOrder? byEscrow(String escrowId) {
    for (final o in byId.values) {
      if (o.escrowId == escrowId) return o;
    }
    return null;
  }

  String nextId() => 'ord-demo-${++_seq}';
  String nextRef() => 'AZM-${4100 + _seq}';

  List<DemoOrder> get newestFirst =>
      byId.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
}

/// The order total in cedi for voucher math, or a believable basket.
double? demoOrderTotal(String orderId) =>
    DemoOrders.current.byId[orderId]?.total;

/// The order's price before any voucher.
double? demoOrderBase(String orderId) =>
    DemoOrders.current.byId[orderId]?.subtotal;

/// Takes [discount] off an order the member has not paid yet.
void demoSetOrderDiscount(String orderId, double discount) {
  final o = DemoOrders.current.byId[orderId];
  if (o != null) o.discount = discount;
}

double? _qty(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');

final Map<String, DateTime> _trackStart = <String, DateTime>{};

DemoReply? ordersHandler(DemoCall call) {
  final path = call.path;
  final orders = DemoOrders.current;

  // Order tracking: an order moves through the stages on its own clock, every
  // 25 seconds from the first look, so the tracker can be seen advancing.
  final track = RegExp(r'^/orders/([^/]+)/tracking(/timeline)?$').firstMatch(path);
  if (call.method == 'GET' && track != null) {
    final id = track.group(1)!;
    final started = _trackStart.putIfAbsent(id, DateTime.now);
    final step = (DateTime.now().difference(started).inSeconds ~/ 25).clamp(0, 3);
    const words = ['confirmed', 'preparing', 'out_for_delivery', 'delivered'];
    const notes = [
      'The store accepted your order.',
      'Your order is being prepared.',
      'Kofi is on the way to you.',
      'Delivered. Enjoy.',
    ];
    final now = DateTime.now();
    final timeline = [
      for (var i = 0; i <= step; i++)
        {
          'status': words[i],
          'note': notes[i],
          'timestamp': started.add(Duration(seconds: i * 25)).toUtc().toIso8601String(),
        },
    ];
    if (track.group(2) != null) {
      return DemoReply.ok({'success': true, 'timeline': timeline});
    }
    return DemoReply.ok({
      'success': true,
      'tracking': {
        'id': 'trk-$id',
        'orderId': id,
        'timeline': timeline,
        'estimatedArrival': step >= 3
            ? null
            : now.add(Duration(minutes: 22 - step * 7)).toUtc().toIso8601String(),
        'actualArrival': step >= 3 ? now.toUtc().toIso8601String() : null,
        'deliveryAddress': '14 Palm Close, East Legon, Accra',
        if (step >= 2) 'driverName': 'Kofi Boateng',
        if (step >= 2) 'vehiclePlate': 'GR 4821-24',
        if (step >= 2) 'driverPhone': '+233200000000',
      },
    });
  }

  if (call.method == 'GET' && path == '/storefront/me/orders') {
    final status = call.query['status'];
    final list = [
      for (final o in orders.newestFirst)
        if (status == null || status.isEmpty || o.toJson()['status'] == status)
          o.toJson(),
    ];
    return DemoReply.ok({
      'success': true,
      'data': {'orders': list, 'nextCursor': null},
    });
  }
  final detail = RegExp(r'^/storefront/me/orders/([^/]+)$').firstMatch(path);
  if (call.method == 'GET' && detail != null) {
    final o = orders.byId[detail.group(1)];
    if (o == null) {
      return DemoReply.error(404, 'Order not found.', code: 'ORDER_NOT_FOUND');
    }
    return DemoReply.ok({
      'success': true,
      'data': {'order': o.toJson()},
    });
  }

  final checkout = RegExp(r'^/storefront/([^/]+)/checkout$').firstMatch(path);
  if (call.method == 'POST' && checkout != null) {
    final profileId = Uri.decodeComponent(checkout.group(1)!);
    final raw = call.body['items'];
    if (raw is! List || raw.isEmpty) {
      return DemoReply.error(400, 'Your basket is empty.', code: 'EMPTY_CART');
    }
    final fulfilment = call.body['fulfilment']?.toString();
    String? addressId;
    if (fulfilment != null) {
      if (fulfilment != 'PICKUP' && fulfilment != 'DELIVERY') {
        return DemoReply.error(
          400,
          'Choose pickup or delivery.',
          code: 'INVALID_FULFILMENT',
        );
      }
      final offered = demoFulfilmentOptions(profileId);
      if (fulfilment == 'DELIVERY') {
        if (!offered.delivery) {
          return DemoReply.error(
            400,
            'This store does not deliver. Choose pickup.',
            code: 'DELIVERY_NOT_OFFERED',
          );
        }
        addressId = call.body['addressId']?.toString();
        if (DemoShopState.current.address(addressId) == null) {
          return DemoReply.error(
            400,
            'Choose where to deliver this order.',
            code: 'ADDRESS_REQUIRED',
          );
        }
      } else if (!offered.pickup) {
        return DemoReply.error(
          400,
          'This store does not offer pickup. Choose delivery.',
          code: 'PICKUP_NOT_OFFERED',
        );
      }
    }
    final index = _index ??= _products();
    final lines = <Map<String, dynamic>>[];
    var subtotal = 0.0;
    for (final l in raw) {
      if (l is! Map) continue;
      final q = (_qty(l['quantity']) ?? 1).round().clamp(1, 99);
      final p = index['${l['productId']}'];
      final unit = p?.cedi ?? 25.0;
      subtotal += unit * q;
      lines.add({
        'productId': l['productId'],
        'name': p?.name ?? 'Item',
        'quantity': q,
        'unitPriceGhs': unit.toStringAsFixed(2),
      });
    }
    final o = DemoOrder(
      id: orders.nextId(),
      ref: orders.nextRef(),
      profileId: profileId,
      businessName: _businessName(profileId),
      items: lines,
      subtotal: double.parse(subtotal.toStringAsFixed(2)),
      customerNotes: call.body['customerNotes']?.toString(),
    );
    o
      ..fulfilment = fulfilment
      ..addressId = addressId;
    orders.byId[o.id] = o;
    return DemoReply.created({
      'success': true,
      'data': {'order': o.toJson()},
    });
  }

  if (call.method == 'POST' && path == '/escrow/fund') {
    final o = orders.byEscrow('${call.body['escrowId']}');
    if (o == null) {
      return DemoReply.error(404, 'Order not found.', code: 'ESCROW_NOT_FOUND');
    }
    o.sweepExpiry();
    if (o.status == 'CANCELLED') {
      return DemoReply.error(
        409,
        'This order was cancelled because it was not paid in time.',
        code: 'ORDER_EXPIRED',
      );
    }
    if (o.status != 'AWAITING_PAYMENT') {
      return const DemoReply.ok({
        'success': true,
        'data': {'funded': true},
      });
    }
    final w = DemoWallet.current;
    final cost = double.parse(
      ((o.total + o.fee) / DemoWallet.rate).toStringAsFixed(2),
    );
    if (cost > w.balance) {
      return DemoReply.error(
        400,
        'Not enough in your wallet for this order.',
        code: 'INSUFFICIENT_BALANCE',
      );
    }
    w.balance = double.parse((w.balance - cost).toStringAsFixed(2));
    w.add({
      'id': w.nextId('pay'),
      'type': 'STORE_PAYMENT',
      'amount': o.total + o.fee,
      'currency': 'GHS',
      'status': 'COMPLETED',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'description': 'Paid ${o.businessName} (held)',
    });
    o.status = 'PAID';
    o.escrowStatus = 'FUNDED';
    o.paidAt = DateTime.now();
    return const DemoReply.ok({
      'success': true,
      'data': {'funded': true},
    });
  }

  if (call.method == 'POST' && path == '/escrow/satisfy') {
    final o = orders.byEscrow('${call.body['escrowId']}');
    if (o == null) {
      return DemoReply.error(404, 'Order not found.', code: 'ESCROW_NOT_FOUND');
    }
    if (o.toJson()['status'] != 'DELIVERED') {
      return DemoReply.error(
        409,
        'The store has not handed this order over yet.',
        code: 'NOT_DELIVERED',
      );
    }
    o.satisfied = true;
    o.status = 'COMPLETED';
    o.escrowStatus = 'SETTLED';
    DemoRewards.current.redeemFor(
      o.id,
      _profileAliases[o.profileId] ?? o.profileId,
    );
    return const DemoReply.ok({
      'success': true,
      'data': {'settled': true},
    });
  }

  if (call.method == 'POST' && path == '/escrow/dispute') {
    final o = orders.byEscrow('${call.body['escrowId']}');
    if (o == null) {
      return DemoReply.error(404, 'Order not found.', code: 'ESCROW_NOT_FOUND');
    }
    o.status = 'DISPUTED';
    o.escrowStatus = 'DISPUTED';
    return const DemoReply.ok({
      'success': true,
      'data': {'disputed': true},
    });
  }
  return null;
}
