// A shop's server for tests: its orders, what customers say is wrong, its till
// and its branches. It answers with the order the test set.

import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'business_page_harness.dart';
import 'unlock_test_support.dart';

Json orderJson(String id, [Json more = const {}]) => {
  'id': id,
  'orderRef': 'ORD-$id',
  'status': 'AWAITING_PAYMENT',
  'payment': 'AT_STORE',
  'paymentState': 'NOT_PAID',
  'fulfilment': 'PICKUP',
  'stage': null,
  'steps': [
    {'stage': 'PLACED', 'done': true, 'at': '2026-12-25T10:00:00Z'},
    {'stage': 'ACCEPTED', 'done': false},
    {'stage': 'PACKED', 'done': false},
    {
      'stage': more['fulfilment'] == 'DELIVERY' ? 'OUT_FOR_DELIVERY' : 'READY',
      'done': false,
    },
    {'stage': 'HANDED_OVER', 'done': false},
  ],
  'nextStages': ['ACCEPTED'],
  'canStepBack': false,
  'canHandOver': true,
  'history': <Json>[],
  'branchNeeded': false,
  'customer': {'displayName': 'Ama Mensah'},
  'items': [
    {
      'id': 'i-$id',
      'productId': 'shirt',
      'name': 'Kente shirt',
      'quantity': 2,
      'options': [
        {'name': 'Size', 'value': 'M'},
      ],
    },
  ],
  'currency': 'GHS',
  'amount': '240.00',
  'createdAt': '2026-12-25T10:00:00Z',
  'problems': <Json>[],
  ...more,
};

Json problemJson(String id, [Json more = const {}]) => {
  'id': id,
  'what': 'DAMAGED',
  'wants': 'EXCHANGE',
  'status': 'OPEN',
  'note': 'A button is gone.',
  'createdAt': '2026-12-25T11:00:00Z',
  'lines': [
    {'itemId': 'i-a', 'name': 'Kente shirt', 'quantity': 1},
  ],
  ...more,
};

const twoBranches = [
  {'id': 'osu', 'label': 'Osu', 'address': 'Oxford Street'},
  {'id': 'tema', 'label': 'Tema', 'address': 'Community 1'},
];

class ShopServer extends BusinessServer {
  ShopServer({super.rights, super.owner, List<Json>? orders})
    : orders = orders ?? [orderJson('a')];

  @override
  String get kind => 'RETAIL';

  List<Json> orders;
  List<Json> done = [];
  List<Json> problems = [];
  List<Json> branches = [];
  List<Json> goods = [];
  List<Json> sales = [];

  /// What the next act answers instead of its order.
  Json? answer;
  bool down = false;
  final reads = <String>[];

  Json _find(String id) =>
      [...orders, ...done].firstWhere((o) => o['id'] == id);

  @override
  Answer read(String path, Map<String, String> query) {
    reads.add('$path ${query.values.join(' ')}'.trim());
    if (down) return (503, {'success': false, 'message': 'We are resting.'});
    if (path == '/shop/orders') {
      return (
        200,
        {'success': true, 'orders': query['view'] == 'done' ? done : orders},
      );
    }
    if (path == '/shop/problems') {
      return (200, {'success': true, 'problems': problems});
    }
    if (path.startsWith('/shop/orders/') ||
        path.startsWith('/me/shop-orders/')) {
      return (200, {'success': true, 'order': _find(path.split('/').last)});
    }
    if (path.endsWith('/fulfilment-options')) {
      return (
        200,
        {
          'success': true,
          'options': {'pickup': true, 'delivery': true},
          'askBranch': branches.length > 1,
          'branches': branches,
        },
      );
    }
    if (path == '/pos/products') {
      return (200, {'success': true, 'products': goods, 'hasMore': false});
    }
    if (path == '/pos/settlement') {
      return (
        200,
        {
          'success': true,
          'available': true,
          'currency': 'GHS',
          'methods': ['CASH'],
          'taxRules': <Json>[],
        },
      );
    }
    if (path == '/business/orders') {
      return (200, {'success': true, 'orders': sales, 'hasMore': false});
    }
    return (404, {'success': false, 'code': 'NOT_FOUND', 'message': 'No.'});
  }

  @override
  Answer act(String method, String path, Json body) {
    final more = answer;
    answer = null;
    final id =
        path.startsWith('/shop/orders/') || path.startsWith('/me/shop-orders/')
        ? path.split('/')[3]
        : null;
    return (
      200,
      {
        'success': true,
        'order': id == null || id == 'cancel' ? orders.first : _find(id),
        ...?more,
      },
    );
  }
}

/// The phone's lock answers for the person; [phone] counts how often.
List<Override> unlockedBy(FakePhone phone) => [
  phoneLockProvider.overrideWithValue(phone),
  appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
];
