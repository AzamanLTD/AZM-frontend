import 'dart:ui' show FrameTiming;

import 'package:flutter/scheduler.dart';

/// What the frames of one launch said about this phone.
enum AzFrameVerdict { smooth, slow }

/// The longest a frame may take to build, or to draw, and still be on time
/// on a 60 Hz screen.
const Duration azFrameBudget = Duration(microseconds: 16667);

/// The first frames open pages and load pictures, which says little about how
/// the phone copes afterwards.
const int azFramesSkipped = 30;

/// How many frames are judged: about two seconds of movement.
const int azFramesJudged = 120;

/// A phone is slow when more than a quarter of its frames miss
/// [azFrameBudget]. A few late ones are normal on any phone. Pure.
AzFrameVerdict azJudgeFrames(List<Duration> frames) {
  final late = frames.where((f) => f > azFrameBudget).length;
  return late * 4 > frames.length ? AzFrameVerdict.slow : AzFrameVerdict.smooth;
}

/// Listens to real frame times until it has enough to judge, then stops.
class AzFrameWatch {
  AzFrameWatch(this.onVerdict);

  final void Function(AzFrameVerdict verdict) onVerdict;

  final List<Duration> _frames = [];
  int _seen = 0;
  bool _running = false;

  void start() {
    if (_running) return;
    _running = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void stop() {
    if (!_running) return;
    _running = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      if (!_running) return;
      if (_seen++ < azFramesSkipped) continue;
      final build = t.buildDuration;
      final draw = t.rasterDuration;
      _frames.add(build > draw ? build : draw);
      if (_frames.length < azFramesJudged) continue;
      stop();
      onVerdict(azJudgeFrames(_frames));
    }
  }
}
