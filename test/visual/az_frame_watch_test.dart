import 'dart:ui' show FrameTiming;

import 'package:azaman/visual/az_frame_watch.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _fast = Duration(milliseconds: 6);
const _late = Duration(milliseconds: 40);

FrameTiming _timing({required Duration build, required Duration draw}) {
  final b = build.inMicroseconds;
  final d = draw.inMicroseconds;
  return FrameTiming(
    vsyncStart: 0,
    buildStart: 0,
    buildFinish: b,
    rasterStart: b,
    rasterFinish: b + d,
    rasterFinishWallTime: b + d,
  );
}

void main() {
  group('azJudgeFrames', () {
    List<Duration> frames(int late) => [
      for (var i = 0; i < 100; i++) i < late ? _late : _fast,
    ];

    test('a few late frames are normal', () {
      expect(azJudgeFrames(frames(0)), AzFrameVerdict.smooth);
      expect(azJudgeFrames(frames(25)), AzFrameVerdict.smooth);
    });

    test('more than a quarter late is slow', () {
      expect(azJudgeFrames(frames(26)), AzFrameVerdict.slow);
    });
  });

  group('AzFrameWatch', () {
    void report(FrameTiming timing, int times) => SchedulerBinding
        .instance
        .platformDispatcher
        .onReportTimings
        ?.call([for (var i = 0; i < times; i++) timing]);

    testWidgets('skips the opening, judges once, then stops listening', (
      tester,
    ) async {
      final verdicts = <AzFrameVerdict>[];
      final watch = AzFrameWatch(verdicts.add)..start();
      addTearDown(watch.stop);
      report(_timing(build: _late, draw: _late), azFramesSkipped);
      report(_timing(build: _fast, draw: _fast), azFramesJudged - 1);
      expect(verdicts, isEmpty);
      report(_timing(build: _fast, draw: _fast), 1);
      expect(verdicts, [AzFrameVerdict.smooth]);
      report(_timing(build: _late, draw: _late), azFramesJudged * 2);
      expect(verdicts, hasLength(1));
    });

    testWidgets('drawing late counts even when building is quick', (
      tester,
    ) async {
      final verdicts = <AzFrameVerdict>[];
      final watch = AzFrameWatch(verdicts.add)..start();
      addTearDown(watch.stop);
      report(
        _timing(build: _fast, draw: _late),
        azFramesSkipped + azFramesJudged,
      );
      expect(verdicts, [AzFrameVerdict.slow]);
    });
  });

  group('the tier follows the frames', () {
    Future<AzTierState> launch(AzFrameVerdict? verdict) async {
      final container = ProviderContainer(
        overrides: [
          azFrameWatcherProvider.overrideWithValue((report) {
            if (verdict != null) report(verdict);
          }),
        ],
      );
      container.read(azTierControllerProvider);
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      final state = container.read(azTierControllerProvider);
      container.dispose();
      return state;
    }

    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a smooth phone stays Full', () async {
      expect((await launch(AzFrameVerdict.smooth)).benchmark, AzTier.full);
      expect((await launch(null)).benchmark, AzTier.full);
    });

    test('one slow launch is Lite until the app is opened again', () async {
      SharedPreferences.setMockInitialValues({AzTierStore.overrideKey: 'auto'});
      expect((await launch(AzFrameVerdict.slow)).benchmark, AzTier.lite);
      expect((await launch(AzFrameVerdict.smooth)).benchmark, AzTier.full);
      // The smooth launch started the count again.
      expect((await launch(AzFrameVerdict.slow)).benchmark, AzTier.lite);
      expect((await launch(null)).benchmark, AzTier.full);
    });

    test('two slow launches in a row are Lite for good', () async {
      SharedPreferences.setMockInitialValues({AzTierStore.overrideKey: 'auto'});
      await launch(AzFrameVerdict.slow);
      await launch(AzFrameVerdict.slow);
      final state = await launch(null);
      expect(state.benchmark, AzTier.lite);
      expect(state.override, AzTierOverride.auto);
      expect(
        resolveAzTier(
          override: state.override,
          benchmark: state.benchmark,
          reducedMotion: false,
          lowPower: false,
        ),
        AzTier.lite,
      );
    });

    test(
      'slow frame history never switches the default away from Full',
      () async {
        for (final verdict in [
          AzFrameVerdict.slow,
          AzFrameVerdict.slow,
          null,
        ]) {
          final state = await launch(verdict);
          expect(state.benchmark, AzTier.lite);
          expect(state.override, AzTierOverride.full);
          expect(
            resolveAzTier(
              override: state.override,
              benchmark: state.benchmark,
              reducedMotion: false,
              lowPower: false,
            ),
            AzTier.full,
          );
        }
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey(AzTierStore.overrideKey), isFalse);
      },
    );

    test('a look picked by hand stays', () async {
      SharedPreferences.setMockInitialValues({
        AzTierStore.overrideKey: 'full',
        AzTierStore.benchmarkKey: 'full',
      });
      final state = await launch(AzFrameVerdict.slow);
      expect(state.override, AzTierOverride.full);
      expect(
        resolveAzTier(
          override: state.override,
          benchmark: state.benchmark,
          reducedMotion: false,
          lowPower: false,
        ),
        AzTier.full,
      );
    });
  });
}
