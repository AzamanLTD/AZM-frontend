// The launcher in the middle of the bottom bar (NavBubble).
//
//   * A tap is Home and never asks for anything, locked or not.
//   * A hold opens the actions. While money is locked the person's own check
//     comes first; then the actions open by themselves, with one check only.
//   * Letting go early is a tap, sliding away is nothing.
//   * With the actions up, the finger may slide to one and let go on it.
//   * Full, Lite and Still take the same time to hold.
//   * A hold cannot be seen, so a line says it is there until it was done
//     twice; a screen reader has it as an action; and a setting opens the
//     actions with one tap.
//
// These replace the contracts of the old "+" beside the bar, whose face was a
// lock and whose tap opened the unlock page (owner, 25 Dec 2026).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/launcher_habits.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_logo_mark.dart';
import 'package:azaman/widgets/home/plus_action_launcher.dart';
import 'package:azaman/widgets/navigation/nav_bubble.dart';

import '../support/nav_support.dart';
import '../support/unlock_test_support.dart';

/// A tier fixed by the test, so the suite never depends on the first-launch
/// benchmark that resolves on a real install.
class _FixedTier extends AzTierController {
  _FixedTier(this.tier);

  final AzTier tier;

  @override
  AzTierState build() => AzTierState(
    override: AzTierOverride.parse(tier.name),
    benchmark: tier,
    loaded: true,
  );
}

class _Bar {
  _Bar({bool open = true, FakePhone? phone})
    : phone = phone ?? FakePhone(answer: true) {
    if (open) access.finishUnlock(access.beginUnlock());
  }

  final access = MoneyAccessController();
  final launcher = PlusLauncherController();
  final FakePhone phone;
  final picked = <String>[];
  int home = 0;
  int assisted = 0;

