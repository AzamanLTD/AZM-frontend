// Work mode, Eat: the kitchen queue and the waiter's floor, against the demo
// restaurant (one set of tickets and tables, so the two phones agree).
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:azaman/work/shop/work_till_tab.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/work/work_tabs.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:azaman/work/eat/service_place.dart';
import 'package:azaman/work/eat/work_floor_tab.dart';
import 'package:azaman/work/eat/work_kitchen_tab.dart';
import 'package:azaman/work/work_ui.dart';

/// An ApiClient whose server is the demo restaurant.
ApiClient _demoApi() => ApiClient(
  client: MockClient((req) async {
    final path = req.url.path.replaceFirst(RegExp(r'^.*/api'), '');
    final endpoint = req.url.hasQuery ? '$path?${req.url.query}' : path;
    final body = req.body.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(req.body) as Map);
    final http.Response? res = switch (req.method) {
      'GET' => await DemoServer.get(endpoint),
      'POST' => await DemoServer.post(endpoint, body),
      'PATCH' => await DemoServer.patch(endpoint, body),
      _ => null,
    };
    return res ?? http.Response('{"success":false}', 404);
  }),
);

class _Kitchen extends KitchenService {
  _Kitchen() : super(_demoApi());

  final preparing = Completer<void>();
  final writes = <String>[];
  int? readFailure;
  Completer<List<KitchenTicket>>? pending;
  static const ticket = KitchenTicket(
    id: 't',
    number: 7,
    status: 'NEW',
    items: [KitchenItem(id: 'i', name: 'Rice', quantity: 1, status: 'NEW')],
  );

  @override
  Future<List<KitchenTicket>> board() async {
    final failure = readFailure;
    if (failure != null) {
      throw ApiException(statusCode: failure, message: 'Read failed');
    }
    if (pending != null) return pending!.future;
    return const [ticket];
  }

  @override
  Future<KitchenTicket> setItem(
    KitchenTicket reviewed,
    String itemId,
    String status,
  ) async {
    writes.add(status);
    if (status == 'PREPARING') await preparing.future;
    return reviewed;
  }

  @override
  Future<void> setStatus(KitchenTicket ticket, String status) async {
    writes.add(status);
  }
}

ProviderContainer _container() {
  final c = ProviderContainer(
    overrides: [apiClientProvider.overrideWithValue(_demoApi())],
  );
  addTearDown(c.dispose);
  // The board and the floor read when first listened to.
  c.listen(kitchenBoardProvider, (_, __) {});
  return c;
}

