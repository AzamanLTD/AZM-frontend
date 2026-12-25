// The launcher's actions (PlusActionLauncher).
//
// Closed: nothing. Open: the page goes out of focus and the actions stand
// DIRECTLY on the screen above the launcher (no boxed modal); a pick closes,
// runs the action, and reports exactly once. The layer is a reusable
// component: these tests pass their own actions, nothing Home-specific is
// involved. The mark, the tap and the hold are NavBubble's own contract
// (nav_bubble_test.dart).
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
import 'package:azaman/widgets/home/plus_action_launcher.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart';

import '../support/nav_support.dart';

/// A fresh controller per pump — the shell owns the controller so it can
/// toggle the launcher from the nav band; the tests own one each.
PlusLauncherController? _lastController;

Future<void> _pumpLauncher(
  WidgetTester tester, {
  bool reducedMotion = false,
  required List<PlusLauncherAction> actions,
}) async {
  final controller = PlusLauncherController();
  _lastController = controller;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(400, 900),
          ).copyWith(disableAnimations: reducedMotion),
          child: Scaffold(
            body: PlusActionLauncher(controller: controller, actions: actions),
          ),
        ),
      ),
    ),
  );
}

/// The geometry tests mount the REAL bar too, exactly like the shell, so the
/// layer measures the launcher's own place instead of falling back to the
/// no-bar default.
Future<void> _pumpShell(
  WidgetTester tester, {
  required List<PlusLauncherAction> actions,
  Size size = const Size(400, 900),
}) async {
  final controller = PlusLauncherController();
  _lastController = controller;
  final access = MoneyAccessController();
  access.finishUnlock(access.beginUnlock());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [moneyAccessProvider.overrideWith((ref) => access)],
      child: MaterialApp(
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        home: MediaQuery(
          data: MediaQueryData(size: size),
          child: Scaffold(
            extendBody: true,
            bottomNavigationBar: PremiumBottomNav(
              selectedIndex: 0,
              onItemSelected: (_) {},
              launcher: controller,
            ),
            body: Stack(
              children: [
                Positioned.fill(
                  child: PlusActionLauncher(
                    controller: controller,
                    actions: actions,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  // Holding the launcher runs the unlock flow, which hydrates the member's
  // saved method from SharedPreferences before it reads it. Without a mock
  // store the platform channel never answers here, so the flow's bounded wait
  // would still be pending when the test ends. A real, empty store keeps these
  // contracts measuring the launcher rather than a timeout.
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('closed at rest: the layer is empty — the launcher lives '
      'in the bar, not here', (tester) async {
    await _pumpLauncher(
      tester,
      actions: [
        PlusLauncherAction(
          icon: Icons.send,
          label: 'Send',
          onTap: () => fail(
            'must not '
            'fire while closed',
          ),
        ),
      ],
    );

    expect(
      find.text('Send'),
      findsNothing,
      reason: 'no action rows mount while the launcher is closed',
    );
  });

  testWidgets('opening puts the actions directly on the screen; picking '
      'closes and reports exactly once', (tester) async {
    final picked = <String>[];
    await _pumpLauncher(
      tester,
      actions: [
        PlusLauncherAction(
          icon: Icons.send,
          label: 'Send',
          onTap: () => picked.add('Send'),
        ),
        PlusLauncherAction(
          icon: Icons.qr_code,
          label: 'Receive',
          onTap: () => picked.add('Receive'),
        ),
        PlusLauncherAction(
          icon: Icons.add_card,
          label: 'Add Cash',
          onTap: () => picked.add('Add Cash'),
        ),
        PlusLauncherAction(
          icon: Icons.money_off,
          label: 'Withdraw',
          onTap: () => picked.add('Withdraw'),
        ),
      ],
    );

    // The bar calls controller.open() — the exact signal under test.
    _lastController!.open();
    await tester.pumpAndSettle();

    // All four actions visible — Send / Receive / Add Cash / Withdraw.
    expect(find.text('Send'), findsOneWidget);
    expect(find.text('Receive'), findsOneWidget);
    expect(find.text('Add Cash'), findsOneWidget);
    expect(find.text('Withdraw'), findsOneWidget);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    expect(picked, ['Send'], reason: 'exactly one pick, exactly once');
    expect(
      find.text('Withdraw'),
      findsNothing,
      reason: 'picking closes the launcher',
    );
  });

  testWidgets('dismissal: tapping the de-emphasized background closes '
      'without picking', (tester) async {
    final picked = <String>[];
    await _pumpLauncher(
      tester,
      actions: [
        PlusLauncherAction(
          icon: Icons.send,
          label: 'Send',
          onTap: () => picked.add('Send'),
        ),
      ],
    );
    _lastController!.open();
    await tester.pumpAndSettle();

    // Tap the scrim (top of the screen — no action sits there).
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    expect(picked, isEmpty);
    expect(find.text('Send'), findsNothing);
  });

  testWidgets('reduced motion: actions appear immediately, gesture '
      'semantics unchanged', (tester) async {
    final picked = <String>[];
    await _pumpLauncher(
      tester,
      reducedMotion: true,
      actions: [
        PlusLauncherAction(
          icon: Icons.send,
          label: 'Send',
          onTap: () => picked.add('Send'),
        ),
      ],
    );

    _lastController!.open();
    // ONE pump: reduced motion means no entrance traversal.
    await tester.pump();
    expect(find.text('Send'), findsOneWidget);

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(picked, ['Send']);
  });
  group('the actions stand on the launcher', () {
    Rect rowOf(WidgetTester tester, String label) => tester.getRect(
      find
          .ancestor(of: find.text(label), matching: find.byType(AzGlassButton))
          .first,
    );

    for (final width in [320.0, 360.0, 430.0]) {
      testWidgets('centred over it, above it and inside the screen at '
          '${width.toInt()} wide', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await _pumpShell(
          tester,
          size: Size(width, 800),
          actions: [
            PlusLauncherAction(icon: Icons.send, label: 'Go', onTap: () {}),
            PlusLauncherAction(
              icon: Icons.qr_code,
              label: 'Add Cash',
              onTap: () {},
            ),
          ],
        );
        _lastController!.open();
        await tester.pumpAndSettle();

        final launcher = tester.getRect(navLauncher());
        final first = rowOf(tester, 'Go');
        final second = rowOf(tester, 'Add Cash');
        expect(launcher.center.dx, closeTo(width / 2, .5));
        for (final row in [first, second]) {
          expect(row.center.dx, closeTo(launcher.center.dx, 1));
          expect(row.left, greaterThanOrEqualTo(AzSpace.lg));
          expect(row.right, lessThanOrEqualTo(width - AzSpace.lg));
        }
        // A short name and a long one are one width: the rows read as one
        // group, not as loose chips.
        expect(first.width, closeTo(second.width, .5));
        // The first action is the one nearest the thumb.
        expect(first.bottom, lessThan(launcher.top));
        expect(launcher.top - first.bottom, lessThan(40));
        expect(second.bottom, lessThan(first.top));
      });
    }

    testWidgets('the words are at the left and the icon at the right', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        actions: [
          PlusLauncherAction(icon: Icons.send, label: 'Send', onTap: () {}),
          PlusLauncherAction(
            icon: Icons.qr_code,
            label: 'Withdraw',
            onTap: () {},
          ),
        ],
      );
      _lastController!.open();
      await tester.pumpAndSettle();
      for (final (label, icon) in [
        ('Send', Icons.send),
        ('Withdraw', Icons.qr_code),
      ]) {
        expect(
          tester.getRect(find.text(label)).right,
          lessThanOrEqualTo(tester.getRect(find.byIcon(icon)).left),
        );
      }
      // The icons share one line down the group.
      expect(
        tester.getCenter(find.byIcon(Icons.send)).dx,
        closeTo(tester.getCenter(find.byIcon(Icons.qr_code)).dx, .5),
      );
    });

    testWidgets('opening and closing preserves the same anchor', (
      tester,
    ) async {
      await _pumpShell(
        tester,
        actions: [
          PlusLauncherAction(icon: Icons.send, label: 'Send', onTap: () {}),
        ],
      );

      _lastController!.open();
      await tester.pumpAndSettle();
      final firstOpenRect = tester.getRect(find.text('Send'));

      _lastController!.close();
      await tester.pumpAndSettle();
      expect(find.text('Send'), findsNothing);

      _lastController!.open();
      await tester.pumpAndSettle();
      final secondOpenRect = tester.getRect(find.text('Send'));

      expect(secondOpenRect, firstOpenRect);
    });
  });
}
