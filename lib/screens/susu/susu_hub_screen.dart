// =============================================================================
// SUSU HUB SCREEN
//
// Lists the caller's own Susus, in Home's two tones (AzTwoToneFrame):
//   • upper: what matters now — the next contribution due, the member's own
//     payout turn, and the two actions (start a Susu, credit score);
//   • lower: the member's Susus grouped by status (Frozen / Pending / Active /
//     Completed) as cards with cycle progress, payout slot and what is due.
//
// Privacy: this screen only renders Susus the caller is a member of —
// the backend's `GET /api/susu/me` already filters appropriately. We
// never call any list endpoint that could leak non-member Susus.
//
// What the server sends per row (susuOverlayController.listMine): the group,
// the caller's own member row (status, cycleSlot — no role), the FIRST
// PENDING cycle only (cycleNumber, collectionDate, payoutUserId,
// payoutAmount) and the group chat's name. Everything below is read from
// that; nothing is filled in. A cycle already collecting is not PENDING, so
// it does not appear as "next" — the copy says "next cycle", not "due now".
//
// Amounts are in the group's own denomination (USDC, contributionUsdc) and
// are hidden while money is locked (MoneyText).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/susu_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/susu_provider.dart';
import 'package:azaman/screens/susu/susu_credit_score_screen.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/home/money_lock_surface.dart';
import 'package:azaman/widgets/money/native_amount_display.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/theme/az_space.dart';

class SusuHubScreen extends ConsumerWidget {
  const SusuHubScreen({super.key});

