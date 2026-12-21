// lib/work/stay/work_stay_tab.dart
// =============================================================================
// FRONT DESK (Work mode, Stay): guest requests and today's arrivals. Approved
// mock: 03-stay.png, screens 1 to 4.
//
// Benchmarks: Airbnb host inbox and Booking.com Pulse (urgency ordering),
// Toast Go "take it" claim, Mews and Cloudbeds mobile arrivals with room
// readiness, Booking.com approve or decline with the cost shown.
//
// Requests use a PROPOSED contract (see stay_requests_data.dart). Arrivals use
// the front desk read that exists; check-in with the ID match, walk-ins and
// moving a room happen on the existing Front desk screen, opened from here.
// A reply is "sent" until the guest's app has shown it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/screens/worker/hotel/my_rooms_screen.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/work/stay/stay_requests_data.dart';
import 'package:azaman/work/work_ui.dart';

enum StayView { requests, arrivals, rooms }

List<StayView> liveStayViewsFor(StaffAccess a) => [
  if (a.canRunFrontDesk) StayView.arrivals,
  if (a.canKeepRooms) StayView.rooms,
];

List<StayView> stayViewsFor(StaffAccess a) => [
  if (a.canRunFrontDesk || a.canKeepRooms) StayView.requests,
  if (a.canRunFrontDesk) StayView.arrivals,
];

class WorkStaySection extends ConsumerStatefulWidget {
  const WorkStaySection({
    super.key,
    required this.access,
    required this.tone,
    this.clock,
    required this.demo,
  });
  final bool demo;
  final StaffAccess access;
  final WorkTone tone;
  final DateTime Function()? clock;

  @override
  ConsumerState<WorkStaySection> createState() => _WorkStaySectionState();
}

class _WorkStaySectionState extends ConsumerState<WorkStaySection> {
  StayView _view = StayView.requests;

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final views = widget.demo
        ? stayViewsFor(widget.access)
        : liveStayViewsFor(widget.access);
    if (views.isEmpty) return const SizedBox.shrink();
    if (!views.contains(_view)) _view = views.first;
    final reqs = widget.demo
        ? ref.watch(guestRequestsProvider).requests.valueOrNull
        : null;

    Widget seg(StayView v, String label) => Expanded(
      child: GestureDetector(
        key: ValueKey('stay-view-${v.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _view = v),
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _view == v ? widget.tone.seed : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: _view == v ? Colors.white : colors.textSecondary,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (views.length > 1)
          Container(
            padding: const EdgeInsets.all(4),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              children: [
                if (widget.demo)
                  seg(StayView.requests, 'Requests ${reqs?.length ?? '—'}'),
                seg(StayView.arrivals, 'Arrivals'),
                if (!widget.demo) seg(StayView.rooms, 'My rooms'),
              ],
            ),
          ),
        if (_view == StayView.rooms)
          RoomAssignments(
            rooms: ref.watch(myRoomsProvider),
            tone: AzTwoTone.of(ref.watch(themeProvider)),
          )
        else if (_view == StayView.requests)
          _Requests(
            tone: widget.tone,
            canDecide: widget.access.canRunFrontDesk,
            clock: widget.clock,
          )
        else
          _Arrivals(tone: widget.tone, clock: widget.clock),
      ],
    );
  }
}

// ── Requests ────────────────────────────────────────────────────────────────

IconData _kindIcon(String kind) => switch (kind) {
  'HOUSEKEEPING' => HugeIconsStroke.bathtub01,
  'MAINTENANCE' => HugeIconsStroke.wrench01,
  'LATE_CHECKOUT' => HugeIconsStroke.clock01,
  'FOOD' => HugeIconsStroke.restaurant01,
  _ => HugeIconsStroke.notification01,
};

