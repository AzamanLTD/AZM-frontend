// lib/screens/marketplace/table_booking_screen.dart
// =============================================================================
// Book a table at a restaurant, from its Eat page.
//
// Top panel (two-tone): how many people, and which day. Below: the free times
// the server gives for that party and day (a time is free only when a table
// that seats the party is free for the whole booking), the guest's own
// bookings here (cancel), and the waitlist (join, see the place, leave).
// The table is the server's choice; the screen says which one it gave.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_renders.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/table_booking_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/marketplace/dining_tide.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

const _days = 14;
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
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

String _hhmm(DateTime d) {
  final u = d.toUtc();
  return '${u.hour.toString().padLeft(2, '0')}:${u.minute.toString().padLeft(2, '0')}';
}

String _dayText(DateTime d) {
  final u = d.toUtc();
  return '${_weekdays[u.weekday - 1]} ${u.day} ${_months[u.month - 1]}';
}

class TableBookingScreen extends ConsumerStatefulWidget {
  const TableBookingScreen({
    super.key,
    required this.bizId,
    required this.businessName,
    this.isTesting = false,
    this.businessProfileId,
    this.clock,
  });

  /// The restaurant's BIZ- id or profile id (the server takes either).
  final String bizId;
  final String businessName;

  /// The restaurant is one of Azaman's own testing businesses.
  final bool isTesting;
  final String? businessProfileId;
  final DateTime Function()? clock;

  @override
  ConsumerState<TableBookingScreen> createState() => _TableBookingScreenState();
}

class _TableBookingScreenState extends ConsumerState<TableBookingScreen> {
  int _party = 2;
  late DateTime _day;
  BookingDay? _slots;
  Object? _slotsError;
  bool _loadingSlots = true;
  List<TableBooking> _mine = const [];
  WaitlistPlace? _place;
  String? _busy;
  TableBooking? _justBooked;
  int _ask = 0;
  int _mineVersion = 0;
  int _placeVersion = 0;

  DateTime get _now => (widget.clock ?? DateTime.now)().toUtc();

  @override
  void initState() {
    super.initState();
    final n = _now;
    _day = DateTime.utc(n.year, n.month, n.day);
    _loadSlots();
    _loadMine();
    _loadPlace();
  }

  TableBookingService get _svc => ref.read(tableBookingServiceProvider);

  /// Only this restaurant's bookings and places belong on its page.
  bool _here(String? businessProfileId, String? name) =>
      widget.businessProfileId != null && businessProfileId != null
      ? businessProfileId == widget.businessProfileId
      : name == widget.businessName;

  Future<void> _loadSlots() async {
    final ask = ++_ask;
    setState(() {
      _loadingSlots = true;
      _slotsError = null;
    });
    try {
      final day = await _svc.slots(
        bizId: widget.bizId,
        day: _day,
        partySize: _party,
      );
      if (!mounted || ask != _ask) return;
      setState(() {
        _slots = day;
        _loadingSlots = false;
      });
    } catch (e) {
      if (!mounted || ask != _ask) return;
      setState(() {
        _slotsError = e;
        _loadingSlots = false;
      });
    }
  }

  Future<void> _loadMine() async {
    final version = ++_mineVersion;
    try {
      final bookings = await _svc.mine();
      if (!mounted || version != _mineVersion) return;
      setState(() {
        _mine = bookings
            .where(
              (b) => b.isBooked && _here(b.businessProfileId, b.businessName),
            )
            .toList();
      });
    } catch (_) {
      // The guest can still check availability and their waiting place.
    }
  }

