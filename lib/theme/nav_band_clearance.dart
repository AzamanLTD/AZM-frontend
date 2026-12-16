// =============================================================================
// NAV BAND CLEARANCE  (Persistent-nav occlusion fix, 2026-10-13)
//
// THE PROBLEM THIS FILE EXISTS FOR
// --------------------------------
// The shell runs `Scaffold(extendBody: true, bottomNavigationBar:
// PremiumBottomNav)`. Tab content therefore paints BEHIND the persistent
// band — and until now each page guessed its own bottom padding with magic
// numbers (120, 120, 106…). A guess that is too small on one device hides
// the last interactive item behind the band; a guess that is too large
// wastes a strip of screen on every other device.
//
// THE SINGLE SOURCE OF TRUTH
// -------------------------
// Flutter's Scaffold (extendBody: true) ALREADY publishes the live
// bottom-widget height into the body's MediaQuery:
//
//     padding.bottom = max(system safe-area bottom, band height)
//
// That value tracks the band itself — compression while scrolling, the
// IME-riding pad while the band's search field has focus, and the device's
// safe area — with zero hardcoded numbers. Every tab page keeps
// `SafeArea(bottom: false)` so the inset survives to this call.
//
//     final clearance = navBandClearance(context);   // exact, live
//
// On routes WITHOUT the persistent band (pushed screens live above the
// shell), the same call degrades to the system safe-area bottom — so a
// widget can use it uniformly and never over-pad a band-less surface.
//
// [AzSpace.navClearanceHeight] remains ONLY where a constraint-STABLE
// number is genuinely required (Home's fold composition measures against
// a fixed extent; it must not re-read mid-gesture). Everything else reads
// the live value.
// =============================================================================

import 'package:flutter/widgets.dart';

/// The live bottom clearance of the persistent nav band, in logical pixels.
///
/// Under the shell this is the exact height the band eats from the page
/// (including the safe area); away from the shell it is just the safe area.
double navBandClearance(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom;

/// Breathing room kept between the last interactive item and the band.
///
/// "Reachable" should not mean "kissing the pill's top edge": content that
/// ends exactly at the band is visually cramped and half a finger-width of
/// overshoot feels like a miss. Every clearance-consuming surface adds this
/// gap on top of [navBandClearance].
const double kNavBandGap = 16;

/// Scroll padding that clears the nav band: [base] with its bottom raised by
/// [navBandClearance] plus [kNavBandGap]. The one helper every shell tab's
/// ListView, GridView or CustomScrollView uses, so its last row can always be
/// scrolled fully above the band and the + launcher.
EdgeInsets navBandScrollPadding(
  BuildContext context, {
  EdgeInsets base = EdgeInsets.zero,
}) => base.copyWith(
  bottom: base.bottom + navBandClearance(context) + kNavBandGap,
);

// =============================================================================
// THE PUSHED-PAGE BAND INSET  (Nav-band clearance, 2026-12-16)
//
// Everything above covers the SHELL tabs, where the Scaffold publishes the
// band's height. A page PUSHED over the shell has no such Scaffold: the
// contextual band (back chevron + title) is mounted in the MaterialApp builder
// ABOVE the navigator, so it floats over the page and the page knew nothing
// about it. Buttons and last rows ended under it and could not be tapped.
//
// The builder now wraps the navigator in a [NavBandInsetScope] and raises the
// MediaQuery bottom padding and view padding by the band's footprint whenever
// the band is showing. Every SafeArea, every scrollable that takes the default
// padding, every Scaffold floating action button and every dock that wraps
// itself in a SafeArea then sits above the band with no change of its own. A
// page that lays out with explicit padding reads [navBandScrollPadding] or
// [navBandClearance], which now carry the same number.
//
// The shell page itself owns its own bottom nav and is exempt
// ([NavBandInsetExempt]); the band is hidden whenever an imperative route
// (sheet, dialog, sibling screen) covers the page, and the inset goes with it.
// =============================================================================

/// How much of the bottom edge the contextual band covers right now.
///
/// [height] is zero when the band is hidden, when the shell owns the screen, or
/// when the keyboard has pushed it off screen. [outerPadding] and
/// [outerViewPadding] are the MediaQuery values BEFORE the band's share was
/// added, so a page that owns its own bottom can take them back.
class NavBandInsetScope extends InheritedWidget {
  const NavBandInsetScope({
    super.key,
    required this.height,
    required this.outerPadding,
    required this.outerViewPadding,
    required super.child,
  });

  final double height;
  final EdgeInsets outerPadding;
  final EdgeInsets outerViewPadding;

  static NavBandInsetScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NavBandInsetScope>();

  @override
  bool updateShouldNotify(NavBandInsetScope oldWidget) =>
      height != oldWidget.height ||
      outerPadding != oldWidget.outerPadding ||
      outerViewPadding != oldWidget.outerViewPadding;
}

/// The band's current footprint on a pushed page; 0 away from the band.
double navBandInset(BuildContext context) =>
    NavBandInsetScope.maybeOf(context)?.height ?? 0;

/// For a page that draws its own bottom bar (the shell with its Home / Chat /
/// Market pill): hands the page back the MediaQuery it would have had without
/// the contextual band, so the band's inset never double-counts there.
class NavBandInsetExempt extends StatelessWidget {
  const NavBandInsetExempt({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = NavBandInsetScope.maybeOf(context);
    if (scope == null || scope.height == 0) return child;
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(
        padding: mq.padding.copyWith(bottom: scope.outerPadding.bottom),
        viewPadding: mq.viewPadding.copyWith(
          bottom: scope.outerViewPadding.bottom,
        ),
      ),
      child: child,
    );
  }
}
