// =============================================================================
// VAULT PROGRESS CARD  (Master Sprint, 2026-05-27)
//
// Slender vault row matching the new aesthetic:
//   • 32×32 lock icon plate (gradient ring when ACTIVE)
//   • Title + maturity countdown
//   • Slim linear progress + percent label
//   • Streak chip + AZM-earned chip
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/money/native_amount_display.dart';
import 'package:azaman/providers/vault_provider.dart';
import 'package:azaman/widgets/glass/az_glass.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class VaultProgressCard extends ConsumerWidget {
  final Vault vault;
  final AzamanColors colors;
  final VoidCallback onTap;

  /// Clock seam (same contract as VaultDetailScreen.nowFn): goldens pin
  /// the countdown to a fixed instant, production defaults to the real
  /// clock. A live DateTime.now() against a fixture anchored to a FIXED
  /// _kGoldenNow makes the 'Matures in Nd' label decrement every UTC day,
  /// which silently expired the native_amount gallery goldens on 2026-10-27
  /// 12:00 UTC ('73d' -> '72d') and failed every later quality run.
  final DateTime Function()? nowFn;

  const VaultProgressCard({
    super.key,
    required this.vault,
    required this.colors,
    required this.onTap,
    this.nowFn,
  });

  String _shortDuration(Duration d) {
    if (d.inDays >= 1) return '${d.inDays}d';
    if (d.inHours >= 1) return '${d.inHours}h';
    return '${d.inMinutes}m';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = vault.progressFraction;
    final isActive = vault.status == 'ACTIVE';
    final now = nowFn?.call() ?? DateTime.now();
    final remaining = vault.maturityDate.difference(now);
    final accent = isActive ? colors.accent : colors.textTertiary;
    // Yield is shown only as the server reports it: the amount already
    // earned. There used to be a "Projected" figure here computed from a
    // fixed 8% the app made up; no server publishes that rate, so it went.
    final earned = vault.yieldEnabled && vault.yieldEarnedUsdc > 0
        ? vault.yieldEarnedUsdc
        : null;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AzGlassBackdrop.builder(
          sigma: 14,
          builder: (context, tier) {
            final solid = tier == AzGlassTier.solid;
            return Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: colors.card.withValues(alpha: solid ? 1 : 0.55),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: accent.withValues(alpha: 0.20),
                  width: 0.8,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header row
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              accent.withValues(alpha: 0.25),
                              accent.withValues(alpha: 0.10),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.35),
                            width: 0.8,
                          ),
                        ),
                        child: Icon(
                          isActive
                              ? HugeIconsStroke.lockKey
                              : HugeIconsStroke.key01,
                          color: accent,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              vault.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.1,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _statusLine(remaining),
                              style: TextStyle(
                                color: colors.textTertiary,
                                fontSize: 11,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _StatusBadge(status: vault.status, colors: colors),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Progress ring + details
                  Row(
                    children: [
                      SizedBox(
                        width: 56,
                        height: 56,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox(
                              width: 56,
                              height: 56,
                              child: CircularProgressIndicator(
                                value: progress.toDouble(),
                                strokeWidth: 4,
                                color: accent,
                                backgroundColor: colors.softSurface,
                              ),
                            ),
                            Text(
                              "${(progress * 100).toInt()}%",
                              style: TextStyle(
                                color: accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // The comparison row keeps BOTH slots in the native
                            // USDC denomination — a converted figure here would mix
                            // units inside one progress comparison. The labelled
                            // GHS estimate lives on its own line below, never posed
                            // as comparable to the USDC target.
                            Row(
                              children: [
                                Flexible(
                                  child: NativeAmountText(
                                    key: const ValueKey(
                                      'vault-progress-current',
                                    ),
                                    amountUsdc: vault.currentAmountUsdc,
                                    forceNative: true,
                                    showEquivalent: false,
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Text(
                                  ' / ${vault.targetAmountUsdc.toStringAsFixed(2)} USDC',
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            AmountEntryEquivalent(
                              amountUsdc: vault.currentAmountUsdc,
                              railNote: 'vault balance held in USDC',
                            ),
                            if (earned != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Yield earned: +${earned.toStringAsFixed(2)} USDC',
                                style: TextStyle(
                                  color: colors.success,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _Chip(
                        icon: HugeIconsStroke.fire,
                        label: '${vault.streakCount}',
                        color: colors.warning,
                      ),
                      const SizedBox(width: 6),
                      _Chip(
                        icon: HugeIconsStroke.flash,
                        label: vault.totalAzmEarned.toStringAsFixed(0),
                        color: colors.accentSecondary,
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  String _statusLine(Duration remaining) {
    if (vault.status == 'COMPLETED') return 'Completed · receipt ready';
    if (vault.status == 'BROKEN_EARLY') return 'Broken early';
    if (vault.status == 'CANCELLED') return 'Cancelled';
    if (remaining.isNegative) return 'Maturing soon';
    return 'Matures in ${_shortDuration(remaining)}';
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;
  final AzamanColors colors;
  const _StatusBadge({required this.status, required this.colors});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      'ACTIVE' => ('LIVE', colors.success),
      'COMPLETED' => ('DONE', colors.accent),
      'BROKEN_EARLY' => ('BROKEN', colors.danger),
      _ => ('—', colors.textTertiary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        color: color.withValues(alpha: 0.10),
        border: Border.all(color: color.withValues(alpha: 0.30), width: 0.7),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.0,
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _Chip({required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: color.withValues(alpha: 0.10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 11),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
