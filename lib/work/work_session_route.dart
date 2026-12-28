import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'work_session.dart';

/// A chooser, clock or handover belongs to the member who opened it.
/// Remove only that route if another page has since been pushed over it.
WidgetBuilder workSessionRoute(BuildContext context, Widget child) {
  final owner = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(workSessionProvider.notifier);
  return (_) => Consumer(
    builder: (context, ref, _) {
      if (identical(ref.watch(workSessionProvider.notifier), owner)) {
        return child;
      }
      final route = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (route != null && route.isActive) {
          route.navigator?.removeRoute(route);
        }
      });
      return const SizedBox.shrink();
    },
  );
}
