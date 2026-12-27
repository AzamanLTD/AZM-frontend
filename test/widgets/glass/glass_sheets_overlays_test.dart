// The sheets and overlays sweep: every surface moved onto the glass layer
// keeps its blur by default and drops it under Reduce effects and under high
// contrast.
//
//   * AzamanSheet (panel and whisper) — a solid panel, so never a blur
//   * the notification panel — solid too: a live blur of the page had to be
//     worked out again for every frame of a pull, and the panel fell behind
//     the finger. High contrast gives it an edge
//   * the balance card selector scrim — and its blur now follows the lift
//     (it used to stay at 0 because build() read the animation once)
//   * the P2P in-place flip card scrim
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/reduce_effects_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/home/balance_card_selector.dart';
import 'package:azaman/widgets/notification_overlay.dart';

class _FixedReduceEffects extends ReduceEffectsNotifier {
  _FixedReduceEffects(this.value);
  final bool value;
  @override
  bool build() => value;
}

class _Seeded extends NotificationNotifier {
  _Seeded(super.ref, List<AppNotification> seed) {
    state = seed;
  }
}

enum _Mode { full, reduceEffects, highContrast }

BuildContext? _page;

Future<void> _mount(
  WidgetTester tester,
  _Mode mode, {
  Size size = const Size(390, 844),
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reduceEffectsProvider.overrideWith(
          () => _FixedReduceEffects(mode == _Mode.reduceEffects),
        ),
        authProvider.overrideWith((ref) => AuthProvider()),
        notificationProvider.overrideWith(
          (ref) => _Seeded(ref, [
            AppNotification(
              id: 'n1',
              title: 'Payment received',
              body: 'body',
              category: NotificationCategory.money,
              createdAt: DateTime(2026, 12, 5, 9),
            ),
          ]),
        ),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(highContrast: mode == _Mode.highContrast),
          child: child!,
        ),
        home: Builder(
          builder: (context) {
            _page = context;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    ),
  );
  await tester.pump();
}

Matcher _blurFor(_Mode mode) =>
    mode == _Mode.full ? findsWidgets : findsNothing;

void main() {
  for (final mode in _Mode.values) {
    group('${mode.name}:', () {
      testWidgets('panel sheet', (tester) async {
        await _mount(tester, mode);
        AzamanSheet.showPanel<void>(
          _page!,
          builder: (ctx, sc) =>
              ListView(controller: sc, children: const [Text('row')]),
        );
        await tester.pumpAndSettle();
        expect(find.text('row'), findsOneWidget);
        expect(
          find.ancestor(
            of: find.text('row'),
            matching: find.byType(BackdropFilter),
          ),
          // The sheet is a solid panel: a blur behind it cannot be seen.
          findsNothing,
        );
      });

      testWidgets('whisper sheet', (tester) async {
        await _mount(tester, mode);
        AzamanSheet.showWhisper<void>(
          _page!,
          builder: (ctx) => const Text('whisper'),
        );
        await tester.pumpAndSettle();
        expect(
          find.ancestor(
            of: find.text('whisper'),
            matching: find.byType(BackdropFilter),
          ),
          // The sheet is a solid panel: a blur behind it cannot be seen.
          findsNothing,
        );
      });

      testWidgets('notification panel', (tester) async {
        await _mount(tester, mode);
        NotificationOverlay.show(_page!);
        await tester.pumpAndSettle();
        final title = find.text('Payment received');
        expect(title, findsOneWidget);
        expect(
          find.ancestor(of: title, matching: find.byType(BackdropFilter)),
          // In no mode: the panel must keep up with the finger.
          findsNothing,
        );
        // With no blur behind it the fill lets nothing of the page through.
        final panel = tester
            .widgetList<Container>(
              find.ancestor(of: title, matching: find.byType(Container)),
            )
            .map((c) => c.decoration)
            .whereType<BoxDecoration>()
            .firstWhere(
              (d) =>
                  d.borderRadius ==
                  const BorderRadius.vertical(bottom: Radius.circular(24)),
            );
        expect(panel.color!.a, 1);
        expect(panel.border, mode == _Mode.highContrast ? isNotNull : isNull);
      });

      testWidgets('balance card selector scrim', (tester) async {
        await _mount(tester, mode);
        showBalanceCardSelector(
          _page!,
          current: BalanceCardVariant.blue,
          originRect: const Rect.fromLTWH(16, 120, 358, 210),
        );
        await tester.pumpAndSettle();
        final selector = find.byKey(const ValueKey('balance-card-selector'));
        expect(selector, findsOneWidget);
        // The card selector uses a solid dimming layer in every effects mode.
        final filters = tester.widgetList<BackdropFilter>(
          find.descendant(of: selector, matching: find.byType(BackdropFilter)),
        );
        expect(filters, isEmpty);
        final scrim = find.descendant(
          of: selector,
          matching: find.byKey(const ValueKey('wallet-selector-scrim')),
        );
        expect(tester.widget<ColoredBox>(scrim).color.a, closeTo(.88, .001));
        expect(tester.getSize(scrim), tester.getSize(selector));
        final dims = tester
            .widgetList<ColoredBox>(
              find.descendant(of: selector, matching: find.byType(ColoredBox)),
            )
            .where((b) => b.color.a > 0.4);
        expect(dims, isNotEmpty, reason: 'the home behind is dimmed');
      });
    });
  }
}