({String text, Color bg, Color fg}) _pill(GuestRequest r) {
  if (r.urgent && r.isNew) {
    return (
      text: 'Urgent',
      bg: const Color(0xFFFBE3E0),
      fg: const Color(0xFFB03A2E),
    );
  }
  return switch (r.status) {
    'NEW' => (
      text: 'New',
      bg: const Color(0xFFFFF3D6),
      fg: const Color(0xFF8A5A00),
    ),
    'NEEDS_APPROVAL' => (
      text: 'Needs approval',
      bg: const Color(0xFFD9F0EA),
      fg: const Color(0xFF0E6B5C),
    ),
    'IN_PROGRESS' => (
      text: r.mine ? 'Yours' : 'In progress',
      bg: const Color(0xFFE5F5EC),
      fg: const Color(0xFF1A7A48),
    ),
    'ENGINEER_TOLD' => (
      text: 'Engineer told',
      bg: const Color(0xFFE5F5EC),
      fg: const Color(0xFF1A7A48),
    ),
    'APPROVED' => (
      text: 'Approved',
      bg: const Color(0xFFE5F5EC),
      fg: const Color(0xFF1A7A48),
    ),
    'DECLINED' => (
      text: 'Declined',
      bg: const Color(0xFFEAEFF7),
      fg: const Color(0xFF3B4B66),
    ),
    _ => (
      text: r.status,
      bg: const Color(0xFFEAEFF7),
      fg: const Color(0xFF3B4B66),
    ),
  };
}

String _ago(int? m) {
  if (m == null) return 'asked —';
  if (m < 1) return 'asked just now';
  if (m < 60) return 'asked $m min ago';
  final h = m ~/ 60;
  return 'asked $h h ago';
}

class _Requests extends ConsumerStatefulWidget {
  const _Requests({required this.tone, required this.canDecide, this.clock});
  final WorkTone tone;
  final bool canDecide;
  final DateTime Function()? clock;

  @override
  ConsumerState<_Requests> createState() => _RequestsState();
}

class _RequestsState extends ConsumerState<_Requests> {
  Future<void> _open(GuestRequest r) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DecisionSheet(
        requestId: r.id,
        tone: widget.tone,
        clock: widget.clock,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final st = ref.watch(guestRequestsProvider);
    final n = ref.read(guestRequestsProvider.notifier);
    final now = (widget.clock ?? DateTime.now)();
    final list = st.requests.valueOrNull;

    if (st.requests.isLoading && list == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (list == null) {
      return WorkNote(
        kind: WorkNoteKind.warning,
        icon: HugeIconsStroke.wifiDisconnected01,
        text: st.requests.hasError
            ? stayErrorText(st.requests.error!)
            : 'Requests could not be read.',
      );
    }
    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: Text(
            'No open guest requests',
            style: TextStyle(color: colors.textSecondary),
          ),
        ),
      );
    }

    return Column(
      children: [
        for (final r in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _RequestCard(
              key: ValueKey('request-${r.id}'),
              r: r,
              now: now,
              tone: widget.tone,
              busy: st.busy.contains(r.id),
              problem: st.problems[r.id],
              canDecide: widget.canDecide,
              onTake: () => n.take(r),
              onEscalate: () => n.escalate(r),
              onDone: () => n.done(r),
              onReview: () => _open(r),
            ),
          ),
      ],
    );
  }
}

class _RequestCard extends ConsumerWidget {
  const _RequestCard({
    super.key,
    required this.r,
    required this.now,
    required this.tone,
    required this.busy,
    required this.problem,
    required this.canDecide,
    required this.onTake,
    required this.onEscalate,
    required this.onDone,
    required this.onReview,
  });
  final GuestRequest r;
  final DateTime now;
  final WorkTone tone;
  final bool busy, canDecide;
  final String? problem;
  final VoidCallback onTake, onEscalate, onDone, onReview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final pill = _pill(r);
    final who = r.takenBy != null && !r.mine ? ' · ${r.takenBy} has it' : '';
    final sub = '${r.room} · ${_ago(r.minutesAgo(now))}$who';

