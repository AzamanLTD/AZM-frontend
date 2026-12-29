// =============================================================================
// AZAMAN — Pull-to-Refresh with Logo Trace Animation
//
// Architecture (fixed):
// The indicator sits in its own dedicated layout space at the TOP of the
// screen — a real SizedBox whose height animates from 0 → triggerDistance.
// The content lives in an Expanded BELOW the indicator. When the user
// pulls down, the indicator height grows, pushing the content down (real
// layout space, not a transform). The indicator renders ABOVE the content
// in stacking order (naturally, as the first child of a Column the content
// is below it and cannot cover it).
//
// For scroll views that use ClampingScrollPhysics (the default via
// AzPullToRefresh's ScrollConfiguration), overscroll at the top
// generates OverscrollNotification which we accumulate into _pullOffset.
//
// The mark: the real three-tier Azaman logo (AzDriftMark). While the refresh
// runs its tiers float past one another in a smooth loop; Still and reduced
// motion show the settled mark.
// =============================================================================

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/widgets/rive/az_rive_loaders.dart';

class AzLogoRefreshIndicator extends ConsumerStatefulWidget {
  final Widget child;
  final RefreshCallback onRefresh;

  const AzLogoRefreshIndicator({
    super.key,
    required this.child,
    required this.onRefresh,
  });

  @override
  ConsumerState<AzLogoRefreshIndicator> createState() =>
      _AzLogoRefreshIndicatorState();
}

class _AzLogoRefreshIndicatorState extends ConsumerState<AzLogoRefreshIndicator>
    with TickerProviderStateMixin {
  double _pullOffset = 0;
  double _peakPull = 0;
  double _contentTop = 0;
  static const double _triggerDistance = 72;
  static const double _maxDrag = 130;
  static const double _markSize = 52;
  static const Duration _minDisplayTime = Duration(milliseconds: 1800);

  bool _isRefreshing = false;
  int _scroll = 0;

  // A refresh of the rows can shorten the viewport while a fling is still
  // settling. Flutter can then signal the scroll end during layout itself.
  void _afterLayout(VoidCallback action) {
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      action();
      return;
    }
    final scroll = _scroll;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll == _scroll && !_isRefreshing) action();
    });
  }

  late final AnimationController _fadeController;
  late final AnimationController _slideController;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _slideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 320),
    );
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _slideController.dispose();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (_isRefreshing) return false;
    if (notification.depth > 0) return false;
    if (notification.metrics.axis != Axis.vertical) return false;

    if (notification is ScrollStartNotification) {
      _scroll += 1;
      // An ancestor route transform may still be awaiting layout during
      // build. Read the position only after layout, when a pull starts.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final box = context.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize) return;
        final top = box.localToGlobal(Offset.zero).dy;
        if (top.isFinite && top != _contentTop) {
          _contentTop = top;
          if (_pullOffset > 0) setState(() {});
        }
      });
      _peakPull = 0;
      if (notification.metrics.pixels <= 0) {
        _pullOffset = 0;
      }
    } else if (notification is OverscrollNotification) {
      if (notification.overscroll < 0 && notification.metrics.pixels <= 0) {
        _pullOffset += (-notification.overscroll) * 0.5;
        if (_pullOffset > _maxDrag) _pullOffset = _maxDrag;
        _peakPull = math.max(_peakPull, _pullOffset);
        _afterLayout(() => setState(() {}));
      }
    } else if (notification is ScrollUpdateNotification) {
      if (notification.metrics.pixels < 0) {
        _pullOffset = (-notification.metrics.pixels) * 0.75;
        if (_pullOffset > _maxDrag) _pullOffset = _maxDrag;
        _peakPull = math.max(_peakPull, _pullOffset);
        _afterLayout(() => setState(() {}));
      } else if (notification.metrics.pixels >= 0) {
        if (_pullOffset > 0) {
          _pullOffset = 0;
          _afterLayout(() => setState(() {}));
        }
      }
    } else if (notification is ScrollEndNotification) {
      if (_peakPull == 0 && _pullOffset == 0) return false;
      _afterLayout(() {
        if (_peakPull >= _triggerDistance) {
          _triggerRefresh();
        } else {
          setState(() {
            _pullOffset = 0;
            _peakPull = 0;
          });
        }
      });
    }
    return false;
  }

  Future<void> _triggerRefresh() async {
    setState(() {
      _isRefreshing = true;
      _pullOffset = _triggerDistance;
      _peakPull = 0;
    });
    _slideController.forward(from: 0);
    _fadeController.forward(from: 0);
    await Future.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    try {
      await Future.wait([widget.onRefresh(), Future.delayed(_minDisplayTime)]);
    } finally {
      if (mounted) {
        _fadeController.reverse();
        _slideController.reverse();
        await Future.delayed(const Duration(milliseconds: 320));
        if (mounted) {
          setState(() {
            _isRefreshing = false;
            _pullOffset = 0;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: AnimatedBuilder(
        animation: Listenable.merge([_slideController, _fadeController]),
        builder: (context, _) {
          double indicatorHeight;
          if (_isRefreshing) {
            indicatorHeight =
                Curves.easeOutCubic.transform(_slideController.value) *
                _triggerDistance;
          } else {
            indicatorHeight = _pullOffset;
          }

          final pullProgress = (_pullOffset / _triggerDistance).clamp(0.0, 1.0);

          double indicatorOpacity;
          if (_isRefreshing) {
            indicatorOpacity = 1.0;
          } else {
            indicatorOpacity = (pullProgress * 0.9 + 0.1).clamp(0.0, 1.0);
          }

          // The zone sits at the top of the content. When that is the top of
          // the screen, the status bar and notch are kept clear, so the mark
          // never hugs them: it rests below, where the eye lands.
          final inset = math.max(
            0.0,
            MediaQuery.viewPaddingOf(context).top - _contentTop,
          );
          final grown = (indicatorHeight / _triggerDistance).clamp(0.0, 1.0);

          return Column(
            children: [
              SizedBox(
                height: indicatorHeight,
                child: ClipRect(
                  child: Padding(
                    padding: EdgeInsets.only(top: inset * grown),
                    child: Center(
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity: indicatorOpacity,
                          // The drifting mark: the tiers float past one
                          // another while the refresh runs, and rest as the
                          // settled mark while it is only being pulled.
                          child: AzRivePullRefresh(
                            pull: pullProgress,
                            busy: _isRefreshing,
                            size: _markSize,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(child: widget.child),
            ],
          );
        },
      ),
    );
  }
}
