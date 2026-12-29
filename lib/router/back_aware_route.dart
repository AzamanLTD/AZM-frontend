// =============================================================================
// AZAMAN — GOING BACK WITH A FINGER, ON EVERY PUSHED PAGE
//
// The app's pages keep their own movement when they open and when a button
// closes them. What a custom transition loses is the platform's own way back:
//
//   iPhone   the swipe from the left edge, which tracks the finger and can be
//            let go half-way.
//   Android  predictive back: the page shrinks under the thumb while the page
//            below shows, and springs back when the gesture is abandoned.
//
// [azBackAwareTransitions] puts both back, once, for every route family:
// [AzPageRoute] (pages pushed by hand), the router pages in
// router/transitions.dart, and the app-wide builder used by
// MaterialPageRoute.
//
// How it works: two layers with fixed places in the tree. While no finger is
// going back, the page's own movement plays and the platform layer rests.
// While a finger is, the own movement rests and the platform layer follows
// the finger. The page is never rebuilt from scratch when they change over.
//
// It does not fight sideways gestures inside a page. The iPhone swipe only
// starts in the first 20 points from the edge, so card pagers, seat maps,
// maps, chat swipes and story groups keep every drag that starts further in;
// on Android the system owns the edge. A page that may not be left yet (a
// PopScope that says no) refuses the gesture, and the ordinary back action
// then asks the person.
// =============================================================================

import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// The page's own movement: what a [PageRouteBuilder.transitionsBuilder] does.
typedef AzRouteMotion =
    Widget Function(
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child,
    );

/// Wraps [motion] so the platform's back gesture works on [route].
Widget azBackAwareTransitions<T>({
  required PageRoute<T> route,
  required BuildContext context,
  required Animation<double> animation,
  required Animation<double> secondaryAnimation,
  required Widget child,
  required AzRouteMotion motion,
  bool shareSurface = true,
}) {
  final fingerIsGoingBack = route.popGestureInProgress;
  final gesture = fingerIsGoingBack ? animation : kAlwaysCompleteAnimation;
  final gestureBelow = fingerIsGoingBack
      ? secondaryAnimation
      : kAlwaysDismissedAnimation;

  final Widget page = switch (Theme.of(context).platform) {
    TargetPlatform.iOS || TargetPlatform.macOS =>
      CupertinoRouteTransitionMixin.buildPageTransitions<T>(
        route,
        context,
        gesture,
        gestureBelow,
        child,
      ),
    TargetPlatform.android =>
      const PredictiveBackPageTransitionsBuilder().buildTransitions<T>(
        route,
        context,
        gesture,
        gestureBelow,
        child,
      ),
    _ => child,
  };

  // A whole-screen shared-axis fill would briefly paint a flat colour
  // across both waterlines. Keep both pages registered to the viewport.
  // The destination reveals its own foreground. Never crossfade two
  // pages of text. On pop retire the covering page as soon as the
  // previous surface is ready. Interactive back still belongs to the OS.
  final shared =
      shareSurface &&
      !fingerIsGoingBack &&
      ToneTideHost.sharesRoute(context, route);
  final rest = fingerIsGoingBack || shared;
  final result = motion(
    context,
    rest ? kAlwaysCompleteAnimation : animation,
    rest ? kAlwaysDismissedAnimation : secondaryAnimation,
    page,
  );
  if (!shareSurface) return result;
  return FadeTransition(
    opacity: shared && animation.status == AnimationStatus.reverse
        ? kAlwaysDismissedAnimation
        : kAlwaysCompleteAnimation,
    child: result,
  );
}

/// [azBackAwareTransitions] for a router page, whose transitions builder is
/// handed no route: it is read from [context].
Widget azBackAwarePageTransitions({
  required BuildContext context,
  required Animation<double> animation,
  required Animation<double> secondaryAnimation,
  required Widget child,
  required AzRouteMotion motion,
}) {
  final route = ModalRoute.of(context);
  if (route is! PageRoute<Object?>) {
    return motion(context, animation, secondaryAnimation, child);
  }
  return azBackAwareTransitions<Object?>(
    route: route,
    context: context,
    animation: animation,
    secondaryAnimation: secondaryAnimation,
    child: child,
    motion: motion,
  );
}

/// A [PageRouteBuilder] the person can also leave with the platform's back
/// gesture. Use it for every full page pushed with its own transition.
///
/// Overlays that are not pages (the photo lightbox, the story viewer, the
/// wallet picker) keep [PageRouteBuilder]: they are closed by a pull or a
/// tap, and the edge belongs to their own sideways swipe.
class AzPageRoute<T> extends PageRouteBuilder<T> {
  AzPageRoute({
    this.shareSurface = false,
    super.settings,
    required super.pageBuilder,
    super.transitionsBuilder,
    super.transitionDuration,
    super.reverseTransitionDuration,
    super.fullscreenDialog,
  });

  final bool shareSurface;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => azBackAwareTransitions<T>(
    route: this,
    context: context,
    animation: animation,
    secondaryAnimation: secondaryAnimation,
    child: child,
    motion: super.buildTransitions,
    shareSurface: shareSurface,
  );
}

/// Eases a page's two movements for as long as the page is there.
///
/// A route's transition is built again on every frame it moves. Making a
/// [CurvedAnimation] there left two more listeners on the route each time,
/// kept until the page was closed. These are made once, follow the route when
/// it hands over another animation (a finger starting to go back), and are let
/// go with the page.
class AzEasedMotion extends StatefulWidget {
  const AzEasedMotion({
    super.key,
    required this.animation,
    required this.secondaryAnimation,
    required this.curve,
    this.reverseCurve,
    required this.builder,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Curve curve;
  final Curve? reverseCurve;
  final Widget Function(
    BuildContext context,
    Animation<double> eased,
    Animation<double> easedBelow,
  )
  builder;

  @override
  State<AzEasedMotion> createState() => _AzEasedMotionState();
}

class _AzEasedMotionState extends State<AzEasedMotion> {
  late CurvedAnimation _eased = _ease(widget.animation);
  late CurvedAnimation _below = _ease(widget.secondaryAnimation);

  CurvedAnimation _ease(Animation<double> parent) => CurvedAnimation(
    parent: parent,
    curve: widget.curve,
    reverseCurve: widget.reverseCurve,
  );

  @override
  void didUpdateWidget(AzEasedMotion old) {
    super.didUpdateWidget(old);
    final curves =
        old.curve != widget.curve || old.reverseCurve != widget.reverseCurve;
    if (curves || old.animation != widget.animation) {
      _eased.dispose();
      _eased = _ease(widget.animation);
    }
    if (curves || old.secondaryAnimation != widget.secondaryAnimation) {
      _below.dispose();
      _below = _ease(widget.secondaryAnimation);
    }
  }

  @override
  void dispose() {
    _eased.dispose();
    _below.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _eased, _below);
}
