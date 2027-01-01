// Live kitchen states on the customer's table bill: tab_kitchen_updated moves
// the lines in place, a line the bill does not hold refetches the tab, and
// the screen joins the tab room while it is open and shows a pill per line.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/dinein_tab_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/shared_bill/dine_in_kitchen_timeline.dart';

http.Response _json(int status, Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _line(String id, String name, String? state) => {
  'id': id,
  'name': name,
  'quantity': 1,
  'unitPriceGhs': '20.00',
  'lineTotalGhs': '20.00',
  'addedAt': '2026-12-07T12:00:00Z',
  'kitchenState': ?state,
};

Map<String, dynamic> _tab(List<Map<String, dynamic>> items) => {
  'tab': {
    'id': 't-1',
    'status': 'OPEN',
    'openedAt': '2026-12-07T11:50:00Z',
    'currency': 'GHS',
    'subtotalGhs': '40.00',
    'taxTotalGhs': '0.00',
    'tipGhs': '0.00',
    'grandTotalGhs': '40.00',
    'businessProfile': {
      'id': 'bp-1',
      'bizId': 'BIZ-1',
      'businessName': 'Chop Bar',
    },
    'items': items,
  },
};

/// A server whose tab lines the test can change between reads.
class _Server {
  List<Map<String, dynamic>> items;
  int gets = 0;
  Map<String, dynamic>? order;
  _Server(this.items);

  MockClient get client => MockClient((req) async {
    if (req.method == 'POST' &&
        req.url.path.endsWith('/tabs/t-1/customer-items')) {
      order = jsonDecode(req.body) as Map<String, dynamic>;
      return _json(201, {'item': items.first});
    }
    gets++;
    return _json(200, _tab(items));
  });
}

KitchenState? _stateOf(DineInTabNotifier n, String id) =>
    n.state.valueOrNull!.items.firstWhere((i) => i.id == id).kitchenState;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('only pending lines show the elapsed time since addition', () {
    final item = DineInTabItem.fromJson(
      _line('a', 'Jollof', 'SENT'),
      ghs: true,
    );
    final now = item.addedAt.add(const Duration(minutes: 12));
    expect(addedAgeLabel(item, now), 'Added 12 min ago');
    expect(addedAgeLabel(item, item.addedAt), 'Added just now');
    expect(
      addedAgeLabel(item, item.addedAt.subtract(const Duration(seconds: 1))),
      isNull,
    );
    for (final state in [
      KitchenState.ready,
      KitchenState.served,
      KitchenState.unavailable,
      null,
    ]) {
      expect(addedAgeLabel(item.withKitchenState(state), now), isNull);
    }
  });
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    SocketService.instance.disconnect();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });
  tearDown(() {
    SocketService.instance.disconnect();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, null);
  });

  group('DineInTabNotifier live kitchen states', () {
    late _Server server;
    late DineInTabNotifier n;
    final socket = SocketService.instance;

    setUp(() async {
      server = _Server([
        _line('i-1', 'Jollof', 'AWAITING_CONFIRMATION'),
        _line('i-2', 'Kelewele', null),
      ]);
      n = DineInTabNotifier(ApiClient(client: server.client), socket, 't-1');
      await n.loadTab('t-1');
    });
    tearDown(() => n.dispose());
    test(
      'guided kitchen writes carry the visit and ordinary orders omit it',
      () async {
        expect(
          await n.addItem(
            't-1',
            productId: 'rice',
            presenceSessionId: 'visit-1',
          ),
          isNotNull,
        );
        expect(server.order?['presenceSessionId'], 'visit-1');
        expect(await n.addItem('t-1', productId: 'drink'), isNotNull);
        expect(server.order, isNot(contains('presenceSessionId')));
      },
    );

    test('tab_kitchen_updated moves the lines in place, no refetch', () {
      expect(_stateOf(n, 'i-1'), KitchenState.awaitingConfirmation);
      expect(_stateOf(n, 'i-2'), isNull);
      final before = server.gets;

      socket.dispatchTestEvent('tab_kitchen_updated', {
        'tabId': 't-1',
        'lines': [
          {'tabItemId': 'i-1', 'kitchenState': 'PREPARING'},
          {'tabItemId': 'i-2', 'kitchenState': 'HELD'},
        ],
      });

      expect(_stateOf(n, 'i-1'), KitchenState.preparing);
      expect(_stateOf(n, 'i-2'), KitchenState.held);
      expect(server.gets, before);
    });

    test('another tab\'s update is ignored', () {
      socket.dispatchTestEvent('tab_kitchen_updated', {
        'tabId': 't-2',
        'lines': [
          {'tabItemId': 'i-1', 'kitchenState': 'READY'},
        ],
      });
      expect(_stateOf(n, 'i-1'), KitchenState.awaitingConfirmation);
    });

    test('a line the bill does not hold refetches the tab', () async {
      server.items = [...server.items, _line('i-3', 'Tilapia', 'SENT')];
      final before = server.gets;
      socket.dispatchTestEvent('tab_kitchen_updated', {
        'tabId': 't-1',
        'lines': [
          {'tabItemId': 'i-3', 'kitchenState': 'SENT'},
        ],
      });
      // The live refetch keeps the bill on screen while it reloads.
      expect(n.state.hasValue, isTrue);
      await pumpEventQueue();
      expect(server.gets, before + 1);
      expect(n.state.valueOrNull!.items, hasLength(3));
      expect(_stateOf(n, 'i-3'), KitchenState.sent);
    });

    test(
      'dine_in_item_added: a known line moves, a new line refetches',
      () async {
        final before = server.gets;
        socket.dispatchTestEvent('dine_in_item_added', {
          'tabId': 't-1',
          'item': {'id': 'i-1', 'kitchenState': 'READY'},
        });
        expect(_stateOf(n, 'i-1'), KitchenState.ready);
        await pumpEventQueue();
        expect(server.gets, before);

        server.items = [...server.items, _line('i-9', 'Banku', 'NOT_SENT')];
        socket.dispatchTestEvent('dine_in_item_added', {
          'tabId': 't-1',
          'item': {'id': 'i-9', 'name': 'Banku'},
        });
        await pumpEventQueue();
        expect(server.gets, before + 1);
        expect(_stateOf(n, 'i-9'), KitchenState.notSent);
      },
    );

    test('dispose removes the kitchen listener', () {
      final count = socket.tabKitchenListenerCount;
      n.dispose();
      expect(socket.tabKitchenListenerCount, count - 1);
      // Re-create so the group tearDown can dispose safely.
      n = DineInTabNotifier(ApiClient(client: server.client), socket, 't-1');
    });
  });

  test('tab rooms are remembered once and forgotten on leave', () {
    final socket = SocketService.instance;
    socket.joinDineInTabRoom('t-1');
    socket.joinDineInTabRoom('t-1');
    expect(socket.joinedDineInTabRoomsForTesting, {'t-1'});
    socket.leaveDineInTabRoom('t-1');
    expect(socket.joinedDineInTabRoomsForTesting, isEmpty);
  });

  testWidgets('the bill shows a kitchen pill per line and moves it live', (
    tester,
  ) async {
    final server = _Server([
      _line('i-1', 'Jollof', 'HELD'),
      _line('i-2', 'Kelewele', null),
    ]);
    SharedPreferences.setMockInitialValues({});
    final tp = ThemeProvider();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeProvider.overrideWith((ref) => tp),
          apiClientProvider.overrideWithValue(ApiClient(client: server.client)),
        ],
        child: const MaterialApp(home: DineInTabScreen(tabId: 't-1')),
      ),
    );
    await tester.pump();
    await tester.pump();

    final socket = SocketService.instance;
    expect(socket.joinedDineInTabRoomsForTesting, {'t-1'});
    expect(find.text('Jollof'), findsOneWidget);
    expect(find.text('Waiting for the kitchen'), findsOneWidget);
    expect(find.byKey(const Key('kitchen-count-waiting')), findsOneWidget);
    expect(find.byKey(const Key('kitchen-count-ready')), findsNothing);
    expect(find.byKey(const ValueKey('kitchen-state-i-1')), findsOneWidget);
    // An older backend sends no state: no pill.
    expect(find.byKey(const ValueKey('kitchen-state-i-2')), findsNothing);
    expect(find.byType(KitchenStatePill), findsOneWidget);

    socket.dispatchTestEvent('tab_kitchen_updated', {
      'tabId': 't-1',
      'lines': [
        {'tabItemId': 'i-1', 'kitchenState': 'READY'},
        {'tabItemId': 'i-2', 'kitchenState': 'UNAVAILABLE'},
      ],
    });
    await tester.pump();
    expect(find.text('Waiting for the kitchen'), findsNothing);
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('Not available'), findsOneWidget);
    expect(find.byKey(const Key('kitchen-count-waiting')), findsNothing);
    expect(find.byKey(const Key('kitchen-count-ready')), findsOneWidget);
    expect(find.byKey(const Key('kitchen-count-unavailable')), findsOneWidget);

    // Closing the bill leaves the room (and stops the periodic refresh).
    await tester.pumpWidget(const SizedBox());
    expect(socket.joinedDineInTabRoomsForTesting, isEmpty);
  });
}
