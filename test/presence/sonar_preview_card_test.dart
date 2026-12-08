// test/presence/sonar_preview_card_test.dart
// =============================================================================
// AZAMAN — the sonar PREVIEW card (owner, 8 Dec 2026)
//
// While presence is not live, the sonar button's local sweep adds an honest
// "coming" Nearby card to the reminder cards: never before a sweep, never on
// a locked app, and never a found store.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/sonar_preview_provider.dart';
import 'package:azaman/widgets/home/home_reminder_deck.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppConfig.setPresenceOverrideForTest(false);
  });
  tearDown(() => AppConfig.setPresenceOverrideForTest(null));

  Future<List<HomeReminderCardData>> cards(
    WidgetTester tester,
    ProviderContainer c,
  ) async {
    var out = <HomeReminderCardData>[];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              out = homeReminderCards(ref, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    return out;
  }

  void unlock(ProviderContainer c) {
    final money = c.read(moneyAccessProvider);
    money.finishUnlock(money.beginUnlock());
  }

  testWidgets('no sweep yet: no preview card', (tester) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    unlock(c);
    final list = await cards(tester, c);
    expect(list.where((x) => x.id == kNearbyPreviewCardId), isEmpty);
  });

  testWidgets('after a sweep: the honest preview card comes first', (
    tester,
  ) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    unlock(c);
    c.read(sonarPreviewProvider.notifier).sweep(duration: Duration.zero);
    expect(c.read(sonarPreviewProvider).scanning, isTrue);
    await tester.pump(const Duration(milliseconds: 1));
    expect(c.read(sonarPreviewProvider).scanning, isFalse);

    final list = await cards(tester, c);
    expect(list.first.id, kNearbyPreviewCardId);
    expect(list.first.title, 'Nearby stores are coming');
    expect(list.first.onTap, isNull);
  });

  testWidgets('a locked app never shows it', (tester) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(sonarPreviewProvider.notifier).sweep(duration: Duration.zero);
    await tester.pump(const Duration(milliseconds: 1));
    final list = await cards(tester, c);
    expect(list.where((x) => x.id == kNearbyPreviewCardId), isEmpty);
  });
}
