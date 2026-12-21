// =============================================================================
// MY ROOMS — a housekeeper's day on the phone, in the work hub.
//
//   • Yours: the tasks given to me or that I took, most urgent first. Start
//     one, then mark it done with a note and an "after" photo if I want.
//     A guest's request keeps the guest's words; my note is added to them.
//   • Nobody has these yet: take one and it is mine, started. If someone
//     else took it a moment before, I am told.
//   • Done today.
//   • Any room: "Problem" reports what is wrong, with a photo, as a repair
//     task on the same board.
//
// services/hotel_staff_service.dart; the server is services/hotelStaffService.
// =============================================================================

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/screens/worker/hotel/hotel_work_pieces.dart';
import 'package:azaman/services/hotel_staff_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class MyRoomsScreen extends ConsumerWidget {
  const MyRoomsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms = ref.watch(myRoomsProvider);
    final data = rooms.valueOrNull;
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
    final parts = <String>[
      '${d.mine.length} for you',
      if (d.open.isNotEmpty) '${d.open.length} to take',
      if (d.doneToday.isNotEmpty) '${d.doneToday.length} done today',
    ];
    return parts.join(' · ');
  }
}

class RoomAssignments extends StatelessWidget {
  const RoomAssignments({super.key, required this.rooms, required this.tone});
  final AsyncValue<MyRooms> rooms;
  final AzTwoTone tone;
  @override
  Widget build(BuildContext context) => rooms.when(
    loading: () => const Padding(
      padding: EdgeInsets.all(AzSpace.xxl),
      child: Center(child: CircularProgressIndicator()),
    ),
    error: (e, _) => StaffEmpty(
      tone: tone,
      text: staffSaid(e, 'Your rooms did not load. Pull to try again.'),
    ),
    data: (d) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StaffHeading(title: 'Yours', tone: tone, count: d.mine.length),
        if (d.mine.isEmpty)
          StaffEmpty(tone: tone, text: 'Nothing given to you right now.'),
        for (final t in d.mine) _TaskCard(task: t, tone: tone),
        StaffHeading(
          title: 'Nobody has these yet',
          tone: tone,
          count: d.open.length,
        ),
        if (d.open.isEmpty)
          StaffEmpty(tone: tone, text: 'Every task has someone.'),
        for (final t in d.open) _TaskCard(task: t, tone: tone),
        if (d.doneToday.isNotEmpty) ...[
          StaffHeading(
            title: 'Done today',
            tone: tone,
            count: d.doneToday.length,
          ),
          for (final t in d.doneToday) _TaskCard(task: t, tone: tone),
        ],
      ],
    ),
  );
}

class _TaskCard extends ConsumerStatefulWidget {
  const _TaskCard({required this.task, required this.tone});
  final HousekeepingTask task;
  final AzTwoTone tone;

  @override
  ConsumerState<_TaskCard> createState() => _TaskCardState();
}

class _TaskCardState extends ConsumerState<_TaskCard> {
  bool _busy = false;

  Future<void> _take() async {
    setState(() => _busy = true);
    try {
      await ref.read(hotelStaffServiceProvider).take(widget.task.id);
      if (mounted) showStaffNote(context, 'Room ${_room()} is yours.');
    } catch (e) {
      if (mounted) {
        showStaffNote(context, staffSaid(e, 'It did not go through.'));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        ref.invalidate(myRoomsProvider);
      }
    }
  }

  Future<void> _done() async {
    final finished = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const ContinuousRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(48)),
      ),
      builder: (_) => _DoneSheet(task: widget.task),
    );
    if (finished == true && mounted) {
      showStaffNote(context, 'Done. Room ${_room()} is off your list.');
      ref.invalidate(myRoomsProvider);
    }
  }

  Future<void> _problem() async {
    final room = widget.task.room;
    if (room == null) return;
    if (await showRoomProblemSheet(context, room)) {
      ref.invalidate(myRoomsProvider);
    }
  }

  String _room() => widget.task.room?.number ?? '';

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    final tone = widget.tone;
    final c = tone.lower;
    final finished = !(t.status == 'PENDING' || t.status == 'IN_PROGRESS');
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
                      if (t.urgent && !finished)
                        _Tag(label: 'Urgent', tone: tone),
                      if (t.forGuest) _Tag(label: 'Guest', tone: tone),
                    ],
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
                        t.status == 'FAILED'
                            ? 'Did not pass inspection'
                            : t.status == 'INSPECTED'
                            ? 'Checked and passed'
                            : 'Done',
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
  const _DoneSheet({required this.task});
  final HousekeepingTask task;

  @override
  ConsumerState<_DoneSheet> createState() => _DoneSheetState();
}

class _DoneSheetState extends ConsumerState<_DoneSheet> {
  final _note = TextEditingController();
  File? _photo;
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
      if (file != null && mounted) setState(() => _photo = file);
    } catch (_) {
      if (mounted) setState(() => _error = 'The camera did not open.');
    }
  }

  Future<void> _finish() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final service = ref.read(hotelStaffServiceProvider);
    try {
      String? url;
      if (_photo != null) url = await service.uploadPhoto(_photo!);
      await service.finish(widget.task.id, note: _note.text, photoUrl: url);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = staffSaid(e, 'It did not go through. Try again.');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final room = widget.task.room?.number;
    return Padding(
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
                ? '${widget.task.label}: done'
                : 'Room $room: ${widget.task.label.toLowerCase()} done',
            style: AzText.title,
          ),
          const SizedBox(height: AzSpace.sm),
          TextField(
            key: const Key('done-note'),
            controller: _note,
            maxLength: 300,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'A note, if any. e.g. left at the door',
            ),
          ),
          Row(
            children: [
              OutlinedButton.icon(
                key: const Key('done-photo'),
                style: OutlinedButton.styleFrom(
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
                onPressed: _busy ? null : _takePhoto,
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
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _busy ? null : _finish,
            child: Text(_busy ? 'Saving…' : 'Mark done'),
          ),
        ],
      ),
    );
  }
}
