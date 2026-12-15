// =============================================================================
// AZAMAN — DEMO: STORE REWARDS AND VOUCHERS
//
// The store-rewards contract (`/store-rewards/me/...`), with session state:
// progress per store, a vouchers wallet, one-time codes, applying a voucher to
// an order and taking it off again, the weekly draw and the member's choices.
//
// Nothing is shown as applied or used until this "server" has said so. A
// voucher applied to an order is held by that order; releasing it frees it.
// Orders that complete mark their voucher used (see [DemoRewards.redeemFor]).
// =============================================================================

import 'dart:math';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/loyalty_handlers.dart';
import 'package:azaman/demo/handlers/orders_handlers.dart';

class DemoVoucher {
  DemoVoucher({
    required this.id,
    required this.businessId,
    required this.businessName,
    required this.type,
    required this.title,
    required this.description,
    this.percentOff,
    this.amountOffCedi,
    this.minSpendCedi,
    this.itemName,
    required this.daysLeft,
  });

  final String id;
  final String businessId;
  final String businessName;
  final String type;
  final String title;
  final String description;
  final String? percentOff;
  final String? amountOffCedi;
  final String? minSpendCedi;
  final String? itemName;
  final int daysLeft;

  String status = 'AVAILABLE';
  String? appliedOrderId;
  DateTime grantedAt = DateTime.now().subtract(const Duration(days: 3));

  Map<String, dynamic> reward() => {
    'id': 'rw-$id',
    'type': type,
    'title': title,
    'description': description,
    if (percentOff != null) 'percentOff': percentOff,
    if (amountOffCedi != null) 'amountOffCedi': amountOffCedi,
    if (minSpendCedi != null) 'minSpendCedi': minSpendCedi,
    if (itemName != null) 'itemName': itemName,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'status': status,
    'businessProfileId': businessId,
    'businessName': businessName,
    'reward': reward(),
    'grantedAt': grantedAt.toUtc().toIso8601String(),
    'expiresAt': DateTime.now()
        .add(Duration(days: daysLeft))
        .toUtc()
        .toIso8601String(),
    'daysLeft': daysLeft,
    if (appliedOrderId != null) 'appliedOrderId': appliedOrderId,
    'inUse': appliedOrderId != null,
  };
}

class DemoRewards {
  DemoRewards() {
    vouchers.addAll([
      DemoVoucher(
        id: 'vch-1',
        businessId: 'BIZ-REST-001',
        businessName: "Chef Abby's",
        type: 'PERCENT_OFF',
        title: '10% off your next order',
        description: 'Ten percent off any order of GH₵50 or more.',
        percentOff: '10',
        minSpendCedi: '50.00',
        daysLeft: 21,
      ),
      DemoVoucher(
        id: 'vch-2',
        businessId: 'BIZ-REST-001',
        businessName: "Chef Abby's",
        type: 'FREE_ITEM',
        title: 'A free Sobolo',
        description: 'A cold Sobolo on us with any main.',
        itemName: 'Sobolo',
        daysLeft: 9,
      ),
      DemoVoucher(
        id: 'vch-3',
        businessId: 'BIZ-RETAIL-001',
        businessName: 'Mr. Price',
        type: 'AMOUNT_OFF',
        title: 'GH₵20 off',
        description: 'Twenty cedis off when you spend GH₵100 or more.',
        amountOffCedi: '20.00',
        minSpendCedi: '100.00',
        daysLeft: 30,
      ),
    ]);
  }

  static DemoRewards get current {
    final b = DemoState.instance.bucket('rewards');
    return (b['rewards'] ??= DemoRewards()) as DemoRewards;
  }

  final List<DemoVoucher> vouchers = <DemoVoucher>[];
  final Map<String, int> orderCounts = {'BIZ-REST-001': 3, 'BIZ-RETAIL-001': 1};
  bool nameInDraw = true;
  bool notify = true;
  final Random _random = Random();

  DemoVoucher? byId(String id) {
    for (final v in vouchers) {
      if (v.id == id) return v;
    }
    return null;
  }

  /// A completed order: its voucher is used up, and the store's order count
  /// moves on. One more order at 5 grants a thank-you voucher.
  void redeemFor(String orderId, String businessId) {
    for (final v in vouchers) {
      if (v.appliedOrderId == orderId) {
        v.status = 'REDEEMED';
        v.appliedOrderId = null;
      }
    }
    final n = (orderCounts[businessId] ?? 0) + 1;
    orderCounts[businessId] = n;
    DemoLoyalty.stamp(businessId);
    if (n == 5 && businessId == 'BIZ-REST-001') {
      vouchers.add(
        DemoVoucher(
          id: 'vch-${vouchers.length + 1}',
          businessId: businessId,
          businessName: "Chef Abby's",
          type: 'PERCENT_OFF',
          title: '15% off, thank you',
          description: 'Fifteen percent off, for being a regular.',
          percentOff: '15',
          daysLeft: 30,
        ),
      );
    }
  }

