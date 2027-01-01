// =============================================================================
// MY ROOMS — a housekeeper's day on the phone, in the work hub.
//
//   • Sent back: my cleans that failed their inspection, first, with what the
//     inspector wrote. Done again the same way as any task.
//   • Yours: the tasks given to me or that I took, most urgent first. Start
//     one, then mark it done with a note and an "after" photo if I want.
//     A guest's request keeps the guest's words; my note is added to them.
//   • Nobody has these yet: take one and it is mine, started. If someone
//     else took it a moment before, I am told.
//   • Done today.
//   • Any room: "Problem" reports what is wrong, with a photo, as a repair
//     task on the same board.
//   • "Tell us what you finished": typed words open the same finish sheet for
//     one of my started tasks (room_finish_request.dart).
//   • Inside Work mode ([RoomAssignments.workTone]) the same tasks lead with
//     one big room: sent back first, then a guest's urgent request, then the
//     rest of mine, then the ones to take. Everything else is a compact row.
//
// services/hotel_staff_service.dart; the server is services/hotelStaffService.
// =============================================================================

import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/work/duty_handovers.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/hotel/hotel_work_pieces.dart';
import 'package:azaman/screens/worker/hotel/room_finish_request.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:azaman/widgets/az_loading.dart';

class MyRoomsScreen extends ConsumerWidget {
  const MyRoomsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms = ref.watch(myRoomsProvider);
    // Not the last workplace's figures while another one's rooms load.
    final data = rooms.asData?.value;
    return AzTwoToneFrame(
      title: 'My rooms',
      titleKey: const ValueKey('my-rooms-title'),
      scrollKey: const ValueKey('my-rooms-scroll'),
      onRefresh: () async => ref.refresh(myRoomsProvider.future),
      upper: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
        child: Text(
          data == null ? 'Your rooms for today.' : _summary(data),
          key: const ValueKey('my-rooms-summary'),
          style: AzText.bodyL.copyWith(color: tone.upper.textSecondary),
        ),
      ),
      lower: (context, tone) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        child: RoomAssignments(rooms: rooms, tone: tone),
      ),
    );
  }

  static String _summary(MyRooms d) {
    final sentBack = d.sentBack.length;
    final parts = <String>[
      if (sentBack > 0) '$sentBack sent back',
      '${d.assigned.length} for you',
      if (d.open.isNotEmpty) '${d.open.length} to take',
      if (d.doneToday.isNotEmpty) '${d.doneToday.length} done today',
    ];
    return parts.join(' · ');
  }
}

class RoomAssignments extends ConsumerWidget {
  const RoomAssignments({
    super.key,
    required this.rooms,
    required this.tone,
    this.workTone,
  });
  final AsyncValue<MyRooms> rooms;
  final AzTwoTone tone;

