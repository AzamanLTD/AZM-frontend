// lib/business_stay/price_steps.dart
// =============================================================================
// THE QUESTIONS BEHIND THE PRICES PAGE, one at a time:
//
//   PriceStep           one price for one room, one type or every room
//   WeekendNightsStep   which nights have the weekend price
//   DayHoursSteps       from when until when a room is let for the day, and,
//                       when the hotel never said, when night guests come and
//                       leave: one room is let for both on one date
//   SpecialNightSteps   which nights, which rooms, what they cost
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_stay/room_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Saves once and leaves the page; a refusal stays on it, in words.
mixin _Saves<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool busy = false;
  String? error;

  Future<void> save(
    String businessId,
    Future<void> Function(RoomApi api) act,
    String done,
  ) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await act(ref.read(roomApiProvider(businessId)));
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        busy = false;
        error = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    ref.invalidate(roomsProvider(businessId));
    ref.invalidate(hotelChoicesProvider(businessId));
    ref.invalidate(specialNightsProvider(businessId));
    say(context, done);
    Navigator.of(context).pop();
  }
}

/// A price to type, big, in cedis.
class _PriceField extends StatelessWidget {
  const _PriceField({
    required this.tone,
    required this.look,
    required this.price,
    required this.onChanged,
    required this.onDone,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final TextEditingController price;
  final VoidCallback onChanged;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => StepField(
    key: const ValueKey('price-typed'),
    tone: tone,
    look: look,
    controller: price,
    label: 'Price',
    prefix: 'GH₵ ',
    size: 24,
    autofocus: true,
    keyboard: const TextInputType.numberWithOptions(decimal: true),
    only: [cedisTyped],
    onChanged: onChanged,
    onDone: onDone,
  );
}

String? _typed(TextEditingController c) {
  final price = twoPlaces(c.text);
  return price != null && double.parse(price) > 0 ? price : null;
}

class PriceStep extends ConsumerStatefulWidget {
  const PriceStep({
    super.key,
    required this.businessId,
    required this.type,
    required this.kinds,
  });

  final String businessId;
  final RoomType type;

  /// The prices it may be for; with more than one, which is asked first.
  final List<PriceKind> kinds;

  @override
  ConsumerState<PriceStep> createState() => _PriceStepState();
}

class _PriceStepState extends ConsumerState<PriceStep> with _Saves {
  late PriceKind? _kind = widget.kinds.length == 1 ? widget.kinds.single : null;
  late final _price = TextEditingController(
    text: _kind == null ? null : widget.type.price(_kind!),
  );

  bool get _empty => _price.text.trim().isEmpty;
  bool get _mayClear =>
      _kind != PriceKind.night &&
      widget.type.rooms.any((r) => _kind!.of(r) != null);
  bool get _asksKind => widget.kinds.length > 1;

  void _choose(PriceKind? kind) => setState(() {
    error = null;
    _kind = kind;
    _price.text = kind == null ? '' : widget.type.price(kind) ?? '';
  });

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  void _save() {
    final price = _typed(_price);
    if (price == null && !(_empty && _mayClear)) return;
    save(
      widget.businessId,
      (api) => api.setPrice(_kind!, widget.type.meant, price),
      'Saved. Bookings already made keep their price.',
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && (!_asksKind || _kind == null),
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !busy) _choose(null);
    },
    child: SettingsPage(
      title: widget.type.name,
      lower: (context, tone, look) => StepSlider(
        step: _asksKind && _kind != null ? 1 : 0,
        child: switch (_kind) {
          null => _whichPrice(tone, look),
          final kind => _howMuch(tone, look, kind),
        },
      ),
    ),
  );

  Widget _whichPrice(AzTwoTone tone, SettingsLook look) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion('Which price?', look: look),
      for (final k in widget.kinds)
        ChoiceCard(
          key: ValueKey('price-kind-${k.sent}'),
          tone: tone,
          title: switch (k) {
            PriceKind.night => 'A night',
            PriceKind.weekend => 'A weekend night',
            PriceKind.day => 'For the day',
          },
          chosen: false,
          onTap: () => _choose(k),
        ),
    ],
  );

  Widget _howMuch(AzTwoTone tone, SettingsLook look, PriceKind kind) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StepQuestion(
        switch (kind) {
          PriceKind.night => 'What does a night cost?',
          PriceKind.weekend => 'What does a weekend night cost?',
          PriceKind.day => 'What does a room cost for the day?',
        },
        look: look,
        under: widget.type.differ(kind)
            ? '${widget.type.isEvery ? 'Your rooms' : 'Your rooms of this type'} '
                  'have different prices now. This one price takes their '
                  'place.'
            : switch (kind) {
                PriceKind.night => null,
                PriceKind.weekend =>
                  'Leave it empty for the same price as other nights.',
                PriceKind.day =>
                  'Leave it empty if you do not let ${widget.type.isOne
                      ? 'this room'
                      : widget.type.isEvery
                      ? 'rooms'
                      : 'this type'} for the day.',
              },
        error: error,
        errorKey: const ValueKey('price-error'),
      ),
      _PriceField(
        tone: tone,
        look: look,
        price: _price,
        onChanged: () => setState(() => error = null),
        onDone: _save,
      ),
      StepButtons(
        nextKey: const ValueKey('price-save'),
        look: look,
        label: _empty && _mayClear ? 'Take the price away' : 'Save',
        busy: busy,
        onBack: _asksKind ? () => _choose(null) : null,
        onNext: _typed(_price) != null || (_empty && _mayClear) ? _save : null,
      ),
    ],
  );
}

