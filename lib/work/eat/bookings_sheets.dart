// lib/work/eat/bookings_sheets.dart
// =============================================================================
// ONE BOOKING, OR ONE PARTY AT THE DOOR: say yes, they are here (their table
// is opened), cancel, did not come. Seating a guest who has the app puts the
// bill on their own phone.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/business_kit/step_kit.dart' show say;
import 'package:azaman/models/floor_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/floor_service.dart' show floorErrorText;
import 'package:azaman/services/table_booking_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/work/eat/bookings_data.dart';
import 'package:azaman/work/eat/floor_sheets.dart';
import 'package:azaman/work/work_ui.dart';

/// Ask again for the bookings and the people waiting.
void readBookingsAgain(WidgetRef ref) {
  ref.invalidate(dayBookingsProvider);
  ref.invalidate(waitingPartiesProvider);
}

mixin _AtTheDoor<T extends ConsumerStatefulWidget> on SheetActs<T> {
  BookingDesk get desk => ref.read(bookingDeskProvider);

  /// Does it, reads the lists again, says what happened and closes the sheet.
  Future<void> finish(Future<String> Function() act) async {
    var words = '';
    final done = await run(() async => words = await act(), deskErrorText);
    if (!mounted) return;
    // Refused because somebody else was first: the list shows what is true.
    readBookingsAgain(ref);
    if (!done) return;
    AzamanHaptics.confirm();
    say(context, words);
    Navigator.of(context).pop();
  }

  Future<void> sure({
    required String title,
    required String words,
    required String yes,
    required Future<String> Function() act,
  }) async {
    final said = await showFloorSheet<bool>(
      context,
      child: FloorSure(title: title, words: words, yes: yes),
    );
    if (said == true && mounted) await finish(act);
  }

  void floorAgain() {
    if (ref.exists(floorControllerProvider)) {
      unawaited(ref.read(floorControllerProvider.notifier).refresh());
    }
  }

  Widget phoneButton(String phone) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: WorkButton(
      key: const ValueKey('guest-phone'),
      label: 'Call $phone',
      kind: WorkButtonKind.quiet,
      icon: HugeIconsStroke.call02,
      onTap: () => unawaited(
        launchUrl(Uri(scheme: 'tel', path: phone.replaceAll(' ', ''))),
      ),
    ),
  );
}

class BookingSheet extends ConsumerStatefulWidget {
  const BookingSheet({
    super.key,
    required this.booking,
    required this.access,
    required this.tone,
    required this.clock,
  });
  final TableBooking booking;
  final StaffAccess access;
  final WorkTone tone;
  final DateTime Function() clock;

  @override
  ConsumerState<BookingSheet> createState() => _BookingSheetState();
}

