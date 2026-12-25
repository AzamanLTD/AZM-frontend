// AZAMAN — MONEY ROUTE GUARD
//
// Deep links, notifications and pages pushed by hand reach money pages without
// the launcher. This is the answer at the route:
//
//   • locked on arrival: the page behind is NOT BUILT, so its providers never
//     run, no balance is fetched and nothing is painted. The unlock page is in
//     its place and asks at once. The person keeps the address they came for;
//   • locked again while they were away: the page behind is kept but hidden, so
//     a half-filled form and a picture being chosen are still there after the
//     unlock. The unlock page rests until it is touched, because coming back to
//     the app must not ask by itself;
//   • somebody else signed in: nothing of the page before is kept.
//
// It wraps the SCREEN, not the route table, so a route keeps its transition,
// its restoration id and its extras untouched.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/widgets/security/money_unlock_page.dart';

class MoneyRouteGuard extends ConsumerStatefulWidget {
  const MoneyRouteGuard({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MoneyRouteGuard> createState() => _MoneyRouteGuardState();
}

class _MoneyRouteGuardState extends ConsumerState<MoneyRouteGuard> {
  /// The page was open once, for this person.
  bool _opened = false;
  String? _person;

  void _proved() {
    final access = ref.read(moneyAccessProvider);
    if (!access.canViewMoney) access.finishUnlock(access.beginUnlock());
  }

  void _close() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.maybePop();
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final person = ref.watch(authProvider.select((auth) => auth.user?.id));
    if (person != _person) {
      _person = person;
      _opened = false;
    }
    final open = ref.watch(moneyAccessProvider).canViewMoney;
    if (open) _opened = true;
    return Stack(
      fit: StackFit.expand,
      children: [
        // The wrappers are always there: adding them only when locked would
        // build the page again and lose everything on it.
        if (_opened)
          Offstage(
            key: ValueKey(('money', person)),
            offstage: !open,
            child: TickerMode(
              enabled: open,
              child: ExcludeFocus(excluding: !open, child: widget.child),
            ),
          ),
        if (!open)
          MoneyUnlockPage(
            key: const ValueKey('money-guard-lock'),
            resting: _opened,
            onProved: _proved,
            onClose: _close,
          ),
      ],
    );
  }
}
