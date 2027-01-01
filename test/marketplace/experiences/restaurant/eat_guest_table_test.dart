import 'package:azaman/marketplace/experiences/restaurant/eat_guest_table.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Host extends AuthProvider {
  @override
  User get user => User(
    id: 'first',
    username: 'kitchenhost',
    displayName: 'Kofi',
    email: '',
    token: '',
    role: 'USER',
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> show(
    WidgetTester tester,
    int guests, {
    VoidCallback? onMore,
    VoidCallback? onLess,
    double width = 340,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith((ref) => _Host())],
        child: MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                disableAnimations: true,
                textScaler: TextScaler.linear(1.5),
              ),
              child: SizedBox(
                width: width,
                child: EatGuestTable(
                  guests: guests,
                  onMore: onMore,
                  onLess: onLess,
                  ink: Colors.black,
                  gold: Colors.amber,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('only the host has a name and guests are numbered in order', (
    t,
  ) async {
    await show(t, 8, width: 260);
    final seats = t.widgetList<ChatAvatar>(find.byType(ChatAvatar)).toList();
    expect(seats, hasLength(8));
    expect(seats.first.name, 'Kofi');
    for (var i = 1; i < 8; i++) {
      expect(seats[i].name, '${i + 1}');
      expect(seats[i].imageUrl, isNull);
    }
    expect(find.bySemanticsLabel('8 guests including you'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('the guest controls respect the count and the order lock', (
    t,
  ) async {
    var delta = 0;
    final less = find.byTooltip('One fewer guest');
    final more = find.byTooltip('One more guest');
    await show(t, 1, onLess: () => delta--, onMore: () => delta++);
    expect(t.getSize(more).shortestSide, greaterThanOrEqualTo(48));
    await t.tap(less);
    await t.tap(more);
    expect(delta, 1);
    await show(t, 8, onLess: () => delta--, onMore: () => delta++);
    await t.tap(more);
    await t.tap(less);
    expect(delta, 0);
    await show(t, 2);
    await t.tap(more);
    await t.tap(less);
    expect(delta, 0);
  });
}
