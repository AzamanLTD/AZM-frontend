// The customer's phone at the till: a code connects it, every change of the
// basket reaches it, the sale leaves the receipt on it, and nothing about it
// can stop a sale.

import 'dart:async';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart'
    show shopBranchesProvider;
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/shop/work_till_tab.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';
import '../support/shop_server.dart';
import '../support/unlock_test_support.dart';

class _Socket implements SocketService {
  final listeners = <void Function(Map<String, dynamic>)>{};
  final line = StreamController<void>.broadcast();

  @override
  Stream<void> get connections => line.stream;
  @override
  void onTillCustomerChanged(void Function(Map<String, dynamic>) cb) =>
      listeners.add(cb);
  @override
  void removeTillCustomerListener(void Function(Map<String, dynamic>) cb) =>
      listeners.remove(cb);

  void tell(Json basket) {
    for (final cb in listeners.toList()) {
      cb({'basket': basket});
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Shop extends ShopServer {
  _Shop() : super(rights: const ['orders.manage'], owner: false) {
    goods = [
      {'id': 'soap', 'name': 'Soap', 'priceGhs': '5.00', 'stockQty': 9},
    ];
  }

  @override
  Json get facts => const {'id': 'b1', 'bizId': 'BIZ-1'};

  String status = 'LIVE';
  String? closedBy;
  String? connectedBy;
  String? locationId;
  int revision = 0;
  bool kept = true;
  bool accessLost = false;
  VoidCallback? beforeReceipt;

  /// What the till's door answers beside the money side of it.
  Json door = const {
    'available': true,
    'currency': 'GHS',
    'methods': ['CASH'],
  };

  Json basket([Json more = const {}]) => {
    'id': 'k1',
    'status': status,
    'closedBy': closedBy,
    'revision': revision,
    'connectedBy': connectedBy,
    'locationId': locationId,
    'customer': status == 'LIVE' ? {'name': 'Ama', 'pictureUrl': null} : null,
    ...more,
  };

  Iterable<Said> get changes => said.where((s) => s.method == 'PUT');

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/pos/live/k1') {
      reads.add(path);
      if (accessLost) return (403, {'message': 'Access changed'});
      return (200, {'basket': basket()});
    }
    if (path == '/pos/settlement') {
      return (200, {'success': true, 'taxRules': const <Json>[], ...door});
    }
    if (path == '/pos/orders/s1/receipt') {
      return (
        200,
        {
          'receipt': {'url': 'https://azaman.tech/r/abc', 'kept': kept},
        },
      );
    }
    return super.read(path, query);
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/pos/live') return (201, {'basket': basket()});
    if (path == '/pos/live/k1' && method == 'PUT') {
      revision = body['change'] as int;
      return (200, {'basket': basket(), 'stale': false});
    }
    if (path == '/pos/live/k1/let-go') {
      status = 'CLOSED';
      closedBy = 'SHOP';
      return (200, {'basket': basket()});
    }
    if (path == '/pos/order') {
      beforeReceipt?.call();
      return (
        200,
        {
          'success': true,
          'order': {'id': 's1', 'orderRef': 'POS-1', 'status': 'COMPLETED'},
          'currency': 'GHS',
          'computedGrand': '5.00',
          'change': '0.00',
          'receipt': {'url': 'https://azaman.tech/r/abc', 'kept': kept},
        },
      );
    }
    return super.act(method, path, body);
  }
}

Future<_Socket> _show(
  WidgetTester tester,
  _Shop server, {
  String? scans,
  double text = 1,
  Size size = const Size(390, 1500),
}) async {
  final socket = _Socket();
  addTearDown(socket.line.close);
  await showPage(
    tester,
    server,
    Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: WorkTillTab(
          tone: WorkTone.of(null),
          bizId: 'BIZ-1',
          workplaceId: 'b1',
          scanner: (_) async => scans,
        ),
      ),
    ),
    text: text,
    size: size,
    more: [
      ...unlockedBy(FakePhone(answer: true)),
      socketServiceProvider.overrideWithValue(socket),
    ],
  );
  await settle(tester);
  return socket;
}