  // NEW-B, fourth pass — Whisper.
  //
  // classify(): not scrollable, four fixed instruction lines plus a single CTA,
  // no unbounded or free-text content. Height is bounded by constants, so it is
  // a Whisper on content, not a Panel. The 20px radius, the surface colour and
  // the bottom safe-area are deleted rather than ported — AzSheetSurface owns
  // all three, and its radius is the AzRadius.sheetTop 28px step.
  void _showStartHelp(BuildContext context, AzamanColors colors) {
    AzamanSheet.showWhisper<void>(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AzSpace.lg,
          AzSpace.xl,
          AzSpace.lg,
          AzSpace.xxl,
        ),
        child: AzStaggeredColumn(
          children: [
            Text(
              'Start a Susu',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'A Susu now starts inside a group chat:\n\n'
              '1.  Go to the Chat tab and create a group (or open one).\n'
              '2.  Add the members you want in the Susu.\n'
              '3.  Open the group profile and tap "Initiate Susu".\n'
              '4.  Everyone verifies KYC + proof of residency before the '
              'countdown ends, and the Susu activates automatically.',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  ctx.push('/messages');
                },
                icon: const Icon(HugeIconsSolid.message01, size: 16),
                label: const Text(
                  'Go to Chats',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.textPrimary,
                  foregroundColor: colors.isDark ? Colors.black : Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listAsync = ref.watch(susuListProvider);
    final myId = ref.watch(authProvider).user?.id;

    return AzTwoToneFrame(
      doodles: DoodlePage.susu,
      title: 'Susu',
      titleKey: const ValueKey('susu-title'),
      scrollKey: const ValueKey('susu-scroll'),
      onRefresh: () => ref.read(susuListProvider.notifier).refresh(),
      actions: [
        AzFrameIconButton(
          icon: HugeIconsSolid.analytics01,
          label: 'Credit Score',
          onTap: () => pushWithVerticalTransition(
            context,
            const SusuCreditScoreScreen(),
          ),
        ),
      ],
      upper: (context, tone) => _Upper(
        tone: tone,
        rows: listAsync.valueOrNull,
        failed: listAsync.hasError && !listAsync.hasValue,
        myId: myId,
        onStart: () => _showStartHelp(context, ref.read(themeProvider).colors),
        onCreditScore: () =>
            pushWithVerticalTransition(context, const SusuCreditScoreScreen()),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: listAsync.when(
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
          error: (e, _) => _ErrorView(tone: tone),
          data: (rows) => _HubBody(rows: rows, tone: tone, myId: myId),
        ),
      ),
    );
  }
}

// ── UPPER ─────────────────────────────────────────────────────────────────

/// The Susu that needs the member soonest: the active group whose next
/// pending cycle runs first.
SusuSummary? _nextDue(List<SusuSummary> rows) {
  SusuSummary? best;
  for (final s in rows) {
    if (s.status != SusuStatus.active || s.nextCycle == null) continue;
    if (best == null ||
        s.nextCycle!.scheduledRunAt.isBefore(best.nextCycle!.scheduledRunAt)) {
      best = s;
    }
  }
  return best;
}

/// The active group where the member's own turn is closest: a next cycle
/// that pays the member wins; otherwise the group with a known slot.
SusuSummary? _myTurn(List<SusuSummary> rows, String? myId) {
  SusuSummary? paysMe;
  SusuSummary? withSlot;
  for (final s in rows) {
    if (s.status != SusuStatus.active) continue;
    final c = s.nextCycle;
    if (c != null && myId != null && '${c.payoutUserId}' == myId) {
      if (paysMe == null ||
          c.scheduledRunAt.isBefore(paysMe.nextCycle!.scheduledRunAt)) {
        paysMe = s;
      }
    } else if (s.myCycleSlot != null && withSlot == null) {
      withSlot = s;
    }
  }
  return paysMe ?? withSlot;
}

String _when(DateTime at, {DateTime? now}) {
  final diff = at.difference(now ?? DateTime.now());
  if (diff.isNegative) return 'now';
  if (diff.inDays >= 1) return 'in ${diff.inDays}d';
  if (diff.inHours >= 1) return 'in ${diff.inHours}h';
  if (diff.inMinutes >= 1) return 'in ${diff.inMinutes}m';
  return 'in <1m';
}

class _Upper extends ConsumerWidget {
  const _Upper({
    required this.tone,
    required this.rows,
    required this.failed,
    required this.myId,
    required this.onStart,
    required this.onCreditScore,
  });

  final AzTwoTone tone;
  final List<SusuSummary>? rows;
  final bool failed;
  final String? myId;
  final VoidCallback onStart;
  final VoidCallback onCreditScore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(nativeAmountTextProvider);
    final list = rows;
    final due = list == null ? null : _nextDue(list);
    final turn = list == null ? null : _myTurn(list, myId);
    final turnIsNext =
        turn?.nextCycle != null &&
        myId != null &&
        '${turn!.nextCycle!.payoutUserId}' == myId;

    // Unknown (still loading or failed) is a dash, never "nothing due".
    final String dueTitle;
    final String? dueDetail;
    final String? dueAmount;
    if (list == null) {
      dueTitle = '—';
      dueDetail = failed ? "Couldn't load" : null;
      dueAmount = null;
    } else if (due == null) {
      dueTitle = 'Nothing scheduled';
      dueDetail = 'No active cycle';
      dueAmount = null;
    } else {
      dueTitle = due.name;
      dueDetail =
          'Cycle ${due.nextCycle!.cycleNumber} '
          '${_when(due.nextCycle!.scheduledRunAt)}';
      dueAmount = money(due.contributionUsdc);
    }

    final String turnTitle;
    final String? turnDetail;
    if (list == null) {
      turnTitle = '—';
      turnDetail = null;
    } else if (turn == null) {
      turnTitle = 'No turn yet';
      turnDetail = 'Slots are set when a Susu starts';
    } else if (turnIsNext) {
      turnTitle = turn.name;
      turnDetail = 'Your payout ${_when(turn.nextCycle!.scheduledRunAt)}';
    } else {
      turnTitle = turn.name;
      turnDetail = 'Slot #${turn.myCycleSlot} of ${turn.totalCycles}';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _NowTile(
                    key: const ValueKey('susu-next-contribution'),
                    tone: tone,
                    icon: HugeIconsSolid.calendar03,
                    eyebrow: 'Next contribution',
                    title: dueTitle,
                    detail: dueDetail,
                    amount: dueAmount,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _NowTile(
                    key: const ValueKey('susu-next-payout'),
                    tone: tone,
                    icon: HugeIconsSolid.moneyReceive01,
                    eyebrow: 'Your payout',
                    title: turnTitle,
                    detail: turnDetail,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              SizedBox(
                width: 92,
                child: AzFrameAction(
                  key: const ValueKey('susu-action-start'),
                  icon: HugeIconsSolid.add01,
                  label: 'Start a Susu',
                  semanticLabel: 'Start a Susu',
                  primary: true,
                  onTap: onStart,
                ),
              ),
              SizedBox(
                width: 92,
                child: AzFrameAction(
                  key: const ValueKey('susu-action-credit'),
                  icon: HugeIconsSolid.analytics01,
                  label: 'Credit score',
                  semanticLabel: 'Open your Susu credit score',
                  onTap: onCreditScore,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One "now" fact on the upper tone.
class _NowTile extends StatelessWidget {
  const _NowTile({
    super.key,
    required this.tone,
    required this.icon,
    required this.eyebrow,
    required this.title,
    this.detail,
    this.amount,
  });

  final AzTwoTone tone;
  final IconData icon;
  final String eyebrow;
  final String title;
  final String? detail;
  final String? amount;

  @override
  Widget build(BuildContext context) {
    final colors = tone.upper;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: ShapeDecoration(
        color: tone.chipFill,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(36),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: colors.textSecondary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  eyebrow,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.label.copyWith(color: colors.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AzText.title.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (amount != null) ...[
            const SizedBox(height: 2),
            MoneyText(
              amount!,
              style: AzText.money(
                colors.textPrimary,
                size: 15,
                weight: FontWeight.w700,
                tracking: -0.2,
                height: 1.3,
              ),
            ),
          ],
          if (detail != null) ...[
            const SizedBox(height: 2),
            Text(
              detail!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AzText.bodyS.copyWith(color: colors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

// ── LOWER ─────────────────────────────────────────────────────────────────

class _HubBody extends StatelessWidget {
  final List<SusuSummary> rows;
  final AzTwoTone tone;
  final String? myId;
  const _HubBody({required this.rows, required this.tone, required this.myId});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return _EmptyState(tone: tone);

    final pending = rows
        .where((s) => s.status == SusuStatus.configuring)
        .toList();
    final active = rows.where((s) => s.status == SusuStatus.active).toList();
    final frozen = rows
        .where((s) => s.status == SusuStatus.frozenDispute)
        .toList();
    final completed = rows
        .where((s) => s.status == SusuStatus.completed)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (frozen.isNotEmpty)
          _Section(
            title: 'Frozen',
            rows: frozen,
            tone: tone,
            myId: myId,
            danger: true,
          ),
        if (pending.isNotEmpty)
          _Section(title: 'Pending', rows: pending, tone: tone, myId: myId),
        if (active.isNotEmpty)
          _Section(title: 'Active', rows: active, tone: tone, myId: myId),
        if (completed.isNotEmpty)
          _Section(title: 'Completed', rows: completed, tone: tone, myId: myId),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<SusuSummary> rows;
  final AzTwoTone tone;
  final String? myId;
  final bool danger;
  const _Section({
    required this.title,
    required this.rows,
    required this.tone,
    required this.myId,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final travel = AzMotion.of(context).travel;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AzFrameSectionLabel(
            title,
            trailing: '${rows.length}',
            color: danger ? tone.lower.danger : null,
          ),
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _animate(
                _SusuCard(row: rows[i], tone: tone, myId: myId),
                i,
                travel,
              ),
            ),
        ],
      ),
    );
  }

  static Widget _animate(Widget child, int i, bool travel) {
    if (!travel) return child;
    return child
        .animate()
        .fadeIn(delay: (i * 35).ms, duration: 260.ms)
        .slideY(begin: 0.04, end: 0);
  }
}

class _SusuCard extends ConsumerWidget {
  final SusuSummary row;
  final AzTwoTone tone;
  final String? myId;
  const _SusuCard({required this.row, required this.tone, required this.myId});

  /// How far the group is through its rotation: the cycles before the next
  /// pending one, out of the total. Unknown when the server gave no next
  /// cycle for a group that is still running.
  double? get _progress {
    final total = row.totalCycles;
    if (total <= 0) return null;
    if (row.status == SusuStatus.completed) return 1;
    final next = row.nextCycle?.cycleNumber;
    if (row.status != SusuStatus.active || next == null) return null;
    return ((next - 1).clamp(0, total)) / total;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(nativeAmountTextProvider);
    final ink = tone.lowerInk;
    final secondary = tone.lowerSecondaryInk;
    final frozen = row.status == SusuStatus.frozenDispute;
    final next = row.nextCycle;
    final paysMe =
        next != null && myId != null && '${next.payoutUserId}' == myId;
    final progress = _progress;
    final cycleWord = switch (row.status) {
      SusuStatus.completed => '${row.totalCycles} of ${row.totalCycles} cycles',
      SusuStatus.active when next != null =>
        'Cycle ${next.cycleNumber} of ${row.totalCycles}',
      SusuStatus.configuring => 'Waiting for members to verify',
      SusuStatus.frozenDispute => 'Frozen while a dispute is resolved',
      _ => '${row.totalCycles} cycles',
    };
    final dueWord = row.status == SusuStatus.active && next != null
        ? (paysMe
              ? 'Your payout ${_when(next.scheduledRunAt)}'
              : 'Next cycle ${_when(next.scheduledRunAt)}')
        : null;

    return AzFrameCard(
      onTap: () => context.push('/susu/${row.id}'),
      outline: frozen ? tone.lower.danger.withValues(alpha: 0.55) : null,
      semanticLabel: [
        row.name,
        row.status.label,
        cycleWord,
        if (row.myCycleSlot != null) 'slot ${row.myCycleSlot}',
        if (dueWord != null) dueWord,
      ].join(', '),
      padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
      child: Row(
        children: [
          AzProgressRing(
            progress: progress,
            color: frozen ? tone.lower.danger : ink,
            track: tone.lowerTrack,
            size: 54,
            child: Text(
              row.myCycleSlot == null ? '—' : '#${row.myCycleSlot}',
              style: AzText.money(
                ink,
                size: 13,
                weight: FontWeight.w800,
                tracking: -0.2,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.title.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${money(row.contributionUsdc)} · ${row.frequency.label}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.money(
                          secondary,
                          size: 13,
                          weight: FontWeight.w600,
                          tracking: 0,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  dueWord == null ? cycleWord : '$cycleWord · $dueWord',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.bodyS.copyWith(
                    color: frozen ? tone.lower.danger : secondary,
                    fontWeight: paysMe ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(HugeIconsSolid.arrowRight01, size: 18, color: secondary),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final AzTwoTone tone;
  const _EmptyState({required this.tone});

  @override
  Widget build(BuildContext context) {
    return AzFrameCard(
      key: const ValueKey('susu-empty'),
      semanticLabel: 'No Susus yet',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(HugeIconsSolid.userGroup, size: 22, color: tone.lowerInk),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No Susus yet',
                  style: AzText.title.copyWith(
                    color: tone.lowerInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'A Susu is a private rotating savings group. Start one '
                  'from a group chat: tap "Start a Susu" above to see how.',
                  style: AzText.bodyS.copyWith(
                    color: tone.lowerSecondaryInk,
                    height: 1.45,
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

class _ErrorView extends StatelessWidget {
  final AzTwoTone tone;
  const _ErrorView({required this.tone});

  @override
  Widget build(BuildContext context) {
    // A failed read is not "no Susus".
    return AzFrameCard(
      key: const ValueKey('susu-load-failed'),
      child: Row(
        children: [
          Icon(HugeIconsSolid.wifiError01, size: 20, color: tone.lowerInk),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              "Couldn't load your Susus. Pull down to try again.",
              style: AzText.body.copyWith(color: tone.lowerInk),
            ),
          ),
        ],
      ),
    );
  }
}
