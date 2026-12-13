import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/az_paid_drop.dart';
import 'package:azaman/widgets/seal/az_seal.dart';
import 'package:azaman/widgets/seal/az_seal_painter.dart';

class _Recorder implements AzSealChannels {
  final calls = <String, Object?>{};
  @override
  void setState(String v) => calls['state'] = v;
  @override
  void setAccent(Color c) => calls['accent'] = c;
  @override
  void setAmountText(String t) => calls['amountText'] = t;
  @override
  void setReducedMotion(bool v) => calls['reducedMotion'] = v;
}

Widget _host(Widget child, {bool reduced = false}) => MediaQuery(
  data: MediaQueryData(disableAnimations: reduced),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: child),
  ),
);

void main() {
  group('fallback painter', () {
    test('the three tier paths parse into real shapes inside the mark box', () {
      for (final d in [
        kAzMarkCrownPath,
        kAzMarkMiddlePath,
        kAzMarkFoundationPath,
      ]) {
        final b = azPathFromSvg(d).getBounds();
        expect(b.isEmpty, isFalse);
        expect(kAzMarkBounds.inflate(0.5).contains(b.topLeft), isTrue);
        expect(kAzMarkBounds.inflate(0.5).contains(b.bottomRight), isTrue);
      }
    });

    test('a command outside M, C and Z is refused, not drawn wrong', () {
      expect(() => azPathFromSvg('M0 0L10 10Z'), throwsFormatException);
    });

    testWidgets('draws in tests instead of the Rive file', (tester) async {
      await tester.pumpWidget(
        _host(
          const AzSeal(state: AzSealState.confirmed, accent: Color(0xFF0A499E)),
        ),
      );
      expect(find.byKey(const ValueKey('az-seal-still')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('animate: false (still / lite tier) draws the same mark', (
      tester,
    ) async {
      AzSeal.debugUseRive = true;
      addTearDown(() => AzSeal.debugUseRive = null);
      await tester.pumpWidget(
        _host(
          const AzSeal(
            state: AzSealState.waiting,
            accent: Color(0xFF0A499E),
            animate: false,
          ),
        ),
      );
      expect(find.byKey(const ValueKey('az-seal-still')), findsOneWidget);
    });

    testWidgets('paints white tiers on an accent disc, grey when failed', (
      tester,
    ) async {
      Future<void> pumpState(AzSealState s) => tester.pumpWidget(
        _host(
          RepaintBoundary(
            child: AzSeal(state: s, accent: const Color(0xFF0A499E), size: 100),
          ),
        ),
      );
      await pumpState(AzSealState.confirmed);
      final painter =
          tester
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey('az-seal-still')),
                  )
                  .painter!
              as AzSealPainter;
      expect(painter.accent, const Color(0xFF0A499E));
      expect(
        painter.shouldRepaint(
          AzSealPainter(state: AzSealState.failed, accent: painter.accent),
        ),
        isTrue,
      );
    });
  });

  group('state mapping', () {
    test('each state goes to the view model enum value of the same name', () {
      expect(AzSealState.waiting.riveName, 'waiting');
      expect(AzSealState.confirmed.riveName, 'confirmed');
      expect(AzSealState.failed.riveName, 'failed');
    });

    test('state, accent, amount and reduced motion all reach the channels', () {
      final r = _Recorder();
      applySealProps(
        r,
        state: AzSealState.confirmed,
        accent: const Color(0xFFE91E63),
        amountText: 'GH₵ 12.00',
        reducedMotion: true,
      );
      expect(r.calls, {
        'state': 'confirmed',
        'accent': const Color(0xFFE91E63),
        'amountText': 'GH₵ 12.00',
        'reducedMotion': true,
      });
    });

    test('no amount is sent as an empty string, never zero', () {
      final r = _Recorder();
      applySealProps(
        r,
        state: AzSealState.waiting,
        accent: const Color(0xFF0A499E),
        amountText: null,
        reducedMotion: false,
      );
      expect(r.calls['amountText'], '');
    });

    test('the store colour wins; otherwise the app brand variant', () {
      expect(
        azSealAccent(
          store: const Color(0xFF123456),
          variant: BalanceCardVariant.blue,
        ),
        const Color(0xFF123456),
      );
      expect(
        azSealAccent(variant: BalanceCardVariant.blue),
        const Color(0xFF0A499E),
        reason: 'the install default is Azaman blue',
      );
    });
  });

  group('reduced motion', () {
    testWidgets('on when the OS asks for no animation', (tester) async {
      late bool reduced;
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (c) {
              reduced = azSealReducedMotion(c);
              return const SizedBox();
            },
          ),
          reduced: true,
        ),
      );
      expect(reduced, isTrue);
    });

    testWidgets('off otherwise', (tester) async {
      late bool reduced;
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (c) {
              reduced = azSealReducedMotion(c);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(reduced, isFalse);
    });

    testWidgets('the Seal is still shown, and still, inside the paid drop', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const AzPaidDrop(
            child: AzSeal(
              state: AzSealState.confirmed,
              accent: Color(0xFF0A499E),
            ),
          ),
          reduced: true,
        ),
      );
      expect(find.byKey(const ValueKey('az-seal-still')), findsOneWidget);
      expect(find.byKey(const ValueKey('az-paid-drop-moving')), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('money lock', () {
    test('locked or authenticating: no amount, whatever the figure', () {
      expect(
        azSealAmountText(canViewMoney: false, formatted: 'GH₵ 12.00'),
        isNull,
      );
    });

    test('unlocked: the formatted figure passes through', () {
      expect(
        azSealAmountText(canViewMoney: true, formatted: 'GH₵ 12.00'),
        'GH₵ 12.00',
      );
    });

    test('an unknown or blank figure is null, never 0', () {
      expect(azSealAmountText(canViewMoney: true, formatted: null), isNull);
      expect(azSealAmountText(canViewMoney: true, formatted: '  '), isNull);
    });

    testWidgets('a locked Seal draws no amount line; an unlocked one does', (
      tester,
    ) async {
      final lock = MoneyAccessController();
      Widget seal() => Consumer(
        builder: (context, ref, _) => AzSeal(
          state: AzSealState.confirmed,
          accent: const Color(0xFF0A499E),
          amountText: azSealAmountText(
            canViewMoney: ref.watch(moneyAccessProvider).canViewMoney,
            formatted: 'GH₵ 12.00',
          ),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [moneyAccessProvider.overrideWith((ref) => lock)],
          child: _host(seal()),
        ),
      );
      expect(find.byKey(const ValueKey('az-seal-amount')), findsNothing);
      expect(find.textContaining('12.00'), findsNothing);

      final attempt = lock.beginUnlock();
      lock.finishUnlock(attempt);
      await tester.pump();
      expect(find.byKey(const ValueKey('az-seal-amount')), findsOneWidget);
      expect(find.text('GH₵ 12.00'), findsOneWidget);
    });
  });
}
