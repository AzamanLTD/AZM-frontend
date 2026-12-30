import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/floor_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/floor_service.dart';
import 'package:azaman/work/eat/floor_sheets.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:azaman/work/eat/work_kitchen_tab.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Waiter extends FloorService {
  _Waiter() : super(ApiClient());
  List<FloorReadyItem>? sent;

  @override
  Future<FloorTable> serve(String tabId, {List<FloorReadyItem>? items}) async {
    sent = items;
    return FloorTable(tabId: tabId, status: 'OPEN');
  }
}

final _sent = DateTime.utc(2026, 1, 1);
final _order = {
  'id': 'a',
  'sentAt': _sent.toIso8601String(),
  'status': 'NEW',
  'targetPrepMinutes': 30,
  'items': [
    {'id': 'rice', 'name': 'Rice', 'quantity': 1, 'status': 'NEW'},
  ],
};

final _tableTicket = {
  ..._order,
  'tableNumber': 'T4',
  'locationId': 'north',
  'updatedAt': _sent.toIso8601String(),
  'dineInTab': {'id': 'tab', 'status': 'OPEN'},
};

final _queued = <String, dynamic>{
  ..._tableTicket,
  'businessProfileId': 'eat',
  'status': 'HELD',
  'courseHeldAt': null,
  'ticketNumber': 9,
  'specialInstructions': 'No garnish',
  'allergyAlerts': ['Sesame'],
};

class _Queue extends KitchenService {
  _Queue() : super(ApiClient(), workplaceId: 'eat', branch: 'north');
  var writes = 0;
  var offline = false;
  var conflict = false;
  var heldByWaiter = false;
  final release = Completer<void>();

  @override
  Future<List<KitchenTicket>> board() async {
    if (offline) throw ApiException(message: 'Offline', statusCode: 503);
    return [
      KitchenTicket.fromJson({
        ..._queued,
        if (heldByWaiter) 'courseHeldAt': _sent.toIso8601String(),
        if (release.isCompleted) 'status': 'NEW',
      }, reviewedRelease: true),
      KitchenTicket.fromJson({
        ..._queued,
        'id': 'second',
        'ticketNumber': 10,
        'courseHeldAt': _sent.toIso8601String(),
      }),
      KitchenTicket.fromJson({
        ..._queued,
        'id': 'pending',
        'ticketNumber': 11,
        'status': 'PENDING',
      }),
    ];
  }

  @override
  Future<void> releaseQueued(KitchenTicket ticket) async {
    writes++;
    if (conflict) {
      heldByWaiter = true;
      throw ApiException(message: 'Ticket changed.', statusCode: 409);
    }
    await release.future;
  }
}

class _Kitchen extends KitchenService {
  _Kitchen() : super(ApiClient());
  Completer<List<KitchenTicket>>? pending;
  bool offline = false;

  @override
  Future<List<KitchenTicket>> board() async {
    if (offline) throw ApiException(message: 'Offline', statusCode: 503);
    if (pending != null) return pending!.future;
    return [KitchenTicket.fromJson(_order)];
  }

  @override
  Future<void> setStatus(KitchenTicket ticket, String status) async {
    throw ApiException(message: 'Forbidden', statusCode: 403);
  }
}

class _DelayedKitchen extends _Kitchen {
  final writes = <String>[];

  @override
  Future<void> setStatus(KitchenTicket ticket, String status) async {
    writes.add('${ticket.id} $status');
    pending = Completer<List<KitchenTicket>>();
  }
}

Map<String, dynamic> _instructions({bool review = false}) => {
  ..._tableTicket,
  'businessProfileId': 'eat',
  'dineInTabId': 'tab',
  'needsInstructionReview': review,
  'specialInstructions': review ? 'No garnish\nNo pepper' : 'No garnish',
};

class _InstructionService extends _Kitchen {
  final changes = <String?>[];
  bool review = false;
  @override
  Future<List<KitchenTicket>> board() async => [
    KitchenTicket.fromJson(
      _instructions(review: review),
      instructionReview: true,
    ),
  ];
  @override
  Future<void> instructions(KitchenTicket ticket, {String? addition}) async {
    changes.add(addition);
    review = addition != null;
  }
}

