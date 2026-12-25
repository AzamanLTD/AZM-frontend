// =============================================================================
// AZAMAN — ACCOUNTS  (the single home for saved money endpoints)
//
// The settings IA keeps ONE entry: "Accounts". Deposit sources (MoMo
// STK-push), payout destinations and saved bill references live together here as
// three clean rows on the two tones: squircle icon tile, title, one plain
// line. The bills row is a saved-reference list, deliberately not a payment
// surface. Reference: Revolut and Wise account lists (one row per way money
// moves, no balances invented).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/bills/bills_saved_accounts_screen.dart';
import 'package:azaman/screens/saved_momo_accounts_screen.dart';
import 'package:azaman/screens/saved_wallets_screen.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Launch edition: rows for a feature that waits are not built.
    final walletTools = !ref.watch(
      featureLockedProvider(LaunchFeature.walletTools),
    );
    final bills = !ref.watch(featureLockedProvider(LaunchFeature.bills));

    return AzTwoToneFrame(
      title: 'Accounts',
      showBack: true,
      onBack: () => Navigator.maybePop(context),
      doodles: DoodlePage.home,
      upper: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
        child: Text(
          'Where your money comes in from, where it goes out to, and the '
          'bills you have saved.',
          style: AzText.body.copyWith(
            color: tone.upper.textSecondary,
            height: 1.35,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
        child: Column(
          children: [
            if (walletTools) ...[
              _AccountsRow(
                key: const ValueKey('accounts-deposit'),
                tone: tone,
                icon: HugeIconsStroke.moneyReceive01,
                title: 'Deposit accounts',
                subtitle: 'MoMo numbers saved for STK-push',
                onTap: () => pushWithVerticalTransition(
                  context,
                  const MoneyRouteGuard(child: SavedMomoAccountsScreen()),
                ),
              ),
              _AccountsRow(
                key: const ValueKey('accounts-payout'),
                tone: tone,
                icon: HugeIconsStroke.moneySend01,
                title: 'Payout destinations',
                subtitle: 'Where withdrawals land',
                onTap: () => pushWithVerticalTransition(
                  context,
                  const MoneyRouteGuard(child: SavedWalletsScreen()),
                ),
              ),
            ],
            if (bills)
              // Third category: bills the member has saved a reference for. It
              // is its own screen over the Bills saved-account contract, not a
              // MoMo or wallet account, and it carries no Pay action.
              _AccountsRow(
                key: const ValueKey('accounts-bills'),
                tone: tone,
                icon: HugeIconsStroke.invoice01,
                title: 'Saved bill accounts',
                subtitle: 'Meter, smartcard and account references',
                onTap: () => pushWithVerticalTransition(
                  context,
                  const BillsSavedAccountsScreen(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AccountsRow extends StatelessWidget {
  const _AccountsRow({
    super.key,
    required this.tone,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final AzTwoTone tone;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lower.textPrimary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        button: true,
        label: '$title. $subtitle',
        excludeSemantics: true,
        child: ScaleTap(
          onTap: () {
            AzamanHaptics.nav();
            onTap();
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: ShapeDecoration(
              color: tone.lowerCard,
              shape: activitySquircle(20),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: ShapeDecoration(
                    color: ink.withValues(alpha: 0.07),
                    shape: activitySquircle(44),
                  ),
                  child: Icon(icon, size: 22, color: ink),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: AzText.body.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: AzText.caption.copyWith(
                          color: tone.lowerSecondaryInk,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  HugeIconsStroke.arrowRight01,
                  size: 16,
                  color: tone.lowerSecondaryInk,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
