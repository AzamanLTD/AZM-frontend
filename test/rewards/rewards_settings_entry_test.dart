// The one entry to Rewards lives in Settings, behind the Labs flag
// `store_rewards`, which is off by default.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/rewards/rewards_repository.dart';
import 'package:azaman/rewards/rewards_screen.dart';
import 'package:azaman/screens/settings_screen.dart';

import 'rewards_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(WidgetTester tester, {required bool flagOn}) async {
    SharedPreferences.setMockInitialValues(
      flagOn ? {kLabsKey: '{"store_rewards":true}'} : <String, Object>{},
    );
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
        storeRewardsRepositoryProvider.overrideWithValue(
          FakeRewardsRepository(storesJson: [], grantsJson: []),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  test('the flag is registered, snake case and off by default', () {
    final flag = labFlagById(LabIds.storeRewards);
    expect(flag, isNotNull);
    expect(flag!.id, 'store_rewards');
    expect(flag.defaultEnabled, isFalse);
  });

  testWidgets('off: no Rewards row in Settings', (tester) async {
    await pump(tester, flagOn: false);
    expect(find.text('Progress and vouchers from your stores'), findsNothing);
  });

  testWidgets('on: the row is there and opens the Rewards screen', (
    tester,
  ) async {
    await pump(tester, flagOn: true);
    final row = find.text('Progress and vouchers from your stores');
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    var target = 0.0;
    while (row.evaluate().isEmpty &&
        target <= scroll.position.maxScrollExtent) {
      scroll.position.jumpTo(target);
      await tester.pump(const Duration(milliseconds: 50));
      target += 300;
    }
    expect(row, findsOneWidget);
    await tester.ensureVisible(row);
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(RewardsScreen), findsOneWidget);
  });

  Future<bool> searchFinds(WidgetTester tester, {required bool flagOn}) async {
    await pump(tester, flagOn: flagOn);
    await tester.tap(find.byKey(const ValueKey('settings-search')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(
      find.byKey(const ValueKey('settings-search-field')),
      'voucher',
    );
    await tester.pump();
    return find
        .byKey(const ValueKey('settings-result-rewards'))
        .evaluate()
        .isNotEmpty;
  }

  testWidgets('search lists Rewards only while the flag is on', (tester) async {
    expect(await searchFinds(tester, flagOn: true), isTrue);
  });

  testWidgets('search hides Rewards while the flag is off', (tester) async {
    expect(await searchFinds(tester, flagOn: false), isFalse);
  });
}
