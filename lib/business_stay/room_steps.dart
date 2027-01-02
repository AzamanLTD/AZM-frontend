// lib/business_stay/room_steps.dart
// =============================================================================
// A ROOM, ONE QUESTION AT A TIME
//
//   number   its number or name, or the first and last of several alike
//   type     Standard, Deluxe, or the hotel's own word
//   sleeps   how many people
//   beds     what beds are in it
//   price    what a night costs
//
// Adding asks these five and saves once, at the end. Correcting opens on the
// one thing that was tapped. CloseRoomSteps closes a room for some days.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_stay/room_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum RoomQuestion { number, type, sleeps, beds, price, weekend, day, has }

class RoomSteps extends ConsumerStatefulWidget {
  const RoomSteps.add({
    super.key,
    required this.businessId,
    this.types = const [],
  }) : room = null,
       only = null;

  const RoomSteps.correct({
    super.key,
    required this.businessId,
    required Room this.room,
    required RoomQuestion this.only,
  }) : types = const [];

  final String businessId;
  final Room? room;

  /// The one thing being corrected; null when adding.
  final RoomQuestion? only;

  /// The types this hotel has already.
  final List<String> types;

  @override
  ConsumerState<RoomSteps> createState() => _RoomStepsState();
}

class _RoomStepsState extends ConsumerState<RoomSteps> {
  static const _order = [
    RoomQuestion.number,
    RoomQuestion.type,
    RoomQuestion.sleeps,
    RoomQuestion.beds,
    RoomQuestion.price,
  ];
  static const _types = ['Standard', 'Deluxe', 'Executive', 'Suite', 'Family'];
  static const _beds = [
    'One double bed',
    'One king bed',
    'Two single beds',
    'One single bed',
  ];
  static const _things = [
    'Air conditioner',
    'Fan',
    'Wi-Fi',
    'TV',
    'Hot water',
    'Own bathroom',
    'Shared bathroom',
    'Fridge',
    'Balcony',
    'Work desk',
    'Kitchen',
    'Kitchenette',
    'Shared kitchen',
    'Step-free access',
    'Safe',
    'Breakfast included',
  ];

  Room? get _room => widget.room;
  late RoomQuestion _step = widget.only ?? _order.first;
  late final _number = TextEditingController(text: _room?.number);
  final _last = TextEditingController();
  late final _type = TextEditingController(
    text: _room == null ? null : typeName(_room!.type),
  );
  late final _sleeps = TextEditingController(text: _room?.sleeps?.toString());
  late final _bed = TextEditingController(text: _room?.beds);
  late final _price = TextEditingController(
    text: switch (widget.only) {
      RoomQuestion.weekend => _room?.weekendPrice,
      RoomQuestion.day => _room?.dayPrice,
      _ => _room?.nightPrice,
    },
  );
  late final Set<String> _has = {...?_room?.has};
  final _more = TextEditingController();

  bool _several = false;
  bool _busy = false;
  String? _error;

  bool get _adding => _room == null;
  bool get _mayBeEmpty =>
      _step == RoomQuestion.weekend || _step == RoomQuestion.day;

  @override
  void dispose() {
    for (final c in [_number, _last, _type, _sleeps, _bed, _price, _more]) {
      c.dispose();
    }
    super.dispose();
  }

  int? get _from => int.tryParse(_number.text.trim());
  int? get _to => int.tryParse(_last.text.trim());

  bool get _priced {
    final typed = twoPlaces(_price.text);
    return typed != null && double.parse(typed) > 0;
  }

  bool get _answered => switch (_step) {
    RoomQuestion.number =>
      _several
          ? _from != null && _to != null && _from! > 0 && _to! > _from!
          : _number.text.trim().isNotEmpty,
    RoomQuestion.type => _type.text.trim().isNotEmpty,
    RoomQuestion.sleeps =>
      (int.tryParse(_sleeps.text) ?? 0) >= 1 &&
          (int.tryParse(_sleeps.text) ?? 0) <= 50,
    RoomQuestion.beds || RoomQuestion.has => true,
    RoomQuestion.price => _priced,
    RoomQuestion.weekend ||
    RoomQuestion.day => _price.text.trim().isEmpty || _priced,
  };

