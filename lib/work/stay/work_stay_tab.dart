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
// the front desk read that exists, and a pending one is confirmed here
// (stay_confirm.dart); check-in with the ID match, walk-ins and
// moving a room happen on the existing Front desk screen, opened from here.
// A reply is "sent" until the guest's app has shown it.
// =============================================================================

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:azaman/work/eat/service_scene.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_stay/desk_data.dart';
import 'package:azaman/business_stay/waiting_section.dart';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/screens/worker/hotel/my_rooms_screen.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
export 'package:azaman/screens/worker/hotel/front_desk_screen.dart'
    show arrivalRoomLabel;
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/work/stay/stay_confirm.dart';
import 'package:azaman/work/stay/stay_requests_data.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';

enum StayView { requests, arrivals, rooms }

final stayStationProvider = StateProvider.autoDispose.family<StayView?, String>(
  (ref, id) => null,
);

StayView? resolveStayStation(StaffAccess access, StayView? choice) {
  final views = liveStayViewsFor(access);
  return views.contains(choice) ? choice : views.firstOrNull;
}

StayView? stayStation(StaffAccess access, WidgetRef ref) => resolveStayStation(
  access,
  ref.watch(stayStationProvider(access.business.id)),
);

class StayServiceHeader extends ConsumerStatefulWidget {
  const StayServiceHeader({super.key, required this.access});
  final StaffAccess access;
  @override
  ConsumerState<StayServiceHeader> createState() => _StayHeaderState();
}

final _deskDate = StateProvider.autoDispose<DateTime>(
  (ref) => DateUtils.dateOnly(DateTime.now()),
);

