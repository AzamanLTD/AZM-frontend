// =============================================================================
// AZAMAN — Spending
//
// What you spent this month, in cedi, built only from the completed outgoing
// records Activity has loaded. The page is on the two tones: the month's
// figure and a plain-words comparison on the upper tone, eight weeks and the
// kinds of spending on the lower tone, all in the page's own ink (no green or
// red: spending is not a gain or a loss).
//
// Honesty: a figure is "—" when any record behind it lacks its cedi value; a
// comparison with last month appears only when the loaded records reach back
// past the start of last month; older records that are not loaded make the
// page say "so far", never "total".
//
// Reference: Monzo and Revolut spending views (one figure, weeks, categories),
// Trade Republic's one-number home (without its gain and loss colours).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/activity/spending_breakdown.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class SpendingInsightsScreen extends ConsumerStatefulWidget {
  const SpendingInsightsScreen({super.key});

  @override
  ConsumerState<SpendingInsightsScreen> createState() =>
      _SpendingInsightsScreenState();
}

class _SpendingInsightsScreenState
    extends ConsumerState<SpendingInsightsScreen> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// First page, then up to five more so last month is usually reached.
  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final notifier = ref.read(transactionHistoryProvider.notifier);
    await notifier.refresh();
    var pages = 0;
    while (mounted &&
        ref.read(transactionHistoryProvider).hasMore &&
        pages < 5) {
      await notifier.loadMore();
      pages++;
    }
    if (mounted) setState(() => _loading = false);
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
    final state = ref.watch(transactionHistoryProvider);
    final entries = [for (final r in state.items) ActivityEntry(r)];
    final failed = !_loading && state.error != null && entries.isEmpty;
    final breakdown = _loading || failed
        ? null
        : SpendingBreakdown.from(entries, hasMore: state.hasMore);

    return AzTwoToneFrame(
      title: 'Spending',
      showBack: true,
      onBack: _back,
      doodles: DoodlePage.save,
      onRefresh: _load,
      upper: (context, tone) => _Upper(tone: tone, breakdown: breakdown),
      lower: (context, tone) {
        if (_loading) return ActivitySkeleton(tone: tone);
        if (failed) {
          return ActivityMessage(
            scene: AzStateScene.error,
            title: 'Could not load your spending',
            body: 'Your activity did not load, so nothing is shown here.',
            tone: tone,
            actionLabel: 'Try again',
            onAction: _load,
          );
        }
        final b = breakdown!;
        if (!b.hasSpend && b.spent == null) {
          return ActivityMessage(
            scene: AzStateScene.emptyBox,
            title: 'Nothing to show yet',
            body:
                'Spending appears here once you have completed payments '
                'this month.',
            tone: tone,
          );
        }
        return _Lower(tone: tone, breakdown: b);
      },
    );
  }
}

String _compareLine(SpendingBreakdown b) {
  final d = b.changeFromLastMonth;
  if (d == null) return 'Compared with last month: $kActivityUnknown';
  if (d.abs() < 0.005) return 'Same as last month';
  final word = d > 0 ? 'more' : 'less';
  return '${cediLabel(d.abs())} $word than last month';
}

class _Upper extends StatelessWidget {
  const _Upper({required this.tone, required this.breakdown});

  final AzTwoTone tone;
  final SpendingBreakdown? breakdown;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    final b = breakdown;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            b != null && b.partial
                ? 'Spent this month so far'
                : 'Spent this month',
            style: AzText.caption.copyWith(
              color: tone.upper.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Semantics(
            label: 'Spent this month',
            value: b == null ? 'loading' : cediLabel(b.spent),
            excludeSemantics: true,
            child: Text(
              b == null ? kActivityUnknown : cediLabel(b.spent),
              key: const ValueKey('spending-total'),
              style: AzText.money(ink, size: 40),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            b == null ? ' ' : _compareLine(b),
            key: const ValueKey('spending-compare'),
            style: AzText.body.copyWith(
              color: tone.upper.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (b != null && b.partial) ...[
            const SizedBox(height: 6),
            Text(
              'Older activity is not loaded, so this may be higher.',
              style: AzText.caption.copyWith(color: tone.upper.textTertiary),
            ),
          ],
        ],
      ),
    );
  }
}

class _Lower extends StatelessWidget {
  const _Lower({required this.tone, required this.breakdown});

  final AzTwoTone tone;
  final SpendingBreakdown breakdown;

  @override
  Widget build(BuildContext context) {
    final b = breakdown;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 120),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Card(
            tone: tone,
            title: 'Last 8 weeks',
            child: _WeekBars(tone: tone, breakdown: b),
          ),
          const SizedBox(height: 12),
          _Card(
            tone: tone,
            title: 'Where it went',
            child: b.lines.isEmpty
                ? Text(
                    'No spending recorded this month.',
                    style: AzText.body.copyWith(color: tone.lowerSecondaryInk),
                  )
                : Column(
                    children: [
                      for (final l in b.lines) _LineRow(tone: tone, line: l),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          _Card(
            tone: tone,
            title: 'Money in this month',
            child: Text(
              cediLabel(b.received),
              key: const ValueKey('spending-received'),
              style: AzText.money(tone.lower.textPrimary, size: 24),
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.tone, required this.title, required this.child});

  final AzTwoTone tone;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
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
              title,
              style: AzText.body.copyWith(
                color: tone.lower.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.tone, required this.breakdown});

  final AzTwoTone tone;
  final SpendingBreakdown breakdown;

  static const double _height = 110;

  @override
  Widget build(BuildContext context) {
    final b = breakdown;
    final ink = tone.lower.textPrimary;
    var max = 0.0;
    for (final w in b.weeks) {
      if (w != null && w > max) max = w;
    }
    final summary = [
      for (var i = 0; i < b.weeks.length; i++)
        'week of ${b.weekLabels[i]} ${cediLabel(b.weeks[i])}',
    ].join(', ');
    return Semantics(
      label: 'Spending by week: $summary',
      excludeSemantics: true,
      child: SizedBox(
        height: _height + 22,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < b.weeks.length; i++)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      key: ValueKey('spending-week-$i'),
                      width: 20,
                      height: b.weeks[i] == null
                          ? 6
                          : max <= 0
                          ? 3
                          : (b.weeks[i]! / max * _height).clamp(3.0, _height),
                      decoration: ShapeDecoration(
                        color: ink.withValues(
                          alpha: b.weeks[i] == null
                              ? 0.12
                              : i == b.weeks.length - 1
                              ? 1
                              : 0.32,
                        ),
                        shape: activitySquircle(8),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      b.weekLabels[i],
                      maxLines: 1,
                      style: AzText.caption.copyWith(
                        color: tone.lowerSecondaryInk,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({required this.tone, required this.line});

  final AzTwoTone tone;
  final SpendingLine line;

  @override
  Widget build(BuildContext context) {
    final ink = tone.lower.textPrimary;
    final share = line.share;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: ShapeDecoration(
              color: ink.withValues(alpha: 0.07),
              shape: activitySquircle(40),
            ),
            child: Icon(
              activityIconFor(line.rawType, outbound: true),
              size: 20,
              color: ink,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.label,
                  style: AzText.body.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: share ?? 0,
                    minHeight: 4,
                    backgroundColor: tone.lowerTrack,
                    valueColor: AlwaysStoppedAnimation(ink),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                cediLabel(line.ghs),
                style: AzText.money(ink, size: 15, tracking: -0.2),
              ),
              Text(
                share == null ? kActivityUnknown : '${(share * 100).round()}%',
                style: AzText.caption.copyWith(color: tone.lowerSecondaryInk),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