class _BookingSheetState extends ConsumerState<BookingSheet>
    with SheetActs<BookingSheet>, _AtTheDoor<BookingSheet> {
  bool _seating = false;

  Future<void> _arrive(String? table) => finish(() async {
    final b = await desk.arrive(widget.booking.id, table: table);
    floorAgain();
    return '${b.tableLabel ?? 'Their bill'} is open for them.';
  });

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final now = widget.clock();
    final today = accraToday(now);
    final day = accraToday(b.startsAt);
    final isToday = day == today;
    final open = widget.access.canKeepBookings && b.isBooked;
    final guest = b.guest ?? 'Guest';
    final note = b.note?.trim() ?? '';
    final phone = b.phone?.trim() ?? '';
    if (_seating) {
      return TablePick(
        over: guest,
        party: b.partySize,
        kept: b.tableId,
        tone: widget.tone,
        busy: busy,
        problem: problemNote,
        onPick: _arrive,
      );
    }
    return FloorSheetFrame(
      children: [
        FloorSheetTitle(
          guest,
          over: '${clockOf(b.startsAt)} · ${bookingDayText(day, today)}',
          under: [
            peopleText(b.partySize),
            ?b.tableLabel,
            if (!b.isBooked) b.statusText,
            if (b.ref.isNotEmpty) b.ref,
          ].join(' · '),
        ),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 12),
          WorkNote(
            key: const ValueKey('booking-note'),
            kind: WorkNoteKind.info,
            icon: HugeIconsStroke.message01,
            text: note,
          ),
        ],
        ...problemNote,
        const SizedBox(height: 16),
        if (open && isToday)
          WorkButton(
            key: const ValueKey('booking-arrived'),
            label: 'They are here',
            tone: widget.tone,
            icon: HugeIconsStroke.tick02,
            onTap: busy
                ? null
                : widget.access.canWaitTables
                ? () => setState(() => _seating = true)
                : () => _arrive(b.tableId),
          ),
        if (open && !b.confirmed) ...[
          if (isToday) const SizedBox(height: 8),
          WorkButton(
            key: const ValueKey('booking-confirm'),
            label: 'Say yes to it',
            tone: widget.tone,
            kind: isToday ? WorkButtonKind.quiet : WorkButtonKind.primary,
            onTap: busy
                ? null
                : () => finish(
                    () async => await desk.confirm(b.id)
                        ? 'Confirmed. $guest was told.'
                        : 'Confirmed. Call $guest to say so.',
                  ),
          ),
        ],
        if (phone.isNotEmpty) phoneButton(phone),
        if (open) ...[
          const SizedBox(height: 8),
          if (now.isAfter(b.startsAt))
            WorkButton(
              key: const ValueKey('booking-missed'),
              label: 'They did not come',
              kind: WorkButtonKind.dangerOutline,
              onTap: busy
                  ? null
                  : () => sure(
                      title: 'They did not come?',
                      words: 'The table is free for others.',
                      yes: 'They did not come',
                      act: () async {
                        await desk.missed(b.id);
                        return 'Noted. The table is free for others.';
                      },
                    ),
            )
          else
            WorkButton(
              key: const ValueKey('booking-cancel'),
              label: 'Cancel the booking',
              kind: WorkButtonKind.dangerOutline,
              onTap: busy
                  ? null
                  : () => sure(
                      title: 'Cancel this booking?',
                      words: b.inApp
                          ? 'We tell $guest.'
                          : '$guest is not in the app. Call them to say so.',
                      yes: 'Cancel it',
                      act: () async => await desk.cancel(b.id)
                          ? 'Cancelled. $guest was told.'
                          : 'Cancelled. Call $guest to say so.',
                    ),
            ),
        ],
      ],
    );
  }
}

class WaitingSheet extends ConsumerStatefulWidget {
  const WaitingSheet({
    super.key,
    required this.party,
    required this.access,
    required this.tone,
    required this.clock,
  });
  final WaitingParty party;
  final StaffAccess access;
  final WorkTone tone;
  final DateTime Function() clock;

  @override
  ConsumerState<WaitingSheet> createState() => _WaitingSheetState();
}

class _WaitingSheetState extends ConsumerState<WaitingSheet>
    with SheetActs<WaitingSheet>, _AtTheDoor<WaitingSheet> {
  bool _seating = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.party;
    final m = p.minutes(widget.clock());
    if (_seating) {
      return TablePick(
        over: p.name,
        party: p.party,
        tone: widget.tone,
        busy: busy,
        problem: problemNote,
        onPick: (table) => finish(() async {
          await desk.seat(p.id, table);
          floorAgain();
          return '${p.name} is seated.';
        }),
      );
    }
    return FloorSheetFrame(
      children: [
        FloorSheetTitle(
          p.name,
          over: m == null ? 'Waiting' : 'Waiting $m min',
          under: peopleText(p.party),
        ),
        ...problemNote,
        const SizedBox(height: 16),
        if (widget.access.canWaitTables)
          WorkButton(
            key: const ValueKey('waiting-seat'),
            label: 'Give them a table',
            tone: widget.tone,
            icon: HugeIconsStroke.userMultiple,
            onTap: busy ? null : () => setState(() => _seating = true),
          ),
        if (p.inApp) ...[
          const SizedBox(height: 8),
          WorkButton(
            key: const ValueKey('waiting-call'),
            label: p.called ? 'Tell them again' : 'Tell them it is ready',
            kind: WorkButtonKind.quiet,
            icon: HugeIconsStroke.notification01,
            onTap: busy
                ? null
                : () => finish(
                    () async => await desk.call(p.id)
                        ? '${p.name} was told.'
                        : 'Their phone could not be told. Call them.',
                  ),
          ),
        ],
        if (p.phone case final phone?) phoneButton(phone),
        const SizedBox(height: 8),
        WorkButton(
          key: const ValueKey('waiting-gone'),
          label: 'They left',
          kind: WorkButtonKind.dangerOutline,
          onTap: busy
              ? null
              : () => sure(
                  title: 'Take ${p.name} off the list?',
                  words: 'They lose their place.',
                  yes: 'They left',
                  act: () async {
                    await desk.gone(p.id);
                    return '${p.name} is off the list.';
                  },
                ),
        ),
      ],
    );
  }
}