  String? get _typed =>
      _price.text.trim().isEmpty ? null : twoPlaces(_price.text);

  /// A type kept as the hotel's rooms have it already, so "Deluxe" and
  /// "DELUXE" never become two types.
  String get _typeSent {
    final said = _type.text.trim();
    final had = _room?.type;
    if (had != null && typeName(had) == said) return had;
    final all = ref.read(roomsProvider(widget.businessId)).valueOrNull;
    for (final r in all ?? const <Room>[]) {
      if (typeName(r.type).toLowerCase() == said.toLowerCase()) return r.type;
    }
    return said;
  }

  Json _fields(RoomQuestion q) => switch (q) {
    RoomQuestion.number =>
      _several
          ? {'startNumber': _from, 'endNumber': _to}
          : {'roomNumber': _number.text.trim()},
    RoomQuestion.type => {'roomType': _typeSent},
    RoomQuestion.sleeps => {'capacity': int.parse(_sleeps.text)},
    RoomQuestion.beds => {
      'bedConfig': _bed.text.trim().isEmpty ? null : _bed.text.trim(),
    },
    RoomQuestion.price => {'basePriceGhs': _typed},
    RoomQuestion.weekend => {'weekendPriceGhs': _typed},
    RoomQuestion.day => {'dayPriceGhs': _typed},
    RoomQuestion.has => {
      'amenities': [
        ..._has,
        if (_more.text.trim().isNotEmpty) _more.text.trim(),
      ],
    },
  };

  void _back() => setState(() {
    _error = null;
    _step = _order[_order.indexOf(_step) - 1];
  });

