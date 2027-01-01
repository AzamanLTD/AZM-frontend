import 'dart:async';

import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';

/// A short exit ending at the server deadline. The deadline has a separate
/// timer because tickers may be paused when a chat is covered.
class ExpiryPop extends StatefulWidget {
  const ExpiryPop({
    super.key,
    this.now = DateTime.now,
    required this.deadline,
    required this.tier,
    required this.child,
  });
  final DateTime deadline;
  final DateTime Function() now;
  final AzTier tier;
  final Widget child;
  @override
  State<ExpiryPop> createState() => _ExpiryPopState();
}

class _ExpiryPopState extends State<ExpiryPop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _window = Duration(milliseconds: 200);
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: _window,
  );
  Timer? _start;
  Timer? _end;
  bool _gone = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule();
  }

  void _schedule() {
    _start?.cancel();
    _end?.cancel();
    final left = widget.deadline.difference(widget.now());
    _gone = left <= Duration.zero;
    if (_gone) return;
    _end = Timer(left, () {
      if (mounted) setState(() => _gone = true);
    });
    if (left > _window) {
      _start = Timer(left - _window, () => _progress.forward(from: 0));
    } else {
      _progress.forward(from: 1 - left.inMicroseconds / _window.inMicroseconds);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_gone) setState(_schedule);
  }

  @override
  void didUpdateWidget(ExpiryPop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.deadline != widget.deadline) {
      _progress.reset();
      _schedule();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _start?.cancel();
    _end?.cancel();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_gone || !widget.deadline.isAfter(widget.now())) {
      return const SizedBox.shrink();
    }
    if (widget.tier == AzTier.still ||
        MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _progress,
      child: widget.child,
      builder: (context, child) {
        final t = _progress.value;

        final fade = Curves.easeIn.transform(t);
        final scale = t < .24
            ? 1 + .025 * Curves.easeOut.transform(t / .24)
            : 1.025 - .24 * Curves.easeIn.transform((t - .24) / .76);
        if (widget.tier == AzTier.lite) {
          return Opacity(opacity: 1 - fade, child: child);
        }
        final collapse = Curves.easeIn.transform(
          ((t - .24) / .76).clamp(0.0, 1.0),
        );
        return Align(
          heightFactor: 1 - collapse,
          child: Opacity(
            opacity: 1 - fade,
            child: Transform.scale(scale: scale * (1 - collapse), child: child),
          ),
        );
      },
    );
  }
}
