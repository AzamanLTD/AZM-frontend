// The notification hub tells the truth about what is waiting: unread is counted
// from the real rows, an empty inbox shows a dash (not a claim of zero), rows
// group by day, chips filter by category with their counts, only rows that
// really open something carry an action word, and swiping marks a row read.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/screens/notification_hub_screen.dart';

class _FakeNotifications extends StateNotifier<List<AppNotification>>
    implements NotificationNotifier {
  _FakeNotifications(super.initial);

  final List<String> read = [];
  final List<String> deleted = [];

  /// What the server answers to a dismissal.
  bool deleteOk = true;
  int refreshed = 0;

  @override
  Future<bool> deleteNotification(String id) async {
    deleted.add(id);
    if (deleteOk) {
      state = [for (final n in state) if (n.id != id) n];
    }
    return deleteOk;
  }

  @override
  void markAsRead(String id) {
    read.add(id);
    state = [
      for (final n in state)
        if (n.id == id)
          AppNotification(
            id: n.id,
            title: n.title,
            body: n.body,
            category: n.category,
            actionPayload: n.actionPayload,
            createdAt: n.createdAt,
            isRead: true,
          )
        else
          n,
    ];
  }

  @override
  Future<int?> markAllAsRead() async => 0;

  @override
  Future<void> refresh() async => refreshed++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AppNotification _n(
  String id,
  String title,
  NotificationCategory category, {
  required DateTime at,
  bool isRead = false,
  Map<String, dynamic>? payload,
}) => AppNotification(
  id: id,
  title: title,
  body: 'Body of $title',
  category: category,
  actionPayload: payload,
  createdAt: at,
  isRead: isRead,
);

Future<_FakeNotifications> _pump(
  WidgetTester tester,
  List<AppNotification> rows, {
  NotificationLoadState load = NotificationLoadState.loaded,
}) async {
  tester.view.physicalSize = const Size(900, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final fake = _FakeNotifications(rows);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notificationProvider.overrideWith((ref) => fake),
        notificationLoadProvider.overrideWith((ref) => load),
      ],
      child: const MaterialApp(home: NotificationHubScreen()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return fake;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'azaman_theme': 1});
  });

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 12);
  final yesterday = today.subtract(const Duration(days: 1));
  final older = today.subtract(const Duration(days: 9));

  testWidgets(
    'confirmed owner activity displays a handle and vertical without a buyer profile link',
    (tester) async {
      final rows = [
        for (final purchase in [false, true])
          AppNotification.fromJson({
            'id': purchase ? 'purchase' : 'signup',
            'category': 'ADMIN_SYSTEM',
            'title': purchase
                ? 'Shop purchase completed'
                : 'New Azaman account',
            'body': purchase
                ? 'A customer completed a purchase in Shop.'
                : '@ama joined Azaman.',
            'actionPayload': {
              'type': purchase ? 'OWNER_PURCHASE' : 'OWNER_SIGNUP',
            },
            'createdAt': today.toUtc().toIso8601String(),
          }),
      ];
      await _pump(tester, rows);
      expect(
        rows.every((row) => row.category == NotificationCategory.system),
        isTrue,
      );
      expect(find.text('@ama joined Azaman.'), findsOneWidget);
      expect(find.text('Shop purchase completed'), findsOneWidget);
      expect(find.text('2 unread'), findsOneWidget);
      expect(find.text('Open'), findsNothing);
    },
  );

  List<AppNotification> sample() => [
    _n(
      'a',
      'Susu due',
      NotificationCategory.money,
      at: today,
      payload: {'action': 'OPEN_SUSU', 'susuId': 'susu-1'},
    ),
    _n(
      'b',
      'Order moving',
      NotificationCategory.money,
      at: today,
      payload: {'action': 'OPEN_ORDER', 'orderId': 'o1'},
    ),
    _n('c', 'New sign-in', NotificationCategory.securityAccount, at: yesterday),
    _n(
      'd',
      'Old welcome',
      NotificationCategory.system,
      at: older,
      isRead: true,
    ),
  ];

  testWidgets('groups rows by day, newest day first', (tester) async {
    await _pump(tester, sample());
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    final todayY = tester.getTopLeft(find.text('Today')).dy;
    final yesterdayY = tester.getTopLeft(find.text('Yesterday')).dy;
    expect(todayY, lessThan(yesterdayY));
    expect(find.text('Susu due'), findsOneWidget);
    expect(find.text('Old welcome'), findsOneWidget);
  });

  testWidgets('the unread count comes from the real rows', (tester) async {
    await _pump(tester, sample());
    expect(find.text('3 unread'), findsOneWidget);
    expect(find.byKey(const ValueKey('notification-unread-dot')), findsNWidgets(3));
  });

  testWidgets('category chips carry counts and filter the list', (tester) async {
    await _pump(tester, sample());
    String? count(String chip) => tester
        .widget<Text>(find.byKey(ValueKey('notification-chip-count-$chip')))
        .data;
    expect(count('money'), '1');
    expect(count('orders'), '1');
    expect(count('security'), '1');
    await tester.tap(find.byKey(const ValueKey('notification-chip-money')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Susu due'), findsOneWidget);
    // The server filed the order's notification under money; it opens an
    // order, so it is found under Orders and nowhere twice.
    expect(find.text('Order moving'), findsNothing);
    expect(find.text('New sign-in'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('notification-chip-orders')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Order moving'), findsOneWidget);
    expect(find.text('Susu due'), findsNothing);
  });

  testWidgets('an empty category says so, never an invented row', (tester) async {
    await _pump(tester, sample());
    await tester.tap(find.text('People'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Nothing in People'), findsOneWidget);
  });

  testWidgets('only rows that open something carry an action word', (tester) async {
    await _pump(tester, sample());
    expect(find.text('Open'), findsOneWidget); // the Susu row
    expect(find.text('Track'), findsOneWidget); // the order row
    // The sign-in row is informational: no action word on it.
    final signIn = find.ancestor(
      of: find.text('New sign-in'),
      matching: find.byType(Row),
    );
    expect(
      find.descendant(of: signIn.first, matching: find.text('Open')),
      findsNothing,
    );
  });

  testWidgets('a long swipe right on a plain unread notice marks it read', (
    tester,
  ) async {
    final fake = await _pump(tester, [
      _n('p', 'Plain notice', NotificationCategory.system, at: today),
    ]);
    await tester.drag(find.text('Plain notice'), const Offset(450, 0));
    await tester.pumpAndSettle();
    expect(fake.read, contains('p'));
    // The row is still there (read), and the unread count went down.
    expect(find.text('Plain notice'), findsOneWidget);
    expect(find.text('All caught up'), findsOneWidget);
  });

  testWidgets('swiping left offers Clear, which removes the row on the server', (
    tester,
  ) async {
    final fake = await _pump(tester, sample());
    await tester.drag(find.text('Susu due'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notification-swipe-dismiss-a')));
    await tester.pumpAndSettle();
    expect(fake.deleted, ['a']);
    expect(find.text('Susu due'), findsNothing);
    expect(find.text('Cleared'), findsOneWidget);
  });

  testWidgets('a refused dismissal is reported as refused, not as done', (
    tester,
  ) async {
    final fake = await _pump(tester, sample());
    fake.deleteOk = false;
    await tester.drag(find.text('Susu due'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notification-swipe-dismiss-a')));
    await tester.pumpAndSettle();
    expect(find.text('Cleared'), findsNothing);
    expect(find.textContaining("Couldn't remove that"), findsOneWidget);
    expect(find.text('Susu due'), findsOneWidget);
  });

  testWidgets('each row offers only the buttons that exist for it', (
    tester,
  ) async {
    await _pump(tester, sample());
    // A security alert is reviewed, never swiped away: no left buttons.
    await tester.drag(find.text('New sign-in'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-swipe-dismiss-c')), findsNothing);
    expect(find.byKey(const ValueKey('notification-swipe-delete-c')), findsNothing);
    // An order tracks on the right.
    await tester.drag(find.text('Order moving'), const Offset(70, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-swipe-track-b')), findsOneWidget);
  });

  testWidgets('an empty inbox shows a dash, not a claim of zero', (tester) async {
    await _pump(tester, const []);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(find.text('0 unread'), findsNothing);
  });

  testWidgets('everything read says all caught up', (tester) async {
    await _pump(tester, [
      _n('z', 'Read one', NotificationCategory.chat, at: today, isRead: true),
    ]);
    expect(find.text('All caught up'), findsOneWidget);
    expect(find.byKey(const ValueKey('notification-unread-dot')), findsNothing);
    expect(find.byKey(const ValueKey('notifications-mark-all')), findsNothing);
  });

  testWidgets('while the first answer is on its way it shows a stand-in, not an empty claim', (
    tester,
  ) async {
    await _pump(tester, const [], load: NotificationLoadState.loading);
    expect(find.byKey(const ValueKey('notification-skeleton')), findsOneWidget);
    expect(find.text('No notifications yet'), findsNothing);
    expect(find.text('All caught up'), findsNothing);
    expect(find.text('\u2014'), findsOneWidget);
  });

  testWidgets('when the server could not be reached it says so and retries', (
    tester,
  ) async {
    final fake = await _pump(tester, const [], load: NotificationLoadState.failed);
    expect(find.text("Couldn't load notifications"), findsOneWidget);
    expect(find.text('No notifications yet'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(fake.refreshed, 1);
  });

  testWidgets('a failed refresh keeps the rows and says what it could not do', (
    tester,
  ) async {
    await _pump(tester, sample(), load: NotificationLoadState.failed);
    expect(find.text('Susu due'), findsOneWidget);
    expect(find.textContaining("Couldn't refresh"), findsOneWidget);
  });

  testWidgets('older days fall under This week and Earlier', (tester) async {
    final fake = DateTime.now();
    await _pump(tester, [
      _n('w', 'Midweek', NotificationCategory.system,
          at: DateTime(fake.year, fake.month, fake.day, 12).subtract(const Duration(days: 4))),
      _n('e', 'Long ago', NotificationCategory.system,
          at: DateTime(fake.year, fake.month, fake.day, 12).subtract(const Duration(days: 30))),
    ]);
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('Earlier'), findsOneWidget);
  });

  testWidgets('before anything has been asked it is not an answer either', (
    tester,
  ) async {
    await _pump(tester, const [], load: NotificationLoadState.idle);
    expect(find.byKey(const ValueKey('notification-skeleton')), findsOneWidget);
    expect(find.text('No notifications yet'), findsNothing);
  });
}
