import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/az_drift_mark.dart';
import 'package:azaman/widgets/rive/az_rive_loaders.dart';
import 'package:azaman/widgets/rive/az_rive_result.dart';

const _blue = Color(0xFF0A499E);

class _Rec implements AzRiveInputSink {
  final calls = <String, Object?>{};
  @override
  void setBool(String n, bool v) => calls[n] = v;
  @override
  void setNumber(String n, double v) => calls[n] = v;
  @override
  void setEnum(String n, String v) => calls[n] = v;
  @override
  void setColor(String n, Color v) => calls[n] = v;
  @override
  void fire(String n) => calls['fire:$n'] = true;
}

class _Throws extends _Rec {
  @override
  void setBool(String n, bool v) => throw StateError('no such input');
}

Widget _host(Widget child, {bool reduced = false}) => ProviderScope(
  child: MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Overlay(
        initialEntries: [OverlayEntry(builder: (_) => Center(child: child))],
      ),
    ),
  ),
);

void main() {
  tearDown(() {
    AzRiveLoaders.debugUseRive = null;
    AzRiveLoaders.debugLoader = null;
    AzRiveLoaders.debugReset();
  });

  group('input mapping', () {
    test('loader passes tier, accent, reduced motion and busy', () {
      final m = azLoaderInputs(
        tier: AzTier.full,
        reducedMotion: false,
        accent: _blue,
      );
      expect(m['tier'], 'full');
      expect(m['accent'], _blue);
      expect(m['reducedMotion'], false);
      expect(m['busy'], true);
      expect(m.containsKey('progress'), isFalse, reason: 'unknown is not 0');
    });

    test('still tier or reduced motion both switch reducedMotion on', () {
      expect(
        azFeedbackInputs(
          tier: AzTier.still,
          reducedMotion: false,
          accent: _blue,
        )['reducedMotion'],
        true,
      );
      expect(
        azFeedbackInputs(
          tier: AzTier.lite,
          reducedMotion: true,
          accent: _blue,
        )['reducedMotion'],
        true,
      );
      expect(
        azFeedbackInputs(
          tier: AzTier.lite,
          reducedMotion: false,
          accent: _blue,
        )['tier'],
        'lite',
      );
    });

    test('progress is clamped, and only sent when known', () {
      Map<String, Object> m(double? p) => azLoaderInputs(
        tier: AzTier.full,
        reducedMotion: false,
        accent: _blue,
        progress: p,
      );
      expect(m(1.7)['progress'], 1.0);
      expect(m(-2)['progress'], 0.0);
      expect(m(0.4)['progress'], 0.4);
      expect(m(double.nan).containsKey('progress'), isFalse);
    });

    test('pull is held at 1 while busy and clamped otherwise', () {
      Map<String, Object> m(double pull, bool busy) => azPullRefreshInputs(
        tier: AzTier.full,
        reducedMotion: false,
        accent: _blue,
        pull: pull,
        busy: busy,
      );
      expect(m(0.2, true)['pull'], 1.0);
      expect(m(0.4, false)['pull'], 0.4);
      expect(m(3, false)['pull'], 1.0);
      expect(m(double.nan, false)['pull'], 0.0);
    });

    test('apply writes each input by type and skips failures', () {
      final r = _Rec();
      azApplyRiveInputs(
        r,
        azPullRefreshInputs(
          tier: AzTier.lite,
          reducedMotion: false,
          accent: _blue,
          pull: 0.5,
          busy: false,
        ),
      );
      expect(r.calls, {
        'accent': _blue,
        'reducedMotion': false,
        'tier': 'lite',
        'pull': 0.5,
        'busy': false,
      });
      final t = _Throws();
      expect(
        () => azApplyRiveInputs(
          t,
          azLoaderInputs(
            tier: AzTier.full,
            reducedMotion: false,
            accent: _blue,
          ),
        ),
        returnsNormally,
      );
      expect(t.calls['tier'], 'full', reason: 'later inputs still land');
    });
  });

  group('fallback', () {
    testWidgets('every widget draws the mark under test', (t) async {
      // The loader and the pull-to-refresh are the drifting mark; the result
      // marks are the settled one.
      for (final w in <Widget>[const AzRiveSuccess(), const AzRiveFail()]) {
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(_host(w));
        expect(find.byType(AzMarkStill), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      for (final w in <Widget>[
        const AzRiveLoader(),
        const AzRivePullRefresh(pull: 0.5, busy: false),
      ]) {
        // A fresh overlay each time: its entries are built only once.
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(_host(w));
        expect(find.byType(AzDriftMark), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    });

    testWidgets('a custom fallback replaces the mark', (t) async {
      await t.pumpWidget(
        _host(const AzRiveLoader(fallback: Text('wait', key: Key('fb')))),
      );
      expect(find.byKey(const Key('fb')), findsOneWidget);
      expect(find.byType(AzDriftMark), findsNothing);
    });

    testWidgets('a failing loader keeps the mark and never throws', (t) async {
      AzRiveLoaders.debugUseRive = true;
      var asked = 0;
      AzRiveLoaders.debugLoader = (asset) async {
        asked++;
        return null;
      };
      await t.pumpWidget(_host(const AzRiveSuccess()));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(asked, 1);
      expect(find.byType(AzMarkStill), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('a throwing loader keeps the mark and never throws', (t) async {
      AzRiveLoaders.debugUseRive = true;
      AzRiveLoaders.debugLoader = (asset) async => throw StateError('bad');
      await t.pumpWidget(_host(const AzRiveFail()));
      await t.pump();
      expect(find.byType(AzMarkStill), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('the runtime is not asked for at all under test', (t) async {
      var asked = 0;
      AzRiveLoaders.debugLoader = (asset) async {
        asked++;
        return null;
      };
      await t.pumpWidget(_host(const AzRiveLoader()));
      await t.pump();
      expect(asked, 0);
    });

    testWidgets('semantics: loader says Loading, pull refresh is silent', (
      t,
    ) async {
      final h = t.ensureSemantics();
      await t.pumpWidget(_host(const AzRiveLoader()));
      expect(find.bySemanticsLabel('Loading'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(_host(const AzRivePullRefresh(pull: 0, busy: false)));
      expect(find.bySemanticsLabel('Loading'), findsNothing);
      h.dispose();
    });

    testWidgets('reduced motion still renders without error', (t) async {
      await t.pumpWidget(_host(const AzRiveLoader(), reduced: true));
      expect(find.byType(AzDriftMark), findsOneWidget);
      // Reduced motion is the settled mark: nothing is left ticking.
      expect(t.hasRunningAnimations, isFalse);
    });
  });

  group('result overlay', () {
    testWidgets('shows the matching mark, then removes it', (t) async {
      late BuildContext ctx;
      await t.pumpWidget(
        _host(
          Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      );
      showAzRiveResult(ctx, success: true);
      await t.pump();
      expect(
        find.byKey(const ValueKey('az-rive-result-success')),
        findsOneWidget,
      );
      await t.pump(const Duration(milliseconds: 1700));
      expect(
        find.byKey(const ValueKey('az-rive-result-success')),
        findsNothing,
      );
      showAzRiveResult(ctx, success: false);
      await t.pump();
      expect(find.byKey(const ValueKey('az-rive-result-fail')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1700));
    });
  });
}