  String newCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    return List.generate(8, (_) => chars[_random.nextInt(chars.length)]).join();
  }
}

String _cedi(double v) => v.toStringAsFixed(2);

/// What the demo knows of an order's total in cedi: the orders the session has
/// placed, otherwise a believable basket.
double demoOrderTotalCedi(String orderId) => demoOrderTotal(orderId) ?? 120.00;

Map<String, dynamic> _store(String id, String name, DemoRewards r) {
  final count = r.orderCounts[id] ?? 0;
  final available = r.vouchers
      .where((v) => v.businessId == id && v.status == 'AVAILABLE')
      .length;
  const target = 5;
  return {
    'businessProfileId': id,
    'businessName': name,
    'programState': 'ACTIVE',
    'orderCount': count,
    'lastOrderAt': DateTime.now()
        .subtract(const Duration(days: 4))
        .toUtc()
        .toIso8601String(),
    'vouchersAvailable': available,
    'rules': [
      {
        'ruleId': '$id-5th',
        'kind': 'ORDER_COUNT',
        'repeatable': false,
        'reward': {
          'id': '$id-rw-5th',
          'title': '15% off, thank you',
          'type': 'PERCENT_OFF',
          'validDays': 30,
        },
        'progress': {
          'unit': 'orders',
          'current': count.clamp(0, target),
          'target': target,
          'remaining': (target - count).clamp(0, target),
        },
      },
      {
        'ruleId': '$id-streak',
        'kind': 'STREAK',
        'repeatable': true,
        'reward': {
          'id': '$id-rw-streak',
          'title': 'A free treat',
          'type': 'FREE_ITEM',
          'validDays': 14,
        },
        'progress': {
          'unit': 'weeks',
          'current': 2,
          'target': 4,
          'remaining': 2,
          'streak': {'current': 2, 'longest': 3},
        },
      },
    ],
  };
}

