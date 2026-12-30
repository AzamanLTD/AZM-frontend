// =============================================================================
// AZAMAN — DEMO: SHOP ADDRESSES, PICKUP OR DELIVERY, THE ORDER'S STEPS
//
// The routes the shop's fulfilment uses, in the shapes ShopFulfilmentApi reads:
//
//   GET/POST /me/addresses, DELETE /me/addresses/:id     saved delivery places
//   GET  /storefront/:id/fulfilment-options              what a store offers
//   GET  /me/shop-orders/:id                             the order and its steps
//   POST /me/shop-orders/:id/pickup-code                 a new code
//   GET  /business-os/shop/orders?view=open|done         the store's side
//   POST /business-os/shop/orders/:id/stage              the store moves it on
//   POST /business-os/shop/orders[/:id]/handover         the code at the counter
//
// An order the member has paid for is placed, then the store accepts it, packs
// it, and sends it out (delivery) or has it ready (pickup). The store works on
// its own clock; a delivery arrives by itself a little later, a pickup is
// handed over only when the counter is given the order's code. Five wrong
// codes lock the handover until the member gets a new one. Nothing shows as
// done before the demo server says so.
// =============================================================================

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/orders_handlers.dart';

/// The steps of a shop order, in order.
const List<String> kShopPickupSteps = [
  'PLACED',
  'ACCEPTED',
  'PACKED',
  'READY',
  'HANDED_OVER',
];
const List<String> kShopDeliverySteps = [
  'PLACED',
  'ACCEPTED',
  'PACKED',
  'OUT_FOR_DELIVERY',
  'HANDED_OVER',
];