class _StayHeaderState extends ConsumerState<StayServiceHeader>
    with WidgetsBindingObserver {
  late final Timer _timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _refresh() {
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final day = DateUtils.dateOnly(DateTime.now());
    if (day != ref.read(_deskDate)) ref.read(_deskDate.notifier).state = day;
    final access = widget.access;
    final station = resolveStayStation(
      access,
      ref.read(stayStationProvider(access.business.id)),
    );
    if (station == null) return;
    if (station == StayView.rooms && access.canKeepRooms) {
      if (!ref.read(myRoomsProvider).isLoading) ref.invalidate(myRoomsProvider);
    } else if (access.canViewFrontDesk &&
        !ref.read(frontDeskDayProvider(day)).isLoading) {
      ref.invalidate(frontDeskDayProvider(day));
      if (access.canRunFrontDesk) {
        ref.invalidate(waitingProvider(access.business.id));
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final station = stayStation(widget.access, ref);
    if (station == null) return const SizedBox.shrink();
    final rooms = station == StayView.rooms;
    String caption = '\u2014';
    if (rooms) {
      final data = ref.watch(myRoomsProvider).asData?.value;
      if (data != null) {
        final count = data.sentBack.isEmpty
            ? '${data.mine.length} assigned'
            : '${data.sentBack.length} returned';
        caption = '$count  /  ${data.open.length} to take';
      }
    } else {
      final day = ref
          .watch(frontDeskDayProvider(ref.watch(_deskDate)))
          .asData
          ?.value;
      if (day != null) {
        caption =
            '${day.arrivals.length} arriving  /  ${day.departures.length} leaving';
      }
    }
    return WorkHeaderArt(
      hotel: true,
      compact: true,
      steady: true,
      title: rooms ? 'My rooms' : 'Front desk',
      caption: caption,
      asset: rooms ? 'room_double_01' : 'facade',
    );
  }
}

List<StayView> liveStayViewsFor(StaffAccess a) => [
  if (a.canViewFrontDesk) StayView.arrivals,
  if (a.canKeepRooms) StayView.rooms,
];

List<StayView> stayViewsFor(StaffAccess a) => [
  if (a.canRunFrontDesk || a.canKeepRooms) StayView.requests,
  if (a.canViewFrontDesk) StayView.arrivals,
];

class WorkStaySection extends ConsumerStatefulWidget {
  const WorkStaySection({
    super.key,
    required this.access,
    required this.tone,
    this.clock,
    required this.demo,
    this.inShell = false,
  });
  final bool demo, inShell;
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
    final views = widget.demo && !widget.inShell
        ? stayViewsFor(widget.access)
        : liveStayViewsFor(widget.access);
    if (widget.inShell && views.isNotEmpty) {
      _view = stayStation(widget.access, ref) ?? views.first;
    }
    if (views.isEmpty) return const SizedBox.shrink();
    if (!views.contains(_view)) _view = views.first;
    final reqs =
        widget.demo && !widget.inShell && views.contains(StayView.requests)
        ? ref.watch(guestRequestsProvider).requests.valueOrNull
        : null;

    Widget seg(StayView v, String label) => Expanded(
      child: GestureDetector(
        key: ValueKey('stay-view-${v.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_view == v) return;
          if (v == StayView.arrivals) {
            ref.invalidate(frontDeskDayProvider(ref.read(_deskDate)));
          } else if (v == StayView.rooms) {
            ref.invalidate(myRoomsProvider);
          }
          if (widget.inShell) {
            ref
                    .read(
                      stayStationProvider(widget.access.business.id).notifier,
                    )
                    .state =
                v;
          } else {
            setState(() => _view = v);
          }
        },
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
                if (views.contains(StayView.requests))
                  seg(StayView.requests, 'Requests ${reqs?.length ?? '—'}'),
                seg(StayView.arrivals, 'Arrivals'),
                if (views.contains(StayView.rooms))
                  seg(StayView.rooms, 'My rooms'),
              ],
            ),
          ),
        if (_view == StayView.rooms)
          RoomAssignments(
            workTone: widget.tone,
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
          _Arrivals(
            canManage: widget.access.canRunFrontDesk,
            businessId: widget.access.business.id,
            tone: widget.tone,
            clock: widget.clock,
          ),
        if (widget.demo &&
            widget.inShell &&
            (widget.access.canRunFrontDesk || widget.access.canKeepRooms))
          ExpansionTile(
            key: const ValueKey('stay-view-requests'),
            title: const Text('Guest requests preview'),
            children: [
              _Requests(
                tone: widget.tone,
                canDecide: widget.access.canRunFrontDesk,
                clock: widget.clock,
              ),
            ],
          ),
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
        child: AzLoadingRows(rows: 3),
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
  const _Arrivals({
    required this.businessId,
    required this.tone,
    required this.canManage,
    this.clock,
  });
  final bool canManage;
  final String businessId;
  final WorkTone tone;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final day = clock == null
        ? ref.watch(_deskDate)
        : DateUtils.dateOnly(clock!());
    final data = ref.watch(frontDeskDayProvider(day));

    void reload() {
      if (context.mounted) ref.invalidate(frontDeskDayProvider(day));
    }

    Future<void> desk() async {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => FrontDeskScreen(today: day)),
      );
      reload();
    }

    const deskKey = ValueKey('arrivals-open-desk');
    Widget openDesk() => WorkButton(
      key: deskKey,
      label: 'Open front desk',
      tone: tone,
      onTap: desk,
    );
    if (data.hasError) {
      return Column(
        children: [
          const WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.wifiDisconnected01,
            text: 'Could not update the desk. Pull down to try again.',
          ),
          if (canManage) openDesk(),
        ],
      );
    }
    if (!data.hasValue) return const AzLoadingRows(rows: 3);
    final board = data.requireValue;
    // A request that waits is said once, on top, not again as an arrival.
    final waits = {
      if (canManage)
        for (final r
            in ref.watch(waitingProvider(businessId)).asData?.value ??
                const <StayRequest>[])
          r.id,
    };
    final arrivals = [
      for (final s in board.arrivals)
        if (!waits.contains(s.id)) s,
    ];
    final late = [
      for (final s in board.inHouse)
        if (s.late) s,
    ];
    final lateIds = {for (final s in late) s.id};
    final leavingToday = [
      for (final s in board.departures)
        if (!lateIds.contains(s.id)) s,
    ];
    final first = arrivals.firstOrNull;
    bool ready(FrontDeskStay s) =>
        s.status == 'CONFIRMED' && s.room?.status == 'AVAILABLE';
    String state(FrontDeskStay s) => s.status != 'CONFIRMED'
        ? 'Awaiting confirmation'
        : s.room == null
        ? 'Unassigned'
        : arrivalRoomLabel(s.room?.status);
    String facts(FrontDeskStay s) {
      final when = s.when;
      final guests = s.partySize;
      return [
        if (guests != null) '$guests guest${guests == 1 ? '' : 's'}',
        if (when != null)
          when.forDay ? '${when.from} to ${when.until}' : when.length,
      ].join('  /  ');
    }

    final ink = colors.isDark
        ? const Color(0xff72ded4)
        : const Color(0xff08655e);
    Widget label(
      String title,
      double size, {
      Color? color,
      FontWeight weight = FontWeight.w700,
    }) => Text(
      title,
      style: TextStyle(
        fontSize: size,
        color: color ?? colors.textPrimary,
        fontWeight: weight,
        letterSpacing: size > 24 ? -1 : 0,
      ),
    );
    Widget heading(String title) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 6),
      child: label(title, 20),
    );
    Widget row(FrontDeskStay s, {bool leaving = false}) => ListTile(
      key: ValueKey(leaving ? 'departure-${s.id}' : 'arrival-${s.id}'),
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 60,
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: ink.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(16),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: label(s.room?.number ?? '\u2014', 18),
        ),
      ),
      title: label(s.guest, 16),
      subtitle: Wrap(
        spacing: 8,
        runSpacing: 3,
        children: [
          label(
            s.late
                ? s.when?.until == null
                      ? 'Should have left by now'
                      : 'Should have left at ${s.when!.until}'
                : leaving
                ? 'Check-out due today'
                : state(s),
            13,
            color: !leaving && ready(s) ? ink : colors.textSecondary,
            weight: FontWeight.w600,
          ),
          if (!leaving && facts(s).isNotEmpty)
            label(
              facts(s),
              13,
              color: colors.textSecondary,
              weight: FontWeight.w500,
            ),
        ],
      ),
      trailing: canManage
          ? Icon(HugeIconsStroke.arrowRight01, color: ink)
          : null,
      onTap: !canManage
          ? null
          : !leaving && ready(s)
          ? () => openStayCheckIn(context, s, reload, accent: tone.seed)
          : !leaving && stayNeedsConfirming(s)
          ? () => openStayConfirm(context, s, reload, tone: tone)
          : desk,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canManage)
          WaitingSection(
            businessId: businessId,
            tone: AzTwoTone.of(ref.watch(themeProvider)),
            onAnswered: reload,
          ),
        if (waits.isNotEmpty) const SizedBox(height: 14),
        if (late.isNotEmpty) heading('Late to leave'),
        for (final s in late) row(s, leaving: true),
        if (first == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: label('No arrivals left today', 17),
          )
        else if (!canManage)
          row(first)
        else
          Container(
            key: ValueKey('arrival-${first.id}'),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.card,
              borderRadius: BorderRadius.circular(26),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    label('ROOM', 12, color: colors.textSecondary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Icon(HugeIconsStroke.key01, size: 19, color: ink),
                          const SizedBox(width: 6),
                          Flexible(
                            child: label(
                              state(first),
                              14,
                              color: ready(first)
                                  ? ink
                                  : colors.isDark
                                  ? const Color(0xffffcb88)
                                  : const Color(0xff90491c),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 100),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: label(
                          first.room?.number ?? '\u2014',
                          41,
                          weight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          label(first.guest, 17),
                          if (facts(first).isNotEmpty)
                            label(
                              facts(first),
                              14,
                              color: colors.textSecondary,
                              weight: FontWeight.w500,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                label(
                  ready(first)
                      ? 'Room available for check-in.'
                      : first.status != 'CONFIRMED'
                      ? 'Confirm this booking before check-in.'
                      : first.room == null
                      ? 'No room assigned yet.'
                      : 'Check-in opens when the room is ready.',
                  14,
                  color: colors.textSecondary,
                  weight: FontWeight.w500,
                ),
                const SizedBox(height: 16),
                if (ready(first))
                  WorkButton(
                    key: ValueKey('arrival-checkin-${first.id}'),
                    label: 'Check in',
                    tone: tone,
                    onTap: () => openStayCheckIn(
                      context,
                      first,
                      reload,
                      accent: tone.seed,
                    ),
                  )
                else if (stayNeedsConfirming(first))
                  WorkButton(
                    key: ValueKey('arrival-confirm-${first.id}'),
                    label: 'Confirm booking',
                    tone: tone,
                    onTap: () =>
                        openStayConfirm(context, first, reload, tone: tone),
                  )
                else
                  openDesk(),
              ],
            ),
          ),
        if (canManage &&
            (first == null || ready(first) || stayNeedsConfirming(first)))
          TextButton(
            key: deskKey,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: ink,
            ),
            onPressed: desk,
            child: const Text('Open front desk'),
          ),
        if (arrivals.length > 1) heading('Also arriving'),
        for (final s in arrivals.skip(1)) row(s),
        if (leavingToday.isNotEmpty) heading('Leaving today'),
        for (final s in leavingToday) row(s, leaving: true),
      ],
    );
  }
}
