// The bottom navigation follows router pages and explicitly labelled
// marketplace routes. A sheet or dialog covering either hides the band.
// Notifications are coalesced so navigation can finish before rebuilding.

import 'package:azaman/router/route_registry.dart';

import 'dart:async';

import 'package:flutter/widgets.dart';

/// Listens to the root navigator and exposes whether the CURRENT TOPMOST
/// route is router-owned (Page-backed) or an imperative overlay.
///
/// Registered once on the GoRouter (`observers: [topRouteObserver]`,
/// see router/app_router.dart) and listened to by the contextual nav band.
class TopRouteKindObserver extends NavigatorObserver with ChangeNotifier {
  TopRouteKindObserver();

  // Category pages may be pushed imperatively. Keep their label on the
  // route so covering sheets hide the band and popping restores it.
  final _labels = Expando<String>();
  Route<dynamic>? _top;
  String? get marketLabel => _top == null ? null : _labels[_top!];

  // Every route on the navigator, bottom first.
  final List<Route<dynamic>> _stack = [];

  /// The open marketplace pages, top first: everything from the lowest
  /// category or store page upwards. Empty outside a category. Choosing
  /// another category clears these, so back returns to the Marketplace.
  List<Route<dynamic>> get marketRoutes {
    final lowest = _stack.indexWhere((route) => _labels[route] != null);
    if (lowest < 0) return const [];
    return _stack.sublist(lowest).reversed.toList(growable: false);
  }

  void labelMarketRoute(Route<dynamic>? route, String? label) {
    if (route == null || _labels[route] == label) return;
    _labels[route] = label;
    if (identical(route, _top)) _scheduleNotify();
  }

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    final previous = marketLabel;
    _top = topRoute;
    _update(_isPage(topRoute));
    if (previous != marketLabel) _scheduleNotify();
  }

  /// The kind of the topmost route the observer has seen so far. Starts
  /// `true` (the navigator's initial route is always a router page).
  bool _topIsPage = true;

  /// Whether the current topmost route is a router-owned page — i.e. no
  /// imperative route (screen / sheet / dialog) covers it.
  bool get topRouteIsRouterPage => _topIsPage;

  int _notifyScheduled = 0;

  void _update(bool topIsPage) {
    if (_topIsPage == topIsPage) return;
    _topIsPage = topIsPage;
    _scheduleNotify();
  }

  /// Coalesce notifications into ONE microtask: several pushes/pops can
  /// land inside a single navigator frame, and listeners (the band) must
  /// rebuild once, after the frame's mutations complete.
  void _scheduleNotify() {
    if (_notifyScheduled > 0) return;
    _notifyScheduled++;
    scheduleMicrotask(() {
      _notifyScheduled = 0;
      notifyListeners();
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final below = previousRoute == null ? -1 : _stack.indexOf(previousRoute);
    _stack.insert(below < 0 ? _stack.length : below + 1, route);
    if (route.settings.name == AzRouteNames.businessProfile &&
        previousRoute != null) {
      labelMarketRoute(route, _labels[previousRoute]);
    }
    _update(route.settings is Page);
  }

  static bool _isPage(Route<dynamic>? route) =>
      route != null && route.settings is Page;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    // `previousRoute` is the route BELOW the popped one — the new top.
    _update(_isPage(previousRoute));
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (at >= 0) _stack.removeAt(at);
    if (newRoute != null) _stack.insert(at < 0 ? _stack.length : at, newRoute);
    _update(_isPage(newRoute));
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _update(_isPage(previousRoute));
  }
}

/// The app-scoped observer instance. One navigator, one observer.
final TopRouteKindObserver topRouteObserver = TopRouteKindObserver();
