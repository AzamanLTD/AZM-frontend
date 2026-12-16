// =============================================================================
// ACTIVITY — the money timeline.
//
// Wears Home's two tones (AzTwoToneFrame) as one scroll:
//   * upper: the month at a glance (spent, received, last seven days, from
//     the records loaded and nothing else), a search pill and filter chips;
//   * lower: the records grouped by day, each day on one card, each record
//     with a squircle face, a quiet line and a tabular amount. A record
//     opens as a receipt.
//
// Honest by construction: a figure the record does not carry is "—", a
// record is called done only when the server said so, and the whole list is
// not built at all while the money lock is closed.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/router/route_registry.dart';

import 'package:azaman/models/currency_model.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/activity/transaction_receipt_screen.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/home/money_lock_surface.dart';
import 'package:azaman/widgets/scale_tap.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The chips, with the server filter each one asks for. "Pending" is a view
/// of what is loaded, so it keeps the server filter at ALL.
const List<(String, String)> _kChips = <(String, String)>[
  ('All', 'ALL'),
  ('Money in', 'IN'),
  ('Money out', 'OUT'),
  ('Transfers', 'INTERNAL'),
  ('Pending', 'ALL'),
];
const int _kPendingChip = 4;

class TransactionHistoryScreen extends ConsumerStatefulWidget {
  const TransactionHistoryScreen({super.key});

  @override
  ConsumerState<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState
    extends ConsumerState<TransactionHistoryScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  int _chip = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(transactionHistoryProvider.notifier).loadMore(),
    );
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _selectChip(int i) {
    if (i == _chip) return;
    HapticFeedback.selectionClick();
    setState(() => _chip = i);
    ref.read(transactionHistoryProvider.notifier).setFilter(_kChips[i].$2);
  }

  bool _matches(ActivityEntry e) {
    if (_chip == _kPendingChip && e.status != ActivityStatus.pending) {
      return false;
    }
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final hay = <String>[
      e.title,
      e.typeLabel,
      e.record.provider,
      e.reference,
      e.record.id,
      e.record.description,
      e.amountText(cediFirst: true),
    ].join(' ').toLowerCase();
    return hay.contains(q);
  }

  void _open(ActivityEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TransactionReceiptScreen(entry: entry),
      ),
    );
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 320) {
      ref.read(transactionHistoryProvider.notifier).loadMore();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(transactionHistoryProvider);
    // Transaction history is protected money. While the local gate is locked
    // nothing sensitive is built, so nothing reaches semantics or a
    // screenshot.
    final locked = !ref.watch(moneyAccessProvider).canViewMoney;
    final cediFirst = ref.watch(currencyProvider) == DisplayCurrency.ghs;
    final entries = [for (final r in state.items) ActivityEntry(r)];
    final insights = locked || entries.isEmpty
        ? null
        : ActivityInsights.from(entries, hasMore: state.hasMore);
    final shown = [
      for (final e in entries)
        if (_matches(e)) e,
    ];

    return NotificationListener<ScrollNotification>(
      onNotification: locked ? null : _onScroll,
      child: AzTwoToneFrame(
        title: 'Activity',
        showBack: true,
        onBack: () {
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(AzRoutes.shell);
          }
        },
        doodles: DoodlePage.bills,
        onRefresh: locked
            ? null
            : () => ref.read(transactionHistoryProvider.notifier).refresh(),
        upper: (context, tone) => locked
            ? const SizedBox(height: 16)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ActivitySummary(
                    insights: insights,
                    tone: tone,
                    loading: state.isLoading && entries.isEmpty,
                    onOpenInsights: () => context.push('/spending-insights'),
                  ),
                  ActivitySearchField(
                    controller: _search,
                    tone: tone,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 4),
                  ActivityChips(
                    labels: [for (final c in _kChips) c.$1],
                    selected: _chip,
                    tone: tone,
                    onSelect: _selectChip,
                  ),
                  const SizedBox(height: 4),
                ],
              ),
        lower: (context, tone) => locked
            ? _LockedHistory(tone: tone)
            : _body(context, tone, state, shown, cediFirst),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AzTwoTone tone,
    TransactionHistoryState state,
    List<ActivityEntry> shown,
    bool cediFirst,
  ) {
    if (state.error != null && state.items.isEmpty) {
      return ActivityMessage(
        scene: AzStateScene.error,
        title: 'We could not load your activity',
        body: state.error!,
        tone: tone,
        actionLabel: 'Try again',
        onAction: () =>
            ref.read(transactionHistoryProvider.notifier).refresh(),
      );
    }
    if (state.items.isEmpty && (state.isLoading || state.hasMore)) {
      return ActivitySkeleton(tone: tone);
    }
    if (shown.isEmpty) {
      final searching = _query.trim().isNotEmpty;
      final pending = _chip == _kPendingChip;
      return ActivityMessage(
        scene: searching ? AzStateScene.search : AzStateScene.receipt,
        title: searching
            ? 'No match for \u{201C}${_query.trim()}\u{201D}'
            : pending
            ? 'Nothing is pending'
            : 'Nothing here yet',
        body: searching
            ? 'Try a name, a shop or a reference number.'
            : pending
            ? 'Payments waiting for the server to confirm them show up here.'
            : 'Money you send, receive or pay appears here the moment the '
                  'server confirms it.',
        tone: tone,
      );
    }
    final days = groupByDay(shown);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final d in days)
          ActivityDayCard(
            day: d,
            tone: tone,
            cediFirst: cediFirst,
            onOpen: _open,
          ),
        if (state.hasMore)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: state.isLoading
                ? ActivitySkeleton(tone: tone)
                : ScaleTap(
                    onTap: () => ref
                        .read(transactionHistoryProvider.notifier)
                        .loadMore(),
                    child: SizedBox(
                      height: 48,
                      child: Center(
                        child: Text(
                          'Load earlier activity',
                          style: AzText.body.copyWith(
                            color: tone.lowerSecondaryInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Center(
              child: Text(
                'That is everything.',
                style: TextStyle(
                  color: tone.lowerSecondaryInk,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// What stands in for the history while locked. One clear way forward: unlock
/// here, or from the Home trigger. Nothing behind it is built, so a locked
/// member cannot read an amount from the accessibility tree.
class _LockedHistory extends ConsumerWidget {
  const _LockedHistory({required this.tone});

  final AzTwoTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = tone.lower;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Column(
        children: [
          const LockedMoneySurface(
            message: 'Transactions are locked',
            hint: 'Unlock to see what came in, what went out and when.',
          ),
          const SizedBox(height: 20),
          ScaleTap(
            key: const ValueKey('history-unlock'),
            onTap: () => runMoneyUnlockFlow(context, ref),
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: colors.textPrimary,
                shape: activitySquircle(52),
              ),
              child: Text(
                'Unlock',
                style: AzText.label.copyWith(
                  color: tone.lowerFill,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
