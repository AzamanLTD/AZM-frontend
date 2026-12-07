// HOME FIT — how much vertical air the resting Home can afford.
//
// Owner direction (7 Dec 2026): on a common 360x800 phone the resting Home
// must show the whole reminder deck above the floating nav, and the top of
// Recent, without a scroll. The gaps between the header icons and the
// greeting, the greeting and the cards, and the Balance/Visa pills and the
// curvy lines are therefore tight on compact phones and open back up on
// tall ones, so a tall phone keeps the airy composition it had.
//
// The measure is the height left once the system bars are taken away (the
// status bar and the gesture or three-button bar, from the view padding):
// a 360x800 phone with three-button navigation has 24dp less room than the
// same phone with a gesture bar, and gets a tighter Home.
//
//   * [HomeFitData.fit]: 0 when the usable height is 752dp or less (360x800
//     with a 24dp status bar and a 24dp gesture bar), 1 at 867dp or more,
//     linear between. Each gap lerps between its compact and roomy value.
//   * [HomeFitData.squeeze]: 0 at 752dp, 1 at 728dp or less (the same phone
//     with a 48dp three-button bar). A few gaps give up a little more.
//
// Home computes the data once, above its SafeArea, and publishes it with
// [HomeFitScope] so every block reads the same numbers. Outside Home (a
// widget pumped on its own) there is no scope and every block keeps its
// roomy, original geometry.
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

@immutable
class HomeFitData {
  const HomeFitData({required this.fit, required this.squeeze});

  /// The original, airy composition: what a block outside Home gets.
  static const HomeFitData roomy = HomeFitData(fit: 1, squeeze: 0);

  /// Usable height at or below which every gap takes its compact value.
  static const double compactHeight = 752;

  /// Usable height at or above which every gap takes its roomy value.
  static const double roomyHeight = 867;

  /// How far below [compactHeight] the squeeze reaches its full strength.
  static const double squeezeSpan = 24;

  /// The data for a usable (system-bar-free) height.
  factory HomeFitData.forUsableHeight(double usable) => HomeFitData(
    fit: ((usable - compactHeight) / (roomyHeight - compactHeight)).clamp(
      0.0,
      1.0,
    ),
    squeeze: ((compactHeight - usable) / squeezeSpan).clamp(0.0, 1.0),
  );

  /// The data for the view: its height less the system bars' view padding.
  factory HomeFitData.fromMediaQuery(MediaQueryData data) =>
      HomeFitData.forUsableHeight(
        data.size.height - data.viewPadding.top - data.viewPadding.bottom,
      );

  /// 0 (compact) .. 1 (roomy).
  final double fit;

  /// 0 (no extra squeeze) .. 1 (a short phone: a few gaps tighten more).
  final double squeeze;

  /// [compact] on a compact phone, [roomy] on a tall one, linear between.
  double gap(double compact, double roomy) => lerpDouble(compact, roomy, fit)!;

  @override
  bool operator ==(Object other) =>
      other is HomeFitData && other.fit == fit && other.squeeze == squeeze;

  @override
  int get hashCode => Object.hash(fit, squeeze);
}

/// Publishes Home's [HomeFitData] to the blocks inside it.
class HomeFitScope extends InheritedWidget {
  const HomeFitScope({super.key, required this.data, required super.child});

  final HomeFitData data;

  @override
  bool updateShouldNotify(HomeFitScope oldWidget) => oldWidget.data != data;
}

abstract final class HomeFit {
  /// Home's fit data, or [HomeFitData.roomy] outside Home.
  static HomeFitData of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeFitScope>()?.data ??
      HomeFitData.roomy;

  /// [compact] on a compact phone, [roomy] on a tall one, linear between.
  static double gap(BuildContext context, double compact, double roomy) =>
      of(context).gap(compact, roomy);
}
