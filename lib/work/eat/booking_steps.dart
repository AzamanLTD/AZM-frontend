// lib/work/eat/booking_steps.dart
// =============================================================================
// A BOOKING TAKEN BY PHONE, or somebody at the door who will wait. One question
// at a time: how many, which day, what time, who. The times offered are the
// ones guests see; the restaurant may still take another.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/services/table_booking_service.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/eat/bookings_data.dart';
import 'package:azaman/work/eat/bookings_sheets.dart' show readBookingsAgain;

enum _Ask { people, day, time, who }

class PartySteps extends ConsumerStatefulWidget {
  const PartySteps({
    super.key,
    required this.businessId,
    required this.today,
    required this.day,
    this.waiting = false,
    this.onBooked,
  });

  final String businessId;
  final DateTime today;

  /// The day that was being looked at.
  final DateTime day;

  /// They are at the door: no day and no time.
  final bool waiting;
  final ValueChanged<DateTime>? onBooked;

  @override
  ConsumerState<PartySteps> createState() => _PartyStepsState();
}

class _PartyStepsState extends ConsumerState<PartySteps>
    with SavesOnce<PartySteps> {
  static const _more = 'More';
  static const _otherDay = 'Another day';

  final _number = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _note = TextEditingController();

  late final _order = widget.waiting
      ? const [_Ask.people, _Ask.who]
      : _Ask.values;
  late _Ask _step = _order.first;
  int? _party;
  bool _many = false;
  late DateTime _day = widget.day.isBefore(widget.today)
      ? widget.today
      : widget.day;
  String? _time;
  Future<BookingDay>? _times;

  @override
  void dispose() {
    for (final c in [_number, _name, _phone, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _ready => switch (_step) {
    _Ask.people => _party != null,
    _Ask.day => true,
    _Ask.time => _time != null,
    _Ask.who => _name.text.trim().length >= 2,
  };

  void _next() {
    if (_step != _order.last) {
      setState(() {
        error = null;
        _step = _order[_order.indexOf(_step) + 1];
        if (_step == _Ask.time) {
          _time = null;
          _times = ref
              .read(bookingDeskProvider)
              .times(business: widget.businessId, day: _day, party: _party!)
            // Said on the page; it may come before the page listens.
            ..ignore();
        }
      });
      return;
    }
    final desk = ref.read(bookingDeskProvider);
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final day = bookingDayText(_day, widget.today);
    save(
      () async {
        if (widget.waiting) {
          return desk.addWaiting(name: name, party: _party!, phone: phone);
        }
        final [hour, minute] = _time!.split(':').map(int.parse).toList();
        await desk.book(
          startsAt: _day.add(Duration(hours: hour, minutes: minute)),
          party: _party!,
          name: name,
          phone: phone,
          note: _note.text.trim(),
        );
      },
      done: widget.waiting
          ? '$name is on the list.'
          : '$day at $_time is booked for $name.',
      after: () {
        readBookingsAgain(ref);
        widget.onBooked?.call(_day);
      },
    );
  }

  void _back() => setState(() {
    error = null;
    _step = _order[_order.indexOf(_step) - 1];
  });

  Future<void> _askDay() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: widget.today,
      lastDate: widget.today.add(const Duration(days: 60)),
    );
    if (day != null && mounted) {
      setState(() => _day = DateTime.utc(day.year, day.month, day.day));
    }
  }

  Future<void> _askTime() async {
    final at = await askTime(context, _time ?? '19:00');
    if (at != null && mounted) setState(() => _time = at);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && _step == _order.first,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !busy) _back();
    },
    child: SettingsPage(
      title: widget.waiting ? 'Waiting for a table' : 'Take a booking',
      lower: (context, tone, look) => StepSlider(
        step: _step.index,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              switch (_step) {
                _Ask.people => 'How many people?',
                _Ask.day => 'Which day?',
                _Ask.time => 'What time?',
                _Ask.who => 'Who is it for?',
              },
              look: look,
              error: error,
              errorKey: const ValueKey('booking-error'),
            ),
            ...switch (_step) {
              _Ask.people => _people(tone, look),
              _Ask.day => [_days(tone)],
              _Ask.time => [_hours(tone, look)],
              _Ask.who => _who(tone, look),
            },
            StepButtons(
              nextKey: const ValueKey('booking-next'),
              look: look,
              label: _step != _order.last
                  ? 'Next'
                  : widget.waiting
                  ? 'Put on the list'
                  : 'Book it',
              busy: busy,
              onBack: _step == _order.first ? null : _back,
              onNext: _ready ? _next : null,
            ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _people(AzTwoTone tone, SettingsLook look) => [
    StepChips(
      tone: tone,
      keyName: 'party',
      all: [for (var n = 1; n <= 8; n++) '$n', _more],
      chosen: (one) => one == _more ? _many : !_many && one == '$_party',
      onTap: (one) => setState(() {
        _many = one == _more;
        _party = _many ? int.tryParse(_number.text) : int.parse(one);
      }),
    ),
    if (_many)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: StepField(
          key: const ValueKey('party-number'),
          tone: tone,
          look: look,
          controller: _number,
          label: 'People',
          autofocus: true,
          keyboard: TextInputType.number,
          only: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(2),
          ],
          onChanged: () => setState(() {
            final n = int.tryParse(_number.text) ?? 0;
            _party = n < 1 ? null : n;
          }),
        ),
      ),
  ];

  Widget _days(AzTwoTone tone) {
    final near = {
      for (var i = 0; i < 6; i++)
        bookingDayText(widget.today.add(Duration(days: i)), widget.today):
            widget.today.add(Duration(days: i)),
    };
    final said = bookingDayText(_day, widget.today);
    return StepChips(
      tone: tone,
      keyName: 'day',
      all: [...near.keys, if (!near.containsKey(said)) said, _otherDay],
      chosen: (one) => one == said,
      onTap: (one) {
        if (one == _otherDay) {
          _askDay();
        } else if (near[one] case final day?) {
          setState(() => _day = day);
        }
      },
    );
  }

  Widget _hours(AzTwoTone tone, SettingsLook look) => FutureBuilder<BookingDay>(
    future: _times,
    builder: (context, read) {
      Widget words(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        child: Text(
          text,
          key: const ValueKey('time-words'),
          style: TextStyle(color: look.groundInk, fontSize: 14, height: 1.4),
        ),
      );
      if (read.connectionState != ConnectionState.done) {
        return words('Looking for free tables…');
      }
      final day = read.data;
      final free = [
        for (final s in day?.slots ?? const <BookingSlot>[])
          if (s.available) clockOf(s.startsAt),
      ];
      // With bookings in the app switched off there are no times to show, and
      // the restaurant still takes one by phone.
      final off = switch (read.error) {
        ApiException(code: 'BOOKINGS_OFF') => true,
        _ => false,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (day != null && day.tooLarge)
            words(
              'Your largest table seats ${day.largestTable}. '
              'Take it as two bookings.',
            )
          else if (day != null && free.isEmpty)
            words('No table is free at the usual times.')
          else if (read.hasError && !off)
            words('The free times could not be read. You can still set one.'),
          if (day?.tooLarge != true)
            StepChips(
              tone: tone,
              keyName: 'time',
              all: [
                ...free,
                if (_time != null && !free.contains(_time)) _time!,
                if (free.isEmpty) 'Set the time' else 'Another time',
              ],
              chosen: (one) => one == _time,
              onTap: (one) => one.contains(':')
                  ? setState(() => _time = one)
                  : _askTime(),
            ),
        ],
      );
    },
  );

  List<Widget> _who(AzTwoTone tone, SettingsLook look) {
    void typed() => setState(() => error = null);
    return [
      StepField(
        key: const ValueKey('guest-name'),
        tone: tone,
        look: look,
        controller: _name,
        label: 'Name',
        capitals: TextCapitalization.words,
        autofocus: true,
        onChanged: typed,
      ),
      const SizedBox(height: 10),
      StepField(
        key: const ValueKey('guest-number'),
        tone: tone,
        look: look,
        controller: _phone,
        label: 'Phone (optional)',
        keyboard: TextInputType.phone,
        only: [LengthLimitingTextInputFormatter(20)],
        onChanged: typed,
        onDone: widget.waiting && _ready ? _next : null,
      ),
      if (!widget.waiting) ...[
        const SizedBox(height: 10),
        StepField(
          key: const ValueKey('guest-note'),
          tone: tone,
          look: look,
          controller: _note,
          label: 'Anything to know? (optional)',
          lines: 3,
          onChanged: typed,
        ),
      ],
    ];
  }
}
