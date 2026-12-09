import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/utils/azaman_haptics.dart';

/// What an [AzCrate] item builder needs to know about one item.
@immutable
class AzCrateItemState {
  const AzCrateItemState({
    required this.index,
    required this.offset,
    required this.isFocused,
    required this.isSelected,
    required this.isSelectable,
  });

  final int index;

  /// Signed distance from the centre, in items (0 is face-on).
  final double offset;

  /// The item currently resting at (or nearest to) the centre.
  final bool isFocused;

  /// The item that was chosen; the rest have cleared away.
  final bool isSelected;

  final bool isSelectable;
}

/// Drives an [AzCrate]: which item is centred and which one was chosen.
class AzCrateController extends ChangeNotifier {
  AzCrateController({int initialIndex = 0, this.viewportFraction = 0.62})
    : _focused = initialIndex,
      pageController = PageController(
        initialPage: initialIndex,
        viewportFraction: viewportFraction,
      );

  final double viewportFraction;

  /// The scroller underneath. Exposed for tests and for screens that need
  /// the fractional page; move the crate through [animateTo] / [jumpTo].
  final PageController pageController;

  int _focused;
  int? _selected;

  int get focusedIndex => _focused;
  int? get selectedIndex => _selected;

  /// Fractional position of the crate, in items.
  double get page =>
      pageController.hasClients && pageController.position.haveDimensions
      ? pageController.page ?? _focused.toDouble()
      : _focused.toDouble();

  Future<void> animateTo(
    int index, {
    Duration duration = const Duration(milliseconds: 250),
    Curve curve = Curves.easeOutCubic,
  }) async {
    if (!pageController.hasClients) {
      _focused = index;
      notifyListeners();
      return;
    }
    if (duration == Duration.zero) {
      pageController.jumpToPage(index);
      return;
    }
    await pageController.animateToPage(index, duration: duration, curve: curve);
  }

  void jumpTo(int index) {
    if (pageController.hasClients) {
      pageController.jumpToPage(index);
    } else {
      _focused = index;
      notifyListeners();
    }
  }

  /// Brings the cleared items back after a choice was backed out of.
  void clearSelection() {
    if (_selected == null) return;
    _selected = null;
    notifyListeners();
  }

  void _setFocused(int index) {
    if (_focused == index) return;
    _focused = index;
    notifyListeners();
  }

  void _setSelected(int index) {
    _selected = index;
    notifyListeners();
  }

  @override
  void dispose() {
    pageController.dispose();
    super.dispose();
  }
}

/// A horizontal picker that flips through items like records in a crate.
///
/// Items lean away in 3D by their distance from the centre, the centred one
/// face-on. A fast flick opens the lean a little; letting go springs to the
/// nearest item with a selection click. Tapping a side item brings it to the
/// centre; tapping the centred item chooses it, and the others clear away.
///
/// Under reduced motion (OS setting or the app's own override) nothing
/// leans, the crate settles on the nearest item instantly, and the others
/// clear without travel.
class AzCrate<T> extends StatefulWidget {
  const AzCrate({
    super.key,
    required this.items,
    required this.itemBuilder,
    this.controller,
    this.onSelected,
    this.onFocusChanged,
    this.isSelectable,
    this.semanticLabelOf,
    this.height = 220,
    this.maxTilt = 0.62,
    this.clearOnSelect = true,
    this.chooseOnTap = false,
  });

  final List<T> items;
  final Widget Function(BuildContext context, T item, AzCrateItemState state)
  itemBuilder;

  /// Optional; the crate makes its own when null.
  final AzCrateController? controller;

  /// Called when the centred, selectable item is tapped.
  final void Function(int index, T item)? onSelected;

  /// Called each time a different item comes to rest at (or passes) centre.
  final void Function(int index, T item)? onFocusChanged;

  /// Items for which this returns false can be browsed but not chosen.
  final bool Function(T item)? isSelectable;

  final String Function(T item)? semanticLabelOf;
  final double height;

  /// Lean, in radians, of an item one place from the centre.
  final double maxTilt;

  final bool clearOnSelect;

  /// When true, one tap on any selectable item centres it and chooses it,
  /// for pickers where a single tap already meant "this one".
  final bool chooseOnTap;

  @override
  State<AzCrate<T>> createState() => _AzCrateState<T>();
}

class _AzCrateState<T> extends State<AzCrate<T>> with TickerProviderStateMixin {
  AzCrateController? _own;
  AzCrateController get _controller => widget.controller ?? _own!;

  /// 0 at rest; rises with flick speed and eases back when the crate stops.
  late final AnimationController _spread = AnimationController(
    vsync: this,
    duration: AzMotionTokens.defaults.base,
  );

  /// 0 with everything present; 1 once the unchosen items have cleared.
  late final AnimationController _clear = AnimationController(
    vsync: this,
    duration: AzMotionTokens.defaults.slow,
  );

