// AZAMAN — MONEY ROUTE GUARD
//
// The gate covered Home, the history and the savings sheet. Deep links were
// the hole left: `/withdraw`, `/send`, `/deposit`, `/convert`, `/card-transfer`
// and a payment request's `/request/:token` all resolve straight to a screen
// that reads a wallet and composes a payment. A notification tap — or a link
// opened while the app sat locked in the background — would have landed the
// member on a live money composer without ever passing the Home trigger.
//
// This is the route-level answer, and it is deliberately not a redirect:
//
//   • the child is NOT BUILT while locked, so the screen's own providers never
//     run, no balance is fetched, no quote is requested, nothing is painted;
//   • the member keeps the address they came for — unlocking rebuilds in place
//     and they land on the screen the link pointed at, not back at Home;
//   • it is the same [LockedMoneySurface] as everywhere else, so the blocked
//     gesture (selection haptic, one small shake, a hint at the Home trigger)
//     is identical and does not navigate.
//
// It wraps the SCREEN, not the route table, so a route keeps its transition,
// its restoration id and its extras untouched.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/home/money_lock_surface.dart';

class MoneyRouteGuard extends ConsumerWidget {
  const MoneyRouteGuard({
    super.key,
    required this.child,
    this.message = 'Your money is locked',
    this.hint = 'Unlock to see this page, or go back to Home.',
  });

  final Widget child;
  final String message;
  final String hint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = !ref.watch(moneyAccessProvider).canViewMoney;
    if (!locked) return child;

    final colors = ref.watch(themeProvider).colors;
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: colors.scaffoldBackground,
      // Back is always available, even when the link was opened cold and
      // there is nothing to pop: then it goes to Home. The page also carries
      // its own Unlock action, so a locked member is never stranded on it.
      appBar: AppBar(
        backgroundColor: colors.scaffoldBackground,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading: IconButton(
          key: const ValueKey('money-guard-back'),
          tooltip: 'Back',
          icon: Icon(HugeIconsStroke.arrowLeft01, color: colors.textPrimary),
          onPressed: () => canPop ? Navigator.of(context).pop() : context.go('/'),
        ),
      ),
      // SafeArea carries the contextual nav band's inset (it is folded into the
      // MediaQuery padding), so the Unlock button always clears the band.
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, kNavBandGap),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              LockedMoneySurface(message: message, hint: hint),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('money-guard-unlock'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.textPrimary,
                    foregroundColor: colors.scaffoldBackground,
                    minimumSize: const Size.fromHeight(52),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => _unlock(context, ref),
                  child: Text(
                    'Unlock',
                    style: AzText.label.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The same unlock the Home trigger runs: one challenge at a time, a
  /// generation-checked transition, and a refusal is never an unlock.
  Future<void> _unlock(BuildContext context, WidgetRef ref) async {
    final access = ref.read(moneyAccessProvider);
    if (access.canViewMoney || access.isAuthenticating) return;
    final attempt = access.beginUnlock();
    final result = await runMoneyUnlockFlow(context, ref);
    if (result.isSuccess) {
      access.finishUnlock(attempt);
      AzamanHaptics.confirm();
    } else {
      access.cancelUnlock(attempt);
      AzamanHaptics.selection();
    }
  }
}