  /// Set inside Work mode: the lower body in Work's own layout and colours.
  /// The Work header above it carries the title and the summary.
  final WorkTone? workTone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final work = workTone;
    final hotel = ref.watch(hotelStaffServiceProvider).workplaceId;
    final access = hotel == null ? null : ref.watch(staffAccessProvider);
    final staff = access?.asData?.value;
    // Owners can review unresolved duties even without an employee record.
    // Never borrow rights from a different workplace.
    final hands = hotel != null && access?.asData != null && staff == null
        ? ref.watch(handsProvider(hotel))
        : null;
    final mayTransfer =
        hotel != null &&
        hotel.isNotEmpty &&
        access?.isLoading == false &&
        ((staff != null && staff.business.id == hotel && staff.canKeepRooms) ||
            (hands?.isLoading == false &&
                hands?.asData?.value.isOwner == true)) &&
        rooms.asData != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Outside the list's own states, so a reload never closes the way
        // from the question to the finish sheet.
        if (rooms.valueOrNull?.mine.isNotEmpty ?? false)
          RoomFinishEntry(
            ink: work == null
                ? tone.lower.textPrimary
                : _workInk(work, ref.watch(themeProvider).colors.isDark),
            accent: work?.seed,
            onTask: (context, ref, task) =>
                _finishTask(context, ref, task, work),
          ),
        // Someone with no tasks yet may still be receiving a room.
        if (mayTransfer)
          DutyHandovers(
            key: ValueKey(('ROOM', hotel)),
            businessId: hotel,
            kind: 'ROOM',
            onChanged: () {
              if (!context.mounted ||
                  ref.read(hotelStaffServiceProvider).workplaceId != hotel) {
                return;
              }
              ref.invalidate(myRoomsProvider);
              ref.invalidate(frontDeskDayProvider);
            },
          ),
        if (work == null)
          _standalone()
        else
          _WorkRooms(rooms: rooms, tone: tone, work: work),
      ],
    );
  }

  /// Keyed by task, so a card's progress never moves to the next task when the
  /// list is read again.
  Widget _card(HousekeepingTask t) =>
      _TaskCard(key: ValueKey('room-task-${t.id}'), task: t, tone: tone);

  Widget _standalone() => rooms.when(
    loading: () => const Padding(
      padding: EdgeInsets.all(AzSpace.xxl),
      child: AzLoadingRows(rows: 3),
    ),
    error: (e, _) => StaffEmpty(
      tone: tone,
      text: staffSaid(e, 'Your rooms did not load. Pull to try again.'),
    ),
    data: (d) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (d.sentBack.isNotEmpty) ...[
          StaffHeading(
            title: 'Sent back to you',
            tone: tone,
            count: d.sentBack.length,
          ),
          for (final t in d.sentBack) _card(t),
        ],
        StaffHeading(title: 'Yours', tone: tone, count: d.assigned.length),
        if (d.assigned.isEmpty)
          StaffEmpty(
            tone: tone,
            text: d.sentBack.isEmpty
                ? 'Nothing given to you right now.'
                : 'Nothing else given to you right now.',
          ),
        for (final t in d.assigned) _card(t),
        StaffHeading(
          title: 'Nobody has these yet',
          tone: tone,
          count: d.open.length,
        ),
        if (d.open.isEmpty)
          StaffEmpty(tone: tone, text: 'Every task has someone.'),
        for (final t in d.open) _card(t),
        if (d.doneToday.isNotEmpty) ...[
          StaffHeading(
            title: 'Done today',
            tone: tone,
            count: d.doneToday.length,
          ),
          for (final t in d.doneToday) _card(t),
        ],
      ],
    ),
  );
}

/// The accent for words and icons on Work's lower panel: the business's Work
/// colour, moved light or dark enough to read there.
Color _workInk(WorkTone work, bool dark) =>
    HSLColor.fromColor(work.seed).withLightness(dark ? 0.74 : 0.24).toColor();

/// Something that needs attention: sent back, or urgent.
Color _attentionInk(bool dark) =>
    dark ? const Color(0xFFFFCB88) : const Color(0xFF90491C);

/// My rooms inside Work mode: one big room to do next, then compact rows.
class _WorkRooms extends ConsumerWidget {
  const _WorkRooms({
    required this.rooms,
    required this.tone,
    required this.work,
  });
  final AsyncValue<MyRooms> rooms;
  final AzTwoTone tone;
  final WorkTone work;

  static bool _urgentGuest(HousekeepingTask t) => t.urgent && t.forGuest;

  /// A guest's urgent tasks first; the server's order is kept otherwise.
  static List<HousekeepingTask> _ranked(List<HousekeepingTask> tasks) => [
    ...tasks.where(_urgentGuest),
    ...tasks.where((t) => !_urgentGuest(t)),
  ];

  /// The room to do next: sent back, then a guest's urgent request (mine
  /// before one nobody has), then the rest of mine, then the ones to take.
  static HousekeepingTask? _leadOf(MyRooms d) =>
      _ranked(d.sentBack).firstOrNull ??
      [...d.assigned, ...d.open].where(_urgentGuest).firstOrNull ??
      d.assigned.firstOrNull ??
      d.open.firstOrNull;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;

