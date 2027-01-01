// lib/widgets/settings/az_reveal_drawer.dart
// =============================================================================
// THE REVEAL DRAWER — the page moves, the drawer was always there.
//
// The settings drawer does not slide OVER the app. It lives underneath, on
// the right, and the whole app (page + bottom nav) slides left ON TOP of it
// to reveal it, the way the X side menu works: as it travels the page
// rounds its corners, settles back slightly (a small scale) and casts a soft
// shadow onto the drawer, so it clearly sits above it. Tapping or dragging
// the slid-away page brings it back; so does system back.
//
//   closed                         open
//   ┌──────────────┐             ╭────╮┌──────────────┐
//   │   the app    │      →      │app ││   drawer     │
//   │              │             │dim ││  (was here)  │
//   └──────────────┘             ╰────╯└──────────────┘
//
// Gestures: drag from the right edge to open (the page follows the finger),
// drag the page right or tap it to close. A drag commits once it has
// covered [kRevealCommitFraction] of the travel, or on a fling; anything
// shorter snaps back to where it started.
//
// Reduced motion: open and close snap instead of travelling (a drag still
// follows the finger — that is direct manipulation, not animation).
// Reduce effects: the page keeps its rounded corners and dim but drops the
// blurred shadow and the scale; a hairline keeps its edge readable instead.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/reduce_effects_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/after_opening.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_release.dart';
import 'package:azaman/router/back_layers.dart';
import 'package:azaman/theme/az_control_motion.dart';
import 'package:azaman/widgets/settings/drawer_portrait.dart';

/// How much of the travel a drag must cover to commit (open from closed, or
/// close from open). Shorter drags snap back.
const double kRevealCommitFraction = 0.35;

/// A fling at or above this speed (logical px/s) commits in its direction,
/// however short the drag.
const double kRevealFlingVelocity = 350;

/// The page's corner radius once the drawer is fully open.
const double kRevealPageRadius = 30;

/// How far the page settles back (scale 1 → 1 - this) when fully open.
const double kRevealPageSettle = 0.06;

/// Opens and closes an [AzRevealDrawer] from anywhere that holds it.
class AzRevealDrawerController extends ChangeNotifier {
  _AzRevealDrawerState? _state;

  bool get isOpen => _state?._isOpen ?? false;

  void open() => _state?._animateTo(1);
  void close() => _state?._animateTo(0);
  void toggle() => isOpen ? close() : open();

  void _changed() => notifyListeners();
}

/// Lets anything inside the drawer close it (a row that navigates should
/// close the drawer first, never pop a route).
class AzRevealDrawerScope extends InheritedWidget {
  const AzRevealDrawerScope({
    super.key,
    required this.close,
    required super.child,
  });

  final VoidCallback close;

  static AzRevealDrawerScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AzRevealDrawerScope>();

  @override
  bool updateShouldNotify(AzRevealDrawerScope old) => false;
}

class AzRevealDrawer extends ConsumerStatefulWidget {
  const AzRevealDrawer({
    super.key,
    required this.controller,
    required this.drawer,
    required this.child,
    this.edgeDragWidth = 20,
    this.transferPortrait = false,
    this.enabled = true,
  });

  final AzRevealDrawerController controller;
  final Widget drawer;
  final Widget child;

  /// Width of the right-edge strip that starts an opening drag, measured
  /// from the end of the system gesture inset (Android's back-gesture zone),
  /// so the strip is never entirely inside the zone the OS keeps.
  final double edgeDragWidth;
  final bool transferPortrait;

  /// When false (e.g. the + launcher owns the screen) the edge drag is off.
  final bool enabled;

  @override
  ConsumerState<AzRevealDrawer> createState() => _AzRevealDrawerState();
}

