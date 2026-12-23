import 'menu_lookup.dart';
import 'dart:async';
import 'package:flutter/widgets.dart';

final assistantRoutes = AssistantRoutes();

/// Observe the navigator itself so that a dialog, sheet or imperative push
/// immediately invalidates a request made on the previous page.
class AssistantRoutes extends NavigatorObserver with ChangeNotifier {
  Route<dynamic>? top;
  final menus = Expando<MenuTarget>();
  MenuTarget? get menu => top == null ? null : menus[top!];
  final _stations = Expando<String>();
  void setWorkStation(Route<dynamic>? route, String? label) {
    if (route != null) _stations[route] = label;
  }

  String? get workStation => top == null ? null : _stations[top!];

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    top = topRoute;
    scheduleMicrotask(() {
      if (top == topRoute) notifyListeners();
    });
  }

  bool get onPage =>
      top is PageRoute && top!.isCurrent && _hidden[top!] != true;

  void hide(Route<dynamic> route) {
    if (_hidden[route] == true) return;
    _hidden[route] = true;
    if (top == route) scheduleMicrotask(notifyListeners);
  }
}

// A screen can be entered through several navigators and transition helpers.
// Mark the route itself, without retaining it after the navigator discards it.
final _hidden = Expando<bool>();

mixin HideAssistant<T extends StatefulWidget> on State<T> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) assistantRoutes.hide(route);
  }
}