class WeekendNightsStep extends ConsumerStatefulWidget {
  const WeekendNightsStep({
    super.key,
    required this.businessId,
    required this.choices,
  });

  final String businessId;
  final HotelChoices choices;

  @override
  ConsumerState<WeekendNightsStep> createState() => _WeekendNightsStepState();
}

class _WeekendNightsStepState extends ConsumerState<WeekendNightsStep>
    with _Saves {
  late final _nights = {...widget.choices.weekendNights};

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Weekend price',
    lower: (context, tone, look) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepQuestion(
          'Which nights are your weekend?',
          look: look,
          under: 'Friday means the guest sleeps on Friday night.',
          error: error,
          errorKey: const ValueKey('price-error'),
        ),
        StepChips(
          tone: tone,
          keyName: 'night',
          all: [...nightNames.skip(1), nightNames.first],
          chosen: (n) => _nights.contains(nightNames.indexOf(n)),
          onTap: (n) => setState(() {
            final i = nightNames.indexOf(n);
            error = null;
            _nights.contains(i) ? _nights.remove(i) : _nights.add(i);
          }),
        ),
        StepButtons(
          nextKey: const ValueKey('price-save'),
          look: look,
          label: 'Save',
          busy: busy,
          onNext: _nights.isEmpty
              ? null
              : () => save(
                  widget.businessId,
                  (api) =>
                      api.choose({'weekendNights': _nights.toList()..sort()}),
                  'Saved.',
                ),
        ),
      ],
    ),
  );
}

class DayHoursSteps extends ConsumerStatefulWidget {
  const DayHoursSteps({
    super.key,
    required this.businessId,
    required this.choices,
    this.onlyNightTimes = false,
  });

  final String businessId;
  final HotelChoices choices;

  /// Only when night guests come and leave.
  final bool onlyNightTimes;

  @override
  ConsumerState<DayHoursSteps> createState() => _DayHoursStepsState();
}

class _DayHoursStepsState extends ConsumerState<DayHoursSteps> with _Saves {
  late String? _from = widget.choices.dayFrom;
  late String? _until = widget.choices.dayUntil;
  late String? _in = widget.choices.checkIn;
  late String? _out = widget.choices.checkOut;
  late bool _night = widget.onlyNightTimes;

  bool get _turningOn => !widget.onlyNightTimes && !widget.choices.dayOn;

  /// Asked only when the hotel never said them.
  bool get _asksNight =>
      widget.choices.checkIn == null || widget.choices.checkOut == null;