class _AzRevealDrawerState extends ConsumerState<AzRevealDrawer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );

  final _portraits = DrawerPortraitAnchors();
  double _drawerWidth = 320;

  /// True from the first move of a drag that started on the edge strip
  /// until it ends. The strip must stay MOUNTED for that whole drag: it
  /// used to be built only while the drawer was fully closed, so the first
  /// pixel of travel removed it, its recognizer was disposed mid-gesture,
  /// the drag end never arrived and the drawer stayed stuck a few pixels
  /// open instead of opening.
  bool _edgeDragging = false;

  /// The drawer is out of sight at first, so building it (and the calls it
  /// makes) waits until the page has arrived, or until it is pulled.
  bool _built = false;

  /// Where the drawer was when the current drag started (0 closed, 1 open).
  double _dragStart = 0;

  bool get _isOpen => _t.value > 0.5 || (_t.isAnimating && _t.velocity > 0);

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
    afterOpening(() {
      if (mounted && !_built) setState(() => _built = true);
    });
  }

  @override
  void didUpdateWidget(AzRevealDrawer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller._state = null;
      widget.controller._state = this;
    }
  }

  @override
  void dispose() {
    if (widget.controller._state == this) widget.controller._state = null;
    _t.dispose();
    super.dispose();
  }

  /// [speed], in drawers per second, is what a finger left behind.
  void _animateTo(double target, [double? speed]) {
    if (!mounted) return;
    final opening = target > _t.value;
    if (opening && _t.value < 0.05) HapticFeedback.lightImpact();
    final travel = AzMotion.of(context).travel;
    if (!travel) {
      _t.value = target;
    } else if (speed != null) {
      _t.release(
        target,
        velocity: speed,
        response: opening ? .40 : .34,
        damping: 1,
        point: 1 / _drawerWidth,
      );
    } else {
      _t.animateTo(
        target,
        duration: Duration(
          milliseconds: (380 * (target - _t.value).abs())
              .clamp(140, 380)
              .round(),
        ),
        curve: opening ? Curves.easeOutCubic : Curves.easeInOutCubic,
      );
    }
    widget.controller._changed();
  }

  void _onDragStart(DragStartDetails _) {
    _t.stop();
    _dragStart = _t.value;
  }

  void _onEdgeDragStart(DragStartDetails d) {
    _edgeDragging = true;
    _onDragStart(d);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    // Dragging LEFT opens (the page travels left with the finger).
    _t.value = (_t.value - d.primaryDelta! / _drawerWidth).clamp(0.0, 1.0);
  }

  /// The edge drag is over: the strip may leave (it is only offered while
  /// the drawer is closed).
  void _endEdgeDrag() {
    if (_edgeDragging && mounted) setState(() => _edgeDragging = false);
  }

  void _onDragEnd(DragEndDetails d) {
    _endEdgeDrag();
    final v = d.primaryVelocity ?? 0;
    final speed = -v / _drawerWidth;
    if (v <= -kRevealFlingVelocity) {
      _animateTo(1, speed);
    } else if (v >= kRevealFlingVelocity) {
      _animateTo(0, speed);
    } else {
      // Commit once the drag has covered enough of the travel in either
      // direction; otherwise go back to where the drag began.
      final moved = _t.value - _dragStart;
      if (moved >= kRevealCommitFraction) {
        _animateTo(1, speed);
      } else if (moved <= -kRevealCommitFraction) {
        _animateTo(0, speed);
      } else {
        _animateTo(_dragStart >= 0.5 ? 1 : 0, speed);
      }
    }
  }

  void _onDragCancel() {
    _endEdgeDrag();
    // A drag that died half way (another gesture won, the pointer was
    // cancelled) goes back to where it began instead of staying stuck.
    if (!_t.isAnimating && _t.value > 0 && _t.value < 1) {
      _animateTo(_dragStart >= 0.5 ? 1 : 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final reduceEffects = ref.watch(reduceEffectsProvider);
    final motion = AzControlMotion.of(context, ref);
    final edgeWidth =
        widget.edgeDragWidth + MediaQuery.systemGestureInsetsOf(context).right;
    return LayoutBuilder(
      builder: (context, box) {
        _drawerWidth = math.min(box.maxWidth * 0.84, 360.0);
        return AnimatedBuilder(
          animation: _t,
          builder: (context, _) {
            final t = _t.value;
            final shown = t > 0;
            if (shown) _built = true;
            final radius = kRevealPageRadius * t;
            final scale = reduceEffects ? 1.0 : 1 - kRevealPageSettle * t;
            final dark = colors.isDark;
            // Inside the builder so it tracks the drawer as it moves: while
            // it shows, system back closes it instead of leaving.
            final portrait =
                widget.transferPortrait &&
                    shown &&
                    motion.moving &&
                    !reduceEffects
                ? _portraits.portrait
                : null;
            final flying = portrait != null && t < 1;
            return DrawerPortraitScope(
              anchors: _portraits,
              hideHome: portrait != null,
              hideDrawer: flying,
              child: AzBackLayer(
                active: shown,
                priority: AzBackPriority.drawer,
                onBack: () => _animateTo(0),
                child: Stack(
                  key: _portraits.stack,
                  fit: StackFit.expand,
                  children: [
                    // The floor under everything: the drawer's own surface,
                    // so the settled page sits on the drawer, not on a hole.
                    // Always in the list (only offstage when closed): every
                    // child here keeps its slot, so the page below is never
                    // re-mounted when the drawer starts to show.
                    Offstage(
                      offstage: !shown,
                      child: ColoredBox(
                        key: const ValueKey('reveal-drawer-floor'),
                        color: colors.background,
                      ),
                    ),

                    // The drawer, underneath. A slight parallax: it starts a
                    // fifth of its width in and settles as the page clears it.
                    Positioned(
                      top: 0,
                      bottom: 0,
                      right: 0,
                      width: _drawerWidth,
                      child: Offstage(
                        offstage: !shown,
                        child: TickerMode(
                          enabled: shown,
                          child: Transform.translate(
                            offset: Offset(_drawerWidth * 0.22 * (1 - t), 0),
                            child: AzRevealDrawerScope(
                              close: () => _animateTo(0),
                              child: _built
                                  ? widget.drawer
                                  : const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // The app, ON TOP, travelling left. It settles back around
                    // its right edge, so that edge stays on the drawer's
                    // boundary while the page gains depth.
                    Transform.translate(
                      offset: Offset(-_drawerWidth * t, 0),
                      child: Transform.scale(
                        scale: scale,
                        alignment: Alignment.centerRight,
                        child: DecoratedBox(
                          key: const ValueKey('reveal-drawer-page'),
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(radius),
                            // A faint hairline keeps the page's edge readable
                            // where its shadow is not enough (dark theme) or
                            // not drawn (Reduce effects).
                            border: shown && (dark || reduceEffects)
                                ? Border.all(
                                    color: (dark ? Colors.white : Colors.black)
                                        .withValues(alpha: 0.12 * t),
                                    width: 0.8,
                                  )
                                : null,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(radius),
                              // Cast onto the drawer (to the right): the page
                              // is above it. A wide soft shadow for depth and
                              // a tight one that grounds the edge.
                              boxShadow: shown && !reduceEffects
                                  ? [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: (dark ? 0.55 : 0.22) * t,
                                        ),
                                        blurRadius: 40,
                                        spreadRadius: -4,
                                        offset: const Offset(10, 0),
                                      ),
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: (dark ? 0.35 : 0.10) * t,
                                        ),
                                        blurRadius: 8,
                                        offset: const Offset(2, 0),
                                      ),
                                    ]
                                  : const [],
                            ),
                            child: ClipRRect(
                              key: const ValueKey('reveal-drawer-page-clip'),
                              borderRadius: BorderRadius.circular(radius),
                              clipBehavior: shown ? Clip.antiAlias : Clip.none,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  ExcludeSemantics(
                                    excluding: t >= 1,
                                    // The page slides as one picture; it is
                                    // not drawn again on every frame.
                                    child: RepaintBoundary(
                                      key: _portraits.page,
                                      child: widget.child,
                                    ),
                                  ),
                                  if (shown)
                                    Positioned.fill(
                                      child: Semantics(
                                        button: true,
                                        label: 'Close menu',
                                        child: GestureDetector(
                                          key: const ValueKey(
                                            'reveal-drawer-scrim',
                                          ),
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => _animateTo(0),
                                          onHorizontalDragStart: _onDragStart,
                                          onHorizontalDragUpdate: _onDragUpdate,
                                          onHorizontalDragEnd: _onDragEnd,
                                          onHorizontalDragCancel: _onDragCancel,
                                          child: ColoredBox(
                                            color: Colors.black.withValues(
                                              alpha: 0.32 * t,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    if (flying)
                      IgnorePointer(
                        child: ExcludeSemantics(
                          child: Flow(
                            key: const ValueKey('settings-profile-flight'),
                            delegate: DrawerPortraitPath(
                              _portraits,
                              t,
                              _drawerWidth * .22 * (1 - t),
                              motion.full,
                            ),
                            children: [portrait],
                          ),
                        ),
                      ),
                    // The opening edge: a strip on the right of the closed
                    // page that hands the drag to the drawer. It stays mounted
                    // for the whole of a drag it started (see _edgeDragging).
                    if ((!shown || _edgeDragging) && widget.enabled)
                      Positioned(
                        top: 0,
                        bottom: 0,
                        right: 0,
                        width: edgeWidth,
                        child: GestureDetector(
                          key: const ValueKey('reveal-drawer-edge'),
                          behavior: HitTestBehavior.translucent,
                          onHorizontalDragStart: _onEdgeDragStart,
                          onHorizontalDragUpdate: _onDragUpdate,
                          onHorizontalDragEnd: _onDragEnd,
                          onHorizontalDragCancel: _onDragCancel,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
