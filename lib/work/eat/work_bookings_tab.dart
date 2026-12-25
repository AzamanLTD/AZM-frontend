// lib/work/eat/work_bookings_tab.dart
// =============================================================================
// BOOKINGS (Work mode, Eat): the people waiting at the door, then one day's
// bookings by time. A tap opens the one act that comes next.
//
// Benchmarks: Resy OS and OpenTable for iPhone (the day by time, the waitlist
// above it, one large "seated" act) and Toast Tables.
//
// Every state here is the server's. A guest who booked in the app is told by
// the app; for the others the page says that they have to be called.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/worker/floor/floor_controller.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/table_booking_service.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/work/eat/booking_steps.dart';
import 'package:azaman/work/eat/bookings_data.dart';
import 'package:azaman/work/eat/bookings_sheets.dart';
import 'package:azaman/work/eat/floor_sheets.dart';
import 'package:azaman/work/eat/kitchen_data.dart';
import 'package:azaman/work/eat/service_place.dart';
import 'package:azaman/work/work_ui.dart';

class WorkBookingsTab extends ConsumerStatefulWidget {
  const WorkBookingsTab({
    super.key,
    required this.access,
    required this.tone,
    this.clock,
  });
  final StaffAccess access;
  final WorkTone tone;
  final DateTime Function()? clock;

  @override
  ConsumerState<WorkBookingsTab> createState() => _WorkBookingsTabState();
}

class _WorkBookingsTabState extends ConsumerState<WorkBookingsTab> {
  late DateTime _day = accraToday(_now());
  late final SocketService _socket;
  Timer? _timer;

  DateTime _now() => (widget.clock ?? DateTime.now)();
  StaffAccess get _access => widget.access;

