// The one Profile page: it renders with nothing known (no network under test),
// shows dashes rather than invented figures, and carries its main actions.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/profile_screen.dart';

void main() {
  testWidgets('profile shows unknowns as dashes and keeps its actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: ProfileScreen())),
    );
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byKey(const ValueKey('profile-edit')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-share')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-photo')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-id-card')), findsOneWidget);
    // Nothing is known: the name and the handle read "—", never a guess.
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('profile-name'))).data,
      '—',
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('profile-handle'))).data,
      '—',
    );
    // The friends figure could not be read (no network under test): it is
    // unknown, so it shows a dash and never 0.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('profile-stat-friends')),
        matching: find.text('—'),
      ),
      findsOneWidget,
    );
    expect(find.text('0'), findsNothing);
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Bookings'), findsOneWidget);
  });
}