    Widget? actions;
    if (busy) {
      actions = Text(
        'Waiting for the front desk to confirm.',
        key: ValueKey('request-busy-${r.id}'),
        style: TextStyle(color: colors.textSecondary, fontSize: 13),
      );
    } else if (r.needsApproval) {
      actions = canDecide
          ? WorkButton(
              key: ValueKey('request-review-${r.id}'),
              label: 'Review',
              tone: tone,
              onTap: onReview,
            )
          : Text(
              'A front desk role approves this.',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            );
    } else if (r.isNew) {
      actions = Row(
        children: [
          Expanded(
            child: WorkButton(
              key: ValueKey('request-take-${r.id}'),
              label: 'Take it',
              tone: tone,
              onTap: onTake,
            ),
          ),
          if (r.kind == 'MAINTENANCE') ...[
            const SizedBox(width: 10),
            Expanded(
              child: WorkButton(
                key: ValueKey('request-engineer-${r.id}'),
                label: 'Tell engineer',
                kind: WorkButtonKind.quiet,
                onTap: onEscalate,
              ),
            ),
          ],
        ],
      );
    } else if (r.mine &&
        (r.status == 'IN_PROGRESS' || r.status == 'ENGINEER_TOLD')) {
      actions = WorkButton(
        key: ValueKey('request-done-${r.id}'),
        label: 'Mark done',
        tone: tone,
        onTap: onDone,
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: ShapeDecoration(
                  color: tone.seed.withValues(alpha: 0.14),
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: Icon(_kindIcon(r.kind), color: tone.seed, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.title,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                      ),
                    ),
                    Text(
                      sub,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                key: ValueKey('request-pill-${r.id}'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: pill.bg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  pill.text,
                  style: TextStyle(
                    color: pill.fg,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          if (r.decided) ...[const SizedBox(height: 10), _SeenNote(r: r)],
          if (problem != null) ...[
            const SizedBox(height: 8),
            Text(
              problem!,
              key: ValueKey('request-problem-${r.id}'),
              style: const TextStyle(
                color: Color(0xFFC0392B),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (actions != null) ...[const SizedBox(height: 12), actions],
        ],
      ),
    );
  }
}

class _SeenNote extends StatelessWidget {
  const _SeenNote({required this.r});
  final GuestRequest r;
  @override
  Widget build(BuildContext context) {
    final seen = r.guestSeenAt != null;
    return WorkNote(
      key: ValueKey(seen ? 'seen-${r.id}' : 'unseen-${r.id}'),
      kind: seen ? WorkNoteKind.confirmed : WorkNoteKind.pending,
      icon: seen ? HugeIconsStroke.checkmarkCircle02 : HugeIconsStroke.clock01,
      text: seen
          ? 'The guest has seen the reply.'
          : 'Reply sent. Guest has not seen it yet.',
    );
  }
}

class _DecisionSheet extends ConsumerWidget {
  const _DecisionSheet({
    required this.requestId,
    required this.tone,
    this.clock,
  });
  final String requestId;
  final WorkTone tone;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final st = ref.watch(guestRequestsProvider);
    final n = ref.read(guestRequestsProvider.notifier);
    final r = st.requests.valueOrNull
        ?.where((x) => x.id == requestId)
        .firstOrNull;
    if (r == null) {
      return const SizedBox.shrink();
    }
    final busy = st.busy.contains(r.id);
    final cost = r.extraCost == null ? '—' : 'GH₵ ${r.extraCost}';

    Widget row(String k, String v, {Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(k, style: TextStyle(color: colors.textSecondary)),
          ),
          Text(
            v,
            key: key,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Request from the guest app',
            style: TextStyle(color: colors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            r.title,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: colors.border),
            ),
            child: Text(
              '${r.guest ?? 'Guest'} · ${r.room}\n${r.detail ?? ''}'.trim(),
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 10),
          row('Extra cost', cost, key: const ValueKey('decision-cost')),
          Divider(color: colors.border, height: 1),
          row('Room needed by', '—'),
          Divider(color: colors.border, height: 1),
          row(
            'Next arrival',
            r.nextArrival ?? '—',
            key: const ValueKey('decision-next'),
          ),
          const SizedBox(height: 12),
          if (r.decided)
            _SeenNote(r: r)
          else
            Row(
              children: [
                Expanded(
                  child: WorkButton(
                    key: const ValueKey('decision-decline'),
                    label: 'Decline',
                    kind: WorkButtonKind.quiet,
                    onTap: busy ? null : () => n.decide(r, false),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: WorkButton(
                    key: const ValueKey('decision-approve'),
                    label: busy ? 'Waiting…' : 'Approve',
                    tone: tone,
                    onTap: busy ? null : () => n.decide(r, true),
                  ),
                ),
              ],
            ),
          if (st.problems[r.id] != null) ...[
            const SizedBox(height: 10),
            Text(
              st.problems[r.id]!,
              key: const ValueKey('decision-problem'),
              style: const TextStyle(
                color: Color(0xFFC0392B),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Approving needs the front-desk right. Housekeeping is told after the server records it.',
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 12.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Arrivals ────────────────────────────────────────────────────────────────

class _Arrivals extends ConsumerWidget {
  const _Arrivals({required this.tone, this.clock});
  final WorkTone tone;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final now = (clock ?? DateTime.now)();
    final day = DateTime(now.year, now.month, now.day);
    final data = ref.watch(frontDeskDayProvider(day));

    Widget body;
    if (data.isLoading && !data.hasValue) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (data.hasError && !data.hasValue) {
      body = const WorkNote(
        kind: WorkNoteKind.warning,
        icon: HugeIconsStroke.wifiDisconnected01,
        text: 'Arrivals could not be read. Nothing is shown as checked in.',
      );
    } else {
      final arrivals = data.value!.arrivals;
      body = arrivals.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No arrivals left today',
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
            )
          : Column(
              children: [
                for (final s in arrivals)
                  _ArrivalRow(
                    key: ValueKey('arrival-${s.id}'),
                    stay: s,
                    tone: tone,
                  ),
              ],
            );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        body,
        const SizedBox(height: 4),
        WorkButton(
          key: const ValueKey('arrivals-open-desk'),
          label: 'Check in, walk-in and move room',
          tone: tone,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const FrontDeskScreen()),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Check-in matches the guest’s ID on the front desk screen. The room shows Occupied only after the server confirms.',
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 12.5,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

String _initials(String name) {
  final p = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((x) => x.isNotEmpty)
      .toList();
  if (p.isEmpty) return '?';
  return (p.first[0] + (p.length > 1 ? p.last[0] : '')).toUpperCase();
}

String arrivalRoomLabel(String? status) => switch (status) {
  'AVAILABLE' => 'Ready',
  'OCCUPIED' => 'Occupied',
  'DIRTY' => 'Needs cleaning',
  'CLEANING' => 'Cleaning',
  'MAINTENANCE' => 'Maintenance',
  'RESERVED' => 'Reserved',
  _ => '\u2014',
};

class _ArrivalRow extends ConsumerWidget {
  const _ArrivalRow({super.key, required this.stay, required this.tone});
  final FrontDeskStay stay;
  final WorkTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final s = stay;
    final nights = (s.start != null && s.end != null)
        ? s.end!.difference(s.start!).inDays
        : null;
    final room = s.room;
    final String pill;
    final Color bg, fg;
    if (room == null) {
      pill = 'Unassigned';
      bg = const Color(0xFFD9F0EA);
      fg = const Color(0xFF0E6B5C);
    } else if (room.status == 'AVAILABLE') {
      pill = arrivalRoomLabel(room.status);
      bg = const Color(0xFFE5F5EC);
      fg = const Color(0xFF1A7A48);
    } else {
      pill = arrivalRoomLabel(room.status);
      bg = const Color(0xFFFFF3D6);
      fg = const Color(0xFF8A5A00);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: tone.seed.withValues(alpha: 0.16),
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              child: Text(
                _initials(s.guest),
                style: TextStyle(color: tone.seed, fontWeight: FontWeight.w900),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.guest,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    '${nights == null ? '—' : '$nights night${nights == 1 ? '' : 's'}'} · ${s.roomLabel == 'No room yet' ? 'Room —' : s.roomLabel}',
                    style: TextStyle(color: colors.textSecondary, fontSize: 13),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                pill,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