Future<void> _frames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _until(bool Function() ok) async {
  for (var i = 0; i < 100 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  test(
    'dine-in management can read KDS but only kitchen management moves tickets',
    () {
      StaffAccess withRight(String permission) => StaffAccess(
        business: BusinessProfile.fromJson({
          'id': 'eat',
          'category': 'FOOD_BEVERAGE',
        }),
        permissions: {permission},
      );
      final manager = withRight('restaurant.dinein.manage');
      expect(eatViewsFor(manager), contains(EatView.kitchen));
      expect(manager.canRunKitchen, isFalse);
      expect(
        eatViewsFor(withRight('restaurant.floor.serve')),
        isNot(contains(EatView.kitchen)),
      );
      expect(withRight('restaurant.kitchen.manage').canRunKitchen, isTrue);
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    DemoState.instance.reset();
    DemoState.instance.workMode = true;
    SocketService.instance.disconnect();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });

  test(
    'rush first within each kitchen queue, with holds kept out of cooking',
    () {
      KitchenTicket ticket(
        String id,
        String status,
        int hour, {
        bool rush = false,
      }) => KitchenTicket(
        id: id,
        number: hour,
        status: status,
        items: const [],
        isRush: rush,
        sentAt: DateTime.utc(2026, 12, 1, hour),
      );
      final board = KitchenBoardState(
        tickets: AsyncValue.data([
          ticket('old', 'NEW', 8),
          ticket('rush', 'NEW', 10, rush: true),
          ticket('first', 'NEW', 9, rush: true),
          ticket('hold', 'HELD', 6),
          ticket('wait', 'PENDING', 7),
        ]),
      );
      expect(board.inStatus('NEW').map((t) => t.id), ['first', 'rush', 'old']);
      expect(board.inStatus('HELD').single.id, 'hold');
      expect(board.inStatus('PENDING').single.id, 'wait');
    },
  );

  group('ticket ages', () {
    final sent = DateTime(2026, 12, 16, 10, 0);
    KitchenTicket at() => KitchenTicket(
      id: 'a',
      number: 9,
      status: 'NEW',
      items: const [],
      sentAt: sent,
    );
    test('green under 8 minutes, amber to 15, red after', () {
      expect(at().age(sent.add(const Duration(minutes: 2))), TicketAge.fresh);
      expect(
        at().age(sent.add(const Duration(minutes: 7, seconds: 59))),
        TicketAge.fresh,
      );
      expect(at().age(sent.add(const Duration(minutes: 8))), TicketAge.slowing);
      expect(
        at().age(sent.add(const Duration(minutes: 14))),
        TicketAge.slowing,
      );
      expect(at().age(sent.add(const Duration(minutes: 15))), TicketAge.late);
    });
    test('no send time reads unknown, never zero minutes', () {
      const t = KitchenTicket(id: 'a', number: 9, status: 'NEW', items: []);
      expect(t.minutes(DateTime.now()), isNull);
      expect(t.age(DateTime.now()), TicketAge.unknown);
    });
    test('titles', () {
      expect(
        KitchenTicket.fromJson({
          'id': 'x',
          'ticketNumber': 409,
          'tableNumber': 'Table 4',
        }).title,
        '#0409 · Table 4',
      );
      expect(
        KitchenTicket.fromJson({
          'id': 'x',
          'ticketNumber': 411,
          'businessOrder': {
            'customer': {'username': 'Yaw'},
          },
        }).title,
        '#0411 · Takeaway · Yaw',
      );
    });
  });

  group('kitchen access', () {
    for (final code in [401, 403]) {
      test('a $code clears tickets and stops the next dish write', () async {
        final service = _Kitchen();
        final c = ProviderContainer(
          overrides: [kitchenServiceProvider.overrideWithValue(service)],
        );
        addTearDown(c.dispose);
        c.listen(kitchenBoardProvider, (_, __) {});
        final board = c.read(kitchenBoardProvider.notifier);
        await _until(() => c.read(kitchenBoardProvider).tickets.hasValue);
        service.readFailure = 503;
        await board.refresh();
        expect(c.read(kitchenBoardProvider).tickets.value, [_Kitchen.ticket]);
        final action = board.itemReady(
          _Kitchen.ticket,
          _Kitchen.ticket.items.single,
        );
        service.readFailure = code;
        await board.refresh();
        final denied = c.read(kitchenBoardProvider);
        expect(denied.tickets.hasValue, isFalse);
        expect(denied.tickets.hasError, isTrue);
        expect(denied.readAt, isNull);
        expect(denied.busy, isEmpty);
        await board.start(_Kitchen.ticket);
        service.readFailure = null;
        await board.refresh();
        service.preparing.complete();
        await action;
        expect(service.writes, ['PREPARING']);
      });
    }

    test(
      'a delayed poll cannot restore tickets after a denied reload',
      () async {
        final service = _Kitchen();
        final c = ProviderContainer(
          overrides: [kitchenServiceProvider.overrideWithValue(service)],
        );
        addTearDown(c.dispose);
        c.listen(kitchenBoardProvider, (_, __) {});
        final board = c.read(kitchenBoardProvider.notifier);
        await _until(() => c.read(kitchenBoardProvider).tickets.hasValue);
        final pending = Completer<List<KitchenTicket>>();
        service.pending = pending;
        final poll = board.refresh();
        service.readFailure = 403;
        await board.start(_Kitchen.ticket);
        pending.complete(const [_Kitchen.ticket]);
        await poll;
        expect(c.read(kitchenBoardProvider).tickets.hasValue, isFalse);
        expect(service.writes, ['PREPARING']);
      },
    );
  });

  group('the demo kitchen', () {
    test('the board has New 2, Cooking 3, Ready 1', () async {
      final c = _container();

      await _until(() => c.read(kitchenBoardProvider).tickets.hasValue);
      final s = c.read(kitchenBoardProvider);
      expect(s.inStatus('NEW'), hasLength(2));
      // 409, 411 and 413. The dish 408 holds back is a held ticket of its own.
      expect(s.inStatus('PREPARING'), hasLength(3));
      expect(s.inStatus('READY'), hasLength(1));
    });

    test(
      'Start then Ready then Served moves a ticket, only after the server says so',
      () async {
        final c = _container();
        await _until(() => c.read(kitchenBoardProvider).tickets.hasValue);
        final n = c.read(kitchenBoardProvider.notifier);
        final t = c.read(kitchenBoardProvider).inStatus('NEW').first;
        await n.start(t);
        expect(
          c
              .read(kitchenBoardProvider)
              .inStatus('PREPARING')
              .any((x) => x.id == t.id),
          isTrue,
        );
        final cooking = c
            .read(kitchenBoardProvider)
            .inStatus('PREPARING')
            .firstWhere((x) => x.id == t.id);
        await n.ready(cooking);
        expect(
          c
              .read(kitchenBoardProvider)
              .inStatus('READY')
              .any((x) => x.id == t.id),
          isTrue,
        );
        final ready = c
            .read(kitchenBoardProvider)
            .inStatus('READY')
            .firstWhere((x) => x.id == t.id);
        await n.served(ready);
        expect(
          c.read(kitchenBoardProvider).tickets.value!.any((x) => x.id == t.id),
          isFalse,
        );
      },
    );

    test('a refusal is said on the ticket and the ticket stays', () async {
      final c = _container();
      await _until(() => c.read(kitchenBoardProvider).tickets.hasValue);
      final n = c.read(kitchenBoardProvider.notifier);
      final t = c.read(kitchenBoardProvider).inStatus('NEW').first;
      await n.served(t); // not ready yet: the server refuses
      final s = c.read(kitchenBoardProvider);
      expect(s.problems[t.id], isNotNull);
      expect(s.inStatus('NEW').any((x) => x.id == t.id), isTrue);
    });
  });

  group('waiter and kitchen agree', () {
    test(
      'serving a ready table clears its ready dishes and the kitchen ticket',
      () async {
        final api = _demoApi();
        final floor = FloorService(api);
        var snap = await floor.floor();
        expect(snap.byTab('tab-t4')!.readyCount, 3);
        await floor.serve('tab-t4');
        snap = await floor.floor();
        expect(snap.byTab('tab-t4')!.readyCount, 0);
        expect(floorCellOf(snap.byTab('tab-t4')!), isNot(FloorCell.serveNow));
      },
    );

    test(
      'a dish kept back leaves the cooking work at once, and comes back when sent',
      () async {
        final api = _demoApi();
        final floor = FloorService(api);
        final kitchen = KitchenService(api);

        await floor.holdCourse('tab-t7', 'l-i6');
        final held = (await floor.floor())
            .byTab('tab-t7')!
            .lines
            .firstWhere((l) => l.tabItemId == 'l-i6');
        expect(held.isCourseHeld, isTrue);
        var board = await kitchen.board();
        expect(
          board.firstWhere((x) => x.id == 'k412').items.map((i) => i.name),
          ['Red red'],
        );
        final apart = board.firstWhere(
          (x) => x.items.any((i) => i.name == 'Kelewele'),
        );
        expect(apart.status, 'HELD');
        expect(apart.courseHeld, isTrue);

        await floor.fireCourse('tab-t7', 'l-i6');
        board = await kitchen.board();
        expect(
          board.firstWhere((x) => x.id == 'k412').items.map((i) => i.name),
          ['Kelewele', 'Red red'],
        );
        // The kitchen has begun: it cannot be kept back any more.
        await kitchen.setStatus(
          board.firstWhere((x) => x.id == 'k412'),
          'PREPARING',
        );
        await expectLater(
          floor.holdCourse('tab-t7', 'l-i6'),
          throwsA(isA<ApiException>()),
        );
      },
    );

    test('seating a free table opens a tab with the party size', () async {
      final floor = FloorService(_demoApi());
      var snap = await floor.floor();
      expect(snap.freeTables.map((f) => f.id), containsAll(['t1', 't3']));
      final t = await floor.seat(
        tableId: 't1',
        guestCount: 4,
        guestLabel: 'Mensah',
      );
      expect(t.guestCount, 4);
      snap = await floor.floor();
      expect(snap.freeTables.any((f) => f.id == 't1'), isFalse);
      expect(snap.byTab(t.tabId), isNotNull);
    });

    test(
      'table colours: serve now, cooking, held, bill, seated, other',
      () async {
        final snap = await FloorService(_demoApi()).floor();
        FloorCell of(String tab) => floorCellOf(snap.byTab(tab)!);
        expect(of('tab-t4'), FloorCell.serveNow);
        expect(of('tab-t7'), FloorCell.cooking);
        expect(of('tab-t5'), FloorCell.held);
        expect(of('tab-t6'), FloorCell.bill);
        expect(of('tab-t2'), FloorCell.seated);
        expect(of('tab-t8'), FloorCell.other);
      },
    );

    test('open items at end of shift come from the live tables', () async {
      final api = _demoApi();
      final res = await api.get('/business-os/employees/work/open-items');
      final items = (jsonDecode(res.body)['items'] as List)
          .map((i) => (i as Map)['text'])
          .toList();
      expect(items, contains('Table 4: 3 dishes ready, not served'));
      expect(items, contains(startsWith('Table 6: bill GH₵')));
      await FloorService(api).serve('tab-t4');
      final after = await api.get('/business-os/employees/work/open-items');
      expect(after.body, isNot(contains('Table 4')));
    });
  });

  group('screens', () {
    Future<void> pump(
      WidgetTester tester,
      Widget child, {
      List<Override> extra = const [],
    }) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => ThemeProvider()),
            apiClientProvider.overrideWithValue(_demoApi()),
            ...extra,
          ],
          child: MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
    }

    testWidgets(
      'kitchen: ticket ages show, Ready moves a ticket only after the server says so',
      (tester) async {
        await pump(
          tester,
          WorkKitchenTab(tone: WorkTone.of(null), canManage: true),
        );
        expect(find.text('New 2'), findsOneWidget);
        expect(find.text('Cooking 3'), findsOneWidget);
        expect(find.text('Ready 1'), findsOneWidget);
        // New tab: #0412 sent 2 minutes ago.
        expect(
          find.byKey(const ValueKey('kitchen-ticket-k412')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('kitchen-age-k412')),
            matching: find.text('2 min'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('kitchen-seg-cooking')));
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('kitchen-age-k409')),
            matching: find.text('19 min'),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('kitchen-ready-k411')),
        );
        await tester.tap(find.byKey(const ValueKey('kitchen-ready-k411')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
        expect(find.text('Cooking 2'), findsOneWidget);
        expect(find.text('Ready 2'), findsOneWidget);
        expect(find.byKey(const ValueKey('kitchen-ticket-k411')), findsNothing);
      },
    );

    testWidgets('the old kitchen sheet cannot pause a new workplace', (
      tester,
    ) async {
      await pump(
        tester,
        WorkKitchenTab(tone: WorkTone.of(null), canManage: true),
      );
      final c = ProviderScope.containerOf(
        tester.element(find.byType(WorkKitchenTab)),
        listen: false,
      );
      await tester.tap(find.byKey(const ValueKey('kitchen-rules')));
      await _frames(tester);
      expect(find.byKey(const ValueKey('kitchen-pause')), findsOneWidget);
      c.read(serviceOpenProvider.notifier).state = 'another-restaurant';
      await _frames(tester);
      expect(find.byKey(const ValueKey('kitchen-pause')), findsNothing);
      expect(find.text('Access changed. Reopen the kitchen.'), findsOneWidget);
    });

    testWidgets('kitchen without the manage right is read-only', (
      tester,
    ) async {
      await pump(
        tester,
        WorkKitchenTab(tone: WorkTone.of(null), canManage: false),
      );
      expect(find.byKey(const ValueKey('kitchen-start-k412')), findsNothing);
      expect(find.byKey(const ValueKey('kitchen-ticket-k412')), findsOneWidget);
    });

    testWidgets(
      'the ready shortcut opens the exact table for review without serving',
      (tester) async {
        await pump(tester, WorkFloorTab(tone: WorkTone.of(null)));
        tester.view.physicalSize = const Size(360, 640);
        await tester.pump();
        final open = find.byKey(const ValueKey('floor-ready-review'));
        expect(open.hitTestable(), findsOneWidget);
        await tester.tap(open);
        await _frames(tester);
        expect(find.byKey(const ValueKey('table-sheet-sub')), findsOneWidget);
        expect(
          tester
              .widget<WorkButton>(find.byKey(const ValueKey('table-serve')))
              .onTap,
          isNotNull,
        );
        await tester.tapAt(const Offset(5, 5));
        await _frames(tester);
        expect(find.byKey(const ValueKey('table-sheet-sub')), findsNothing);
        expect(find.text('3 dishes ready to serve'), findsOneWidget);
      },
    );

    testWidgets('floor: a colour per table, Serve ready clears the pass', (
      tester,
    ) async {
      await pump(tester, WorkFloorTab(tone: WorkTone.of(null)));
      expect(find.byKey(const ValueKey('floor-table-tab-t4')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('floor-table-t1')),
        findsOneWidget,
      ); // a free table
      expect(find.text('Serve now'), findsOneWidget);
      expect(find.text('Course held'), findsOneWidget);
      expect(find.text('Bill asked'), findsOneWidget);
      expect(find.text('3 dishes ready to serve'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('floor-table-tab-t4')));
      await _frames(tester);
      expect(find.text('Table 4'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('table-serve')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      final serve = tester.widget<WorkButton>(
        find.byKey(const ValueKey('table-serve')),
      );
      expect(serve.onTap, isNull, reason: 'nothing left to serve');
    });

    testWidgets('floor: a dish kept back is held at once', (tester) async {
      await pump(tester, WorkFloorTab(tone: WorkTone.of(null)));
      await tester.tap(find.byKey(const ValueKey('floor-table-tab-t7')));
      await _frames(tester);
      await tester.tap(find.byKey(const ValueKey('table-hold')));
      await _frames(tester);
      await tester.tap(find.byKey(const ValueKey('hold-pick-l-i6')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('hold-send')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await _frames(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('table-line-l-i6')),
          matching: find.text('Held'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'a kitchen reader sees tickets without a false empty state or staff actions',
      (tester) async {
        await pump(
          tester,
          SizedBox(
            height: 1500,
            child: WorkToolsTab(
              workplace: const Workplace(
                id: 'eat',
                businessName: "Chef Abby's",
                vertical: 'Eat',
                roleLabel: 'Cook',
              ),
              tone: WorkTone.of(null),
              bottomInset: 0,
            ),
          ),
          extra: [
            staffAccessProvider.overrideWith(
              (ref) async => StaffAccess(
                business: BusinessProfile.fromJson({
                  'id': 'b1',
                  'businessName': "Chef Abby's",
                  'category': 'FOOD_BEVERAGE',
                }),
                permissions: const {'restaurant.kitchen.view'},
              ),
            ),
          ],
        );
        await _frames(tester);
        expect(find.text('New 2'), findsOneWidget);
        expect(find.byKey(const ValueKey('eat-view-floor')), findsNothing);
        expect(find.byKey(const ValueKey('kitchen-start-k412')), findsNothing);
        expect(find.textContaining('No tools'), findsNothing);
        expect(find.text('MORE TOOLS'), findsNothing);
      },
    );

    testWidgets(
      'a restaurant cashier can add a dish without floor or kitchen access',
      (tester) async {
        await pump(
          tester,
          SizedBox(
            height: 1500,
            child: WorkToolsTab(
              workplace: const Workplace(
                id: 'eat',
                businessName: "Chef Abby's",
                vertical: 'Eat',
                roleLabel: 'General manager',
              ),
              tone: WorkTone.of(null),
              bottomInset: 0,
            ),
          ),
          extra: [
            workShelfProvider.overrideWith((ref, key) async {
              expect(key.workplaceId, 'b1');
              return const [
                TillProduct(
                  id: 'rice',
                  name: 'Jollof',
                  pesewas: 2050,
                  soldOut: false,
                ),
              ];
            }),
            staffAccessProvider.overrideWith(
              (ref) async => StaffAccess(
                business: BusinessProfile.fromJson({
                  'id': 'b1',
                  'businessName': "Chef Abby's",
                  'category': 'FOOD_BEVERAGE',
                }),
                permissions: const {'orders.manage', 'restaurant.menu.view'},
              ),
            ),
          ],
        );
        await _frames(tester);
        expect(find.text('Search the menu'), findsOneWidget);
        expect(find.byKey(const ValueKey('till-scan')), findsNothing);
        expect(find.byKey(const ValueKey('eat-view-floor')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('till-tile-rice')));
        await tester.pump();
        expect(find.byKey(const ValueKey('till-line-rice')), findsOneWidget);
      },
    );
    test(
      'a menu viewer or order manager alone cannot open the takeaway till',
      () {
        for (final right in ['orders.manage', 'restaurant.menu.view']) {
          expect(
            canTakeaway(
              StaffAccess(
                business: BusinessProfile.fromJson({'id': 'b1'}),
                permissions: {right},
              ),
            ),
            isFalse,
          );
        }
      },
    );
    testWidgets(
      'the Eat Work tab shows Floor and Kitchen for a role with both',
      (tester) async {
        await pump(
          tester,
          SizedBox(
            height: 1500,
            child: WorkToolsTab(
              workplace: const Workplace(
                id: 'eat',
                businessName: "Chef Abby's",
                vertical: 'Eat',
                roleLabel: 'General manager',
              ),
              tone: WorkTone.of(null),
              bottomInset: 0,
            ),
          ),
          extra: [
            workShelfProvider.overrideWith(
              (ref, key) async => const [
                TillProduct(
                  id: 'rice',
                  name: 'Jollof',
                  pesewas: 2050,
                  soldOut: false,
                ),
              ],
            ),
            staffAccessProvider.overrideWith(
              (ref) async => StaffAccess(
                business: BusinessProfile.fromJson({
                  'id': 'b1',
                  'businessName': "Chef Abby's",
                  'category': 'FOOD_BEVERAGE',
                }),
                permissions: const {'*'},
              ),
            ),
          ],
        );
        await _frames(tester);
        expect(find.byKey(const ValueKey('eat-view-floor')), findsOneWidget);
        expect(find.byKey(const ValueKey('eat-view-kitchen')), findsOneWidget);
        expect(find.text('MORE TOOLS'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('eat-view-kitchen')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await _frames(tester);
        expect(find.text('New 2'), findsOneWidget);
        Future<void> station(String name) async {
          await tester.tap(find.byKey(ValueKey('eat-view-$name')));
          await _frames(tester);
        }

        await station('till');
        await tester.tap(find.byKey(const ValueKey('till-tile-rice')));
        await tester.pump();
        await station('floor');
        await station('till');
        expect(find.byKey(const ValueKey('till-line-rice')), findsOneWidget);
      },
    );

    testWidgets('floor: seating a free table', (tester) async {
      await pump(tester, WorkFloorTab(tone: WorkTone.of(null)));
      await tester.tap(find.byKey(const ValueKey('floor-table-t1')));
      await _frames(tester);
      expect(find.byTooltip('Add one guest'), findsOneWidget);
      expect(find.byTooltip('Remove one guest'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('seat-plus')));
      await tester.pump();
      expect(find.byKey(const ValueKey('seat-count')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('seat-confirm')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(find.byKey(const ValueKey('floor-table-tab-t1')), findsOneWidget);
      expect(find.text('Seated · 3 guests'), findsWidgets);
    });
  });
}
