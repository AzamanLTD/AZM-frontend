// =============================================================================
// AZAMAN — AZM REWARDS
//
// AZM loyalty points on the two tones. Upper tone: the balance and a login
// streak when there is one. Lower tone: the AZM auction entry, how points are
// earned (the server's own rates, always visible), and the earn history
// grouped by day with infinite scroll.
//
// Honest states: while the balance has not loaded it reads "—", never 0; an
// empty history is a calm starting state; a failed load says so with a retry.
// Accessible from the Home AZM balance tap and the Profile "AZM Rewards" row.
//
// Reference: Revolut and Cash App rewards lists (one figure, dated earn rows).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/azm_reward_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/services/azm_reward_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// AZM points as "12,450.00 AZM": grouped thousands, two decimals.
String azmLabel(double v) {
  final fixed = v.abs().toStringAsFixed(2);
  final dot = fixed.indexOf('.');
  final whole = fixed
      .substring(0, dot)
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${v < 0 ? '-' : ''}$whole${fixed.substring(dot)} AZM';
}

class AzmRewardsScreen extends ConsumerStatefulWidget {
  const AzmRewardsScreen({super.key});

  @override
  ConsumerState<AzmRewardsScreen> createState() => _AzmRewardsScreenState();
}

class _AzmRewardsScreenState extends ConsumerState<AzmRewardsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(azmRewardProvider.notifier).primeIfNeeded();
    });
  }

  Future<void> _onRefresh() async {
    AzamanHaptics.nav();
    await ref.read(azmRewardProvider.notifier).refresh();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.extentAfter < 240) {
      ref.read(azmRewardProvider.notifier).loadMore();
    }
    return false;
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AzRoutes.shell);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(azmRewardProvider);
    final balance = ref.watch(azmBalanceProvider);
    final unknown =
        state.summary == null &&
        state.rewards.isEmpty &&
        (state.loading || state.error != null);

    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: AzTwoToneFrame(
        title: 'AZM Rewards',
        showBack: true,
        onBack: _back,
        doodles: DoodlePage.home,
        onRefresh: _onRefresh,
        upper: (context, tone) => _Upper(
          tone: tone,
          balance: unknown ? null : balance,
          streak: state.summary?.loginStreak ?? 0,
        ),
        lower: (context, tone) {
          if (state.loading && state.rewards.isEmpty) {
            return ActivitySkeleton(tone: tone);
          }
          return _Lower(tone: tone, state: state, onRetry: _onRefresh);
        },
      ),
    );
  }
}

class _Upper extends StatelessWidget {
  const _Upper({
    required this.tone,
    required this.balance,
    required this.streak,
  });

