// =============================================================================
// VAULT LIST SCREEN
//
// The member's vaults, in Home's two tones (AzTwoToneFrame):
//   • upper: what a vault is for, and the two things to do here: create a
//     vault (behind the "Rules of the Game" sheet in vault_create_screen) and
//     open shared vaults;
//   • lower: one VaultProgressCard per vault (name, ring, streak, maturity).
//
// A vault list is money: while money is locked the list is not even fetched,
// and the lower part shows the lock instead.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/vault_provider.dart';
import 'package:azaman/screens/vault/vault_create_screen.dart';
import 'package:azaman/screens/vault/vault_detail_screen.dart';
import 'package:azaman/screens/vault/shared_vault_screen.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/home/money_lock_surface.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/widgets/vault/vault_progress_card.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class VaultListScreen extends ConsumerWidget {
  const VaultListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canViewMoney = ref.watch(
      moneyAccessProvider.select((m) => m.canViewMoney),
    );
    // The lock stops the FETCH, not just the paint: the provider is not
    // watched at all while money is locked.
    final vaultsAsync = canViewMoney ? ref.watch(vaultsProvider) : null;

    void openCreate() {
      HapticFeedback.lightImpact();
      pushWithVerticalTransition(context, const VaultCreateScreen());
    }

    void openShared() => pushWithVerticalTransition(
      context,
      const MoneyRouteGuard(child: SharedVaultScreen()),
    );

    return AzTwoToneFrame(
      doodles: DoodlePage.save,
      title: 'Vaults',
      titleKey: const ValueKey('vaults-title'),
      scrollKey: const ValueKey('vaults-scroll'),
      onRefresh: canViewMoney
          ? () => ref.read(vaultsProvider.notifier).refresh()
          : null,
      actions: [
        AzFrameIconButton(
          icon: HugeIconsSolid.userGroup,
          label: 'Shared Vaults',
          onTap: openShared,
        ),
      ],
      upper: (context, tone) {
        final count = vaultsAsync?.valueOrNull?.length;
        final active = vaultsAsync?.valueOrNull
            ?.where((v) => v.status == 'ACTIVE')
            .length;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                count == null || count == 0
                    ? 'Lock money toward a date and earn AZM on every deposit.'
                    : '$active of $count ${count == 1 ? 'vault' : 'vaults'} '
                          'locked and growing.',
                style: AzText.bodyL.copyWith(color: tone.upper.textSecondary),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  SizedBox(
                    width: 92,
                    child: AzFrameAction(
                      key: const ValueKey('vaults-action-create'),
                      icon: HugeIconsSolid.add01,
                      label: 'Create vault',
                      semanticLabel: 'Create a vault',
                      primary: true,
                      onTap: openCreate,
                    ),
                  ),
                  SizedBox(
                    width: 92,
                    child: AzFrameAction(
                      key: const ValueKey('vaults-action-shared'),
                      icon: HugeIconsSolid.userGroup,
                      label: 'Shared',
                      semanticLabel: 'Open shared vaults',
                      onTap: openShared,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
      lower: (context, tone) {
        final Widget body;
        if (vaultsAsync == null) {
          body = const MoneyLockGate(
            message: 'Your vaults are locked',
            child: SizedBox.shrink(),
          );
        } else {
          body = vaultsAsync.when(
            loading: () => Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tone.lowerInk,
                  ),
                ),
              ),
            ),
            error: (e, _) => _ErrorView(
              tone: tone,
              onRetry: () => ref.read(vaultsProvider.notifier).refresh(),
            ),
            data: (vaults) => _Body(vaults: vaults, tone: tone),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [const AzFrameSectionLabel('Your vaults'), body],
          ),
        );
      },
    );
  }
}

class _Body extends StatelessWidget {
  final List<Vault> vaults;
  final AzTwoTone tone;
  const _Body({required this.vaults, required this.tone});

  @override
  Widget build(BuildContext context) {
    if (vaults.isEmpty) {
      return AzFrameCard(
        semanticLabel: 'No vaults yet',
        child: Row(
          children: [
            Icon(HugeIconsSolid.safeBox, size: 22, color: tone.lowerInk),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No vaults yet',
                    style: AzText.title.copyWith(
                      color: tone.lowerInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Create one above to lock funds toward a goal.',
                    style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final travel = AzMotion.of(context).travel;
    return Column(
      children: [
        for (var i = 0; i < vaults.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _maybeAnimate(
              VaultProgressCard(
                vault: vaults[i],
                colors: tone.lower,
                onTap: () {
                  pushWithVerticalTransition(
                    context,
                    MoneyRouteGuard(
                      child: VaultDetailScreen(vaultId: vaults[i].id),
                    ),
                  );
                },
              ),
              i,
              travel,
            ),
          ),
      ],
    );
  }

  static Widget _maybeAnimate(Widget child, int i, bool travel) {
    if (!travel) return child;
    return child
        .animate()
        .fadeIn(delay: (i * 60).ms, duration: 280.ms)
        .slideY(begin: 0.06, end: 0, curve: Curves.easeOutCubic);
  }
}

class _ErrorView extends StatelessWidget {
  final AzTwoTone tone;
  final VoidCallback onRetry;
  const _ErrorView({required this.tone, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    // A failed read is not "no vaults": it says so, and offers a retry.
    return AzFrameCard(
      key: const ValueKey('vaults-load-failed'),
      onTap: onRetry,
      semanticLabel: "Couldn't load your vaults. Tap to try again",
      child: Row(
        children: [
          Icon(HugeIconsSolid.wifiError01, size: 20, color: tone.lowerInk),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              "Couldn't load your vaults. Tap to try again.",
              style: AzText.body.copyWith(color: tone.lowerInk),
            ),
          ),
        ],
      ),
    );
  }
}