    Widget quiet(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AzSpace.sm),
      child: Text(
        text,
        style: AzText.bodyL.copyWith(color: colors.textSecondary),
      ),
    );

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: AzSpace.xl, bottom: AzSpace.xs),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: AzText.titleL.copyWith(color: colors.textPrimary),
        ),
      ),
    );

    return rooms.when(
      loading: () => Padding(
        padding: const EdgeInsets.all(AzSpace.xxl),
        child: AzLoadingRows(rows: 3, ink: _workInk(work, colors.isDark)),
      ),
      error: (e, _) =>
          quiet(staffSaid(e, 'Your rooms did not load. Pull to try again.')),
      data: (d) {
        final lead = _leadOf(d);
        List<HousekeepingTask> rest(List<HousekeepingTask> tasks) =>
            _ranked(tasks).where((t) => t.id != lead?.id).toList();
        final sentBack = rest(d.sentBack);
        final assigned = rest(d.assigned);
        final open = rest(d.open);

        List<Widget> rows(List<HousekeepingTask> tasks) => [
          for (final (i, t) in tasks.indexed)
            _TaskCard(
              key: ValueKey('work-task-${t.id}'),
              task: t,
              tone: tone,
              work: work,
              divided: i > 0,
            ),
        ];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (d.mine.isEmpty) quiet('Nothing given to you right now.'),
            if (lead != null)
              _TaskCard(
                key: ValueKey('work-task-${lead.id}'),
                task: lead,
                tone: tone,
                work: work,
                lead: true,
              ),
            if (sentBack.isNotEmpty) ...[
              heading('Also sent back'),
              ...rows(sentBack),
            ],
            if (assigned.isNotEmpty) ...[heading('Yours'), ...rows(assigned)],
            if (open.isNotEmpty || d.open.isEmpty) heading('To take'),
            ...rows(open),
            if (d.open.isEmpty) quiet('Every task has someone.'),
            if (d.doneToday.isNotEmpty) ...[
              heading('Done today'),
              ...rows(d.doneToday),
            ],
          ],
        );
      },
    );
  }
}

/// Opens the finish sheet for [task]. Only its "Mark done" finishes anything.
Future<void> _finishTask(
  BuildContext context,
  WidgetRef ref,
  HousekeepingTask task,
  WorkTone? work,
) async {
  final job = RoomJob.of(context, may: (a) => a.canKeepRooms);
  final finished = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    shape: const ContinuousRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
    ),
    builder: (ctx) =>
        stayActionSheet(ctx, work?.seed, _DoneSheet(task: task, job: job)),
  );
  // The sheet has already asked for the lists again.
  if (finished == true && context.mounted && job.changed == null) {
    showStaffNote(
      context,
      'Done. Room ${task.room?.number ?? ''} is off your list.',
      aboveWorkNav: work != null,
    );
  }
}

// The short acknowledgement can omit the room. If it includes one it must
// match the room the worker saw, even when the list was reordered.
bool _confirmedTask(
  HousekeepingTask expected,
  HousekeepingTask saved,
  String status,
) =>
    expected.id.isNotEmpty &&
    saved.id == expected.id &&
    saved.mine &&
    saved.status == status &&
    (saved.room == null || saved.room?.id == expected.room?.id);

class _TaskCard extends ConsumerStatefulWidget {
  const _TaskCard({
    super.key,
    required this.task,
    required this.tone,
    this.work,
    this.lead = false,
    this.divided = false,
  });
  final HousekeepingTask task;
  final AzTwoTone tone;

  /// Set inside Work mode; [lead] is then the big first room and the others
  /// are compact rows, [divided] from the row above.
  final WorkTone? work;
  final bool lead;
  final bool divided;

  @override
  ConsumerState<_TaskCard> createState() => _TaskCardState();
}

class _TaskCardState extends ConsumerState<_TaskCard> {
  bool _busy = false;

