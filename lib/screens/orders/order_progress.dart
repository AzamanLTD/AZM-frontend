// =============================================================================
// ORDER PROGRESS — where an order stands, read from what the store reported.
//
// The store writes free-form status words into the order's timeline. This file
// maps them onto four stages a customer understands. A word it does not
// recognise is NOT guessed at: the stage stays unknown and the screen says so,
// it never invents progress. Delivered counts only when the store said so or
// the server recorded an arrival.
// =============================================================================

import 'package:flutter/foundation.dart';

/// The four stages every order passes through.
enum TrackStage {
  confirmed('Confirmed'),
  preparing('Preparing'),
  onTheWay('On the way'),
  delivered('Delivered');

  const TrackStage(this.label);
  final String label;
}

/// The stage a single status word belongs to, or null when unrecognised.
TrackStage? stageOfStatus(String status) {
  final s = status.toLowerCase().replaceAll(RegExp(r'[_\-]+'), ' ');
  if (s.contains('out for') ||
      s.contains('on the way') ||
      s.contains('en route') ||
      s.contains('enroute') ||
      s.contains('transit') ||
      s.contains('picked up') ||
      s.contains('dispatch') ||
      s.contains('courier') ||
      s.contains('rider')) {
    return TrackStage.onTheWay;
  }
  if (s.contains('deliver') ||
      s.contains('complete') ||
      s.contains('arrived')) {
    return TrackStage.delivered;
  }
  if (s.contains('prepar') ||
      s.contains('cook') ||
      s.contains('kitchen') ||
      s.contains('pack') ||
      s.contains('ready') ||
      s.contains('process')) {
    return TrackStage.preparing;
  }
  if (s.contains('confirm') ||
      s.contains('accept') ||
      s.contains('paid') ||
      s.contains('placed') ||
      s.contains('received')) {
    return TrackStage.confirmed;
  }
  return null;
}

/// The furthest stage reached by [statuses] (oldest first or any order), or
/// null when none of them is recognised. A recorded arrival means delivered.
TrackStage? currentStage(Iterable<String> statuses, {bool arrived = false}) {
  if (arrived) return TrackStage.delivered;
  TrackStage? best;
  for (final s in statuses) {
    final stage = stageOfStatus(s);
    if (stage != null && (best == null || stage.index > best.index)) {
      best = stage;
    }
  }
  return best;
}

/// "12 min", "1 h 05 min", "Arrived", or null when there is no ETA.
String? etaCountdown(DateTime? eta, {DateTime? now}) {
  if (eta == null) return null;
  final left = eta.difference(now ?? DateTime.now());
  if (left.isNegative) return 'Arrived';
  final mins = left.inMinutes < 1 ? 1 : left.inMinutes;
  if (mins < 60) return '$mins min';
  return '${mins ~/ 60} h ${(mins % 60).toString().padLeft(2, '0')} min';
}

@immutable
class StageStep {
  const StageStep(this.stage, {required this.done, required this.current});
  final TrackStage stage;
  final bool done;
  final bool current;
}

/// The four steps with their state. With an unknown stage nothing is done and
/// nothing is current.
List<StageStep> stageSteps(TrackStage? stage) => [
  for (final s in TrackStage.values)
    StageStep(
      s,
      done: stage != null && s.index < stage.index,
      current: stage != null && s.index == stage.index,
    ),
];