class DemoAddress {
  DemoAddress({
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
  final String line1;
  final String? label;
  final String? area;
  final String? city;
  final String? landmark;
  final String? phone;
  bool isDefault;

  Map<String, dynamic> toJson() => {
    'id': id,
    'line1': line1,
    if (label != null) 'label': label,
    if (area != null) 'area': area,
    if (city != null) 'city': city,
    if (landmark != null) 'landmark': landmark,
    if (phone != null) 'phone': phone,
    'isDefault': isDefault,
  };
}

class DemoShopState {
  DemoShopState() {
    addresses.add(
      DemoAddress(
        id: 'addr-1',
        label: 'Home',
        line1: '12 Oxford Street',
        area: 'Osu',
        city: 'Accra',
        landmark: 'Opposite the Pharmacy',
        phone: '+233 24 000 0001',
        isDefault: true,
      ),
    );
  }

  static DemoShopState get current {
    final b = DemoState.instance.bucket('shop');
    return (b['state'] ??= DemoShopState()) as DemoShopState;
  }

  final List<DemoAddress> addresses = [];
  int _seq = 1;
  String nextId() => 'addr-${++_seq}';

  DemoAddress? address(String? id) {
    for (final a in addresses) {
      if (a.id == id) return a;
    }
    return null;
  }
}

/// What a store offers. Mr. Price does both; the second store is pickup only.
({bool pickup, bool delivery}) demoFulfilmentOptions(String profileId) =>
    profileId == 'retail-002'
    ? (pickup: true, delivery: false)
    : (pickup: true, delivery: true);

DemoReply _err(int status, String message, String code) =>
    DemoReply.error(status, message, code: code);

/// A six-digit code that is different each time.
String _newCode(DemoOrder o) {
  o.codeSeq += 1;
  final n = (o.id.hashCode.abs() * 7919 + o.codeSeq * 104729) % 900000 + 100000;
  return '$n';
}

Map<String, dynamic> _steps(DemoOrder o, int idx) {
  final list = o.isDelivery ? kShopDeliverySteps : kShopPickupSteps;
  return {
    'steps': [
      for (var i = 0; i < list.length; i++)
        {'stage': list[i], 'done': i <= idx},
    ],
    'nextStages': idx >= 3 || o.status == 'DISPUTED'
        ? <String>[]
        : [list[idx + 1]],
  };
}

Map<String, dynamic> _view(DemoOrder o, {required bool forStaff}) {
  final idx = o.shopStageIndex;
  final list = o.isDelivery ? kShopDeliverySteps : kShopPickupSteps;
  final open = idx < 4 && o.status != 'AWAITING_PAYMENT';
  final addr = DemoShopState.current.address(o.addressId);
  return {
    'id': o.id,
    'orderRef': o.ref,
    'status': o.toJson()['status'],
    'payment': o.status == 'AWAITING_PAYMENT' ? 'WAITING' : 'PAID',
    'fulfilment': o.isDelivery ? 'DELIVERY' : 'PICKUP',
    'stage': o.status == 'AWAITING_PAYMENT' ? null : list[idx],
    ..._steps(o, o.status == 'AWAITING_PAYMENT' ? -1 : idx),
    'canHandOver': forStaff && (idx == 3) && o.status != 'DISPUTED',
    if (forStaff) 'pickupLocked': o.wrongCodes >= 5,
    'items': [
      for (final i in o.items) {'name': i['name'], 'quantity': i['quantity']},
    ],
    if (o.isDelivery && addr != null) 'deliveryAddress': addr.toJson(),
    'currency': 'GHS',
    'amount': o.total.toStringAsFixed(2),
    'store': {'id': o.profileId, 'name': o.businessName},
    if (forStaff) 'customer': {'displayName': 'Pyrax'},
    if (!forStaff && open && o.paidAt != null) ...{
      'pickupCode': o.pickupCode ??= _newCode(o),
      'pickupQr': 'azaman-pickup:v1:${o.id}:${o.pickupCode}',
      'pickupLocked': o.wrongCodes >= 5,
    },
    'createdAt': o.createdAt.toUtc().toIso8601String(),
  };
}

DemoReply? shopHandler(DemoCall call) {
  final path = call.path;
  final shop = DemoShopState.current;
  final orders = DemoOrders.current;

  if (path == '/me/addresses') {
    if (call.method == 'GET') {
      return DemoReply.ok({
        'success': true,
        'addresses': [for (final a in shop.addresses) a.toJson()],
      });
    }
    if (call.method == 'POST') {
      final line1 = '${call.body['line1'] ?? ''}'.trim();
      if (line1.isEmpty) {
        return _err(400, 'Enter the street or house.', 'ADDRESS_REQUIRED');
      }
      if (shop.addresses.length >= 5) {
        return _err(
          409,
          'You can keep five addresses. Remove one first.',
          'ADDRESS_LIMIT',
        );
      }
      String? t(String k) {
        final v = '${call.body[k] ?? ''}'.trim();
        return v.isEmpty ? null : v;
      }

      final a = DemoAddress(
        id: shop.nextId(),
        line1: line1,
        label: t('label'),
        area: t('area'),
        city: t('city'),
        landmark: t('landmark'),
        phone: t('phone'),
        isDefault: shop.addresses.isEmpty || call.body['isDefault'] == true,
      );
      if (a.isDefault) {
        for (final x in shop.addresses) {
          x.isDefault = false;
        }
      }
      shop.addresses.add(a);
      return DemoReply.created({'success': true, 'address': a.toJson()});
    }
  }

  final addr = RegExp(r'^/me/addresses/([^/]+)$').firstMatch(path);
  if (addr != null && call.method == 'DELETE') {
    final a = shop.address(Uri.decodeComponent(addr.group(1)!));
    if (a == null) {
      return _err(404, 'That address is not saved.', 'ADDRESS_NOT_FOUND');
    }
    shop.addresses.remove(a);
    if (a.isDefault && shop.addresses.isNotEmpty) {
      shop.addresses.first.isDefault = true;
    }
    return const DemoReply.ok({'success': true});
  }

  final options = RegExp(
    r'^/storefront/([^/]+)/fulfilment-options$',
  ).firstMatch(path);
  if (options != null && call.method == 'GET') {
    final o = demoFulfilmentOptions(Uri.decodeComponent(options.group(1)!));
    return DemoReply.ok({
      'success': true,
      'options': {'pickup': o.pickup, 'delivery': o.delivery},
    });
  }

  final mine = RegExp(
    r'^/me/shop-orders/([^/]+)(?:/(pickup-code))?$',
  ).firstMatch(path);
  if (mine != null) {
    final o = orders.byId[Uri.decodeComponent(mine.group(1)!)];
    if (o == null) {
      return _err(404, 'We could not find that order.', 'ORDER_NOT_FOUND');
    }
    if (call.method == 'GET' && mine.group(2) == null) {
      return DemoReply.ok({
        'success': true,
        'order': _view(o, forStaff: false),
      });
    }
    if (call.method == 'POST' && mine.group(2) == 'pickup-code') {
      if (o.shopStageIndex >= 4) {
        return _err(
          409,
          'This order was already handed over.',
          'ALREADY_HANDED_OVER',
        );
      }
      o.pickupCode = _newCode(o);
      o.wrongCodes = 0;
      return DemoReply.ok({
        'success': true,
        'order': _view(o, forStaff: false),
      });
    }
  }

  if (path == '/business-os/shop/orders' && call.method == 'GET') {
    final done = call.query['view'] == 'done';
    final list = [
      for (final o in orders.newestFirst)
        if (o.status != 'AWAITING_PAYMENT' &&
            (o.fulfilment != null || o.profileId.startsWith('retail')) &&
            ((o.shopStageIndex >= 4) == done))
          _view(o, forStaff: true),
    ];
    return DemoReply.ok({'success': true, 'orders': list});
  }

  final stage = RegExp(
    r'^/business-os/shop/orders/([^/]+)/stage$',
  ).firstMatch(path);
  if (stage != null && call.method == 'POST') {
    final o = orders.byId[Uri.decodeComponent(stage.group(1)!)];
    if (o == null) {
      return _err(404, 'We could not find that order.', 'ORDER_NOT_FOUND');
    }
    final list = o.isDelivery ? kShopDeliverySteps : kShopPickupSteps;
    final want = list.indexOf('${call.body['stage']}');
    final idx = o.shopStageIndex;
    if (want != idx + 1 || want > 3 || o.status == 'DISPUTED') {
      return _err(409, 'This order just changed. Try again.', 'ORDER_CHANGED');
    }
    o.staffIdx = want;
    return DemoReply.ok({'success': true, 'order': _view(o, forStaff: true)});
  }

  final hand = RegExp(
    r'^/business-os/shop/orders(?:/([^/]+))?/handover$',
  ).firstMatch(path);
  if (hand != null && call.method == 'POST') {
    final text = '${call.body['code'] ?? ''}'.trim();
    var orderId = hand.group(1) == null
        ? null
        : Uri.decodeComponent(hand.group(1)!);
    var code = text;
    const prefix = 'azaman-pickup:v1:';
    if (text.startsWith(prefix)) {
      final cut = text.lastIndexOf(':');
      final named = text.substring(prefix.length, cut);
      if (orderId != null && orderId != named) {
        return _err(
          400,
          'That QR is for a different order.',
          'PICKUP_CODE_WRONG_ORDER',
        );
      }
      orderId = named;
      code = text.substring(cut + 1);
    }
    final o = orderId == null ? null : orders.byId[orderId];
    if (o == null) {
      return _err(404, 'We could not find that order.', 'ORDER_NOT_FOUND');
    }
    if (o.shopStageIndex >= 4) {
      return _err(
        409,
        'This order was already handed over.',
        'ALREADY_HANDED_OVER',
      );
    }
    if (o.shopStageIndex < 3) {
      return _err(409, 'This order is not ready yet.', 'ORDER_CHANGED');
    }
    if (o.wrongCodes >= 5) {
      return _err(
        423,
        'Too many wrong codes. Ask the customer to get a new code in the app.',
        'PICKUP_LOCKED',
      );
    }
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      return _err(
        400,
        'Enter the six-digit code or scan the customer’s QR.',
        'PICKUP_CODE_REQUIRED',
      );
    }
    if (code != (o.pickupCode ??= _newCode(o))) {
      o.wrongCodes += 1;
      if (o.wrongCodes >= 5) {
        return _err(
          423,
          'Too many wrong codes. Ask the customer to get a new code in the app.',
          'PICKUP_LOCKED',
        );
      }
      return _err(
        400,
        'That code does not match this order.',
        'PICKUP_CODE_MISMATCH',
      );
    }
    o.handedOver = true;
    o.wrongCodes = 0;
    return DemoReply.ok({'success': true, 'order': _view(o, forStaff: true)});
  }

  return null;
}