  Future<void> pump(
    WidgetTester tester, {
    AzTier tier = AzTier.full,
    bool atHome = true,
    bool actions = true,
    bool assistant = false,
    bool still = false,
    Size viewport = const Size(390, 844),
  }) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          azTierControllerProvider.overrideWith(() => _FixedTier(tier)),
          moneyAccessProvider.overrideWith((ref) => access),
          phoneLockProvider.overrideWithValue(phone),
          appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(size: viewport, disableAnimations: still),
            child: Scaffold(
              extendBody: true,
              body: PlusActionLauncher(
                controller: launcher,
                actions: [
                  for (final label in ['Send', 'Request', 'Records'])
                    PlusLauncherAction(
                      icon: Icons.circle,
                      label: label,
                      onTap: () => picked.add(label),
                    ),
                ],
              ),
              bottomNavigationBar: SizedBox(
                height: 76,
                child: Center(
                  child: NavBubble(
                    width: 214,
                    barHeight: 52,
                    atHome: atHome,
                    onHome: () => home++,
                    left: const SizedBox(),
                    right: const SizedBox(),
                    launcher: actions ? launcher : null,
                    holdFor: actions ? 'send' : null,
                    onHoldWithoutActions: assistant ? () => assisted++ : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }
}

/// The three tiers of the launcher's own mark, from the bottom.
List<double> _tiers(WidgetTester tester) {
  final mark = tester.widget<AzLogoMark>(
    find.descendant(of: navLauncher(), matching: find.byType(AzLogoMark)),
  );
  return [mark.fill3, mark.fill2, mark.fill1];
}

const _hint = ValueKey('nav-hold-hint');
const _lock = ValueKey('nav-preview-lock');

/// Goes through the unlock page, which the phone answers, until it has left.
Future<void> _throughTheCheck(WidgetTester tester) async {
  for (var i = 0; i < 80 && unlockPage().evaluate().isNotEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(unlockPage(), findsNothing);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('a tap', () {
    testWidgets('is Home, locked or not, and asks for nothing', (tester) async {
      for (final open in [true, false]) {
        final bar = _Bar(open: open);
        await bar.pump(tester, atHome: false);
        await tester.tap(navLauncher());
        await tester.pumpAndSettle();
        expect(bar.home, 1);
        expect(bar.phone.asked, 0);
        expect(unlockPage(), findsNothing);
        expect(bar.launcher.isOpen, isFalse);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('goes Home at once; the preview does not hold it up', (
      tester,
    ) async {
      final bar = _Bar();
      await bar.pump(tester, atHome: false);
      await tester.tap(navLauncher());
      expect(bar.home, 1, reason: 'before any frame of the preview');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byKey(const ValueKey('nav-preview')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nav-preview')), findsNothing);
    });

    testWidgets('on Home the lowest tier stays filled, elsewhere none is', (
      tester,
    ) async {
      final bar = _Bar();
      await bar.pump(tester);
      expect(_tiers(tester), [1, 0, 0]);
      await bar.pump(tester, atHome: false);
      await tester.pumpAndSettle();
      expect(_tiers(tester), [0, 0, 0]);
    });

    testWidgets('letting go before it is full is a tap', (tester) async {
      final bar = _Bar();
      await bar.pump(tester);
      final finger = await tester.startGesture(tester.getCenter(navLauncher()));
      await tester.pump(kNavHoldStarts);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Keep holding'), findsOneWidget);
      await finger.up();
      await tester.pumpAndSettle();
      expect(bar.home, 1);
      expect(bar.launcher.isOpen, isFalse);
    });

    testWidgets('sliding away is nothing', (tester) async {
      final bar = _Bar();
      await bar.pump(tester);
      final finger = await tester.startGesture(tester.getCenter(navLauncher()));
      await tester.pump(kNavHoldStarts);
      await finger.moveBy(const Offset(0, -120));
      await tester.pump(kNavHold);
      await finger.up();
      await tester.pumpAndSettle();
      expect(bar.home, 0);
      expect(bar.launcher.isOpen, isFalse);
      expect(_tiers(tester), [1, 0, 0]);
    });
  });

  group('a hold', () {
    testWidgets('fills tier by tier, then opens the actions', (tester) async {
      final bar = _Bar();
      await bar.pump(tester);
      final finger = await tester.startGesture(tester.getCenter(navLauncher()));
      await tester.pump(kNavHoldStarts);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 230));
      final half = _tiers(tester);
      expect(half[0], 1);
      expect(half[1], greaterThan(0));
      expect(half[2], lessThan(1));
      expect(bar.launcher.isOpen, isFalse);

      await tester.pump(const Duration(milliseconds: 200));
      expect(_tiers(tester), [1, 1, 1]);
      await tester.pump(const Duration(milliseconds: 150));
      expect(bar.launcher.isOpen, isTrue);
      expect(bar.home, 0);

      // The finger that held it lets go where it is: they stay open.
      await finger.up();
      await tester.pumpAndSettle();
      expect(bar.launcher.isOpen, isTrue);
      expect(find.text('Send'), findsOneWidget);

      // And a tap on the launcher closes them, without going anywhere.
      await tester.tap(navLauncher());
      await tester.pumpAndSettle();
      expect(bar.launcher.isOpen, isFalse);
      expect(bar.home, 0);
    });

    testWidgets('the finger slides to an action and lets go on it', (
      tester,
    ) async {
      final bar = _Bar();
      await bar.pump(tester);
      final finger = await pressLauncher(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await finger.moveTo(tester.getCenter(find.text('Request')));
      await tester.pump();
      expect(bar.picked, isEmpty, reason: 'only letting go chooses');
      await finger.up();
      await tester.pumpAndSettle();
      expect(bar.picked, ['Request']);
      expect(bar.launcher.isOpen, isFalse);
    });

    testWidgets('takes as long in Full, Lite, Still and reduced motion', (
      tester,
    ) async {
      for (final (tier, still) in [
        (AzTier.full, false),
        (AzTier.lite, false),
        (AzTier.still, false),
        (AzTier.full, true),
      ]) {
        final bar = _Bar();
        await bar.pump(tester, tier: tier, still: still);
        final finger = await tester.startGesture(
          tester.getCenter(navLauncher()),
        );
        await tester.pump(kNavHoldStarts);
        await tester.pump(
          kNavHold - kNavHoldStarts - const Duration(milliseconds: 20),
        );
        expect(bar.launcher.isOpen, isFalse, reason: '$tier $still');
        await tester.pump(const Duration(milliseconds: 20));
        await tester.pump(const Duration(milliseconds: 150));
        expect(bar.launcher.isOpen, isTrue, reason: '$tier $still');
        await finger.up();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('Still changes a whole tier at a time', (tester) async {
      final bar = _Bar();
      await bar.pump(tester, still: true);
      final finger = await tester.startGesture(tester.getCenter(navLauncher()));
      await tester.pump(kNavHoldStarts);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        for (final tier in _tiers(tester)) {
          expect(tier == 0 || tier == 1, isTrue, reason: '$tier');
        }
      }
      await finger.cancel();
      await tester.pumpAndSettle();
    });

    testWidgets('with no actions it is the assistant’s, and asks no check', (
      tester,
    ) async {
      final bar = _Bar(open: false);
      await bar.pump(tester, actions: false, assistant: true);
      await holdLauncher(tester);
      expect(bar.assisted, 1);
      expect(bar.phone.asked, 0);
      expect(bar.access.canViewMoney, isFalse);
    });

    testWidgets('with nothing to open it stays a tap', (tester) async {
      final bar = _Bar();
      await bar.pump(tester, actions: false);
      await holdLauncher(tester);
      await tester.pumpAndSettle();
      expect(bar.home, 1);
    });
  });

  group('while money is locked', () {
    testWidgets('the preview says so; the bar itself never wears a lock', (
      tester,
    ) async {
      final bar = _Bar(open: false);
      await bar.pump(tester);
      expect(find.byKey(_lock), findsNothing);
      final finger = await tester.startGesture(tester.getCenter(navLauncher()));
      await tester.pump(kNavHoldStarts);
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(_lock), findsOneWidget);
      await finger.cancel();
      await tester.pumpAndSettle();
      expect(find.byKey(_lock), findsNothing);
    });

    testWidgets('the check comes first, then the actions open by themselves', (
      tester,
    ) async {
      final sheet = Completer<bool>();
      final bar = _Bar(open: false, phone: FakePhone()..sheet = sheet);
      await bar.pump(tester);
      final finger = await pressLauncher(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(unlockPage(), findsOneWidget);
      expect(bar.launcher.isOpen, isFalse);
      await finger.up();
      sheet.complete(true);
      await _throughTheCheck(tester);
      expect(bar.phone.asked, 1);
      expect(bar.access.canViewMoney, isTrue);
      expect(bar.launcher.isOpen, isTrue, reason: 'no second hold');
      expect(bar.home, 0);

      // Closed and held again: no second check.
      bar.launcher.close();
      await tester.pumpAndSettle();
      await holdLauncher(tester);
      expect(bar.phone.asked, 1);
      expect(bar.launcher.isOpen, isTrue);
    });

    testWidgets('closing the page leaves it locked and the actions shut', (
      tester,
    ) async {
      // Refused by the phone, and a phone with nothing to ask with.
      for (final phone in [FakePhone(), FakePhone(finger: false)]) {
        final bar = _Bar(open: false, phone: phone);
        await bar.pump(tester);
        await holdLauncher(tester);
        await tester.pumpAndSettle();
        expect(unlockPage(), findsOneWidget, reason: 'the pad is still there');
        await tester.tap(find.byKey(const ValueKey('unlock-close')));
        await tester.pumpAndSettle();
        expect(unlockPage(), findsNothing);
        expect(bar.access.state, MoneyAccessState.locked);
        expect(bar.launcher.isOpen, isFalse);

        // An unlock somewhere else later is not taken for this one.
        bar.access.finishUnlock(bar.access.beginUnlock());
        await tester.pumpAndSettle();
        expect(bar.launcher.isOpen, isFalse);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('saying that it can be held', () {
    testWidgets('short screens keep the reminder clear of the launcher hint', (
      tester,
    ) async {
      await _Bar().pump(tester, viewport: const Size(320, 568));
      expect(find.byKey(_hint), findsNothing);
      expect(
        tester.getSemantics(find.byKey(const ValueKey('nav-item-0'))).hint,
        contains('Hold to send'),
      );
    });
    testWidgets('the line shows on Home until it was done twice', (
      tester,
    ) async {
      final bar = _Bar();
      await bar.pump(tester);
      expect(find.text('Hold to send'), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await holdLauncher(tester);
        bar.launcher.close();
        await tester.pumpAndSettle();
      }
      expect(find.byKey(_hint), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('azaman_launcher_holds'), 2);

      // And never again on this phone.
      await tester.pumpWidget(const SizedBox());
      await _Bar().pump(tester);
      expect(find.byKey(_hint), findsNothing);
    });

    testWidgets('no line away from Home, nor where nothing can be opened', (
      tester,
    ) async {
      await _Bar().pump(tester, atHome: false);
      expect(find.byKey(_hint), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await _Bar().pump(tester, actions: false);
      expect(find.byKey(_hint), findsNothing);
    });

    testWidgets('a screen reader has Home, and the actions as an action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final bar = _Bar();
      await bar.pump(tester);
      final node = tester.getSemantics(
        find.byKey(const ValueKey('nav-item-0')),
      );
      expect(node.label, 'Home');
      expect(node.hint, contains('Hold to send'));
      final open = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Open actions'),
      );
      expect(node.getSemanticsData().customSemanticsActionIds, contains(open));
      tester.semantics.customAction(
        find.semantics.byLabel('Home'),
        const CustomSemanticsAction(label: 'Open actions'),
      );
      await tester.pumpAndSettle();
      expect(bar.launcher.isOpen, isTrue);
      expect(
        tester.getSemantics(find.byKey(const ValueKey('nav-item-0'))).label,
        'Close actions',
      );
      handle.dispose();
    });

    testWidgets('one tap opens the actions for whoever chose that', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'azaman_launcher_one_tap': true});
      final bar = _Bar();
      await bar.pump(tester, atHome: false);
      await tester.tap(navLauncher());
      await tester.pumpAndSettle();
      expect(bar.home, 1, reason: 'away from Home a tap is still Home');
      expect(bar.launcher.isOpen, isFalse);

      await bar.pump(tester);
      expect(find.byKey(_hint), findsNothing, reason: 'nothing to teach');
      await tester.tap(navLauncher());
      await tester.pumpAndSettle();
      expect(bar.launcher.isOpen, isTrue);
      expect(bar.home, 1);
    });
  });

  test('two holds teach it, and choosing one tap is kept', () async {
    final habits = LauncherHabitsController();
    await Future<void>.delayed(Duration.zero);
    expect(habits.state.teach, isTrue);
    await habits.openedByHolding();
    expect(habits.state.teach, isTrue);
    await habits.openedByHolding();
    expect(habits.state.teach, isFalse);
    await habits.setOneTap(true);
    final again = LauncherHabitsController();
    await Future<void>.delayed(Duration.zero);
    expect(again.state.oneTap, isTrue);
    expect(again.state.holds, 2);
  });
}
