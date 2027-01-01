// The bell's panel shows the same Notification Center as the page, and still
// opens, follows the finger and leaves the way it always did.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/screens/notifications/notification_feed.dart';
import 'package:azaman/screens/notifications/notification_ticket_actions.dart';
import 'package:azaman/widgets/notification_overlay.dart';

final _now = DateTime(2026, 12, 24, 10);

class _Notes extends StateNotifier<List<AppNotification>>
    implements NotificationNotifier {
  _Notes(super.initial);

  /// Whether the server agrees to clear a notification.
  bool clears = true;

  @override
  Future<bool> deleteNotification(String id) async {
    if (!clears) return false;
    state = [
      for (final n in state)
        if (n.id != id) n,
    ];
    return true;
  }

  @override
  void markAsRead(String id) => state = [
    for (final n in state) n.id == id ? n.copyWith(isRead: true) : n,
  ];

  @override
  Future<void> refresh() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _feed = NotificationFeed(
  status: FeedStatus.ready,
  needs: friendRequestTickets([
    {
      'id': 'r1',
      'requester': {'displayName': 'Esi'},
    },
  ]),
  live: const [
    LiveItem(
      kind: LiveKind.trip,
      id: 't1',
      title: 'Accra to Kumasi',
      status: 'Leaves tomorrow at 06:30',
      vehicleType: 'COACH',
      route: '/trips/t1',
    ),
  ],
);

AppNotification _row(String id, {bool read = false}) => AppNotification(
  id: id,
  title: 'Title $id',
  body: 'Body $id',
  category: NotificationCategory.general,
  createdAt: _now.subtract(const Duration(minutes: 5)),
  isRead: read,
);

class _Rig {
  _Rig(this.notes, this.visited, this.page);
  final _Notes notes;
  final List<String> visited;
  final BuildContext page;
}

Future<_Rig> _pump(
  WidgetTester tester, {
  List<AppNotification>? rows,
  TicketAnswer? answer,
  Size size = const Size(390, 1200),
  double textScale = 1,
  bool still = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final notes = _Notes(rows ?? [_row('n1'), _row('n2')]);
  final visited = <String>[];
  late BuildContext page;
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (_, _) => Scaffold(
          body: Builder(
            builder: (context) {
              page = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    ],
    errorBuilder: (_, state) {
      visited.add(state.uri.toString());
      return Scaffold(body: Text('page ${state.uri}'));
    },
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notificationProvider.overrideWith((ref) => notes),
        notificationLoadProvider.overrideWith(
          (ref) => NotificationLoadState.loaded,
        ),
        friendProvider.overrideWith(FriendProvider.new),
        notificationNowProvider.overrideWithValue(() => _now),
        notificationFeedProvider.overrideWith((ref) => _feed),
        if (answer != null) ticketAnswerProvider.overrideWithValue(answer),
      ],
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
  return _Rig(notes, visited, page);
}

Future<_Rig> _open(
  WidgetTester tester, {
  List<AppNotification>? rows,
  TicketAnswer? answer,
  Size size = const Size(390, 1200),
  double textScale = 1,
  bool still = false,
}) async {
  final rig = await _pump(
    tester,
    rows: rows,
    answer: answer,
    size: size,
    textScale: textScale,
    still: still,
  );
  NotificationOverlay.show(rig.page);
  await tester.pumpAndSettle();
  return rig;
}

final _panel = find.byType(NotificationOverlay);
final _title = find.text('Notifications');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the panel carries the tickets, the live cards and the list', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('Needs you'), findsOneWidget);
    expect(find.text('Esi wants to connect'), findsOneWidget);
    expect(find.text('Happening now'), findsOneWidget);
    expect(find.text('Accra to Kumasi'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Title n1'), findsOneWidget);
  });

  testWidgets('a ticket in the panel waits for the server too', (tester) async {
    final server = Completer<String>();
    await _open(tester, answer: (item, verb) => server.future);
    await tester.tap(find.byKey(const ValueKey('ticket-primary-friend:r1')));
    await tester.pump();
    expect(find.text('Working\u2026'), findsOneWidget);
    expect(find.text('You and Esi are now connected'), findsNothing);
    server.complete('You and Esi are now connected');
    await tester.pumpAndSettle();
    expect(find.text('You and Esi are now connected'), findsWidgets);
  });

  testWidgets('settings and live cards close the panel, then open', (
    tester,
  ) async {
    final rig = await _open(tester);
    await tester.tap(find.byKey(const ValueKey('notification-panel-settings')));
    await tester.pumpAndSettle();
    expect(_panel, findsNothing);
    expect(rig.visited, ['/notification-preferences']);

    GoRouter.of(rig.page).pop();
    await tester.pumpAndSettle();
    NotificationOverlay.show(rig.page);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accra to Kumasi'));
    await tester.pumpAndSettle();
    expect(_panel, findsNothing);
    expect(rig.visited.last, '/trips/t1');
  });

  testWidgets('a refused Clear is told on the panel, and the row is kept', (
    tester,
  ) async {
    final rig = await _open(tester);
    rig.notes.clears = false;
    Future<void> clear() async {
      await tester.timedDrag(
        find.text('Title n1'),
        const Offset(-110, 0),
        const Duration(milliseconds: 400),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pump();
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    await clear();
    final told = find.text("Couldn't remove that. It is back in your list.");
    expect(told, findsOneWidget);
    // On the panel itself: a snack bar would lie underneath it.
    expect(find.descendant(of: _panel, matching: told), findsOneWidget);
    expect(find.text('Title n1'), findsOneWidget);
    // The message leaves by itself.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(told, findsNothing);

    rig.notes.clears = true;
    await clear();
    expect(find.text('Title n1'), findsNothing);
    expect(find.text('Title n2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('mark all read is offered only while something is unread', (
    tester,
  ) async {
    await _open(tester, rows: [_row('n1', read: true)]);
    expect(
      find.byKey(const ValueKey('notification-panel-read-all')),
      findsNothing,
    );
  });

  testWidgets('the panel follows the finger, settles, and can be pushed away', (
    tester,
  ) async {
    final rig = await _pump(tester);
    final reveal = NotificationOverlay.beginReveal(rig.page)!;
    await tester.pump();
    final hidden = tester.getTopLeft(_title).dy;
    expect(hidden, lessThan(0));
    // One panel at a time.
    expect(NotificationOverlay.beginReveal(rig.page), isNull);

    reveal.update(0.5);
    await tester.pump();
    final half = tester.getTopLeft(_title).dy;
    expect(half, greaterThan(hidden));

    reveal.commit();
    await tester.pumpAndSettle();
    final open = tester.getTopLeft(_title).dy;
    expect(open, greaterThan(half));
    expect(open, greaterThanOrEqualTo(0));

    // Settled, it answers to a finger on its own header.
    final finger = await tester.startGesture(tester.getCenter(_title));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(tester.getTopLeft(_title).dy, lessThan(open));
    await finger.up();
    await tester.pumpAndSettle();
    expect(_panel, findsNothing);
  });

  testWidgets('let go, it closes from where the finger left it', (
    tester,
  ) async {
    await _open(tester);
    final open = tester.getTopLeft(_title).dy;
    final finger = await tester.startGesture(tester.getCenter(_title));
    for (var i = 0; i < 8; i++) {
      await finger.moveBy(const Offset(0, -25));
      await tester.pump(const Duration(milliseconds: 16));
    }
    var last = tester.getTopLeft(_title).dy;
    expect(last, lessThan(open - 120));
    await finger.up();
    // Never back down towards the open place, and gone within a quarter second.
    var frames = 0;
    while (_panel.evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 16));
      if (_panel.evaluate().isEmpty) break;
      final now = tester.getTopLeft(_title).dy;
      expect(now, lessThanOrEqualTo(last + 0.01), reason: 'frame $frames');
      last = now;
      expect(++frames, lessThan(16));
    }
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('moved a little, it goes back open from there', (tester) async {
    await _open(tester);
    final open = tester.getTopLeft(_title).dy;
    final finger = await tester.startGesture(tester.getCenter(_title));
    await finger.moveBy(const Offset(0, -20));
    await finger.moveBy(const Offset(0, -20));
    await tester.pump(const Duration(milliseconds: 200));
    final left = tester.getTopLeft(_title).dy;
    expect(left, lessThan(open));
    await finger.up();
    await tester.pump();
    expect(tester.getTopLeft(_title).dy, closeTo(left, 6));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_title).dy, closeTo(open, 0.5));
  });

  testWidgets('a finger catches it on the way out', (tester) async {
    await _open(tester);
    final open = tester.getTopLeft(_title).dy;
    await tester.tapAt(const Offset(200, 1180)); // the page under the panel
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    final going = tester.getTopLeft(_title).dy;
    expect(going, lessThan(open));
    // On the handle: a drag on the list is the list's own.
    final finger = await tester.startGesture(
      tester.getCenter(find.bySemanticsLabel('Close notifications')),
    );
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, 60));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await finger.up();
    await tester.pumpAndSettle();
    expect(_panel, findsOneWidget);
    expect(tester.getTopLeft(_title).dy, closeTo(open, 0.5));
  });

  testWidgets('moves that come before its first picture are not lost', (
    tester,
  ) async {
    final rig = await _pump(tester);
    final height =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final reveal = NotificationOverlay.beginReveal(rig.page)!..update(0.5);
    await tester.pump();
    final half = tester.getTopLeft(_title).dy;
    reveal.update(1);
    await tester.pump();
    expect(tester.getTopLeft(_title).dy - half, closeTo(height * 0.46, 1));
    reveal.cancel();
    await tester.pumpAndSettle();
    expect(_panel, findsNothing);

    // Let go in the very frame it began: it still goes away by itself.
    NotificationOverlay.beginReveal(rig.page)!
      ..update(0.1)
      ..cancel();
    await tester.pumpAndSettle();
    expect(_panel, findsNothing);
  });

  testWidgets('a reveal let go too early leaves nothing behind', (
    tester,
  ) async {
    final rig = await _pump(tester);
    final reveal = NotificationOverlay.beginReveal(rig.page)!;
    await tester.pump();
    reveal.update(0.2);
    await tester.pump();
    reveal.cancel();
    await tester.pumpAndSettle();
    expect(_panel, findsNothing);
  });

  testWidgets('a small phone with large type still fits', (tester) async {
    await _open(
      tester,
      size: const Size(320, 640),
      textScale: 1.6,
      still: true,
    );
    expect(tester.takeException(), isNull);
    expect(_title, findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('notification-panel-scroll')),
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