  @override
  void initState() {
    super.initState();
    _socket = ref.read(socketServiceProvider)..onFloorEvent(_heard);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _again());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _socket.removeFloorEventListener(_heard);
    super.dispose();
  }

  void _heard(String event, Map<String, dynamic> _) {
    if (event == 'table_booking_updated') _again();
  }

  void _again() {
    if (mounted) readBookingsAgain(ref);
  }

  Future<void> _pickDay(DateTime today) async {
    final day = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today.add(const Duration(days: 365)),
    );
    if (day != null && mounted) {
      setState(() => _day = DateTime.utc(day.year, day.month, day.day));
    }
  }

  void _ask({required bool waiting}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PartySteps(
        businessId: _access.business.id,
        waiting: waiting,
        today: accraToday(_now()),
        day: _day,
        onBooked: (day) {
          if (mounted && !waiting) setState(() => _day = day);
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final today = accraToday(_now());
    final waiting = _access.canKeepQueue
        ? ref.watch(waitingPartiesProvider)
        : null;
    final booked = ref.watch(
      dayBookingsProvider(TableBookingService.dayKey(_day)),
    );
    final branches = _access.canWaitTables
        ? ref.watch(
            floorControllerProvider.select((v) => v.valueOrNull?.branches),
          )
        : _access.canViewKitchen
        ? ref.watch(kitchenRulesProvider).valueOrNull?.branches
        : null;

    Widget heading(String text) => Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: 21,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
    Widget arrow(String key, String tooltip, IconData icon, int days) =>
        IconButton(
          key: ValueKey(key),
          tooltip: tooltip,
          onPressed: () =>
              setState(() => _day = _day.add(Duration(days: days))),
          icon: Icon(icon),
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (branches != null && branches.length > 1) ...[
          ServiceBranchPill(branches: branches),
          const SizedBox(height: 16),
        ],
        if (waiting != null) ...[
          Row(
            children: [
              Expanded(child: heading('Waiting now')),
              ServicePill(
                key: const ValueKey('waiting-add'),
                icon: HugeIconsStroke.add01,
                text: 'Add',
                onTap: () => _ask(waiting: true),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (waiting.valueOrNull case final parties?)
            if (parties.isEmpty)
              _quiet('Nobody is waiting.', 'waiting-none')
            else
              for (final p in parties) _waitingRow(p)
          else if (waiting.hasError)
            _problem(waiting.error!)
          else
            const AzLoadingRows(rows: 1),
          const SizedBox(height: 22),
        ],
        Row(
          children: [
            Expanded(
              child: InkWell(
                key: const ValueKey('booking-day'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => _pickDay(today),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: heading(bookingDayText(_day, today)),
                  ),
                ),
              ),
            ),
            arrow(
              'booking-day-before',
              'The day before',
              HugeIconsStroke.arrowLeft01,
              -1,
            ),
            arrow(
              'booking-day-after',
              'The day after',
              HugeIconsStroke.arrowRight01,
              1,
            ),
          ],
        ),
        if (booked.valueOrNull case final all?)
          ..._dayRows(all)
        else if (booked.hasError)
          _problem(booked.error!)
        else
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: AzLoadingRows(rows: 3),
          ),
        if (_access.canKeepBookings && !_day.isBefore(today)) ...[
          const SizedBox(height: 14),
          WorkButton(
            key: const ValueKey('booking-new'),
            label: 'Take a booking',
            kind: WorkButtonKind.quiet,
            icon: HugeIconsStroke.calendarAdd01,
            onTap: () => _ask(waiting: false),
          ),
        ],
      ],
    );
  }

  Widget _quiet(String text, String key) => Text(
    text,
    key: ValueKey(key),
    style: TextStyle(
      color: ref.watch(themeProvider).colors.textSecondary,
      fontSize: 14,
      height: 1.4,
    ),
  );

  Widget _problem(Object error) => WorkNote(
    key: const ValueKey('bookings-problem'),
    kind: WorkNoteKind.warning,
    icon: HugeIconsStroke.wifiDisconnected01,
    text: deskErrorText(error),
  );

  List<Widget> _dayRows(List<TableBooking> all) {
    // Who still comes stands first; what is settled goes below.
    final coming = all.where((b) => b.isBooked).toList();
    final settled = all.where((b) => !b.isBooked);
    final people = coming.fold(0, (n, b) => n + b.partySize);
    return [
      _quiet(
        coming.isNotEmpty
            ? '${coming.length} booking${coming.length == 1 ? '' : 's'} · '
                  '${peopleText(people)}'
            : all.isEmpty
            ? 'Nobody has booked.'
            : 'Nobody else is coming.',
        'booking-summary',
      ),
      const SizedBox(height: 12),
      for (final b in coming.followedBy(settled)) _bookingRow(b),
    ];
  }

  Widget _waitingRow(WaitingParty p) {
    final m = p.minutes(_now());
    return _Row(
      key: ValueKey('waiting-${p.id}'),
      title: p.name,
      under: '${peopleText(p.party)}${m == null ? '' : ' · $m min'}',
      chip: p.called
          ? const FloorChip(text: 'Called', color: Color(0xFF1E8E5A))
          : null,
      onTap: () => showFloorSheet<void>(
        context,
        child: WaitingSheet(
          party: p,
          access: _access,
          tone: widget.tone,
          clock: _now,
        ),
      ),
    );
  }

  Widget _bookingRow(TableBooking b) {
    final grey = ref.watch(themeProvider).colors.textSecondary;
    final late = _now().isAfter(b.startsAt.add(const Duration(minutes: 15)));
    return _Row(
      key: ValueKey('booking-${b.id}'),
      lead: clockOf(b.startsAt),
      title: b.guest ?? 'Guest',
      under: '${peopleText(b.partySize)}'
          '${b.tableLabel == null ? '' : ' · ${b.tableLabel}'}',
      faded: !b.isBooked && b.status != 'SEATED',
      chip: switch (b.status) {
        'SEATED' => const FloorChip(text: 'Here', color: Color(0xFF1E8E5A)),
        'CANCELLED' => FloorChip(text: 'Cancelled', color: grey),
        'NO_SHOW' => FloorChip(text: 'Did not come', color: grey),
        _ when late => const FloorChip(text: 'Late', color: Color(0xFFC0392B)),
        _ when !b.confirmed => const FloorChip(
          text: 'New',
          color: Color(0xFFC98A0B),
        ),
        _ => null,
      },
      onTap: () => showFloorSheet<void>(
        context,
        child: BookingSheet(
          booking: b,
          access: _access,
          tone: widget.tone,
          clock: _now,
        ),
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row({
    super.key,
    required this.title,
    required this.under,
    required this.onTap,
    this.lead,
    this.chip,
    this.faded = false,
  });
  final String title;
  final String under;
  final String? lead;
  final Widget? chip;
  final bool faded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final ink = faded ? colors.textSecondary : colors.textPrimary;
    // Beside a large text there is no room for the mark: it goes under.
    final large = MediaQuery.textScalerOf(context).scale(14) > 18;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: colors.surface,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(22),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 66),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Row(
                children: [
                  if (lead != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 14),
                      child: Text(
                        lead!,
                        style: TextStyle(
                          color: ink,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          under,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 13.5,
                          ),
                        ),
                        if (large && chip != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: chip,
                          ),
                      ],
                    ),
                  ),
                  if (!large && chip != null)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 8),
                      child: chip,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