/// The free tables, the one that fits best already chosen.
class TablePick extends ConsumerStatefulWidget {
  const TablePick({
    super.key,
    required this.over,
    required this.party,
    required this.tone,
    required this.busy,
    required this.problem,
    required this.onPick,
    this.kept,
  });
  final String over;
  final int party;

  /// The table that was booked for them.
  final String? kept;
  final WorkTone tone;
  final bool busy;
  final List<Widget> problem;
  final ValueChanged<String> onPick;

  @override
  ConsumerState<TablePick> createState() => _TablePickState();
}

class _TablePickState extends ConsumerState<TablePick> {
  String? _chosen;

  /// The booked one, then what seats them with the fewest empty chairs, then
  /// what does not say, then what is too small.
  int _fit(FloorFreeTable t) {
    if (t.id == widget.kept) return -1;
    final seats = t.seats;
    if (seats == null) return 1000;
    return seats >= widget.party ? seats - widget.party : 2000 - seats;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final floor = ref.watch(floorControllerProvider);
    final free = [...?floor.valueOrNull?.freeTables]
      ..sort((a, b) {
        final by = _fit(a).compareTo(_fit(b));
        return by != 0 ? by : a.label.compareTo(b.label);
      });
    // A live floor update must never silently redirect a seating action.
    _chosen ??= free.firstOrNull?.id;
    final chosen = free.any((t) => t.id == _chosen) ? _chosen : null;
    return FloorSheetFrame(
      children: [
        FloorSheetTitle(
          'Which table?',
          over: widget.over,
          under: peopleText(widget.party),
        ),
        const SizedBox(height: 14),
        if (!floor.hasValue)
          WorkNote(
            kind: floor.hasError ? WorkNoteKind.warning : WorkNoteKind.info,
            icon: HugeIconsStroke.clock01,
            text: floor.hasError
                ? floorErrorText(floor.error!)
                : 'Looking for free tables…',
          )
        else if (free.isEmpty)
          const WorkNote(
            key: ValueKey('table-none'),
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.clock01,
            text: 'No table is free yet.',
          )
        else
          for (final t in free)
            FloorPick(
              key: ValueKey('pick-table-${t.id}'),
              text: t.label,
              chosen: t.id == chosen,
              tone: widget.tone,
              onTap: () => setState(() => _chosen = t.id),
              trailing: t.id != widget.kept && t.seats == null
                  ? null
                  : Text(
                      t.id == widget.kept
                          ? 'Booked for them'
                          : 'Seats ${t.seats}',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13.5,
                      ),
                    ),
            ),
        if (free.isNotEmpty && chosen == null)
          const WorkNote(
            kind: WorkNoteKind.warning,
            icon: HugeIconsStroke.clock01,
            text: 'That table is no longer free. Choose another table.',
          ),
        ...widget.problem,
        const SizedBox(height: 8),
        WorkButton(
          key: const ValueKey('table-open'),
          label: widget.busy ? 'Opening…' : 'Open the table',
          tone: widget.tone,
          onTap: widget.busy || chosen == null
              ? null
              : () => widget.onPick(chosen),
        ),
      ],
    );
  }
}