  final AzTwoTone tone;
  final double? balance;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your balance',
            style: AzText.caption.copyWith(
              color: tone.upper.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Semantics(
            label: 'AZM balance',
            value: balance == null ? 'not loaded' : azmLabel(balance!),
            excludeSemantics: true,
            child: Text(
              balance == null ? '\u2014' : azmLabel(balance!),
              key: const ValueKey('azm-balance'),
              style: AzText.money(ink, size: 40),
            ),
          ),
          if (streak > 0) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('azm-streak'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: ShapeDecoration(
                color: tone.chipFill,
                shape: activitySquircle(28),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(HugeIconsStroke.fire, size: 16, color: ink),
                  const SizedBox(width: 6),
                  Text(
                    '$streak-day login streak',
                    style: AzText.caption.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Lower extends StatelessWidget {
  const _Lower({
    required this.tone,
    required this.state,
    required this.onRetry,
  });

  final AzTwoTone tone;
  final AzmRewardState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final failed = state.error != null && state.rewards.isEmpty;
    final days = _groupByDay(state.rewards);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Tile(
            key: const ValueKey('azm-auction'),
            tone: tone,
            icon: HugeIconsStroke.megaphone01,
            title: 'AZM Auction',
            subtitle: 'Bid with AZM to boost your ads',
            onTap: () {
              AzamanHaptics.nav();
              context.push('/azm-auction');
            },
          ),
          const SizedBox(height: 12),
          _EarnCard(tone: tone, rates: state.rates),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Semantics(
              header: true,
              child: Text(
                'Earn history',
                style: AzText.body.copyWith(
                  color: tone.lower.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (failed)
            ActivityMessage(
              scene: AzStateScene.error,
              title: 'Could not load your rewards',
              body: 'Your AZM history did not load, so nothing is shown.',
              tone: tone,
              actionLabel: 'Try again',
              onAction: onRetry,
            )
          else if (state.rewards.isEmpty)
            ActivityMessage(
              scene: AzStateScene.emptyBox,
              title: 'No AZM earned yet',
              body: 'Points you earn appear here, newest first.',
              tone: tone,
            )
          else ...[
            for (final d in days) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                child: Text(
                  d.label,
                  style: AzText.caption.copyWith(
                    color: tone.lowerSecondaryInk,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              for (final e in d.entries) _RewardRow(tone: tone, entry: e),
            ],
            if (state.loadingMore)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: tone.lower.textPrimary,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Day {
  _Day(this.label);
  final String label;
  final List<AzmRewardEntry> entries = [];
}

const _months = [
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

List<_Day> _groupByDay(List<AzmRewardEntry> rewards, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final out = <_Day>[];
  DateTime? current;
  for (final r in rewards) {
    final at = r.createdAt.toLocal();
    final day = DateTime(at.year, at.month, at.day);
    if (current != day) {
      final ago = today.difference(day).inDays;
      out.add(
        _Day(
          ago == 0
              ? 'Today'
              : ago == 1
              ? 'Yesterday'
              : '${day.day} ${_months[day.month - 1]}',
        ),
      );
      current = day;
    }
    out.last.entries.add(r);
  }
  return out;
}

IconData _iconFor(String source) {
  switch (source) {
    case 'TRADE_COMPLETE':
      return HugeIconsStroke.exchange01;
    case 'LOGIN_STREAK':
      return HugeIconsStroke.fire;
    case 'REFERRAL_BONUS':
      return HugeIconsStroke.userGroup;
    case 'ACHIEVEMENT_UNLOCK':
      return HugeIconsStroke.award01;
    case 'MILESTONE':
      return HugeIconsStroke.target01;
    default:
      return HugeIconsStroke.gift;
  }
}

class _RewardRow extends StatelessWidget {
  const _RewardRow({required this.tone, required this.entry});

  final AzTwoTone tone;
  final AzmRewardEntry entry;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lower.textPrimary;
    final at = entry.createdAt.toLocal();
    final hour = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final time =
        '$hour:${at.minute.toString().padLeft(2, '0')} ${at.hour >= 12 ? 'PM' : 'AM'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        label:
            '${entry.reason}, plus ${entry.amount.toStringAsFixed(1)} AZM, $time',
        excludeSemantics: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: ShapeDecoration(
            color: tone.lowerCard,
            shape: activitySquircle(18),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: ShapeDecoration(
                  color: ink.withValues(alpha: 0.07),
                  shape: activitySquircle(40),
                ),
                child: Icon(_iconFor(entry.source), size: 20, color: ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.reason,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.body.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      time,
                      style: AzText.caption.copyWith(
                        color: tone.lowerSecondaryInk,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '+${azmLabel(entry.amount)}',
                style: AzText.money(ink, size: 15, tracking: -0.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EarnCard extends StatelessWidget {
  const _EarnCard({required this.tone, required this.rates});

  final AzTwoTone tone;
  final AzmRates? rates;

  @override
  Widget build(BuildContext context) {
    final r = rates;
    final rows = <(IconData, String, String)>[
      if (r != null) ...[
        (
          HugeIconsStroke.exchange01,
          'Complete a trade',
          '+${r.tradeComplete.toStringAsFixed(0)} AZM',
        ),
        (
          HugeIconsStroke.fire,
          'Daily login streak',
          '+${r.loginStreakDaily.toStringAsFixed(0)} AZM/day',
        ),
        (
          HugeIconsStroke.calendar03,
          '7-day streak bonus',
          '+${r.loginStreak7Day.toStringAsFixed(0)} AZM',
        ),
        (
          HugeIconsStroke.calendar03,
          '30-day streak bonus',
          '+${r.loginStreak30Day.toStringAsFixed(0)} AZM',
        ),
        (
          HugeIconsStroke.userGroup,
          'Refer a friend',
          '+${r.referral.toStringAsFixed(0)} AZM',
        ),
      ],
    ];
    final ink = tone.lower.textPrimary;
    return Container(
      key: const ValueKey('azm-earn'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(
        color: tone.lowerCard,
        shape: activitySquircle(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'How to earn AZM',
              style: AzText.body.copyWith(
                color: ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (r == null)
            Text(
              '\u2014',
              style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
            )
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(row.$1, size: 18, color: ink),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        row.$2,
                        style: AzText.body.copyWith(color: ink),
                      ),
                    ),
                    Text(
                      row.$3,
                      style: AzText.body.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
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
    return Semantics(
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      child: ScaleTap(
        onTap: onTap,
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
    );
  }
}