  Future<void> _take() async {
    if (_busy) return;
    final task = widget.task;
    final job = RoomJob.of(context, may: (a) => a.canKeepRooms);
    setState(() => _busy = true);
    try {
      final saved = await job.service.take(task.id);
      if (mounted && job.changed == null) {
        if (!_confirmedTask(task, saved, 'IN_PROGRESS')) {
          showStaffNote(
            context,
            'Assignment could not be confirmed. Check your room list.',
            aboveWorkNav: widget.work != null,
          );
          return;
        }
        showStaffNote(
          context,
          'Room ${task.room?.number ?? ''} is yours.',
          aboveWorkNav: widget.work != null,
        );
      }
    } catch (e) {
      if (mounted && job.changed == null) {
        showStaffNote(
          context,
          staffSaid(e, 'It did not go through.'),
          aboveWorkNav: widget.work != null,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        job.reload();
      }
    }
  }

  Future<void> _done() => _finishTask(context, ref, widget.task, widget.work);

  Future<void> _problem() async {
    final room = widget.task.room;
    if (room == null) return;
    if (await showRoomProblemSheet(context, room) && mounted) {
      ref.invalidate(myRoomsProvider);
    }
  }

  bool get _finished =>
      !(widget.task.status == 'PENDING' || widget.task.status == 'IN_PROGRESS');

  /// How a finished task ended.
  String get _outcome {
    final t = widget.task;
    return switch (t.status) {
      'FAILED' =>
        t.inspectionReason == null
            ? 'Did not pass inspection'
            : 'Did not pass inspection: ${t.inspectionReason}',
      'INSPECTED' => 'Checked and passed',
      _ => 'Done',
    };
  }

  // ── Work mode ──────────────────────────────────────────────────────────────

  static const _cleans = {
    'CHECKOUT_CLEAN',
    'DAILY_REFRESH',
    'DEEP_CLEAN',
    'GUEST_HOUSEKEEPING',
  };

  /// The one next step for a task: its key, its words and what it does.
  /// [long] is the big button's wording.
  ({Key key, String label, VoidCallback run}) _step({required bool long}) {
    final t = widget.task;
    final noun = _cleans.contains(t.taskType) ? 'clean' : 'task';
    if (!t.mine) {
      return (
        key: ValueKey('task-take-${t.id}'),
        label: long ? 'Take this room' : 'Take',
        run: _take,
      );
    }
    if (t.underWay) {
      return (
        key: ValueKey('task-done-${t.id}'),
        label: long ? 'Finish $noun' : 'Finish',
        run: _done,
      );
    }
    return (
      key: ValueKey('task-start-${t.id}'),
      label: long ? 'Start $noun' : 'Start',
      run: _take,
    );
  }

  /// A guest asked for it, or a guest is staying in the room.
  String? get _guestWord {
    final t = widget.task;
    if (!t.forGuest) return null;
    return t.taskType.startsWith('GUEST_') ? 'Guest request' : 'Guest';
  }

  /// The room type as words: "DELUXE_SUITE" reads "Deluxe suite".
  String? get _roomType {
    final raw = widget.task.room?.roomType;
    if (raw == null || raw != raw.toUpperCase()) return raw;
    final words = raw.replaceAll('_', ' ').toLowerCase();
    return '${words[0].toUpperCase()}${words.substring(1)}';
  }

  Widget _workLead(WorkTone work) {
    final t = widget.task;
    final colors = ref.watch(themeProvider).colors;
    final attention = t.needsRework || t.urgent;
    final badgeInk = attention
        ? _attentionInk(colors.isDark)
        : _workInk(work, colors.isDark);
    final badge = t.needsRework
        ? 'Sent back'
        : t.urgent
        ? 'Urgent'
        : !t.mine
        ? 'To take'
        : t.underWay
        ? 'In progress'
        : 'To start';
    final facts = [
      if (t.room?.floor != null) 'Floor ${t.room!.floor}',
      ?_roomType,
      if (t.urgent && t.needsRework) 'Urgent',
      ?_guestWord,
    ].join('  /  ');
    final step = _step(long: true);
    return Container(
      key: ValueKey('task-${t.id}'),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                'ROOM',
                style: AzText.eyebrow.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(width: AzSpace.sm),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Icon(
                      attention
                          ? HugeIconsStroke.alert02
                          : HugeIconsStroke.bedSingle01,
                      size: 19,
                      color: badgeInk,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        badge,
                        style: AzText.button.copyWith(color: badgeInk),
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
                constraints: const BoxConstraints(maxWidth: 132),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    t.room?.number ?? '—',
                    style: AzText.hero.copyWith(
                      color: colors.textPrimary,
                      fontFeatures: AzText.tabular,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AzSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.label,
                      style: AzText.title.copyWith(color: colors.textPrimary),
                    ),
                    if (facts.isNotEmpty)
                      Text(
                        facts,
                        style: AzText.body.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (t.needsRework) ...[
            const SizedBox(height: AzSpace.sm),
            _InspectionReason(
              key: ValueKey('task-reason-${t.id}'),
              reason: t.inspectionReason,
              tone: widget.tone,
              ink: colors.textPrimary,
            ),
          ],
          if (t.description != null) ...[
            const SizedBox(height: AzSpace.sm),
            Text(
              t.description!,
              style: AzText.body.copyWith(color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: AzSpace.lg),
          WorkButton(
            key: step.key,
            label: _busy ? 'Saving…' : step.label,
            tone: work,
            onTap: _busy ? null : step.run,
          ),
          if (t.room != null)
            TextButton.icon(
              key: ValueKey('task-problem-${t.id}'),
              style: TextButton.styleFrom(
                foregroundColor: colors.textSecondary,
                minimumSize: const Size(48, 48),
                textStyle: AzText.button,
              ),
              onPressed: _problem,
              icon: const Icon(HugeIconsStroke.wrench01, size: 18),
              label: const Text('Problem in this room'),
            )
          else
            const SizedBox(height: AzSpace.md),
        ],
      ),
    );
  }

  Widget _workRow(WorkTone work) {
    final t = widget.task;
    final colors = ref.watch(themeProvider).colors;
    final ink = _workInk(work, colors.isDark);
    final urgent = t.urgent && !_finished;
    final facts = [
      if (t.room?.floor != null) 'Floor ${t.room!.floor}',
      ?_guestWord,
      if (_finished) _outcome,
    ].join('  /  ');

    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          t.label,
          style: AzText.bodyL.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (urgent || facts.isNotEmpty)
          Text.rich(
            TextSpan(
              children: [
                if (urgent)
                  TextSpan(
                    text: 'Urgent',
                    style: TextStyle(
                      color: _attentionInk(colors.isDark),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (urgent && facts.isNotEmpty) const TextSpan(text: '  /  '),
                TextSpan(text: facts),
              ],
            ),
            style: AzText.body.copyWith(color: colors.textSecondary),
          ),
        if (t.needsRework)
          _InspectionReason(
            key: ValueKey('task-reason-${t.id}'),
            reason: t.inspectionReason,
            tone: widget.tone,
            ink: colors.textPrimary,
          ),
        if (t.description != null)
          Text(
            t.description!,
            style: AzText.body.copyWith(color: colors.textSecondary),
          ),
      ],
    );

    return Container(
      key: ValueKey('task-${t.id}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: widget.divided
          ? BoxDecoration(
              border: Border(top: BorderSide(color: colors.divider)),
            )
          : null,
      child: LayoutBuilder(
        builder: (context, box) {
          // Large text or a narrow phone: the buttons go under the words.
          final under =
              box.maxWidth < 320 ||
              MediaQuery.textScalerOf(context).scale(10) > 13;
          return Row(
            children: [
              Container(
                width: 57,
                height: 48,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: ShapeDecoration(
                  color: ink.withValues(alpha: 0.1),
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(30),
                  ),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    t.room?.number ?? '—',
                    style: AzText.title.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontFeatures: AzText.tabular,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: under && !_finished
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [words, _rowActions(colors, ink)],
                      )
                    : words,
              ),
              if (!under && !_finished) _rowActions(colors, ink),
            ],
          );
        },
      ),
    );
  }

  Widget _rowActions(AzamanColors colors, Color ink) {
    final room = widget.task.room;
    final step = _step(long: false);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (room != null)
          IconButton(
            key: ValueKey('task-problem-${widget.task.id}'),
            tooltip: 'Problem in room ${room.number}',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: _problem,
            icon: Icon(
              HugeIconsStroke.wrench01,
              size: 20,
              color: colors.textSecondary,
            ),
          ),
        TextButton(
          key: step.key,
          style: TextButton.styleFrom(
            foregroundColor: ink,
            minimumSize: const Size(56, 48),
            padding: const EdgeInsets.symmetric(horizontal: AzSpace.md),
            textStyle: AzText.button,
          ),
          onPressed: _busy ? null : step.run,
          child: _busy ? AzTurning(size: 16, color: ink) : Text(step.label),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final work = widget.work;
    if (work != null) return widget.lead ? _workLead(work) : _workRow(work);
    final t = widget.task;
    final tone = widget.tone;
    final c = tone.lower;
    final finished = _finished;
    final Widget? action = finished
        ? null
        : !t.mine
        ? StaffPill(
            key: ValueKey('task-take-${t.id}'),
            label: 'Take',
            tone: tone,
            strong: true,
            busy: _busy,
            onTap: _take,
          )
        : t.underWay
        ? StaffPill(
            key: ValueKey('task-done-${t.id}'),
            label: 'Done',
            tone: tone,
            strong: true,
            onTap: _done,
          )
        : StaffPill(
            key: ValueKey('task-start-${t.id}'),
            label: 'Start',
            tone: tone,
            strong: true,
            busy: _busy,
            onTap: _take,
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: AzSpace.sm),
      child: StaffCard(
        key: ValueKey('task-${t.id}'),
        tone: tone,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 56,
              child: Text(
                t.room?.number ?? '—',
                style: AzText.titleL.copyWith(
                  color: c.textPrimary,
                  fontFeatures: AzText.tabular,
                ),
              ),
            ),
            const SizedBox(width: AzSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        t.label,
                        style: AzText.bodyL.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (t.needsRework) _Tag(label: 'Do again', tone: tone),
                      if (t.urgent && !finished)
                        _Tag(label: 'Urgent', tone: tone),
                      if (t.forGuest) _Tag(label: 'Guest', tone: tone),
                    ],
                  ),
                  if (t.needsRework)
                    _InspectionReason(
                      key: ValueKey('task-reason-${t.id}'),
                      reason: t.inspectionReason,
                      tone: tone,
                    ),
                  if (t.description != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      t.description!,
                      style: AzText.bodyS.copyWith(
                        color: tone.lowerSecondaryInk,
                      ),
                    ),
                  ],
                  if (finished)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        _outcome,
                        style: AzText.bodyS.copyWith(
                          color: tone.lowerSecondaryInk,
                        ),
                      ),
                    ),
                  if (!finished && t.room != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AzSpace.xs),
                      child: GestureDetector(
                        key: ValueKey('task-problem-${t.id}'),
                        onTap: _problem,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              HugeIconsStroke.wrench01,
                              size: 14,
                              color: tone.lowerSecondaryInk,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                'Problem in this room',
                                style: AzText.bodyS.copyWith(
                                  color: tone.lowerSecondaryInk,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (action != null) ...[const SizedBox(width: AzSpace.sm), action],
          ],
        ),
      ),
    );
  }
}

