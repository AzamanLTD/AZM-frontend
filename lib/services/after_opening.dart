import 'package:flutter/scheduler.dart';

/// Runs [work] once the opening movement of a page is over: after the first
/// frame that leaves nothing animating, or after [atMost] if something keeps
/// moving.
///
/// Plugins answer on the thread that builds the page, so starting several of
/// them while a page arrives is felt as a stutter in that arrival.
void afterOpening(
  void Function() work, {
  Duration atMost = const Duration(seconds: 2),
}) {
  final scheduler = SchedulerBinding.instance;
  Duration? began;
  void look(Duration now) {
    final waited = now - (began ??= now);
    if (scheduler.transientCallbackCount == 0 || waited >= atMost) {
      work();
    } else {
      // Something is animating, so another frame is on its way.
      scheduler.addPostFrameCallback(look);
    }
  }

  scheduler.addPostFrameCallback(look);
  scheduler.ensureVisualUpdate();
}
