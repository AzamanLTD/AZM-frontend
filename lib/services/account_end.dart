// lib/services/account_end.dart
// =============================================================================
// THE NEXT PERSON ON THIS PHONE
//
// Lists stay in memory for as long as the app runs, and most of them do not
// know whose they are: payments, wages, jobs, calls. So once an account has
// left and the sign-in page is up, everything held in memory is thrown away and
// the app starts again on that page. A list added later is covered as well.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/widgets/az_message.dart';

class AccountEndWatch extends ConsumerStatefulWidget {
  const AccountEndWatch({
    super.key,
    required this.router,
    required this.startAgain,
  });

  final GoRouter router;

  /// Drops every provider, with what the app keeps outside them.
  final void Function({Color? between}) startAgain;

  @override
  ConsumerState<AccountEndWatch> createState() => _AccountEndWatchState();
}

class _AccountEndWatchState extends ConsumerState<AccountEndWatch> {
  bool _somebodyLeft = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(authProvider.select((auth) => auth.user?.id), (was, now) {
      if (was != null && was != now) _somebodyLeft = true;
      _look();
    });
    widget.router.routerDelegate.addListener(_look);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_look);
    super.dispose();
  }

  /// Not before the sign-in page is up: the page that signed out is still at
  /// work until then.
  void _look() {
    if (!_somebodyLeft) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_somebodyLeft) return;
      final auth = ref.read(authProvider);
      final at = widget.router.routerDelegate.currentConfiguration.uri.path;
      if (auth.user != null || at != AzRoutes.login) return;
      _somebodyLeft = false;
      final why = auth.error;
      widget.startAgain(between: Theme.of(context).scaffoldBackgroundColor);
      if (why != null) _sayAgain(widget.router, why);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// The reason a session was refused was on the page that has just gone.
  static void _sayAgain(GoRouter router, String why, [int tries = 5]) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final page = router.routerDelegate.navigatorKey.currentContext;
        if (page == null || !page.mounted) {
          if (tries > 0) _sayAgain(router, why, tries - 1);
          return;
        }
        ScaffoldMessenger.maybeOf(page)?.showSnackBar(azMessage(why));
      });

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
