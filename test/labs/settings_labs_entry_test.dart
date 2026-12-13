// Settings has a Labs entry that opens the Labs screen and states its status
// from the saved choices (the "—" unknown state is covered in the Labs screen
// and provider tests).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/labs_screen.dart';
import 'package:azaman/screens/settings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final tp = (await tester.runAsync(() async {
      final p = ThemeProvider();
      var guard = 0;
      while (!p.isLoaded && guard++ < 100) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      return p;
    }))!;
    final container = ProviderContainer(
      overrides: [
        themeProvider.overrideWith((ref) => tp),
        currentUserProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    return container;
  }

  Future<void> reveal(WidgetTester tester, Finder f) async {
    final state = tester.state<ScrollableState>(find.byType(Scrollable).first);
    var target = 0.0;
    while (f.evaluate().isEmpty && target <= state.position.maxScrollExtent) {
      state.position.jumpTo(target);
      await tester.pump(const Duration(milliseconds: 50));
      target += 300;
    }
    expect(f, findsWidgets);
    await tester.ensureVisible(f.first);
    await tester.pump(const Duration(milliseconds: 900));
  }

  testWidgets('entry reads "Off" by default once the choices are read', (
    tester,
  ) async {
    await pump(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await reveal(tester, find.text('Early features, off by default'));
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('entry counts flags that are on', (tester) async {
    await pump(tester, prefs: {kLabsKey: '{"live_activities":true}'});
    await tester.pump(const Duration(milliseconds: 100));
    await reveal(tester, find.text('Early features, off by default'));
    expect(find.text('1 on'), findsOneWidget);
  });

  testWidgets('tapping the entry opens the Labs screen', (tester) async {
    await pump(tester);
    final entry = find.text('Early features, off by default');
    await reveal(tester, entry);
    await tester.tap(entry);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LabsScreen), findsOneWidget);
  });
}
