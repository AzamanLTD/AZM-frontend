// The day headings and the states that are not rows.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/notifications/notification_states.dart';

void main() {
  final now = DateTime(2026, 12, 16, 15);

  group('day headings', () {
    test('today, yesterday, this week and earlier', () {
      expect(notificationDayLabel(DateTime(2026, 12, 16, 0, 5), now), 'Today');
      expect(
        notificationDayLabel(DateTime(2026, 12, 15, 23, 59), now),
        'Yesterday',
      );
      expect(notificationDayLabel(DateTime(2026, 12, 12, 9), now), 'This week');
      expect(notificationDayLabel(DateTime(2026, 12, 9, 9), now), 'Earlier');
      expect(notificationDayLabel(DateTime(2026, 1, 3), now), 'Earlier');
    });

    test('a notification dated in the future is still today', () {
      expect(notificationDayLabel(DateTime(2026, 12, 17), now), 'Today');
    });

    test('the order covers every heading', () {
      expect(notificationDayOrder, [
        'Today',
        'Yesterday',
        'This week',
        'Earlier',
      ]);
    });
  });

  testWidgets('the retry button is 48dp tall and runs the callback', (
    tester,
  ) async {
    var tries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NotificationMessage(
            icon: Icons.wifi_off,
            title: "Couldn't load notifications",
            body: 'Check your connection, then try again.',
            ink: Colors.black,
            inkSecondary: Colors.grey,
            actionLabel: 'Try again',
            onAction: () => tries++,
          ),
        ),
      ),
    );
    final retry = find.byKey(const ValueKey('notification-retry'));
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));
    await tester.tap(retry);
    expect(tries, 1);
  });

  testWidgets('the stale banner offers a 48dp retry', (tester) async {
    var tries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NotificationStaleBanner(
            ink: Colors.black,
            inkSecondary: Colors.grey,
            onRetry: () => tries++,
          ),
        ),
      ),
    );
    expect(find.textContaining("Couldn't refresh"), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(tries, 1);
    final box = tester.getSize(
      find.byKey(const ValueKey('notification-stale-banner')),
    );
    expect(box.height, greaterThanOrEqualTo(48));
  });

  testWidgets('the skeleton draws the stand-in rows', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: NotificationSkeleton(color: Colors.grey)),
      ),
    );
    expect(find.byKey(const ValueKey('notification-skeleton')), findsOneWidget);
  });
}