  void _next() {
    if (!_answered || _busy) return;
    if (_adding && _step != _order.last) {
      setState(() {
        _error = null;
        _step = _order[_order.indexOf(_step) + 1];
      });
      return;
    }
    _save();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final api = ref.read(roomApiProvider(widget.businessId));
    var done = 'Saved.';
    try {
      if (!_adding) {
        await api.correct(_room!.id, _fields(_step));
      } else {
        final all = {for (final q in _order) ..._fields(q)};
        if (_several) {
          final answer = await api.addSeveral(all);
          done = [
            answer.made == 1
                ? '1 room is added.'
                : '${answer.made ?? '—'} rooms are added.',
            if (answer.had.isNotEmpty)
              'You had ${answer.had.join(', ')} already.',
          ].join(' ');
        } else {
          await api.add(all);
          done = 'The room is added.';
        }
      }
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      ref.invalidate(roomsProvider(widget.businessId));
      final code = e is ApiException ? e.code : null;
      setState(() {
        _busy = false;
        _error = plainError(e);
        if (_adding &&
            const {
              'ROOM_NUMBER_TAKEN',
              'ROOM_RETIRED',
              'ROOM_NUMBER_REQUIRED',
            }.contains(code)) {
          _step = RoomQuestion.number;
        }
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    ref.invalidate(roomsProvider(widget.businessId));
    say(context, done);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && (!_adding || _step == _order.first),
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_busy) _back();
    },
    child: SettingsPage(
      title: _room?.name ?? 'Add a room',
      lower: (context, tone, look) => StepSlider(
        step: _step.index,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StepQuestion(
              _asks,
              look: look,
              under: _under,
              error: _error,
              errorKey: const ValueKey('room-error'),
            ),
            ..._answers(tone, look),
            StepButtons(
              nextKey: const ValueKey('room-next'),
              look: look,
              label: !_adding
                  ? _mayBeEmpty && _price.text.trim().isEmpty && _hadOwnPrice
                        ? 'Take the price away'
                        : 'Save'
                  : _step == _order.last
                  ? _several
                        ? 'Add ${_to! - _from! + 1} rooms'
                        : 'Add the room'
                  : 'Next',
              busy: _busy,
              onBack: _adding && _step != _order.first ? _back : null,
              onNext: _answered ? _next : null,
            ),
          ],
        ),
      ),
    ),
  );

  bool get _hadOwnPrice => _step == RoomQuestion.weekend
      ? _room?.weekendPrice != null
      : _room?.dayPrice != null;

  String get _asks => switch (_step) {
    RoomQuestion.number =>
      _several ? 'Which numbers?' : 'What is its number or name?',
    RoomQuestion.type => 'What type is it?',
    RoomQuestion.sleeps => 'How many people sleep in it?',
    RoomQuestion.beds => 'What beds are in it?',
    RoomQuestion.price => 'What does a night cost?',
    RoomQuestion.weekend => 'What does a weekend night cost?',
    RoomQuestion.day => 'What does it cost for the day?',
    RoomQuestion.has => 'What does the room have?',
  };

  String? get _under => switch (_step) {
    RoomQuestion.weekend =>
      'Leave it empty for the same price as other nights.',
    RoomQuestion.day =>
      'For a guest who comes and leaves the same day. Leave it empty if you '
          'do not let this room for the day.',
    RoomQuestion.price || RoomQuestion.type when _several =>
      'The same for all ${_to! - _from! + 1} rooms.',
    _ => null,
  };

  List<Widget> _answers(AzTwoTone tone, SettingsLook look) => switch (_step) {
    RoomQuestion.number => [
      _field(
        tone,
        look,
        'room-number',
        _number,
        _several ? 'First number' : 'For example 101',
        keyboard: _several ? TextInputType.number : null,
        last: !_several,
      ),
      if (_several) ...[
        const SizedBox(height: 10),
        _field(
          tone,
          look,
          'room-last',
          _last,
          'Last number',
          keyboard: TextInputType.number,
          last: true,
        ),
      ],
      if (_adding)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SettingsButton(
              key: const ValueKey('room-several'),
              look: look,
              label: _several ? 'Only one room' : 'Several rooms alike',
              onTap: () => setState(() {
                _several = !_several;
                _error = null;
              }),
            ),
          ),
        ),
    ],
    RoomQuestion.type => [
      StepChips(
        tone: tone,
        keyName: 'room-type',
        all: {...widget.types, ..._types}.toList(),
        chosen: (t) => t.toLowerCase() == _type.text.trim().toLowerCase(),
        onTap: (t) => setState(() => _type.text = t),
      ),
      const SizedBox(height: 12),
      _field(tone, look, 'room-type', _type, 'Or your own word', last: true),
    ],
    RoomQuestion.sleeps => [
      StepChips(
        tone: tone,
        keyName: 'room-sleeps',
        all: const ['1', '2', '3', '4', '5', '6'],
        chosen: (n) => n == _sleeps.text,
        onTap: (n) => setState(() => _sleeps.text = n),
      ),
      const SizedBox(height: 12),
      _field(
        tone,
        look,
        'room-sleeps',
        _sleeps,
        'Or type the number',
        keyboard: TextInputType.number,
        only: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(2),
        ],
        last: true,
      ),
    ],
    RoomQuestion.beds => [
      StepChips(
        tone: tone,
        keyName: 'room-beds',
        all: _beds,
        chosen: (b) => b == _bed.text.trim(),
        onTap: (b) =>
            setState(() => _bed.text = _bed.text.trim() == b ? '' : b),
      ),
      const SizedBox(height: 12),
      _field(tone, look, 'room-beds', _bed, 'Or say it yourself', last: true),
    ],
    RoomQuestion.price || RoomQuestion.weekend || RoomQuestion.day => [
      StepField(
        key: const ValueKey('room-price'),
        tone: tone,
        look: look,
        controller: _price,
        label: 'Price',
        prefix: 'GH₵ ',
        size: 24,
        autofocus: true,
        keyboard: const TextInputType.numberWithOptions(decimal: true),
        only: [cedisTyped],
        onChanged: () => setState(() => _error = null),
        onDone: _next,
      ),
    ],
    RoomQuestion.has => [
      StepChips(
        tone: tone,
        keyName: 'room-has',
        all: {
          for (final item in _things)
            if (!(item == 'Own bathroom' && _has.contains('Private bathroom')))
              item,
          ..._has,
        }.toList(),
        chosen: _has.contains,
        onTap: (t) => setState(() {
          if (_has.remove(t)) return;
          const baths = {'Private bathroom', 'Own bathroom', 'Shared bathroom'};
          if (baths.contains(t)) _has.removeWhere(baths.contains);
          _has.add(t);
        }),
      ),
      const SizedBox(height: 12),
      _field(tone, look, 'room-has', _more, 'Something else', last: true),
    ],
  };

  Widget _field(
    AzTwoTone tone,
    SettingsLook look,
    String key,
    TextEditingController controller,
    String label, {
    TextInputType? keyboard,
    List<TextInputFormatter>? only,
    bool last = false,
  }) => StepField(
    key: ValueKey(key),
    tone: tone,
    look: look,
    controller: controller,
    label: label,
    keyboard: keyboard,
    only:
        only ??
        (keyboard == TextInputType.number
            ? [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(5),
              ]
            : null),
    onChanged: () => setState(() => _error = null),
    onDone: last ? _next : null,
  );
}

