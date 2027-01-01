// The Notification Center on the page: tickets whose buttons finish only when
// the server said yes, cards for what is under way, stacked chats, and honest
// words when something could not be read.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/screens/notification_hub_screen.dart';
import 'package:azaman/screens/notifications/notification_feed.dart';
import 'package:azaman/screens/notifications/notification_ticket_actions.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';

import '../../support/money_access_test_support.dart';
import '../../support/unlock_test_support.dart';

final _now = DateTime(2026, 12, 24, 10);

class _Notes extends StateNotifier<List<AppNotification>>
    implements NotificationNotifier {
  _Notes(super.initial);

  final List<String> read = [];
  final List<String> deleted = [];

  /// Ids the server refuses to clear.
  Set<String> refuses = {};

  @override
  Future<bool> deleteNotification(String id) async {
    deleted.add(id);
    if (refuses.contains(id)) return false;
    state = [
      for (final n in state)
        if (n.id != id) n,
    ];
    return true;
  }

  @override
  void markAsRead(String id) {
    read.add(id);
    state = [for (final n in state) n.id == id ? n.copyWith(isRead: true) : n];
  }

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Friends extends FriendProvider {
  _Friends(super.ref) {
    friends = [
      {
        'friendshipId': 'f1',
        'muted': false,
        'friend': {'id': 'u1', 'username': 'esi', 'displayName': 'Esi'},
      },
    ];
  }

  final List<(String, bool?)> preferences = [];

  @override
  Future<void> setChatPreference(
    String friendshipId, {
    bool? muted,
    bool? archived,
  }) async => preferences.add((friendshipId, muted));
}

NeedsYouItem _request(String id, String name) => friendRequestTickets([
  {
    'id': id,
    'requester': {'displayName': name},
  },
]).single;

AppNotification _message(
  String id,
  String body, {
  int minutesAgo = 5,
  bool read = false,
}) => AppNotification(
  id: id,
  title: 'Esi',
  body: body,
  category: NotificationCategory.chat,
  actionPayload: const {'action': 'OPEN_CHAT', 'friendshipId': 'f1'},
  createdAt: _now.subtract(Duration(minutes: minutesAgo)),
  isRead: read,
);

final _feed = StateProvider<NotificationFeed>(
  (ref) => const NotificationFeed(status: FeedStatus.ready),
);

class _Rig {
  _Rig(this.container, this.notes, this.visited);
  final ProviderContainer container;
  final _Notes notes;
  final List<String> visited;

  _Friends get friends => container.read(friendProvider) as _Friends;
  set feed(NotificationFeed value) =>
      container.read(_feed.notifier).state = value;
}

Future<_Rig> _pump(
  WidgetTester tester, {
  NotificationFeed feed = const NotificationFeed(status: FeedStatus.ready),
  List<AppNotification> rows = const [],
  TicketAnswer? answer,
  bool still = false,
  double textScale = 1,
  FakePhone? lockedPhone,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final notes = _Notes(rows);
  final visited = <String>[];
  final container = ProviderContainer(
    overrides: [
      if (lockedPhone == null) unlockedMoneyAccess(),
      if (lockedPhone != null) ...[
        phoneLockProvider.overrideWithValue(lockedPhone),
        appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
      ],
      notificationProvider.overrideWith((ref) => notes),
      notificationLoadProvider.overrideWith(
        (ref) => NotificationLoadState.loaded,
      ),
      friendProvider.overrideWith((ref) => _Friends(ref)),
      notificationNowProvider.overrideWithValue(() => _now),
      _feed.overrideWith((ref) => feed),
      notificationFeedProvider.overrideWith((ref) => ref.watch(_feed)),
      if (answer != null) ticketAnswerProvider.overrideWithValue(answer),
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: '/center',
    routes: [
      GoRoute(
        path: '/center',
        builder: (_, _) => const NotificationHubScreen(),
      ),
    ],
    errorBuilder: (_, state) {
      visited.add(state.uri.toString());
      return Scaffold(body: Text('page ${state.uri}'));
    },
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return _Rig(container, notes, visited);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  AppNotification notice({bool unsupported = false}) => AppNotification(
    id: 'system-1',
    title: 'Store hours',
    body:
        'Saturday opening times have changed. Please check with the desk before travelling to the outlet this weekend.',
    createdAt: _now,
    category: NotificationCategory.system,
    actionPayload: unsupported ? const {'action': 'FUTURE_ACTION'} : null,
  );

  for (final unsupported in [false, true]) {
    testWidgets(
      'system notice expands inline and can undo clear, unsupported $unsupported',
      (tester) async {
        final n = notice(unsupported: unsupported);
        final rig = await _pump(tester, rows: [n]);
        expect(tester.widget<Text>(find.text(n.body)).maxLines, 2);
        await tester.tap(find.text(n.title));
        await tester.pumpAndSettle();
        expect(rig.notes.read, [n.id]);
        expect(rig.visited, isEmpty);
        expect(tester.widget<Text>(find.text(n.body)).maxLines, isNull);
        expect(
          find.text(
            unsupported ? 'The linked action is unavailable.' : 'System notice',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(find.text(n.title), findsNothing);
        await tester.tap(find.text('Undo'));
        await tester.pump(const Duration(seconds: 6));
        expect(rig.notes.deleted, isEmpty);
        expect(find.text(n.title), findsOneWidget);
      },
    );
  }

  for (final still in [false, true]) {
    testWidgets(
      'another swipe closes the previous strip before release, still $still',
      (tester) async {
        final first = notice();
        final second = AppNotification(
          id: 'system-2',
          title: 'Store update',
          body: 'The store has reopened.',
          createdAt: _now.subtract(const Duration(minutes: 1)),
          category: NotificationCategory.system,
        );
        final rig = await _pump(tester, rows: [first, second], still: still);
        final previous = find.byKey(
          const ValueKey('notification-swipe-delete-system-1'),
        );
        final next = find.byKey(
          const ValueKey('notification-swipe-delete-system-2'),
        );
        await tester.drag(find.text(first.title), const Offset(-84, 0));
        await tester.pumpAndSettle();
        expect(previous, findsOneWidget);

        final finger = await tester.startGesture(
          tester.getCenter(find.text(second.title)),
        );
        await finger.moveBy(const Offset(-26, 0));
        await finger.moveBy(const Offset(-50, 0));
        await tester.pump();
        expect(previous, findsNothing);
        expect(next, findsOneWidget);
        expect(rig.notes.deleted, isEmpty);

        await finger.up();
        await tester.pumpAndSettle();
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(find.text(first.title), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await tester.pump(const Duration(seconds: 6));
        expect(find.text(second.title), findsOneWidget);
        expect(rig.notes.deleted, isEmpty);
        expect(rig.notes.read, isEmpty);
        expect(rig.visited, isEmpty);
      },
    );
  }

  testWidgets('a normal thumb swipe clears a read account notice with undo', (
    tester,
  ) async {
    final n = AppNotification(
      id: 'read-alert',
      title: 'Login reviewed',
      body: 'Your account activity is available.',
      category: NotificationCategory.securityAccount,
      createdAt: _now,
      isRead: true,
    );
    final rig = await _pump(tester, rows: [n]);
    await tester.drag(find.text(n.title), const Offset(-150, 0));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(rig.notes.deleted, [n.id]);
    expect(rig.notes.read, isEmpty);
    expect(rig.visited, isEmpty);
  });

  testWidgets('unavailable order alerts expose full text and soft clear', (
    tester,
  ) async {
    final n = AppNotification(
      id: 'order-update',
      title: 'Your delivery',
      body: notice().body,
      category: NotificationCategory.money,
      actionPayload: const {'action': 'FUTURE_ORDER_UPDATE'},
      createdAt: _now,
    );
    final rig = await _pump(tester, rows: [n]);
    await tester.tap(find.text(n.title));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.text(n.body)).maxLines, isNull);
    expect(rig.notes.read, [n.id]);
    expect(rig.visited, isEmpty);
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(seconds: 6));
    expect(rig.notes.deleted, isEmpty);
    expect(find.text(n.title), findsOneWidget);
  });

  for (final refused in [true, false]) {
    testWidgets('swiping a system notice waits for undo, refused $refused', (
      tester,
    ) async {
      final n = notice();
      final rig = await _pump(tester, rows: [n]);
      if (refused) rig.notes.refuses = {n.id};
      await tester.drag(find.text(n.title), const Offset(-260, 0));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget);
      expect(rig.notes.deleted, isEmpty);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(rig.notes.deleted, [n.id]);
      expect(rig.notes.read, isEmpty);
      expect(find.text(n.title), refused ? findsOneWidget : findsNothing);
      expect(
        find.text("Couldn't remove that. It is back in your list."),
        refused ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets(
    'a button works until the server answers, then says what it did',
    (tester) async {
      final server = Completer<String>();
      final asked = <NeedsYouVerb>[];
      final rig = await _pump(
        tester,
        feed: NotificationFeed(
          needs: [_request('r1', 'Esi'), _request('r2', 'Kofi')],
          status: FeedStatus.ready,
        ),
        rows: [
          AppNotification(
            id: 'n1',
            title: 'Friend request',
            body: 'From Esi',
            category: NotificationCategory.social,
            actionPayload: const {
              'action': 'OPEN_FRIEND_REQUEST',
              'friendshipId': 'r1',
            },
            createdAt: _now,
          ),
        ],
        answer: (item, verb) {
          asked.add(verb);
          return server.future;
        },
      );
      expect(find.text('2 need you'), findsOneWidget);

      final accept = find.byKey(const ValueKey('ticket-primary-friend:r1'));
      await tester.tap(accept);
      await tester.pump();
      expect(find.text('Working\u2026'), findsOneWidget);
      // Nothing is claimed yet, and pressing again asks nothing again.
      expect(find.text('You and Esi are now connected'), findsNothing);
      await tester.tap(accept, warnIfMissed: false);
      await tester.tap(
        find.byKey(const ValueKey('ticket-secondary-friend:r1')),
        warnIfMissed: false,
      );
      expect(asked, [NeedsYouVerb.acceptFriend]);
      expect(rig.notes.read, isEmpty);

      server.complete('You and Esi are now connected');
      await tester.pump();
      rig.feed = NotificationFeed(
        needs: [_request('r2', 'Kofi')],
        status: FeedStatus.ready,
      );
      await tester.pumpAndSettle();
      expect(find.text('You and Esi are now connected'), findsOneWidget);
      expect(find.text('Esi wants to connect'), findsNothing);
      expect(find.text('Kofi wants to connect'), findsOneWidget);
      expect(find.text('1 needs you'), findsOneWidget);
      // The notification that brought the request has done its job.
      expect(rig.notes.read, ['n1']);
    },
  );

  testWidgets('a refusal stays on the ticket in plain words', (tester) async {
    var tries = 0;
    await _pump(
      tester,
      feed: NotificationFeed(
        needs: [_request('r1', 'Esi')],
        status: FeedStatus.ready,
      ),
      answer: (item, verb) async {
        tries++;
        throw ApiException(
          message: 'This request was taken back.',
          statusCode: 409,
        );
      },
    );
    await tester.tap(find.byKey(const ValueKey('ticket-primary-friend:r1')));
    await tester.pumpAndSettle();
    expect(find.text('This request was taken back.'), findsOneWidget);
    expect(find.text('Esi wants to connect'), findsOneWidget);
    expect(find.text('Working\u2026'), findsNothing);
    // It can be tried again.
    await tester.tap(find.byKey(const ValueKey('ticket-primary-friend:r1')));
    await tester.pumpAndSettle();
    expect(tries, 2);
  });

  testWidgets('a raw server fault is never printed on a ticket', (
    tester,
  ) async {
    await _pump(
      tester,
      feed: NotificationFeed(
        needs: [_request('r1', 'Esi')],
        status: FeedStatus.ready,
      ),
      answer: (item, verb) async =>
          throw Exception('Failed to accept: {"error":"P2002"}'),
    );
    await tester.tap(find.byKey(const ValueKey('ticket-primary-friend:r1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('P2002'), findsNothing);
    expect(find.text('That did not go through. Try again.'), findsOneWidget);
  });

  testWidgets('a report is asked twice before anything is sent', (
    tester,
  ) async {
    final asked = <NeedsYouVerb>[];
    await _pump(
      tester,
      feed: const NotificationFeed(
        needs: [
          NeedsYouItem(
            key: 'answerBoarding:t1',
            id: 't1',
            title: 'Was this you?',
            detail: 'Boarded by ID check',
            icon: Icons.lock,
            color: 0xFFB91C1C,
            primary: NeedsYouButton(
              'That was me',
              NeedsYouVerb.confirmBoarding,
            ),
            secondary: NeedsYouButton(
              'Not me',
              NeedsYouVerb.reportBoarding,
              askAgain: 'Report that someone else boarded?',
            ),
          ),
        ],
        status: FeedStatus.ready,
      ),
      answer: (item, verb) async {
        asked.add(verb);
        return 'Reported.';
      },
    );
    final notMe = find.byKey(
      const ValueKey('ticket-secondary-answerBoarding:t1'),
    );
    await tester.tap(notMe);
    await tester.pumpAndSettle();
    expect(find.text('Report that someone else boarded?'), findsOneWidget);
    expect(asked, isEmpty);
    await tester.tap(
      find.byKey(const ValueKey('ticket-back-answerBoarding:t1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Boarded by ID check'), findsOneWidget);
    await tester.tap(notMe);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('ticket-confirm-answerBoarding:t1')),
    );
    await tester.pumpAndSettle();
    expect(asked, [NeedsYouVerb.reportBoarding]);
  });

  testWidgets('with money locked, refusing to pay asks and a friend does not', (
    tester,
  ) async {
    final asked = <NeedsYouVerb>[];
    final phone = FakePhone();
    await _pump(
      tester,
      lockedPhone: phone,
      feed: NotificationFeed(
        needs: [
          const NeedsYouItem(
            key: 'transfer:t1',
            id: 't1',
            title: 'Kofi asks for money',
            detail: 'For lunch',
            icon: Icons.lock,
            color: 0xFFB91C1C,
            primary: NeedsYouButton('Decline', NeedsYouVerb.declineTransfer),
          ),
          _request('r1', 'Ama'),
        ],
        status: FeedStatus.ready,
      ),
      answer: (item, verb) async {
        asked.add(verb);
        return 'Done.';
      },
    );
    await tester.tap(find.byKey(const ValueKey('ticket-primary-transfer:t1')));
    await tester.pumpAndSettle();
    expect(unlockPage(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('unlock-close')));
    await tester.pumpAndSettle();
    expect(asked, isEmpty);

    final accept = find.byKey(
      ValueKey('ticket-primary-${_request('r1', 'Ama').key}'),
    );
    await tester.ensureVisible(accept);
    await tester.pumpAndSettle();
    await tester.tap(accept);
    await tester.pumpAndSettle();
    expect(asked, [NeedsYouVerb.acceptFriend]);
    expect(phone.asked, 1);
  });

  testWidgets('a ticket that opens a page leaves the center behind it', (
    tester,
  ) async {
    final rig = await _pump(
      tester,
      feed: NotificationFeed(
        needs: moneyAskTickets(const [
          MoneyAsk(
            id: 'pr1',
            name: 'Kofi',
            amount: '45.00',
            currency: 'GHS',
            transfer: false,
          ),
        ]),
        status: FeedStatus.ready,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('ticket-primary-request:pr1')));
    await tester.pumpAndSettle();
    expect(rig.visited, contains('/payment-requests'));
  });

  testWidgets('with reduced motion a settled ticket is simply gone', (
    tester,
  ) async {
    final rig = await _pump(
      tester,
      still: true,
      feed: NotificationFeed(
        needs: [_request('r1', 'Esi')],
        status: FeedStatus.ready,
      ),
    );
    rig.feed = const NotificationFeed(status: FeedStatus.ready);
    await tester.pump();
    await tester.pump();
    expect(find.text('Esi wants to connect'), findsNothing);
    expect(find.text('Nothing is waiting for you.'), findsOneWidget);
  });

  testWidgets('"nothing" is said only when every list answered', (
    tester,
  ) async {
    final rig = await _pump(
      tester,
      feed: const NotificationFeed(status: FeedStatus.loading),
    );
    expect(find.text('Nothing is waiting for you.'), findsNothing);
    rig.feed = const NotificationFeed(status: FeedStatus.failed);
    await tester.pumpAndSettle();
    expect(find.text('Nothing is waiting for you.'), findsNothing);
    expect(
      find.text("Couldn't check what is waiting for you."),
      findsOneWidget,
    );
    expect(
      tester
          .getSize(find.byKey(const ValueKey('notification-feed-retry')))
          .height,
      greaterThanOrEqualTo(48),
    );
    rig.feed = const NotificationFeed(status: FeedStatus.ready);
    await tester.pumpAndSettle();
    expect(find.text('Nothing is waiting for you.'), findsOneWidget);
  });

  group('happening now', () {
    LiveItem order(String stage, {DateTime? at}) => liveOrders(
      [
        {
          'id': 'o1',
          'status': 'PAID',
          'fulfilment': 'DELIVERY',
          'shopStage': stage,
          'businessProfile': {'businessName': 'Corner Kitchen'},
        },
      ],
      arrivals: {'o1': ?at},
    ).single;

    testWidgets('the card moves on in place, and only when the store does', (
      tester,
    ) async {
      final rig = await _pump(
        tester,
        feed: NotificationFeed(
          live: [order('ACCEPTED')],
          status: FeedStatus.ready,
        ),
      );
      expect(find.text('1 happening now'), findsOneWidget);
      final rider = find.byKey(const ValueKey('notification-live-rider'));
      final before = tester.getCenter(rider).dx;
      await tester.pump(const Duration(seconds: 5));
      expect(tester.getCenter(rider).dx, before);

      rig.feed = NotificationFeed(
        live: [
          order('OUT_FOR_DELIVERY', at: _now.add(const Duration(minutes: 12))),
        ],
        status: FeedStatus.ready,
      );
      await tester.pumpAndSettle();
      expect(tester.getCenter(rider).dx, greaterThan(before));
      expect(find.text('Your order is on the way'), findsOneWidget);
      expect(find.text('12 min'), findsOneWidget);
    });

    testWidgets('a time that has passed is not shown', (tester) async {
      await _pump(
        tester,
        feed: NotificationFeed(
          live: [
            order(
              'OUT_FOR_DELIVERY',
              at: _now.subtract(const Duration(minutes: 3)),
            ),
          ],
          status: FeedStatus.ready,
        ),
      );
      expect(find.text('away'), findsNothing);
      expect(find.text('Your order is on the way'), findsOneWidget);
    });
  });

  group('messages from one chat', () {
    List<AppNotification> chat() => [
      _message('m1', 'Are you coming?', minutesAgo: 1),
      _message('m2', 'We saved you a seat', minutesAgo: 4),
      _message('m3', 'Hello', minutesAgo: 9, read: true),
    ];

    testWidgets('are one row that opens to show each of them', (tester) async {
      final rig = await _pump(tester, rows: chat());
      expect(
        find.byKey(const ValueKey('notification-stack-chat:f1')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const ValueKey('notification-stack-count')),
                matching: find.byType(Text),
              ),
            )
            .data,
        '2',
      );
      expect(find.text('We saved you a seat'), findsNothing);
      await tester.tap(find.text('Are you coming?'));
      await tester.pumpAndSettle();
      expect(find.text('We saved you a seat'), findsOneWidget);
      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('Open chat'), findsOneWidget);
      // Looking is not reading: that happens when the chat is opened.
      expect(rig.notes.read, isEmpty);
    });

    Future<void> swipe(WidgetTester tester) async {
      await tester.drag(find.text('Are you coming?'), const Offset(-120, 0));
      await tester.pumpAndSettle();
    }

    testWidgets('are cleared together', (tester) async {
      final rig = await _pump(tester, rows: chat());
      await swipe(tester);
      await tester.tap(
        find.byKey(const ValueKey('notification-swipe-dismiss-stack-chat:f1')),
      );
      await tester.pumpAndSettle();
      expect(rig.notes.deleted, ['m1', 'm2', 'm3']);
      expect(find.text('Cleared'), findsOneWidget);
      expect(find.text('Are you coming?'), findsNothing);
    });

    testWidgets('say so when some could not be cleared', (tester) async {
      final rig = await _pump(tester, rows: chat());
      rig.notes.refuses = {'m2'};
      await swipe(tester);
      await tester.tap(
        find.byKey(const ValueKey('notification-swipe-dismiss-stack-chat:f1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Cleared'), findsNothing);
      expect(find.textContaining("Couldn't remove 1 of 3"), findsOneWidget);
      expect(find.text('We saved you a seat'), findsOneWidget);
    });

    testWidgets('are muted by muting the chat once', (tester) async {
      final rig = await _pump(tester, rows: chat());
      await swipe(tester);
      await tester.tap(
        find.byKey(const ValueKey('notification-swipe-mute-stack-chat:f1')),
      );
      await tester.pumpAndSettle();
      expect(rig.friends.preferences, [('f1', true)]);
      expect(find.text('Chat muted'), findsOneWidget);
    });
  });

  testWidgets('settings open over the page', (tester) async {
    final rig = await _pump(tester);
    await tester.tap(find.byKey(const ValueKey('notifications-settings')));
    await tester.pumpAndSettle();
    expect(rig.visited, contains('/notification-preferences'));
  });

  testWidgets('nothing overflows with text at twice the size', (tester) async {
    await _pump(
      tester,
      textScale: 2,
      feed: NotificationFeed(
        needs: [_request('r1', 'Esi'), _request('r2', 'Kofi')],
        live: liveOrders(
          [
            {
              'id': 'o1',
              'status': 'PAID',
              'fulfilment': 'DELIVERY',
              'shopStage': 'OUT_FOR_DELIVERY',
              'businessProfile': {'businessName': 'Corner Kitchen'},
            },
          ],
          arrivals: {'o1': _now.add(const Duration(minutes: 12))},
        ),
        status: FeedStatus.failed,
      ),
      rows: [
        _message('m1', 'Are you coming to the market with us today?'),
        _message('m2', 'We saved you a seat'),
      ],
    );
    expect(tester.takeException(), isNull);
    for (final key in ['ticket-primary-friend:r1', 'notification-chip-all']) {
      expect(
        tester.getSize(find.byKey(ValueKey(key))).height,
        greaterThanOrEqualTo(48),
        reason: key,
      );
    }
  });
}