/// Why the inspector sent a clean back, in their words.
class _InspectionReason extends StatelessWidget {
  const _InspectionReason({
    super.key,
    required this.reason,
    required this.tone,
    this.ink,
  });
  final String? reason;
  final AzTwoTone tone;

  /// Work mode's own text colour; the lower tone's when null.
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final ink = this.ink ?? tone.lower.textPrimary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AzSpace.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(HugeIconsStroke.alert02, size: 16, color: ink),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              reason == null
                  ? 'Did not pass inspection. No reason was written.'
                  : 'Inspector: $reason',
              style: AzText.body.copyWith(
                color: ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.tone});
  final String label;
  final AzTwoTone tone;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: ShapeDecoration(
      color: tone.lowerTrack,
      shape: ContinuousRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    child: Text(
      label,
      style: AzText.caption.copyWith(
        color: tone.lower.textPrimary,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// Finishing a task: a note (added to what the task says) and an "after"
/// photo, both optional.
class _DoneSheet extends ConsumerStatefulWidget {
  const _DoneSheet({required this.task, required this.job});
  final RoomJob job;
  final HousekeepingTask task;

  @override
  ConsumerState<_DoneSheet> createState() => _DoneSheetState();
}

class _DoneSheetState extends ConsumerState<_DoneSheet> {
  final _note = TextEditingController();
  File? _photo;
  String? _uploaded;
  // The final check is local too. Only the explicit Finish action may put
  // this room back on sale, together with its current photo and note.
  late final _checks = [
    for (final item in widget.task.checklist)
      !widget.task.needsRework && item.done == true,
  ];
  bool get _review => widget.task.checklistVersion != null;
  bool get _canFinish =>
      !_review ||
      (widget.task.room?.id.isNotEmpty == true &&
          _checks.isNotEmpty &&
          _checks.every((done) => done));
  bool _mustReopen = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _takePhoto() async {
    try {
      final file = await ref.read(staffPhotoPickerProvider)();
      if (file != null && mounted) {
        setState(() {
          _photo = file;
          _uploaded = null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'The camera did not open.');
    }
  }

  // Keep the proof attached to exactly the room and work reviewed. The
  // server still decides ownership atomically when it receives the finish.
  bool _unchanged(HousekeepingTask latest) {
    final task = widget.task;
    return latest.id == task.id &&
        latest.mine &&
        latest.underWay &&
        latest.room?.id == task.room?.id &&
        latest.taskType == task.taskType &&
        latest.needsRework == task.needsRework &&
        latest.inspectionReason == task.inspectionReason &&
        latest.description == task.description &&
        latest.checklistVersion == task.checklistVersion &&
        listEquals(latest.checklist, task.checklist);
  }

  Future<void> _finish() async {
    if (_busy || _mustReopen || !_canFinish) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final job = widget.job;
    final route = ModalRoute.of(context);
    bool ready() {
      // Closing the sheet before anything was sent cancels it.
      if (!mounted || route?.isActive == false) return false;
      final changed = job.changed;
      if (changed == null) return true;
      setState(() {
        _busy = false;
        _error = '$changed Reopen your room list.';
      });
      return false;
    }

    if (!ready()) return;
    final task = widget.task;
    var submitted = false;
    try {
      if (_photo != null) {
        _uploaded ??= await job.service.uploadPhoto(_photo!);
        if (!ready()) return;
      }
      // The sheet may have outlived a reassignment, or an inspector may
      // have issued different instructions while the camera was open.
      if (_review || _photo != null || task.needsRework) {
        final current = await job.service.myRooms();
        if (!ready()) return;
        if (!current.mine.any(_unchanged)) {
          job.reload();
          setState(() {
            _mustReopen = true;
            _busy = false;
            _error =
                'This task changed. Check your room list before finishing.';
          });
          return;
        }
      }
      submitted = true;
      final saved = await job.service.finish(
        task.id,
        checklistReview: !_review
            ? null
            : {
                'version': task.checklistVersion,
                'roomId': task.room!.id,
                'items': [
                  for (final (index, item) in task.checklist.indexed)
                    {'task': item.task, 'done': _checks[index]},
                ],
              },
        note: _note.text,
        photoUrl: _uploaded,
      );
      // Also when the sheet was closed meanwhile: the list must say so.
      job.reload();
      if (!_confirmedTask(task, saved, 'COMPLETED') ||
          !saved.confirmsReview(task)) {
        if (mounted) {
          setState(() {
            _busy = false;
            _mustReopen = true;
            _error = 'Completion could not be confirmed. Check your room list.';
          });
        }
        return;
      }
      if (mounted) closeStaffSheet(context, true);
    } catch (e) {
      // A lost reply does not mean the server rejected the work. Reload
      // before offering another finish, even when the sheet was dismissed.
      final uncertain =
          submitted &&
          (e is! ApiException ||
              e.statusCode < 400 ||
              e.statusCode >= 500 ||
              e.statusCode == 408);
      if (uncertain ||
          (e is ApiException && const {403, 404, 409}.contains(e.statusCode))) {
        _mustReopen = true;
        job.reload();
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _error = uncertain
              ? 'Completion could not be confirmed. Check your room list.'
              : staffSaid(e, 'It did not go through. Try again.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final room = widget.task.room?.number;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg,
        AzSpace.lg + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            room == null
                ? 'Finish ${widget.task.label.toLowerCase()}'
                : 'Finish ${widget.task.label.toLowerCase()} in room $room',
            style: AzText.title,
          ),
          const SizedBox(height: AzSpace.sm),
          if (widget.task.needsRework) ...[
            Text(
              widget.task.inspectionReason == null
                  ? 'Sent back for rework. No reason was written.'
                  : 'Rework: ${widget.task.inspectionReason}',
              key: const Key('done-rework'),
              style: AzText.bodyL,
            ),
            const SizedBox(height: AzSpace.sm),
          ],
          if (widget.task.checklist.isNotEmpty) ...[
            const Text('Check before finishing', style: AzText.bodyL),
            if (_review)
              for (final (index, item) in widget.task.checklist.indexed)
                CheckboxListTile(
                  key: ValueKey('room-check-$index'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(item.task, style: AzText.body),
                  value: _checks[index],
                  onChanged: _busy || _mustReopen
                      ? null
                      : (value) =>
                            setState(() => _checks[index] = value == true),
                )
            else
              for (final item in widget.task.checklist)
                Padding(
                  padding: const EdgeInsets.only(top: AzSpace.xs),
                  child: Text(switch (item.done) {
                    true => '${item.task} · Marked done',
                    false => '${item.task} · Not checked',
                    null => '${item.task} · —',
                  }, style: AzText.body),
                ),
            const SizedBox(height: AzSpace.sm),
          ],
          TextField(
            key: const Key('done-note'),
            readOnly: _busy || _mustReopen,
            controller: _note,
            maxLength: 300,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'A note, if any. e.g. left at the door',
            ),
          ),
          Wrap(
            children: [
              OutlinedButton.icon(
                key: const Key('done-photo'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 52),
                  visualDensity: VisualDensity.standard,
                  foregroundColor: scheme.primary,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
                onPressed: _busy || _mustReopen ? null : _takePhoto,
                icon: Icon(
                  _photo == null
                      ? HugeIconsStroke.camera01
                      : HugeIconsSolid.checkmarkCircle02,
                  size: 18,
                ),
                label: Text(
                  _photo == null ? 'Photo of the room' : 'Photo added',
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: AzSpace.sm),
            Text(
              _error!,
              key: const Key('done-error'),
              style: AzText.body.copyWith(color: scheme.error),
            ),
          ],
          const SizedBox(height: AzSpace.md),
          FilledButton(
            key: const Key('done-send'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 52),
              visualDensity: VisualDensity.standard,
              backgroundColor: scheme.primary,
              foregroundColor: scheme.onPrimary,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _busy
                ? null
                : _mustReopen
                ? () => closeStaffSheet(context, false)
                : _canFinish
                ? _finish
                : null,
            child: Text(
              _busy
                  ? 'Saving…'
                  : _mustReopen
                  ? 'Back to rooms'
                  : 'Mark done',
            ),
          ),
        ],
      ),
    );
  }
}
