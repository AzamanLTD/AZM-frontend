// =============================================================================
// AZAMAN — WHAT ONE BACK CLOSES
//
// A page can have several things open that are not routes of their own: a
// search, the + launcher, the settings drawer, a menu, an unsent form. Every
// PopScope on a route is told about every back, so several of them used to
// answer one press together. [AzBackLayer] makes ONE of them answer: the
// highest [AzBackPriority], and among equals the one that joined last (the
// innermost).
// =============================================================================

import 'package:flutter/widgets.dart';

/// Which open layer a back closes first.
enum AzBackPriority {
  /// Where the page itself goes when nothing on it is open (the first tab).
  page,

  /// A form that must ask before it is left.
  form,

  /// A search or a mode inside the page.
  content,

  /// A menu or launcher over the page.
  menu,

  /// The settings drawer.
  drawer,
}

/// While [active], a back calls [onBack] instead of leaving the page.
class AzBackLayer extends StatefulWidget {
  const AzBackLayer({
    super.key,
    required this.active,
    required this.onBack,
    required this.child,
    this.priority = AzBackPriority.content,
  });

  final bool active;
  final VoidCallback onBack;
  final AzBackPriority priority;
  final Widget child;

  @override
  State<AzBackLayer> createState() => _AzBackLayerState();
}

class _AzBackLayerState extends State<AzBackLayer> {
  static final Expando<List<_AzBackLayerState>> _byRoute = Expando();

  ModalRoute<Object?>? _route;
  bool _shown = true;

  bool get _wantsBack => widget.active && _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = AzBackLayerTab._shownOf(context);
    final route = ModalRoute.of(context);
    if (identical(route, _route)) return;
    _leave();
    _route = route;
    if (route != null) (_byRoute[route] ??= []).add(this);
  }

  void _leave() {
    final route = _route;
    if (route != null) _byRoute[route]?.remove(this);
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }

  /// True when no other open layer on this page comes first.
  bool get _comesFirst {
    final route = _route;
    final layers = route == null ? null : _byRoute[route];
    if (layers == null) return true;
    _AzBackLayerState? first;
    for (final layer in layers) {
      if (!layer._wantsBack) continue;
      if (first == null ||
          layer.widget.priority.index >= first.widget.priority.index) {
        first = layer;
      }
    }
    return identical(first, this);
  }

  void _onPopInvoked(bool didPop, Object? _) {
    if (didPop || !_wantsBack || _answered) return;
    if (!_comesFirst) return;
    // The others are told about this same back right after this one, and by
    // then this layer may already be closed. They must not answer it too.
    final route = _route;
    if (route != null) {
      _answeredRoutes[route] = true;
      Future<void>.microtask(() => _answeredRoutes[route] = null);
    }
    widget.onBack();
  }

  static final Expando<bool> _answeredRoutes = Expando();
  bool get _answered {
    final route = _route;
    return route != null && (_answeredRoutes[route] ?? false);
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !_wantsBack,
    onPopInvokedWithResult: _onPopInvoked,
    child: widget.child,
  );
}

/// Marks a page that stays mounted behind a tab. The layers of a tab that is
/// not [shown] never answer a back.
class AzBackLayerTab extends InheritedWidget {
  const AzBackLayerTab({super.key, required this.shown, required super.child});

  final bool shown;

  static bool _shownOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AzBackLayerTab>()?.shown ??
      true;

  @override
  bool updateShouldNotify(AzBackLayerTab oldWidget) => shown != oldWidget.shown;
}
