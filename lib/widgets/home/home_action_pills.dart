// lib/widgets/home/home_action_pills.dart
// =============================================================================
// AZAMAN — HOME: THE FOUR VERBS UNDER THE CARD
//
// Send, Request, Add and Scan: four round 56dp buttons with the word under
// each, directly under the card (Revolut and Monzo put them in the same
// place). Solid surfaces, no glass. Each is one tap to its screen.
//
// At launch the money screens wait; the router already covers them with the
// "coming soon" page, so these buttons simply push the same routes. While the
// money lock is on, a tap gives the usual locked hint and goes nowhere.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/qr_scanner_screen.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/home/money_lock_blocked_feedback.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/scale_tap.dart';

class HomeActionPills extends ConsumerWidget {
  const HomeActionPills({super.key});

  static const double diameter = 56;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = homeColors(context, ref);
    void guarded(VoidCallback go) {
      if (!ref.read(moneyAccessProvider).canViewMoney) {
        blockedMoneyAccessFeedback(ref);
        showMoneyLockedHint(context);
        return;
      }
      AzamanHaptics.nav();
      go();
    }

    final items = <_Verb>[
      _Verb(
        key: 'send',
        label: 'Send',
        icon: HugeIconsSolid.arrowUpRight01,
        onTap: () => guarded(() => context.push(AzRoutes.send())),
      ),
      _Verb(
        key: 'request',
        label: 'Request',
        icon: HugeIconsSolid.arrowDownLeft01,
        onTap: () => guarded(() => context.push(AzRoutes.paymentRequests)),
      ),
      _Verb(
        key: 'add',
        label: 'Add',
        icon: HugeIconsSolid.add01,
        onTap: () => guarded(() => context.push(AzRoutes.deposit())),
      ),
      _Verb(
        key: 'scan',
        label: 'Scan',
        icon: HugeIconsSolid.qrCode,
        onTap: () {
          AzamanHaptics.nav();
          pushWithVerticalTransition(context, const QrScannerScreen());
        },
      ),
    ];

    return Padding(
      key: const ValueKey('home-action-pills'),
      padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [for (final v in items) _VerbButton(verb: v, colors: colors)],
      ),
    );
  }
}

class _Verb {
  const _Verb({
    required this.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String key;
  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

class _VerbButton extends StatelessWidget {
  const _VerbButton({required this.verb, required this.colors});

  final _Verb verb;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: verb.label,
      excludeSemantics: true,
      child: ScaleTap(
        key: ValueKey('home-verb-${verb.key}'),
        onTap: verb.onTap,
        child: SizedBox(
          width: 72,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: HomeActionPills.diameter,
                height: HomeActionPills.diameter,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.card,
                  border: Border.all(
                    color: colors.border.withValues(alpha: 0.7),
                  ),
                ),
                child: Icon(verb.icon, size: 24, color: colors.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                verb.label,
                maxLines: 1,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