  Future<void> _pick(
    String? now,
    String start,
    ValueChanged<String> set,
  ) async {
    final at = await askTime(context, now ?? start);
    if (at == null || !mounted) return;
    setState(() {
      error = null;
      set(at);
    });
  }

  void _next() {
    if (!_night && _asksNight) {
      setState(() {
        _night = true;
        error = null;
      });
      return;
    }
    save(
      widget.businessId,
      (api) => api.choose({
        if (!widget.onlyNightTimes) ...{
          'dayStayOn': true,
          'dayStayFrom': _from,
          'dayStayUntil': _until,
        },
        if (_night) ...{'checkInTime': _in, 'checkOutTime': _out},
      }),
      _turningOn
          ? 'On. Now say what each type of room costs for the day.'
          : 'Saved.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final wrong =
        !_night &&
        _from != null &&
        _until != null &&
        _from!.compareTo(_until!) >= 0;
    final ready = _night
        ? _in != null && _out != null
        : _from != null && _until != null && !wrong;
    return PopScope(
      canPop: !busy && (widget.onlyNightTimes || !_night),
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !busy) setState(() => _night = false);
      },
      child: SettingsPage(
        title: widget.onlyNightTimes ? 'Check-in' : 'Rooms for the day',
        lower: (context, tone, look) => StepSlider(
          step: _night ? 1 : 0,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StepQuestion(
                _night
                    ? 'When do night guests come and leave?'
                    : 'From when until when?',
                look: look,
                under: _night
                    ? widget.onlyNightTimes
                          ? 'Guests see these times on their booking.'
                          : 'One room can be let for the day and again for '
                                'that night, when the times do not touch.'
                    : 'The guest comes and leaves between these times.',
                error:
                    error ??
                    (wrong ? 'It must end later than it begins.' : null),
                errorKey: const ValueKey('price-error'),
              ),
              SettingsCard(
                tone: tone,
                children: _night
                    ? [
                        _time(look, 'time-in', 'They can come from', _in, () {
                          _pick(_in, '14:00', (t) => _in = t);
                        }),
                        _time(look, 'time-out', 'They leave by', _out, () {
                          _pick(_out, '11:00', (t) => _out = t);
                        }),
                      ]
                    : [
                        _time(look, 'time-from', 'From', _from, () {
                          _pick(_from, '09:00', (t) => _from = t);
                        }),
                        _time(look, 'time-until', 'Until', _until, () {
                          _pick(_until, '17:00', (t) => _until = t);
                        }),
                      ],
              ),
              if (wrong
                      ? null
                      : HotelChoices.clash(
                          from: widget.onlyNightTimes && !widget.choices.dayOn
                              ? null
                              : _from,
                          until: _until,
                          checkIn: _in,
                          checkOut: _out,
                        )
                  case final why?)
                Padding(
                  key: const ValueKey('price-clash'),
                  padding: const EdgeInsets.only(top: 6),
                  child: SettingsNote(why, look: look),
                ),
              StepButtons(
                nextKey: const ValueKey('price-save'),
                look: look,
                label: !_night && _asksNight
                    ? 'Next'
                    : _turningOn
                    ? 'Turn it on'
                    : 'Save',
                busy: busy,
                onBack: _night && !widget.onlyNightTimes
                    ? () => setState(() => _night = false)
                    : null,
                onNext: ready ? _next : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _time(
    SettingsLook look,
    String key,
    String title,
    String? at,
    VoidCallback pick,
  ) => SettingsRow(
    key: ValueKey(key),
    look: look,
    icon: HugeIconsStroke.clock01,
    title: title,
    value: at ?? 'Choose',
    onTap: busy ? null : pick,
  );
}

class SpecialNightSteps extends ConsumerStatefulWidget {
  const SpecialNightSteps({
    super.key,
    required this.businessId,
    required this.types,
  });

  final String businessId;
  final List<RoomType> types;

  @override
  ConsumerState<SpecialNightSteps> createState() => _SpecialNightStepsState();
}

class _SpecialNightStepsState extends ConsumerState<SpecialNightSteps>
    with _Saves {
  static const _why = ['Christmas', 'New Year', 'Easter', 'Festival', 'Offer'];

  int _step = 0;
  DateTimeRange? _nights;

  /// Null for every room.
  RoomType? _type;
  final _price = TextEditingController();
  String? _note;

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  /// With one type there is nothing to choose.
  bool get _asksRooms => widget.types.length > 1;

  Future<void> _pick() async {
    final today = ghanaToday();
    final nights = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(today.year + 2, today.month, today.day),
      initialDateRange: _nights,
      helpText: 'First and last night',
      saveText: 'Done',
    );
    if (nights != null && mounted) {
      setState(() {
        error = null;
        _nights = nights;
      });
    }
  }

  String get _nightsWords {
    final n = _nights;
    if (n == null) return 'Choose';
    return n.start == n.end
        ? shortDay.format(n.start)
        : '${shortDay.format(n.start)} to ${shortDay.format(n.end)}';
  }

  void _back() => setState(() {
    error = null;
    _step = _step == 2 && _asksRooms ? 1 : 0;
  });

  void _save() {
    final price = _typed(_price);
    final nights = _nights;
    if (price == null || nights == null) return;
    final type = _type;
    save(
      widget.businessId,
      (api) => api.setNights(
        type == null ? const RoomsMeant.all() : RoomsMeant.type(type.type),
        first: nights.start,
        last: nights.end,
        price: price,
        note: _note,
      ),
      'Saved. Bookings already made keep their price.',
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && _step == 0,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !busy) _back();
    },
    child: SettingsPage(
      title: 'Special nights',
      lower: (context, tone, look) => StepSlider(
        step: _step,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: switch (_step) {
            0 => [
              StepQuestion('Which nights?', look: look),
              SettingsCard(
                tone: tone,
                children: [
                  SettingsRow(
                    key: const ValueKey('special-nights'),
                    look: look,
                    icon: HugeIconsStroke.calendar03,
                    title: 'First to last night',
                    value: _nightsWords,
                    onTap: _pick,
                  ),
                ],
              ),
              StepButtons(
                nextKey: const ValueKey('special-next'),
                look: look,
                label: 'Next',
                onNext: _nights == null
                    ? null
                    : () => setState(() => _step = _asksRooms ? 1 : 2),
              ),
            ],
            1 => [
              StepQuestion('Which rooms?', look: look, under: _nightsWords),
              ChoiceCard(
                key: const ValueKey('special-all'),
                tone: tone,
                title: 'Every room',
                chosen: false,
                onTap: () => setState(() {
                  _type = null;
                  _step = 2;
                }),
              ),
              for (final t in widget.types)
                ChoiceCard(
                  key: ValueKey('special-type-${t.type}'),
                  tone: tone,
                  title: t.name,
                  words: t.price(PriceKind.night) == null
                      ? ''
                      : 'Usually ${cedis(t.price(PriceKind.night))}',
                  chosen: false,
                  onTap: () => setState(() {
                    _type = t;
                    _step = 2;
                  }),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 12),
                child: SettingsButton(look: look, label: 'Back', onTap: _back),
              ),
            ],
            _ => [
              StepQuestion(
                'What does a night cost then?',
                look: look,
                under:
                    '${_type?.name ?? (_asksRooms ? 'Every room' : widget.types.single.name)}, '
                    '$_nightsWords',
                error: error,
                errorKey: const ValueKey('price-error'),
              ),
              _PriceField(
                tone: tone,
                look: look,
                price: _price,
                onChanged: () => setState(() => error = null),
                onDone: _save,
              ),
              const SizedBox(height: 14),
              StepChips(
                tone: tone,
                keyName: 'special-why',
                all: _why,
                chosen: (w) => w == _note,
                onTap: (w) => setState(() => _note = _note == w ? null : w),
              ),
              StepButtons(
                nextKey: const ValueKey('price-save'),
                look: look,
                label: 'Save',
                busy: busy,
                onBack: _back,
                onNext: _typed(_price) == null ? null : _save,
              ),
            ],
          },
        ),
      ),
    ),
  );
}
