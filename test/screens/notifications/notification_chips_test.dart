import 'package:azaman/screens/notifications/notification_chips.dart';
import 'package:azaman/screens/notifications/notification_groups.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'notification filters keep the chat discs, counts and full targets at double text size',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var selected = NotificationGroup.all;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(2),
                ),
                child: SizedBox(
                  width: 320,
                  child: StatefulBuilder(
                    builder: (_, change) => NotificationChips(
                      groups: [
                        for (final group in NotificationGroup.values)
                          (group, group == NotificationGroup.money ? 23 : 0),
                      ],
                      selected: selected,
                      onSelect: (group) => change(() => selected = group),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final group in NotificationGroup.values) {
        final chip = find.byKey(ValueKey('notification-chip-${group.name}'));
        final disc = find.byKey(
          ValueKey('notification-chip-disc-${group.name}'),
        );
        expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
        expect(
          tester.getSize(disc),
          const Size.square(InboxActionPills.iconDisc),
        );
        final fill =
            tester.widget<Container>(disc).decoration! as BoxDecoration;
        expect(fill.shape, BoxShape.circle);
        if (group == NotificationGroup.money) {
          expect(fill.color, InboxAction.send.color);
        }
        final scale = find.descendant(
          of: chip,
          matching: find.byType(AnimatedScale),
        );
        expect(tester.widget<AnimatedScale>(scale).duration, Duration.zero);
      }
      final money = find.byKey(const ValueKey('notification-chip-money'));
      await tester.ensureVisible(money);
      await tester.pumpAndSettle();
      await tester.tap(money);
      await tester.pump();
      expect(selected, NotificationGroup.money);
      expect(find.text('23'), findsOneWidget);
      expect(find.text('0'), findsNothing);
      expect(find.bySemanticsLabel('Money, 23'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
