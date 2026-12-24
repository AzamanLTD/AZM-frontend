import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:azaman/widgets/scale_tap.dart';

import 'package:azaman/providers/home_summary_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/home_summary_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/skeleton_loader.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

String _recentLabel(String title) {
  final t = title.toUpperCase();
  if (t.contains("DEPOSIT") || t.contains("MOMO") || t.contains("FIAT"))
    return "MoMo Deposit";
  if (t.contains("WITHDRAWAL")) return "MoMo Withdrawal";
  if (t.contains("P2P") || t.contains("TRADE")) return "P2P Trade Payout";
  if (t.contains("SUSU") && t.contains("PAYOUT")) return "Susu Payout";
  if (t.contains("SUSU")) return "Susu Contribution";
  if (t.contains("VAULT") || t.contains("LOCK")) return "Vault Lock";
  if (t.contains("ESCROW") || t.contains("TICKET")) return "Escrow Funded";
  if (t.contains("INVOICE")) return "Invoice Payment";
  if (t.contains("REWARD") || t.contains("AZM")) return "AZM Reward";
  if (t.contains("SEND") || t.contains("OUT")) return "Sent";
  if (t.contains("RECEIVE") || t.contains("IN")) return "Received";
  return title;
}

class RecentActivitySection extends ConsumerWidget {
  const RecentActivitySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final summary = ref.watch(homeSummaryProvider);
    final txns = summary.recentTransactions;

    final isColdLoad =
        summary.loading && txns.isEmpty && summary.transactionsError == null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 20,
                decoration: BoxDecoration(
                  color: colors.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 8),
              // Flexible: at accessibility text scales (or wide test-harness
              // font metrics) the title would otherwise overflow the row.
              Flexible(
                child: Text(
                  'Recent Activity',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: colors.textPrimary,
                    letterSpacing: -0.3,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
              const SizedBox(width: 12),
              ScaleTap(
                // NEW-A: canonical account activity route.
                onTap: () => context.push(AzRoutes.accountActivity),
                child: Text(
                  'See All',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.accent,
                  ),
                ),
              ),
            ],
          ).animate().fadeIn(delay: 100.ms, duration: 300.ms),
          const SizedBox(height: 14),
          if (isColdLoad)
            const _ActivitySkeleton()
          else if (txns.isEmpty)
            _EmptyActivity(colors: colors)
          else
            Column(
              children: [
                for (int i = 0; i < txns.length; i++)
                  _ActivityRow(colors: colors, txn: txns[i])
                      .animate()
                      .fadeIn(delay: (80 * i).ms, duration: 280.ms)
                      .slideY(
                        begin: 0.08,
                        end: 0,
                        delay: (80 * i).ms,
                        duration: 280.ms,
                      ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  final AzamanColors colors;
  final TransactionSummary txn;

  const _ActivityRow({required this.colors, required this.txn});

  @override
  Widget build(BuildContext context) {
    final isPending = txn.status == 'PENDING';
    final isFailed = txn.status == 'FAILED' || txn.status == 'CANCELLED';
    final amountColor = isFailed
        ? colors.textTertiary
        : txn.isCredit
        ? colors.success
        : colors.textPrimary;
    final sign = txn.isCredit ? '+' : '-';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.softSurface,
            ),
            child: Icon(
              txn.isCredit
                  ? HugeIconsStroke.arrowDownLeft01
                  : HugeIconsStroke.arrowUpRight01,
              size: 18,
              color: txn.isCredit ? colors.success : colors.textSecondary,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _recentLabel(txn.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _subtitle(txn),
                  style: TextStyle(
                    color: isPending ? colors.warning : colors.textTertiary,
                    fontSize: 12.5,
                    fontWeight: isPending ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$sign\$${_fmt(txn.amount)}',
            style: TextStyle(
              color: amountColor,
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              decoration: isFailed
                  ? TextDecoration.lineThrough
                  : TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }

  String _subtitle(TransactionSummary t) {
    if (t.status == 'PENDING') return 'Pending';
    if (t.status == 'FAILED') return 'Failed';
    if (t.status == 'CANCELLED') return 'Cancelled';
    return _relative(t.createdAt);
  }

  String _fmt(double v) {
    final s = v.toStringAsFixed(2);
    final parts = s.split('.');
    final intPart = parts[0];
    final buf = StringBuffer();
    for (int i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(',');
      buf.write(intPart[i]);
    }
    return '$buf.${parts[1]}';
  }

  String _relative(DateTime? d) {
    if (d == null) return '';
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[d.month - 1]} ${d.day}';
  }
}

class _EmptyActivity extends StatelessWidget {
  final AzamanColors colors;
  const _EmptyActivity({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.softSurface,
          ),
          child: Icon(
            HugeIconsStroke.clock04,
            size: 19,
            color: colors.textTertiary,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'No transactions yet',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Make a payment',
                style: TextStyle(
                  color: colors.textTertiary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            AzamanHaptics.nav();
            // NEW-A: canonical /deposit route.
            context.push(AzRoutes.deposit());
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: colors.accent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              'Add',
              style: TextStyle(
                color: Colors.black,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ActivitySkeleton extends StatelessWidget {
  const _ActivitySkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(
        3,
        (_) => const Padding(
          padding: EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              SkeletonBlock(
                width: 42,
                height: 42,
                borderRadius: BorderRadius.all(Radius.circular(21)),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBlock(width: 140, height: 13),
                    SizedBox(height: 7),
                    SkeletonBlock(width: 80, height: 11),
                  ],
                ),
              ),
              SizedBox(width: 10),
              SkeletonBlock(width: 54, height: 14),
            ],
          ),
        ),
      ),
    );
  }
}