  bool _travel = true;
  AzMotionTokens _tokens = AzMotionTokens.defaults;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) _own = AzCrateController();
    _controller.addListener(_onControllerChanged);
    if (_controller.selectedIndex != null) _clear.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _travel = AzMotion.of(context).travel;
    _tokens = AzMotion.tokens(context);
    _clear.duration = _tokens.slow;
    _spread.duration = _tokens.base;
    if (!_travel) _spread.value = 0;
  }

  @override
  void didUpdateWidget(AzCrate<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _own)?.removeListener(_onControllerChanged);
      if (widget.controller == null) {
        _own ??= AzCrateController();
      }
      _controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _own?.dispose();
    _spread.dispose();
    _clear.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final chosen = _controller.selectedIndex != null;
    if (chosen && _clear.value < 1 && !_clear.isAnimating) {
      if (_travel) {
        _clear.forward();
      } else {
        _clear.value = 1;
      }
    } else if (!chosen && _clear.value > 0) {
      if (_travel) {
        _clear.reverse();
      } else {
        _clear.value = 0;
      }
    }
    if (mounted) setState(() {});
  }

  bool _selectable(int i) => widget.isSelectable?.call(widget.items[i]) ?? true;

  void _click() {
    // A selection click, unless the app's haptics switch is off.
    AzamanHaptics.selection();
  }

  void _onPageChanged(int index) {
    if (index < 0 || index >= widget.items.length) return;
    _controller._setFocused(index);
    _click();
    widget.onFocusChanged?.call(index, widget.items[index]);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is ScrollUpdateNotification && _travel) {
      final delta = (n.scrollDelta ?? 0).abs();
      final width = n.metrics.viewportDimension;
      if (width > 0) {
        // A flick moving more than ~6% of the viewport per frame is fast.
        final target = (delta / (width * 0.06)).clamp(0.0, 1.0);
        if (target > _spread.value) _spread.value = target;
      }
    } else if (n is ScrollEndNotification) {
      if (_travel) {
        _spread.animateTo(0, curve: _tokens.decelerate);
      } else {
        // Reduced motion: the physics do not carry the crate, so finish the
        // settle here in one step.
        final page = _controller.page;
        final nearest = page.round().clamp(0, widget.items.length - 1);
        if ((page - nearest).abs() > 0.001) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _controller.jumpTo(nearest);
          });
        }
      }
    }
    return false;
  }

  void _onTap(int index) {
    if (_controller.selectedIndex != null) return;
    if (index != _controller.focusedIndex) {
      _controller.animateTo(
        index,
        duration: AzMotion.duration(context, _tokens.base),
        curve: _tokens.decelerate,
      );
      if (!widget.chooseOnTap) return;
    }
    if (!_selectable(index)) return;
    _click();
    if (widget.clearOnSelect) _controller._setSelected(index);
    widget.onSelected?.call(index, widget.items[index]);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return SizedBox(
      height: widget.height,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: PageView.builder(
          controller: controller.pageController,
          // Snapping comes from _CratePhysics (the tokens' spring, and no
          // travel under reduced motion); PageView's own would override it.
          pageSnapping: false,
          physics: _CratePhysics(spring: _tokens.spring, settle: _travel),
          clipBehavior: Clip.none,
          itemCount: widget.items.length,
          onPageChanged: _onPageChanged,
          itemBuilder: (context, index) => AnimatedBuilder(
            animation: Listenable.merge([
              controller.pageController,
              _spread,
              _clear,
            ]),
            builder: (context, _) => _buildItem(context, index),
          ),
        ),
      ),
    );
  }

  Widget _buildItem(BuildContext context, int index) {
    final controller = _controller;
    final offset = index - controller.page;
    final selected = controller.selectedIndex == index;
    final state = AzCrateItemState(
      index: index,
      offset: offset,
      isFocused: controller.focusedIndex == index,
      isSelected: selected,
      isSelectable: _selectable(index),
    );
    Widget child = widget.itemBuilder(context, widget.items[index], state);

    final d = offset.clamp(-2.0, 2.0);
    final distance = d.abs();
    if (_travel) {
      final lean = widget.maxTilt * (1 + 0.35 * _spread.value);
      final angle = -lean * (d / (1 + distance * 0.25));
      final scale = 1 - 0.1 * math.min(distance, 1.5);
      child = Transform(
        key: const ValueKey('az-crate-lean'),
        alignment: d > 0 ? Alignment.centerLeft : Alignment.centerRight,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0014)
          ..rotateY(angle)
          ..scaleByDouble(scale, scale, 1, 1),
        child: child,
      );
    }

    final clear = _clear.value;
    if (clear > 0 && !selected) {
      final t = _tokens.accelerate.transform(clear);
      child = Opacity(
        opacity: (1 - t).clamp(0.0, 1.0),
        child: _travel
            ? Transform.translate(offset: Offset(0, 36 * t), child: child)
            : child,
      );
    }

    final label = widget.semanticLabelOf?.call(widget.items[index]);
    return Semantics(
      button: true,
      selected: selected,
      enabled: state.isSelectable,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: clear >= 1 && !selected ? null : () => _onTap(index),
        child: Center(child: child),
      ),
    );
  }
}

class _CratePhysics extends PageScrollPhysics {
  const _CratePhysics({
    super.parent,
    required this.spring,
    required this.settle,
  });

  @override
  final SpringDescription spring;

  /// False under reduced motion: no ballistic travel, the crate jumps.
  final bool settle;

  @override
  _CratePhysics applyTo(ScrollPhysics? ancestor) => _CratePhysics(
    parent: buildParent(ancestor),
    spring: spring,
    settle: settle,
  );

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (!settle) return null;
    return super.createBallisticSimulation(position, velocity);
  }
}