/// Which days, then why. A room with a booking on those days is refused, and
/// the server says so.
class CloseRoomSteps extends ConsumerStatefulWidget {
  const CloseRoomSteps({
    super.key,
    required this.businessId,
    required this.room,
  });

  final String businessId;
  final Room room;

  @override
  ConsumerState<CloseRoomSteps> createState() => _CloseRoomStepsState();
}

class _CloseRoomStepsState extends ConsumerState<CloseRoomSteps> {
  static const _reasons = ['Repairs', 'Painting', 'Kept for somebody'];

  DateTimeRange? _days;
  final _why = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final today = ghanaToday();
    final days = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(today.year + 2, today.month, today.day),
      initialDateRange: _days,
      helpText: 'First and last day closed',
      saveText: 'Done',
    );
    if (days == null || !mounted) return;
    setState(() {
      _days = days;
      _error = null;
    });
  }

  Future<void> _close() async {
    final days = _days;
    if (days == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final why = _why.text.trim();
    try {
      await ref
          .read(roomApiProvider(widget.businessId))
          .close(
            widget.room.id,
            first: days.start,
            last: days.end,
            reason: why.isEmpty ? null : why,
          );
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        _error = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    ref.invalidate(roomsProvider(widget.businessId));
    say(context, '${widget.room.name} is closed for those days.');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final days = _days;
    return SettingsPage(
      title: widget.room.name,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            'Which days is it closed?',
            look: look,
            under: 'Nobody can book it on those days, the last one too.',
            error: _error,
            errorKey: const ValueKey('close-error'),
          ),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('close-days'),
                look: look,
                icon: HugeIconsStroke.calendar03,
                title: 'Days',
                value: days == null
                    ? 'Choose'
                    : days.start == days.end
                    ? shortDay.format(days.start)
                    : '${shortDay.format(days.start)} to '
                          '${shortDay.format(days.end)}',
                onTap: _busy ? null : _pick,
              ),
            ],
          ),
          if (days != null) ...[
            const SizedBox(height: 14),
            StepChips(
              tone: tone,
              keyName: 'close-why',
              all: _reasons,
              chosen: (r) => r == _why.text.trim(),
              onTap: (r) =>
                  setState(() => _why.text = _why.text.trim() == r ? '' : r),
            ),
            const SizedBox(height: 12),
            StepField(
              key: const ValueKey('close-why'),
              tone: tone,
              look: look,
              controller: _why,
              label: 'Why, for your own staff',
              onChanged: () => setState(() {}),
              onDone: _close,
            ),
          ],
          StepButtons(
            nextKey: const ValueKey('close-do'),
            look: look,
            label: 'Close the room',
            busy: _busy,
            onNext: days == null ? null : _close,
          ),
        ],
      ),
    );
  }
}