class _Estimates extends _Kitchen {
  final writes = <int>[];

  @override
  Future<List<KitchenTicket>> board() async {
    if (pending != null) return pending!.future;
    return [KitchenTicket.fromJson(_tableTicket)];
  }

  @override
  Future<void> reviseEstimate(KitchenTicket ticket, int minutes) async {
    writes.add(minutes);
    pending = Completer<List<KitchenTicket>>();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });
  test('the target and wait at the pass use separate clocks', () {
    DateTime after(int minutes) => _sent.add(Duration(minutes: minutes));
    final ticket = KitchenTicket.fromJson(_order);
    expect(ticket.age(after(14)), TicketAge.fresh);
    expect(ticket.age(after(15)), TicketAge.slowing);
    expect(ticket.age(after(30)), TicketAge.late);
    final ready = {..._order, 'status': 'READY'};
    expect(KitchenTicket.fromJson(ready).minutes(after(35)), isNull);
    final waiting = KitchenTicket.fromJson({
      ...ready,
      'readyAt': after(33).toIso8601String(),
    });
    expect(waiting.cookingTarget, isNull);
    expect(waiting.minutes(after(35)), 2);
    expect(waiting.age(after(35)), TicketAge.fresh);
    expect(KitchenTicket.fromJson({'prepTimeMinutes': 4}).cookingTarget, 4);
    expect(
      KitchenTicket.fromJson({'targetPrepMinutes': -1}).cookingTarget,
      isNull,
    );
  });

  test(
    'the due queue follows targets, rush priority and unfinished dishes',
    () {
      final now = _sent.add(const Duration(minutes: 30));
      final board = KitchenBoardState(
        tickets: AsyncValue.data([
          KitchenTicket.fromJson(_order),
          KitchenTicket.fromJson({..._order, 'id': 'rush', 'isRush': true}),
          KitchenTicket.fromJson({
            ..._order,
            'id': 'late',
            'status': 'PREPARING',
            'targetPrepMinutes': 12,
            'items': [
              {'station': 'HOT', 'status': 'READY'},
              {'station': 'HOT', 'status': 'CANCELLED'},
              {'station': 'GRILL', 'status': 'PREPARING'},
            ],
          }),
          KitchenTicket.fromJson({..._order, 'targetPrepMinutes': 31}),
          KitchenTicket.fromJson({..._order, 'targetPrepMinutes': null}),
          KitchenTicket.fromJson({..._order, 'sentAt': null}),
          for (final status in [
            'PENDING',
            'HELD',
            'READY',
            'SERVED',
            'CANCELLED',
          ])
            KitchenTicket.fromJson({..._order, 'status': status}),
        ]),
      );
      expect(board.dueForPrep(now).map((t) => t.id), ['rush', 'late', 'a']);
      expect(board.dueForPrep(now, place: 'GRILL').single.id, 'late');
      expect(board.dueForPrep(now, place: 'HOT').map((t) => t.id), [
        'rush',
        'a',
      ]);
      expect(
        board.dueForPrep(now.subtract(const Duration(seconds: 1))).single.id,
        'late',
      );
    },
  );

  test('serving targets the reviewed dishes even if the list grows', () async {
    final service = _Waiter();
    const rice = FloorReadyItem(
      orderId: 'a',
      itemId: '1',
      name: 'Rice',
      quantity: 1,
    );
    final dishes = [rice];
    final request = serveReviewedDishes(service, 'table', dishes);
    dishes.add(
      const FloorReadyItem(
        orderId: 'a',
        itemId: '2',
        name: 'Soup',
        quantity: 1,
      ),
    );
    await request;
    expect(service.sent, [rice]);
    service.sent = null;
    await expectLater(
      serveReviewedDishes(service, 'table', []),
      throwsFormatException,
    );
    await expectLater(
      serveReviewedDishes(service, 'table', [
        rice,
        FloorReadyItem.fromJson({}),
      ]),
      throwsFormatException,
    );
    expect(service.sent, isNull);
  });

  test(
    'serving is explicit and a later ready result wins across reads',
    () async {
      final writes = <String>[];
      final service = KitchenService(
        ApiClient(
          client: MockClient((req) async {
            if (req.method == 'GET') {
              final ready = req.url.queryParameters['status'] == 'READY';
              return http.Response(
                jsonEncode({
                  'success': true,
                  'board': {
                    'allOrders': [
                      {..._order, 'status': ready ? 'READY' : 'PREPARING'},
                    ],
                  },
                }),
                200,
              );
            }
            writes.add(
              '${req.method} ${req.url.path} ${jsonDecode(req.body)['status']}',
            );
            return http.Response('{"success":true}', 200);
          }),
        ),
      );
      final tickets = await service.board();
      expect(tickets.single.status, 'READY');
      await service.serve(tickets.single);
      expect(writes.single, endsWith('/restaurant/kds/a/status SERVED'));
      expect(writes.single, startsWith('PATCH '));
    },
  );

  test('a waiter can recover the kitchen estimate from the table', () {
    final table = FloorTable.fromJson({
      'tabId': 'tab',
      'lines': [
        {'tabItemId': '1', 'estimatedReadyAt': _sent.toIso8601String()},
        {'tabItemId': '2'},
      ],
    });
    expect(table.lines.first.estimatedReadyAt, _sent);
    expect(table.lines.last.estimatedReadyAt, isNull);
  });

  test('estimates bind the reviewed dine-in ticket to its workplace', () async {
    final service = KitchenService(
      ApiClient(
        client: MockClient((req) async {
          expect(req.method, 'PATCH');
          expect(req.url.path, endsWith('/restaurant/kds/a/estimate'));
          expect(req.headers['x-azaman-business'], 'eat');
          expect(jsonDecode(req.body), {
            'locationId': 'north',
            'expectedUpdatedAt': _sent.toIso8601String(),
            'minutesFromNow': 10,
          });
          return http.Response('{"success":true,"order":{"id":"a"}}', 200);
        }),
      ),
      workplaceId: 'eat',
    );
    await service.reviseEstimate(KitchenTicket.fromJson(_tableTicket), 10);
    for (final row in [
      _order,
      {..._tableTicket, 'updatedAt': null},
      {..._tableTicket, 'status': 'READY'},
      {..._tableTicket, 'status': 'HELD'},
      {
        ..._tableTicket,
        'dineInTab': {'id': 'tab', 'status': 'CLOSED'},
      },
    ]) {
      await expectLater(
        service.reviseEstimate(KitchenTicket.fromJson(row), 10),
        throwsFormatException,
      );
    }
  });

  test('current boards retain the active order filter with one read', () async {
    var reads = 0;
    final service = KitchenService(
      ApiClient(
        client: MockClient((req) async {
          reads++;
          expect(req.url.queryParameters.containsKey('status'), isFalse);
          return http.Response(
            jsonEncode({
              'success': true,
              'board': {
                'counts': {'READY': 0},
                'allOrders': [_order],
              },
            }),
            200,
          );
        }),
      ),
    );
    expect((await service.board()).single.id, 'a');
    expect(reads, 1);
  });

  test(
    'a denied write removes tickets even when a read is in flight',
    () async {
      final service = _Kitchen();
      final c = ProviderContainer(
        overrides: [kitchenServiceProvider.overrideWithValue(service)],
      );
      addTearDown(c.dispose);
      c.listen(kitchenBoardProvider, (_, __) {});
      final board = c.read(kitchenBoardProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      final ticket = c.read(kitchenBoardProvider).tickets.requireValue.single;
      final pending = Completer<List<KitchenTicket>>();
      service.pending = pending;
      final poll = board.refresh();
      await board.start(ticket);
      pending.complete([ticket]);
      await poll;
      expect(c.read(kitchenBoardProvider).tickets.hasValue, isFalse);
      expect(c.read(kitchenBoardProvider).tickets.hasError, isTrue);
      service.pending = null;
      await board.refresh();
      expect(c.read(kitchenBoardProvider).tickets.hasValue, isTrue);
    },
  );

  Future<void> pumpKitchen(
    WidgetTester tester,
    KitchenService service, {
    bool manage = true,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeProvider.overrideWith((ref) => ThemeProvider()),
          kitchenServiceProvider.overrideWithValue(service),
          kitchenRulesProvider.overrideWith(
            (ref) async => const KitchenRules(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WorkKitchenTab(
                tone: WorkTone.of(null),
                canManage: manage,
                clock: () => _sent.add(const Duration(minutes: 33)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  test(
    'instruction updates require a matching newer receipt and the same outlet',
    () async {
      final ticket = KitchenTicket.fromJson(
        _instructions(),
        instructionReview: true,
      );
      expect(
        KitchenTicket.fromJson(_instructions()).canReviewInstructions,
        isFalse,
      );
      final updated = _sent.add(const Duration(seconds: 1)).toIso8601String();
      int calls = 0;
      Map<String, dynamic> override = {};
      final api = ApiClient(
        client: MockClient((req) async {
          calls++;
          expect(req.method, 'PATCH');
          final reading = req.url.path.endsWith('/acknowledge');
          expect(req.headers['x-azaman-business'], 'eat');
          expect(jsonDecode(req.body), {
            'locationId': 'north',
            'expectedUpdatedAt': _sent.toIso8601String(),
            if (!reading) 'note': 'No pepper',
          });
          return http.Response(
            jsonEncode({
              'success': true,
              'order': {
                'id': 'a',
                'updatedAt': updated,
                'specialInstructions': 'No garnish\nNo pepper',
                'needsInstructionReview': !reading,
                ...override,
              },
            }),
            200,
          );
        }),
      );
      final service = KitchenService(api, workplaceId: 'eat', branch: 'north');
      for (final bad in [' ', 'outside\nchange', 'X' * 491]) {
        await expectLater(
          service.instructions(ticket, addition: bad),
          throwsFormatException,
        );
      }
      await expectLater(
        KitchenService(
          api,
          workplaceId: 'other',
        ).instructions(ticket, addition: 'No pepper'),
        throwsFormatException,
      );
      await expectLater(
        KitchenService(
          api,
          branch: 'south',
        ).instructions(ticket, addition: 'No pepper'),
        throwsFormatException,
      );
      await expectLater(service.instructions(ticket), throwsFormatException);
      expect(calls, 0);
      await service.instructions(ticket, addition: 'No pepper');
      await service.instructions(
        KitchenTicket.fromJson(
          _instructions(review: true),
          instructionReview: true,
        ),
      );
      expect(calls, 2);
      for (final bad in <Map<String, dynamic>>[
        {'id': 'wrong'},
        {'needsInstructionReview': false},
        {'specialInstructions': 'No pepper'},
        {'updatedAt': _sent.toIso8601String()},
      ]) {
        override = bad;
        await expectLater(
          service.instructions(ticket, addition: 'No pepper'),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'a sheet opened before another cook changed the note cannot submit',
    () async {
      final service = _InstructionService();
      final board = KitchenBoard(service);
      addTearDown(board.dispose);
      await Future<void>.delayed(Duration.zero);
      final previous = board.state.tickets.requireValue.single;
      service.review = true;
      await board.refresh();
      await board.instructions(previous, addition: 'Stale change');
      expect(service.changes, isEmpty);
      expect(board.state.problems['a'], contains('ticket changed'));
      await board.start(previous);
      expect(
        board.state.tickets.requireValue.single.needsInstructionReview,
        isTrue,
      );
    },
  );

  testWidgets('a cook must read the changed note before starting', (
    tester,
  ) async {
    final service = _InstructionService();
    await pumpKitchen(tester, service);
    Future<void> tap(String key) async {
      final button = find.byKey(ValueKey(key));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await tap('kitchen-instructions-a');
    await tester.enterText(
      find.byKey(const ValueKey('kitchen-note-input')),
      'No pepper',
    );
    await tester.pump();
    await tap('kitchen-note-confirm');
    expect(service.changes, ['No pepper']);
    expect(find.text('No garnish\nNo pepper'), findsOneWidget);
    expect(find.byKey(const ValueKey('kitchen-start-a')), findsNothing);
    expect(find.byKey(const ValueKey('kitchen-estimate-a')), findsNothing);
    await tap('kitchen-instructions-a');
    expect(find.byKey(const ValueKey('kitchen-note-input')), findsNothing);
    await tap('kitchen-note-confirm');
    expect(service.changes, ['No pepper', null]);
    expect(find.byKey(const ValueKey('kitchen-start-a')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('an estimate waits for the refreshed ticket', (tester) async {
    final service = _Estimates();
    await pumpKitchen(tester, service);
    await tester.tap(find.byKey(const ValueKey('kitchen-estimate-a')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10 minutes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(service.writes, [10]);
    expect(find.text('3 min overdue'), findsOneWidget);
    expect(find.textContaining('Estimated ready'), findsNothing);
    service.pending!.complete([
      KitchenTicket.fromJson({
        ..._tableTicket,
        'targetPrepMinutes': 43,
        'prepTimeMinutes': 43,
      }),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Estimated ready'), findsOneWidget);
    expect(find.text('3 min overdue'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'due tickets stay visible through cooking until the board confirms ready',
    (tester) async {
      final service = _DelayedKitchen();
      await pumpKitchen(tester, service);
      await tester.tap(find.text('Due or overdue (1)'));
      await tester.pump();
      expect(find.text('3 min overdue · New'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kitchen-start-a')));
      await tester.pump();
      expect(service.writes, ['a PREPARING']);
      expect(find.text('3 min overdue · New'), findsOneWidget);
      service.pending!.complete([
        KitchenTicket.fromJson({..._order, 'status': 'PREPARING'}),
      ]);
      await tester.pump();
      await tester.pump();
      expect(find.text('3 min overdue · Cooking'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kitchen-ready-a')));
      await tester.pump();
      expect(service.writes, ['a PREPARING', 'a READY']);
      expect(find.text('3 min overdue · Cooking'), findsOneWidget);
      service.pending!.complete([
        KitchenTicket.fromJson({..._order, 'status': 'READY'}),
      ]);
      await tester.pump();
      await tester.pump();
      expect(find.text('No tickets due right now'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kitchen-seg-ready')));
      await tester.pump();
      expect(find.byKey(const ValueKey('kitchen-served-a')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'late dishes stay visible but read-only until a successful retry',
    (tester) async {
      final service = _Kitchen();
      await pumpKitchen(tester, service);
      final c = ProviderScope.containerOf(
        tester.element(find.byType(WorkKitchenTab)),
        listen: false,
      );
      final start = find.byKey(const ValueKey('kitchen-start-a'));
      expect(start, findsOneWidget);
      expect(find.text('3 min overdue'), findsOneWidget);
      service.offline = true;
      await c.read(kitchenBoardProvider.notifier).refresh();
      await tester.pump();
      expect(find.text('3 min overdue'), findsOneWidget);
      expect(start, findsNothing);
      service.offline = false;
      await tester.tap(find.byKey(const ValueKey('kitchen-reload')));
      await tester.pump();
      await tester.pump();
      expect(start, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'only a board supporting version checks allows individual release',
    () async {
      bool reviewed = false;
      final service = KitchenService(
        ApiClient(
          client: MockClient((request) async {
            return http.Response(
              jsonEncode({
                'success': true,
                'board': {
                  if (reviewed) 'reviewedRelease': true,
                  'allOrders': [_queued],
                  'counts': {'READY': 0},
                },
              }),
              200,
            );
          }),
        ),
        workplaceId: 'eat',
      );
      expect(service.canRelease((await service.board()).single), isFalse);
      reviewed = true;
      expect(service.canRelease((await service.board()).single), isTrue);
    },
  );

  test(
    'a queue release names exactly one version at the selected outlet',
    () async {
      final receipt = {..._queued, 'status': 'NEW'};
      final reply = <String, dynamic>{
        'success': true,
        'released': [receipt],
        'skipped': 0,
      };
      var calls = 0;
      final service = KitchenService(
        ApiClient(
          client: MockClient((request) async {
            calls++;
            expect(request.method, 'POST');
            expect(request.url.path, endsWith('/restaurant/kitchen/release'));
            expect(request.headers['x-azaman-business'], 'eat');
            expect(jsonDecode(request.body), {
              'orderIds': ['a'],
              'locationId': 'north',
              'expectedUpdatedAt': _sent.toIso8601String(),
            });
            return http.Response(jsonEncode(reply), 200);
          }),
        ),
        workplaceId: 'eat',
        branch: 'north',
      );
      final ticket = KitchenTicket.fromJson(_queued, reviewedRelease: true);
      await service.releaseQueued(ticket);
      for (final row in [
        {..._queued, 'locationId': 'south'},
        {..._queued, 'locationId': null},
        {..._queued, 'businessProfileId': 'other'},
        {..._queued, 'id': ''},
        {..._queued, 'courseHeldAt': _sent.toIso8601String()},
        {..._queued, 'status': 'PENDING'},
        {..._queued, 'updatedAt': null},
        {
          ..._queued,
          'dineInTab': {'id': 'tab', 'status': 'CLOSED'},
        },
        {..._queued}..remove('courseHeldAt'),
        {..._queued}..remove('locationId'),
      ]) {
        await expectLater(
          service.releaseQueued(
            KitchenTicket.fromJson(row, reviewedRelease: true),
          ),
          throwsFormatException,
        );
      }
      expect(calls, 1);
      for (final rows in [
        [],
        [receipt, receipt],
        [
          {...receipt, 'id': 'b'},
        ],
        [
          {...receipt, 'locationId': 'south'},
        ],
        [
          {...receipt, 'businessProfileId': 'other'},
        ],
        [
          {...receipt, 'courseHeldAt': _sent.toIso8601String()},
        ],
        [_queued],
      ]) {
        reply['released'] = rows;
        await expectLater(service.releaseQueued(ticket), throwsFormatException);
      }
      reply['released'] = [receipt];
      reply['skipped'] = 1;
      await expectLater(service.releaseQueued(ticket), throwsFormatException);
    },
  );

  test(
    'a stale release rechecks a waiter hold and never replays on retry',
    () async {
      final service = _Queue()..conflict = true;
      final c = ProviderContainer(
        overrides: [kitchenServiceProvider.overrideWithValue(service)],
      );
      addTearDown(c.dispose);
      c.listen(kitchenBoardProvider, (_, __) {});
      final board = c.read(kitchenBoardProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      final first = c.read(kitchenBoardProvider).tickets.requireValue.first;
      service.offline = true;
      await board.refresh();
      await board.releaseQueued(first);
      expect(service.writes, 0);
      service.offline = false;
      await board.refresh();
      await board.releaseQueued(first);
      expect(service.writes, 0);
      await board.releaseQueued(
        c.read(kitchenBoardProvider).tickets.requireValue.first,
      );
      final state = c.read(kitchenBoardProvider);
      expect(state.problems['a'], 'Ticket changed.');
      expect(state.tickets.requireValue.first.courseHeld, isTrue);
      await board.releaseQueued(state.tickets.requireValue.first);
      expect(service.writes, 1);
    },
  );

  testWidgets(
    'a single chef release leaves courses and pending checks waiting',
    (tester) async {
      final queue = _Queue();
      await pumpKitchen(tester, queue);
      await tester.tap(find.text('Waiting to start (3)'));
      await tester.pumpAndSettle();
      final release = find.byKey(const ValueKey('kitchen-release-a'));
      expect(release, findsOneWidget);
      expect(find.text('Let this ticket in'), findsOneWidget);
      expect(find.textContaining('Sesame'), findsWidgets);
      expect(find.text('No garnish'), findsWidgets);
      await tester.ensureVisible(release);
      await tester.tap(release);
      await tester.pump();
      expect(queue.writes, 1);
      expect(find.text('Confirming…'), findsOneWidget);
      expect(find.text('Waiting to start (3)'), findsOneWidget);
      expect(tester.widget<WorkButton>(release).onTap, isNull);
      queue.release.complete();
      await tester.pumpAndSettle();
      expect(find.text('Waiting to start (2)'), findsOneWidget);
      expect(find.text('Held for a later course'), findsOneWidget);
      expect(find.text('A waiter checks it first'), findsOneWidget);
      expect(find.byKey(const ValueKey('kitchen-ticket-a')), findsOneWidget);
      expect(release, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a read-only cook sees the queue without a release control', (
    tester,
  ) async {
    await pumpKitchen(tester, _Queue(), manage: false);
    await tester.tap(find.text('Waiting to start (3)'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting in the kitchen queue'), findsOneWidget);
    expect(find.text('Let this ticket in'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
