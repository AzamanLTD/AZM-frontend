// =============================================================================
// AZAMAN — PAGE TRANSITIONS  (Phase I)
//
// Global PageTransitionsBuilder wired into ThemeData so EVERY existing
// `Navigator.push(MaterialPageRoute(...))` call across the app picks up
// a shared-axis-horizontal style transition automatically — no need to
// rewrite 100+ call sites.
//
// The transition:
//   * Inbound page slides in from the right (6%) + fades in
//   * Outbound page drifts left (4%) + dims slightly
//   * 300ms forward, 250ms reverse (asymmetric — pops feel snappier)
//   * easeOutCubic enter, easeInCubic exit (matches MotionTokens)
//
// Respects reduced-motion: if the user has "remove animations" enabled,
// the page appears instantly with a crossfade only.
//
// Android's predictive back gesture works on all of them (back_aware_route).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/router/back_aware_route.dart';
import 'package:azaman/theme/motion_tokens.dart';

class AzamanPageTransitionsBuilder extends PageTransitionsBuilder {
  const AzamanPageTransitionsBuilder();

  static final _slideIn = Tween<Offset>(
    begin: const Offset(0.06, 0),
    end: Offset.zero,
  );
  static final _slideOut = Tween<Offset>(
    begin: Offset.zero,
    end: const Offset(-0.04, 0),
  );
  static final _dim = Tween<double>(begin: 1.0, end: 0.92);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => azBackAwareTransitions<T>(
    route: route,
    context: context,
    animation: animation,
    secondaryAnimation: secondaryAnimation,
    child: child,
    motion: _motion,
  );

  static Widget _motion(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Reduced motion: crossfade only, no slide
    if (MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: animation, child: child);
    }

    return AzEasedMotion(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      curve: MotionTokens.enter,
      reverseCurve: MotionTokens.exit,
      builder: (context, eased, easedBelow) => SlideTransition(
        // Outgoing page: drift left, dim slightly
        position: _slideOut.animate(easedBelow),
        child: FadeTransition(
          opacity: _dim.animate(easedBelow),
          // Inbound page: slide from right, fade in
          child: SlideTransition(
            position: _slideIn.animate(eased),
            child: FadeTransition(opacity: eased, child: child),
          ),
        ),
      ),
    );
  }
}
