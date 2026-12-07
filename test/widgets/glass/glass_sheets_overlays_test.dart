// The sheets and overlays sweep: every surface moved onto the glass layer
// keeps its blur by default and drops it under Reduce effects and under high
// contrast.
//
//   * AzamanSheet (panel and whisper) — the sheet shell
//   * the notification panel — its fill also turns opaque when solid
//   * the balance card selector scrim — and its blur now follows the lift
//     (it used to stay at 0 because build() read the animation once)
//   * the P2P in-place flip card scrim
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/marketplace_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/providers/reduce_effects_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/ad_detail_flip_card.dart';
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
          _blurFor(mode),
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
          _blurFor(mode),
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
          _blurFor(mode),
        );
        // The panel's own fill: translucent over the blur, opaque without it.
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
        if (mode == _Mode.full) {
          expect(panel.color!.a, lessThan(1));
          expect(panel.border, isNull);
        } else {
          expect(panel.color!.a, 1);
          expect(panel.border, isNotNull);
        }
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
        // At the end of the lift the scrim is blurred (sigma 18) and dimmed.
        final filters = tester.widgetList<BackdropFilter>(
          find.descendant(of: selector, matching: find.byType(BackdropFilter)),
        );
        expect(filters, mode == _Mode.full ? hasLength(1) : isEmpty);
        final dims = tester
            .widgetList<ColoredBox>(
              find.descendant(of: selector, matching: find.byType(ColoredBox)),
            )
            .where((b) => b.color.a > 0.4);
        expect(dims, isNotEmpty, reason: 'the home behind is dimmed');
      });

      testWidgets('P2P flip card scrim', (tester) async {
        // Wider than a phone: the test font is wider than Inter and the
        // card's limit row would overflow at 390 for reasons unrelated to
        // the glass.
        await _mount(tester, mode, size: const Size(600, 900));
        showInPlaceFlipCard(
          context: _page!,
          ad: const AdListing(
            id: 'ad1',
            vendorUsername: 'kwame',
            vendorId: 'v1',
            pricePerUSD: 15.2,
            minLimit: 10,
            maxLimit: 500,
            availableUsdc: 900,
            paymentMethod: 'MOMO',
            queueFull: false,
            queueDepth: 0,
            completedTrades: 42,
            completionRate: 0.98,
            aiScore: 0.8,
            isOnline: true,
          ),
          originRect: const Rect.fromLTWH(16, 300, 358, 120),
          onConfirmTrade:
              ({required amountFiat, required buyerDetails}) async {},
        );
        // Early in the open, while the front face shows: the scrim is
        // already blurring and the card has not flipped yet.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(find.byType(BackdropFilter), _blurFor(mode));
        // Let the overlay's own timers run out before teardown.
        await tester.pump(const Duration(seconds: 5));
      });
    });
  }
}