Future<void> _connectByCode(
  WidgetTester tester, [
  String code = '482913',
]) async {
  await tapKey(tester, 'customer-phone');
  await typeIn(tester, 'customer-code', code);
  await tapKey(tester, 'customer-code-connect');
}

Future<void> _pay(WidgetTester tester) async {
  await tapKey(tester, 'till-charge');
  await tapKey(tester, 'tender-cash');
  await tapKey(tester, 'cash-chip-Exact');
  await tapKey(tester, 'cash-confirm');
}

/// The page goes, so no timer of the basket is left.
Future<void> _leave(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

void main() {
  testWidgets(
    'a phone leaving after tender opens cannot silently become a walk-in sale',
    (tester) async {
      final server = _Shop()..connectedBy = 'CODE';
      final socket = await _show(tester, server);
      await _connectByCode(tester);
      await tapKey(tester, 'till-tile-soap');
      await tapKey(tester, 'till-charge');
      await tapKey(tester, 'tender-cash');
      await tapKey(tester, 'cash-chip-Exact');
      socket.tell(server.basket({'status': 'CLOSED', 'closedBy': 'CUSTOMER'}));
      await settle(tester);
      await tapKey(tester, 'cash-confirm');
      expect(server.said.where((s) => s.path == '/pos/order'), isEmpty);
      expect(find.textContaining('The till changed'), findsOneWidget);
      await _leave(tester);
    },
  );

  for (final end in ['CLOSED', 'DONE']) {
    testWidgets('linked cash sale receives $end before the receipt arrives', (
      tester,
    ) async {
      final server = _Shop()..connectedBy = 'CODE';
      final socket = await _show(tester, server);
      await _connectByCode(tester);
      await tapKey(tester, 'till-tile-soap');
      server.beforeReceipt = () => socket.tell(server.basket({'status': end}));
      await _pay(tester);
      expect(
        server.said
            .singleWhere((s) => s.path == '/pos/order')
            .body['liveBasketId'],
        'k1',
      );
      expect(
        byKey('intent-paid'),
        end == 'DONE' ? findsOneWidget : findsNothing,
      );
      if (end == 'CLOSED') {
        expect(find.textContaining('Check the original sale'), findsOneWidget);
      }
      await _leave(tester);
    });
  }

  for (final correct in [true, false]) {
    testWidgets(
      'a six digit phone must agree with the scoped branch (match $correct)',
      (tester) async {
        final server = _Shop()
          ..branches = twoBranches
          ..connectedBy = 'CODE'
          ..locationId = correct ? 'tema' : 'osu';
        server.door = {
          ...server.door,
          'branches': [twoBranches.last],
          'branchRequired': true,
        };
        await _show(tester, server);
        await tapKey(tester, 'till-branch-tema');
        await _connectByCode(tester);
        expect(server.said.first.body, {
          'code': '482913',
          'locationId': 'tema',
        });
        if (correct) {
          expect(find.text('Ama'), findsOneWidget);
        } else {
          expect(server.said.last.path, '/pos/live/k1/let-go');
          expect(server.changes, isEmpty);
          expect(find.text('Ama'), findsNothing);
        }
        await _leave(tester);
      },
    );
  }
  testWidgets('four digits ask only at the chosen branch and keep zeroes', (
    tester,
  ) async {
    final server = _Shop()
      ..branches = twoBranches
      ..status = 'ASKING'
      ..connectedBy = 'PRESENCE'
      ..locationId = 'tema';
    final socket = await _show(tester, server);
    expect(byKey('customer-phone'), findsNothing);
    await tapKey(tester, 'till-branch-tema');
    await tapKey(tester, 'till-tile-soap');
    await _connectByCode(tester, '0007');
    expect(server.said.first.path, '/pos/live');
    expect(server.said.first.body, {'code': '0007', 'locationId': 'tema'});
    expect(find.text('Asking their phone'), findsOneWidget);
    expect(find.text('Ama'), findsNothing);
    expect(find.text('Sees this on their phone'), findsNothing);
    server.status = 'LIVE';
    socket.tell(server.basket());
    await settle(tester);
    expect(find.text('Ama'), findsOneWidget);
    await tapKey(tester, 'till-plus-soap');
    expect(server.changes.last.body['items'], [
      {'productId': 'soap', 'qty': 2},
    ]);
    await tapKey(tester, 'till-branch');
    expect(server.said.last.path, '/pos/live/k1/let-go');
    await tapKey(tester, 'till-branch-osu');
    final changes = server.changes.length;
    socket.tell(server.basket({'status': 'LIVE'}));
    await tapKey(tester, 'till-tile-soap');
    expect(server.changes, hasLength(changes));
    expect(find.text('Show it on their phone'), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('the only active branch is pinned on both the ask and sale', (
    tester,
  ) async {
    final server = _Shop()
      ..branches = [twoBranches.first]
      ..status = 'ASKING'
      ..connectedBy = 'PRESENCE'
      ..locationId = 'osu';
    final socket = await _show(tester, server);
    await tapKey(tester, 'till-tile-soap');
    await _connectByCode(tester, '0007');
    expect(server.said.first.body, {'code': '0007', 'locationId': 'osu'});
    server.status = 'LIVE';
    socket.tell(server.basket());
    await settle(tester);
    await _pay(tester);
    final order = server.said.singleWhere((r) => r.path == '/pos/order');
    expect(order.body['locationId'], 'osu');
    expect(order.body['liveBasketId'], 'k1');
    await _leave(tester);
  });

  testWidgets('without a branch only the full number or shopping code works', (
    tester,
  ) async {
    final server = _Shop()..status = 'ASKING';
    await _show(tester, server);
    await _connectByCode(tester, '0007');
    expect(server.said, isEmpty);
    expect(find.textContaining('confirmed branch'), findsOneWidget);
    await typeIn(tester, 'customer-code', 'AZM-000000007');
    await tapKey(tester, 'customer-code-connect');
    expect(server.said.first.body, {'code': 'AZM-000000007'});
    expect(find.text('Asking their phone'), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('a missing or ambiguous match offers the same private fallback', (
    tester,
  ) async {
    final server = _Shop()..branches = [twoBranches.first];
    await _show(tester, server);
    server.refuse = (409, 'NEARBY_UNAVAILABLE', 'Two matching customers');
    await _connectByCode(tester, '0007');
    expect(find.textContaining('matching customers'), findsNothing);
    expect(find.textContaining('Ask for their six-digit'), findsOneWidget);
    expect(server.changes, isEmpty);
    await typeIn(tester, 'customer-code', '482913');
    await tapKey(tester, 'customer-code-connect');
    expect(server.said[1].body, {'code': '482913'});
    expect(find.text('Ama'), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('an open code page cannot follow the till to another outlet', (
    tester,
  ) async {
    final server = _Shop()..branches = [twoBranches.first];
    await _show(tester, server);
    await tapKey(tester, 'customer-phone');
    await typeIn(tester, 'customer-code', '0007');
    final scope = ProviderScope.containerOf(
      tester.element(byKey('customer-code')),
      listen: false,
    );
    server.branches = [twoBranches.last];
    scope.invalidate(shopBranchesProvider('b1'));
    await settle(tester);
    await tapKey(tester, 'customer-code-connect');
    expect(server.said, isEmpty);
    expect(find.textContaining('The till changed'), findsOneWidget);
    await _leave(tester);
  });

  for (final mismatch in ['branch', 'method', 'consent']) {
    testWidgets('the wrong $mismatch cannot attach a four-digit basket', (
      tester,
    ) async {
      final server = _Shop()
        ..branches = [twoBranches.first]
        ..status = mismatch == 'consent' ? 'LIVE' : 'ASKING'
        ..connectedBy = mismatch == 'method' ? 'CODE' : 'PRESENCE'
        ..locationId = mismatch == 'branch' ? 'tema' : 'osu';
      await _show(tester, server);
      await _connectByCode(tester, '0007');
      expect(server.said.last.path, '/pos/live/k1/let-go');
      expect(server.changes, isEmpty);
      expect(byKey('customer-code-error'), findsOneWidget);
      expect(find.text('Ama'), findsNothing);
      await _leave(tester);
    });
  }

  testWidgets('the typed code connects them and the sale leaves the receipt', (
    tester,
  ) async {
    final server = _Shop();
    await _show(tester, server);
    await tapKey(tester, 'till-tile-soap');
    expect(server.changes, isEmpty, reason: 'nobody is watching');
    await _connectByCode(tester);
    expect(server.said.first.body, {'code': '482913'});
    expect(find.text('Ama'), findsOneWidget);
    expect(find.text('Sees this on their phone'), findsOneWidget);
    expect(server.changes.single.body, {
      'items': [
        {'productId': 'soap', 'qty': 1},
      ],
      'change': 1,
    });

    await tapKey(tester, 'till-plus-soap');
    expect(server.changes.last.body['items'], [
      {'productId': 'soap', 'qty': 2},
    ]);
    expect(server.changes.last.body['change'], 2);
    await tapKey(tester, 'till-minus-soap');

    await _pay(tester);
    final sale = server.said.lastWhere((s) => s.path == '/pos/order');
    expect(sale.body['liveBasketId'], 'k1');
    expect(find.text('The receipt is on Ama’s phone.'), findsOneWidget);
    expect(byKey('receipt-qr'), findsNothing);
    final before = server.said.length;
    await tapKey(tester, 'receipt-new');
    expect(find.text('Show it on their phone'), findsOneWidget);
    expect(
      server.said,
      hasLength(before),
      reason: 'a sold basket is not let go',
    );
    await _leave(tester);
  });

  testWidgets('a scan at the till knows a phone from a product', (
    tester,
  ) async {
    final server = _Shop();
    await _show(tester, server, scans: 'azaman://shop/token');
    await tapKey(tester, 'till-scan');
    expect(server.said.first.path, '/pos/live');
    expect(server.said.first.body['code'], 'azaman://shop/token');
    expect(find.text('Ama'), findsOneWidget);
    await _leave(tester);
    expect(server.said.last.path, '/pos/live/k1/let-go');
  });

  testWidgets('a refused code is said on the page, and can be tried again', (
    tester,
  ) async {
    final server = _Shop();
    await _show(tester, server);
    server.refuse = (404, 'CODE_NOT_FOUND', 'This code does not work.');
    await _connectByCode(tester);
    expect(find.text('This code does not work.'), findsOneWidget);
    await tapKey(tester, 'customer-code-connect');
    expect(find.text('Ama'), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('they are asked by number, and say yes or "Not mine"', (
    tester,
  ) async {
    final server = _Shop()..status = 'ASKING';
    final socket = await _show(tester, server);
    await _connectByCode(tester);
    expect(find.text('Asking their phone'), findsOneWidget);
    server.status = 'LIVE';
    socket.tell(server.basket());
    await settle(tester);
    expect(find.text('Ama'), findsOneWidget);
    // An older word than the one held changes nothing.
    socket.tell(server.basket({'status': 'ASKING'}));
    await settle(tester);
    expect(find.text('Ama'), findsOneWidget);

    socket.tell(server.basket({'status': 'CLOSED', 'closedBy': 'CUSTOMER'}));
    await settle(tester);
    expect(
      find.text('Ama took this basket off their phone. Carry on as usual.'),
      findsOneWidget,
    );
    await tapKey(tester, 'customer-gone');
    expect(byKey('customer-gone'), findsNothing);
    await _leave(tester);
  });

  for (final cause in ['access', 'customer', 'branch']) {
    testWidgets(
      'reconnect checks the current basket before retry after a change of $cause',
      (tester) async {
        final server = _Shop()..connectedBy = 'CODE';
        final socket = await _show(tester, server);
        await _connectByCode(tester);
        server.refuse = (503, 'BUSY', 'We are resting.');
        await tester.tap(byKey('till-tile-soap'));
        await tester.pump(const Duration(milliseconds: 200));
        final sent = server.changes.length;
        expect(sent, 2);
        if (cause == 'access') server.accessLost = true;
        if (cause == 'customer') server.status = 'CLOSED';
        if (cause == 'branch') server.locationId = 'another-outlet';
        socket.line.add(null);
        await settle(tester);
        await tester.pump(const Duration(seconds: 3));
        expect(server.reads, contains('/pos/live/k1'));
        expect(server.changes, hasLength(sent));
        expect(find.text('Ama'), findsNothing);
        await _leave(tester);
      },
    );
  }

  testWidgets(
    'a refused live edit stops later edits from reaching the old phone',
    (tester) async {
      final server = _Shop();
      final socket = await _show(tester, server);
      await _connectByCode(tester);
      server.refuse = (403, 'FORBIDDEN', 'Access changed.');
      await tapKey(tester, 'till-tile-soap');
      final sent = server.changes.length;
      expect(find.text('Ama'), findsNothing);
      await tapKey(tester, 'till-tile-soap');
      socket.line.add(null);
      await settle(tester);
      expect(server.changes, hasLength(sent));
      await _leave(tester);
    },
  );

  testWidgets('a change that did not arrive is said, then sent again', (
    tester,
  ) async {
    final server = _Shop();
    await _show(tester, server);
    await _connectByCode(tester);
    server.refuse = (503, 'BUSY', 'We are resting.');
    await tester.tap(byKey('till-tile-soap'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.text('The last change has not reached their phone yet.'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    expect(find.text('Sees this on their phone'), findsOneWidget);
    expect(server.changes.last.body['items'], hasLength(1));
    await _leave(tester);
  });

  testWidgets('the basket closed meanwhile, and the sale goes on', (
    tester,
  ) async {
    final server = _Shop()..kept = false;
    await _show(tester, server);
    await _connectByCode(tester);
    server
      ..status = 'CLOSED'
      ..closedBy = 'TIME'
      ..refuse = (409, 'BASKET_CLOSED', 'They are not on it any more.');
    await tapKey(tester, 'till-tile-soap');
    expect(byKey('customer-gone'), findsOneWidget);
    await _pay(tester);
    final sale = server.said.lastWhere((s) => s.path == '/pos/order');
    expect(sale.body.containsKey('liveBasketId'), isFalse);
    expect(byKey('receipt-qr'), findsOneWidget);
    await _leave(tester);
  });

  testWidgets('after the line was down the basket is read again', (
    tester,
  ) async {
    final server = _Shop()..status = 'ASKING';
    final socket = await _show(tester, server);
    await _connectByCode(tester);
    server.status = 'LIVE';
    socket.line.add(null);
    await settle(tester);
    expect(find.text('Ama'), findsOneWidget);
    await _leave(tester);
    expect(socket.listeners, isEmpty);
  });

  testWidgets('it fits a small phone with large text', (tester) async {
    final server = _Shop();
    await _show(tester, server, text: 1.6, size: const Size(320, 700));
    await tapKey(tester, 'customer-phone');
    await typeIn(tester, 'customer-code', '482913');
    await tapKey(tester, 'customer-code-connect');
    await tapKey(tester, 'till-tile-soap');
    expect(tester.takeException(), isNull);
    await _leave(tester);
  });

  testWidgets('a testing business is told so before anything is rung up', (
    tester,
  ) async {
    final server = _Shop();
    server.door = {...server.door, 'testing': true};
    await _show(tester, server);
    expect(byKey('till-testing'), findsOne);
    expect(byKey('till-closed'), findsNothing);
  });

  testWidgets('a till that is not open says so and asks for no phone', (
    tester,
  ) async {
    await _show(tester, _Shop()..door = const {'available': false});
    expect(byKey('till-closed'), findsOne);
    expect(byKey('customer-phone'), findsNothing);
  });

  testWidgets('an open till says nothing about it', (tester) async {
    await _show(tester, _Shop());
    expect(byKey('till-testing'), findsNothing);
    expect(byKey('till-closed'), findsNothing);
  });
}