  Future<void> _loadPlace() async {
    final version = ++_placeVersion;
    try {
      final places = await _svc.myWaitlist();
      if (!mounted || version != _placeVersion) return;
      setState(() {
        _place = places
            .where(
              (p) => p.waiting && _here(p.businessProfileId, p.businessName),
            )
            .firstOrNull;
      });
    } catch (_) {
      // A waitlist outage must not hide confirmed bookings.
    }
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(String key, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() => _busy = key);
    try {
      await action();
    } catch (e) {
      if (mounted) _say(bookingErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _book(BookingSlot slot) =>
      _run('book-${slot.startsAt}', () async {
        final booking = await _svc.book(
          bizId: widget.bizId,
          startsAt: slot.startsAt,
          partySize: _party,
        );
        AzamanHaptics.confirm();
        if (!mounted) return;
        setState(() {
          _justBooked = booking;
          _mineVersion++;
          _mine = [..._mine.where((b) => b.id != booking.id), booking]
            ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
        });
        await _loadSlots();
      });

  Future<void> _cancel(TableBooking b) => _run('cancel-${b.id}', () async {
    await _svc.cancel(b.id);
    if (!mounted) return;
    setState(() {
      _mineVersion++;
      _mine = _mine.where((x) => x.id != b.id).toList();
      if (_justBooked?.id == b.id) _justBooked = null;
    });
    _say('Booking cancelled.');
    await _loadSlots();
  });

  Future<void> _join() => _run('join', () async {
    final place = await _svc.joinWaitlist(
      bizId: widget.bizId,
      partySize: _party,
    );
    AzamanHaptics.confirm();
    if (!mounted) return;
    setState(() {
      _placeVersion++;
      _place = place;
    });
  });

  Future<void> _leave() => _run('leave', () async {
    await _svc.leaveWaitlist(_place!.id);
    if (!mounted) return;
    setState(() {
      _placeVersion++;
      _place = null;
    });
  });

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final tone = AzTwoTone.of(theme);
    final panel = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    return Scaffold(
      key: const Key('table-booking'),
      backgroundColor: tone.lowerFill,
      appBar: AppBar(
        backgroundColor: tone.upperFill,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(HugeIconsStroke.arrowLeft01, color: panel.textPrimary),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Book a table',
              style: TextStyle(
                color: panel.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    widget.businessName,
                    style: TextStyle(
                      color: panel.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (widget.isTesting) ...[
                  const SizedBox(width: 6),
                  TestingTag(ink: panel.textPrimary),
                ],
              ],
            ),
          ],
        ),
      ),
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          diningHeader(tone, _top(panel)),
          diningBody(
            tone,
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_justBooked != null) ...[
                    _booked(lower, _justBooked!),
                    const SizedBox(height: 14),
                  ],
                  EatDiningRoom(
                    partySize: _party,
                    mutedColor: lower.textTertiary,
                    textColor: lower.textPrimary,
                  ),
                  const SizedBox(height: 14),
                  _times(lower),
                  const SizedBox(height: 14),
                  _waitlist(lower),
                  if (_mine.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _myBookings(lower),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _top(AzamanColors c) {
    final first = DateTime.utc(_now.year, _now.month, _now.day);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(HugeIconsStroke.userGroup, size: 20, color: c.textSecondary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$_party ${_party == 1 ? 'person' : 'people'}',
                  key: const Key('party-size'),
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              _round(
                c,
                HugeIconsStroke.minusSign,
                'party-less',
                'One guest fewer',
                _party > 1
                    ? () {
                        setState(() => _party -= 1);
                        _loadSlots();
                      }
                    : null,
              ),
              const SizedBox(width: 8),
              _round(
                c,
                HugeIconsStroke.plusSign,
                'party-more',
                'One guest more',
                _party < 20
                    ? () {
                        setState(() => _party += 1);
                        _loadSlots();
                      }
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 64,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _days,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final d = first.add(Duration(days: i));
                final on = d == _day;
                final label = i == 0
                    ? 'Today'
                    : i == 1
                    ? 'Tomorrow'
                    : _weekdays[d.weekday - 1];
                return Material(
                  color: on ? c.textPrimary : c.softSurface,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    key: Key('day-${TableBookingService.dayKey(d)}'),
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      setState(() => _day = d);
                      _loadSlots();
                    },
                    child: SizedBox(
                      width: 72,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                label,
                                style: TextStyle(
                                  color: on ? c.surface : c.textSecondary,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${d.day} ${_months[d.month - 1]}',
                                style: TextStyle(
                                  color: on ? c.surface : c.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _round(
    AzamanColors c,
    IconData icon,
    String key,
    String name,
    VoidCallback? onTap,
  ) => Material(
    color: c.softSurface,
    shape: const CircleBorder(),
    child: IconButton(
      key: Key(key),
      tooltip: name,
      icon: Icon(icon, size: 18),
      color: c.textPrimary,
      disabledColor: c.textTertiary,
      onPressed: onTap,
    ),
  );

  Widget _card(AzamanColors c, {required List<Widget> children, Key? key}) =>
      Container(
        key: key,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  Widget _heading(AzamanColors c, String text, {String? sub}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (sub != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              sub,
              style: TextStyle(color: c.textSecondary, fontSize: 12.5),
            ),
          ),
      ],
    ),
  );

  Widget _times(AzamanColors c) {
    final s = _slots;
    final List<Widget> body;
    if (_loadingSlots && s == null) {
      body = [
        Center(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: CircularProgressIndicator(color: c.textPrimary),
          ),
        ),
      ];
    } else if (_slotsError != null) {
      body = [
        Text(
          bookingErrorText(_slotsError!),
          style: TextStyle(color: c.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('times-retry'),
            style: TextButton.styleFrom(foregroundColor: c.textPrimary),
            onPressed: _loadSlots,
            child: const Text('Try again'),
          ),
        ),
      ];
    } else if (s!.tooLarge) {
      body = [
        Text(
          'No table here seats $_party. The largest seats ${s.largestTable}. Join the waitlist below and the restaurant will find you room.',
          key: const Key('too-large'),
          style: TextStyle(color: c.textSecondary, fontSize: 13),
        ),
      ];
    } else if (s.slots.isEmpty) {
      body = [
        Text(
          'Closed for bookings that day. Choose another day.',
          key: const Key('no-times'),
          style: TextStyle(color: c.textSecondary, fontSize: 13),
        ),
      ];
    } else {
      body = [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final slot in s.slots) _slotChip(c, slot)],
        ),
        if (!s.anyFree)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'Every time that day is taken for $_party. Try another day, or join the waitlist.',
              key: const Key('all-taken'),
              style: TextStyle(color: c.textSecondary, fontSize: 13),
            ),
          ),
      ];
    }
    return _card(
      c,
      key: const Key('times'),
      children: [
        _heading(
          c,
          'Free times · ${_dayText(_day)}',
          sub: s == null
              ? null
              : 'The table is yours for ${s.bookingMinutes} minutes',
        ),
        ...body,
      ],
    );
  }

  Widget _slotChip(AzamanColors c, BookingSlot slot) {
    final key = 'book-${slot.startsAt}';
    final busy = _busy == key;
    return Material(
      color: slot.available ? c.textPrimary : c.softSurface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: Key('slot-${_hhmm(slot.startsAt)}'),
        borderRadius: BorderRadius.circular(14),
        onTap: slot.available && _busy == null ? () => _confirm(slot) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: busy
              ? SizedBox(
                  width: 38,
                  height: 16,
                  child: Center(
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: homePanelFill(c.isDark),
                      ),
                    ),
                  ),
                )
              : Text(
                  _hhmm(slot.startsAt),
                  style: TextStyle(
                    color: slot.available
                        ? homePanelFill(c.isDark)
                        : c.textTertiary,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    decoration: slot.available
                        ? null
                        : TextDecoration.lineThrough,
                  ),
                ),
        ),
      ),
    );
  }

  Future<void> _confirm(BookingSlot slot) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheet) {
        final theme = ref.read(themeProvider);
        final c = homePanelColors(theme);
        return Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
          decoration: BoxDecoration(
            color: homePanelFill(theme.colors.isDark),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'A table for $_party',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_dayText(slot.startsAt)} · ${_hhmm(slot.startsAt)} to ${_hhmm(slot.endsAt)} · ${widget.businessName}',
                  style: TextStyle(color: c.textSecondary, fontSize: 13.5),
                ),
                const SizedBox(height: 6),
                Text(
                  'No deposit. Cancel any time before.',
                  style: TextStyle(color: c.textSecondary, fontSize: 12.5),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  key: const Key('confirm-booking'),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.textPrimary,
                    foregroundColor: c.surface,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  onPressed: () => Navigator.of(sheet).pop(true),
                  child: const Text(
                    'Book it',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (ok == true) await _book(slot);
  }

  Widget _booked(AzamanColors c, TableBooking b) => _card(
    c,
    key: const Key('just-booked'),
    children: [
      Row(
        children: [
          Icon(HugeIconsStroke.checkmarkCircle02, color: c.success, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Booked${b.tableLabel == null ? '' : ': ${b.tableLabel}'}',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        '${_dayText(b.startsAt)} at ${_hhmm(b.startsAt)} for ${b.partySize}. Ref ${b.ref}. When you arrive, staff seat you and your bill opens at the table.',
        style: TextStyle(color: c.textSecondary, fontSize: 13),
      ),
    ],
  );

  Widget _waitlist(AzamanColors c) {
    final p = _place;
    return _card(
      c,
      key: const Key('waitlist'),
      children: [
        _heading(
          c,
          'Waitlist',
          sub: p == null
              ? 'Here now without a booking? Join the line from your phone.'
              : null,
        ),
        if (p == null)
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: c.textPrimary,
                foregroundColor: homePanelFill(c.isDark),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),

              key: const Key('join-waitlist'),
              onPressed: _busy == null ? _join : null,
              child: Text('Join for $_party'),
            ),
          )
        else ...[
          Text(
            p.called
                ? 'Your table is ready. Go to the host.'
                : 'You are number ${p.position ?? '?'} in line, party of ${p.partySize}.',
            key: const Key('waitlist-place'),
            style: TextStyle(
              color: p.called ? c.success : c.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (p.quotedWaitMinutes != null && !p.called)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'About ${p.quotedWaitMinutes} minutes',
                style: TextStyle(color: c.textSecondary, fontSize: 13),
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('leave-waitlist'),
              style: TextButton.styleFrom(foregroundColor: c.textPrimary),
              onPressed: _busy == null ? _leave : null,
              child: const Text('Leave the line'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _myBookings(AzamanColors c) => _card(
    c,
    key: const Key('my-bookings'),
    children: [
      _heading(c, 'Your bookings here'),
      for (final b in _mine)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_dayText(b.startsAt)} · ${_hhmm(b.startsAt)}',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      [
                        '${b.partySize} ${b.partySize == 1 ? 'person' : 'people'}',
                        if (b.tableLabel != null) b.tableLabel!,
                        b.ref,
                      ].join(' · '),
                      style: TextStyle(color: c.textSecondary, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: Key('cancel-${b.id}'),
                onPressed: _busy == null ? () => _cancel(b) : null,
                child: Text('Cancel', style: TextStyle(color: c.danger)),
              ),
            ],
          ),
        ),
    ],
  );
}
