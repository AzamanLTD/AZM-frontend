// A server and a live line for the customer's side of a till.

import 'dart:async';

import 'package:azaman/services/socket_service.dart';

import 'business_page_harness.dart';

class TillSocket implements SocketService {
  final _basket = <void Function(Map<String, dynamic>)>{};
  final _receipt = <void Function(Map<String, dynamic>)>{};
  final _up = StreamController<void>.broadcast();
  final _down = StreamController<void>.broadcast();

  @override
  bool isConnected = true;
  @override
  Stream<void> get connections => _up.stream;
  @override
  Stream<void> get losses => _down.stream;
  @override
  void onTillBasketChanged(void Function(Map<String, dynamic>) cb) =>
      _basket.add(cb);
  @override
  void removeTillBasketListener(void Function(Map<String, dynamic>) cb) =>
      _basket.remove(cb);
  @override
  void onTillReceiptChanged(void Function(Map<String, dynamic>) cb) =>
      _receipt.add(cb);
  @override
  void removeTillReceiptListener(void Function(Map<String, dynamic>) cb) =>
      _receipt.remove(cb);

  void basket(Json said) {
    for (final cb in _basket.toList()) {
      cb({'basket': said});
    }
  }

  void drop() {
    isConnected = false;
    _down.add(null);
  }

  void back() {
    isConnected = true;
    _up.add(null);
  }

  void close() {
    _up.close();
    _down.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TillPhoneServer extends BusinessServer {
  @override
  String get kind => 'RETAIL';

  String status = 'LIVE';
  String? closedBy;
  int revision = 0;
  List<(String, int, String)> lines = const [];
  List<(String, int)> off = const [];
  String? total;

  String receiptStatus = 'PAID';
  bool testing = false;
  bool kept = true;

  /// The sale went through while they were pressing.
  bool paidMeanwhile = false;

  /// Nothing can be reached.
  bool away = false;

  /// A basket is open, for whoever asks what is happening now.
  bool openNow = false;
  bool codes = true;
  List<Json> receipts = const [];

  /// What was last looked for among the receipts.
  String? asked;

  Json get shop => {
    'id': 'b1',
    'name': "Ama's Shop",
    'logoUrl': null,
    'category': 'RETAIL',
    if (testing) 'isTesting': true,
  };

  Json basket({int? revision}) => {
    'id': 'k1',
    'status': status,
    'closedBy': closedBy,
    'revision': revision ?? this.revision,
    'connectedBy': 'CODE',
    'shop': shop,
    'branch': 'Osu',
    'lines': [
      if (status != 'ASKING')
        for (final (name, n, sum) in lines)
          {'name': name, 'quantity': n, 'lineTotal': sum},
    ],
    'takenOff': [
      for (final (name, n) in off) {'name': name, 'quantity': n},
    ],
    'taxLines': const <Json>[],
    'totalGhs': status == 'ASKING' ? null : total,
    'orderId': status == 'DONE' ? 's1' : null,
    'expiresAt': null,
  };

  Json receipt() => {
    'orderId': 's1',
    'number': 'AZM-20261225-000418206',
    'status': receiptStatus,
    'at': '2026-12-25T18:42:00.000',
    'shop': shop,
    'branch': {'label': 'Osu', 'address': 'Accra', 'phone': null},
    'currency': 'GHS',
    'lines': [
      {'name': 'Butter bread', 'quantity': 2, 'lineTotal': '36.00'},
      {'name': 'Fresh milk', 'quantity': 1, 'lineTotal': '24.50'},
    ],
    'taxLines': const <Json>[],
    'subtotal': '60.50',
    'total': '60.50',
    'cashGiven': '100.00',
    'change': '39.50',
    'takenBack': receiptStatus == 'PAID'
        ? null
        : {'at': '2026-12-25T18:50:00.000', 'amount': '60.50'},
    'url': 'https://azaman.tech/r/tok',
    'kept': kept,
  };

  static const Answer _out = (503, {'success': false, 'message': 'x'});

  @override
  Answer read(String path, Map<String, String> query) {
    if (away) return _out;
    if (path == '/me/till-receipts') asked = query['q'];
    return switch (path) {
      '/me/till-baskets' => (
        200,
        {
          'baskets': [if (openNow) basket()],
          'codes': codes,
        },
      ),
      '/me/till-baskets/k1' => (200, {'basket': basket()}),
      '/me/till-receipts' => (200, {'receipts': receipts, 'next': null}),
      '/me/till-receipts/s1' ||
      '/public/receipts/tok' => (200, {'receipt': receipt()}),
      _ => (404, {'success': false, 'message': 'Not there: $path'}),
    };
  }

  @override
  Answer act(String method, String path, Json body) {
    if (away) return _out;
    switch (path) {
      case '/me/shopping-code':
        return (200, {'code': '482067', 'qr': 'azaman://shop/${'a' * 32}'});
      case '/me/till-baskets/k1/yes':
        status = 'LIVE';
        return (200, {'basket': basket()});
      case '/me/till-baskets/k1/not-mine':
        if (paidMeanwhile) {
          status = 'DONE';
          return (
            409,
            {
              'success': false,
              'code': 'BASKET_DONE',
              'message': 'This was paid a moment ago.',
              'basket': basket(),
            },
          );
        }
        status = 'CLOSED';
        closedBy = 'CUSTOMER';
        return (200, {'basket': basket()});
      case '/me/till-receipts/keep':
        kept = true;
        return (200, {'receipt': receipt()});
    }
    return (200, {'success': true});
  }
}
