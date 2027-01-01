import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/widgets.dart';

/// Finish a short deliberate pull at the category controls. A fast scroll,
/// section jump, nested carousel or undersized list keeps its own position.
class EntranceFold extends StatefulWidget {
  const EntranceFold({
    super.key,
    required this.controller,
    required this.extent,
    required this.tier,
    required this.child,
  });
  final ScrollController controller;
  final double extent;
  final AzTier tier;
  final Widget child;

  @override
  State<EntranceFold> createState() => _EntranceFoldState();
}

class _EntranceFoldState extends State<EntranceFold> {
  double? _origin;
  int _turn = 0;

  bool _listen(ScrollNotification event) {
    if (event.depth != 0 || event.metrics.axis != Axis.vertical) return false;
    final controller = widget.controller;
    if (event is ScrollStartNotification) {
      _turn++;
      _origin = null;
    }
    if (controller.positions.length != 1 ||
        event.context == null ||
        Scrollable.maybeOf(event.context!)?.position != controller.position) {
      return false;
    }
    if (event is ScrollUpdateNotification && event.dragDetails != null) {
      _origin ??= event.metrics.pixels - (event.scrollDelta ?? 0);
    }
    if (event is! ScrollEndNotification) return false;
    final from = _origin;
    _origin = null;
    final extent = widget.extent;
    final offset = event.metrics.pixels;
    if (from == null ||
        from < 0 ||
        from > extent ||
        extent < 72 ||
        offset <= 0 ||
        offset >= extent ||
        event.metrics.maxScrollExtent < extent ||
        widget.tier == AzTier.still ||
        !AzMotion.of(context).travel) {
      return false;
    }
    final end = from <= 1
        ? offset >= 48
        : from >= extent - 1
        ? extent - offset < 48
        : offset >= extent / 2;
    final target = end ? extent : 0.0;
    if ((target - offset).abs() < 1) return false;

    final turn = _turn;
    final pos = controller.position;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _turn != turn ||
          widget.controller != controller ||
          controller.positions.length != 1 ||
          pos != controller.position ||
          widget.tier == AzTier.still ||
          !AzMotion.of(context).travel ||
          extent != widget.extent ||
          pos.isScrollingNotifier.value ||
          pos.pixels != offset ||
          target > pos.maxScrollExtent) {
        return;
      }
      final tokens = AzMotion.tokens(context);
      pos.animateTo(
        target,
        duration: widget.tier == AzTier.full ? tokens.base : tokens.fast,
        curve: tokens.decelerate,
      );
    });
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _listen,
        child: widget.child,
      );
}