DemoReply? rewardsHandler(DemoCall call) {
  final path = call.path;
  const base = '/store-rewards/me';
  if (!path.startsWith(base)) return null;
  final r = DemoRewards.current;
  final rest = path.substring(base.length);

  if (call.method == 'GET' && rest == '/stores') {
    return DemoReply.ok({
      'success': true,
      'stores': [
        _store('BIZ-REST-001', "Chef Abby's", r),
        _store('BIZ-RETAIL-001', 'Mr. Price', r),
        _store('BIZ-REST-002', "Mama Titi's Kitchen", r),
      ],
    });
  }
  if (call.method == 'GET' && rest == '/grants') {
    return DemoReply.ok({
      'success': true,
      'grants': [for (final v in r.vouchers) v.toJson()],
    });
  }
  if (call.method == 'GET' && rest == '/preferences') {
    return DemoReply.ok({
      'success': true,
      'preferences': {'nameInDraw': r.nameInDraw, 'notify': r.notify},
    });
  }
  if (call.method == 'PUT' && rest == '/preferences') {
    final v = call.body['nameInDraw'];
    if (v is bool) r.nameInDraw = v;
    return DemoReply.ok({
      'success': true,
      'preferences': {'nameInDraw': r.nameInDraw, 'notify': r.notify},
    });
  }
  final draw = RegExp(r'^/stores/([^/]+)/draw$').firstMatch(rest);
  if (call.method == 'GET' && draw != null) {
    final now = DateTime.now();
    return DemoReply.ok({
      'success': true,
      'draw': {
        'drawActive': true,
        'weekKey': '${now.year}-W${((now.dayOfYear - 1) ~/ 7) + 1}',
        'closesAt': now.add(const Duration(days: 3)).toUtc().toIso8601String(),
        'myEntries': (r.orderCounts[Uri.decodeComponent(draw.group(1)!)] ?? 0)
            .clamp(0, 9),
        'lastDraw': {
          'weekKey': '${now.year}-W${((now.dayOfYear - 1) ~/ 7)}',
          'status': 'DRAWN',
          'youWon': false,
          'winnersDrawn': 2,
          'namedWinners': ['Efua A.', 'Kojo M.'],
        },
      },
    });
  }

  final grant = RegExp(
    r'^/grants/([^/]+)/(code|quote|apply)$',
  ).firstMatch(rest);
  if (grant == null) return null;
  final v = r.byId(Uri.decodeComponent(grant.group(1)!));
  if (v == null) {
    return DemoReply.error(
      404,
      'That voucher could not be found.',
      code: 'GRANT_NOT_FOUND',
    );
  }
  final action = grant.group(2);

  if (call.method == 'POST' && action == 'code') {
    if (v.status != 'AVAILABLE') {
      return DemoReply.error(
        409,
        'This voucher is not available.',
        code: 'GRANT_NOT_AVAILABLE',
      );
    }
    return DemoReply.ok({
      'success': true,
      'grantId': v.id,
      'code': r.newCode(),
      'codeExpiresAt': DateTime.now()
          .add(const Duration(minutes: 5))
          .toUtc()
          .toIso8601String(),
    });
  }

  if (call.method == 'GET' && action == 'quote') {
    final orderId = call.query['orderId'] ?? '';
    final total = demoOrderBase(orderId) ?? demoOrderTotalCedi(orderId);
    final min = double.tryParse(v.minSpendCedi ?? '') ?? 0;
    final applicable = v.status == 'AVAILABLE' && total >= min;
    final discount = _discount(v, total);
    return DemoReply.ok({
      'success': true,
      'quote': {
        'grantId': v.id,
        'orderId': orderId,
        'applicable': applicable,
        if (!applicable)
          'reason': v.status != 'AVAILABLE'
              ? 'This voucher is not available.'
              : 'Spend GH₵${_cedi(min)} or more to use this voucher.',
        'applied': v.appliedOrderId == orderId,
        'orderTotalCedi': _cedi(total),
        'discountCedi': _cedi(applicable ? discount : 0),
        'totalAfterCedi': _cedi(applicable ? total - discount : total),
        if (v.minSpendCedi != null) 'minSpendCedi': v.minSpendCedi,
        'reward': v.reward(),
      },
    });
  }

  if (call.method == 'POST' && action == 'apply') {
    final orderId = '${call.body['orderId'] ?? ''}';
    final total = demoOrderBase(orderId) ?? demoOrderTotalCedi(orderId);
    final min = double.tryParse(v.minSpendCedi ?? '') ?? 0;
    final replay = v.appliedOrderId == orderId;
    if (!replay && (v.status != 'AVAILABLE' || v.appliedOrderId != null)) {
      return DemoReply.error(
        409,
        'This voucher is already in use.',
        code: 'GRANT_NOT_AVAILABLE',
      );
    }
    if (total < min) {
      return DemoReply.error(
        422,
        'Spend GH₵${_cedi(min)} or more to use this voucher.',
        code: 'MIN_SPEND_NOT_MET',
      );
    }
    v.appliedOrderId = orderId;
    final discount = _discount(v, demoOrderBase(orderId) ?? total);
    demoSetOrderDiscount(orderId, discount);
    return DemoReply.ok({
      'success': true,
      'applied': {
        'applied': true,
        'grantId': v.id,
        'orderId': orderId,
        'replayed': replay,
        'discountCedi': _cedi(discount),
        'orderTotalBeforeCedi': _cedi(total),
        'orderTotalCedi': _cedi(total - discount),
        'escrowFeeCedi': _cedi((total - discount) * 0.01),
        'status': 'APPLIED',
        'reward': v.reward(),
      },
    });
  }

  if (call.method == 'DELETE' && action == 'apply') {
    final orderId = v.appliedOrderId;
    if (orderId == null) {
      return DemoReply.error(
        409,
        'This voucher is not on an order.',
        code: 'GRANT_NOT_APPLIED',
      );
    }
    v.appliedOrderId = null;
    demoSetOrderDiscount(orderId, 0);
    final total = demoOrderBase(orderId) ?? demoOrderTotalCedi(orderId);
    return DemoReply.ok({
      'success': true,
      'released': {
        'applied': false,
        'grantId': v.id,
        'orderId': orderId,
        'orderTotalCedi': _cedi(total),
        'escrowFeeCedi': _cedi(total * 0.01),
      },
    });
  }
  return null;
}

double _discount(DemoVoucher v, double total) {
  final pct = double.tryParse(v.percentOff ?? '');
  if (pct != null) return double.parse((total * pct / 100).toStringAsFixed(2));
  final off = double.tryParse(v.amountOffCedi ?? '');
  if (off != null) return off > total ? total : off;
  // A free item: the demo prices the item at GH₵ 12.
  return total < 12 ? total : 12;
}

extension on DateTime {
  int get dayOfYear => difference(DateTime(year)).inDays + 1;
}
