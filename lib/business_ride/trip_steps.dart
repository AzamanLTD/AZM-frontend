// lib/business_ride/trip_steps.dart
// =============================================================================
// MAKING TRIPS FROM A ROUTE
//
//   route     which one, or a new one
//   often     once, or every day for a week or two
//   day       the day, or the first one
//   time …    only what the route does not say yet: time, vehicle, price
//   look      everything in one place; a tap changes it; one button makes it
//
// Many trips take the times, the vehicle and the price kept on the route, so
// what is changed here is kept there first, and the page says so.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/route_steps.dart';
import 'package:azaman/business_ride/routes_screen.dart' show byName;
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_change_steps.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/business_ride/vehicle_data.dart' show Vehicle;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum _Ask { route, often, day, time, vehicle, price, look }

/// Leaves with the first day the trips are on.
class TripSteps extends ConsumerStatefulWidget {
  const TripSteps({
    super.key,
    required this.businessId,
    required this.day,
    this.route,
  });

  final String businessId;

  /// The day that was being looked at.
  final DateTime day;

  /// Already chosen, when it starts from a route.
  final RideRoute? route;

  @override
  ConsumerState<TripSteps> createState() => _TripStepsState();
}

class _TripStepsState extends ConsumerState<TripSteps> with SavesOnce {
  RideRoute? _route;
  int? _days;
  late DateTime _day;
  Set<String> _times = {};
  Vehicle? _vehicle;
  final _price = TextEditingController();
  _Ask _ask = _Ask.route;

  /// Something on the last page is being changed: back there after it.
  bool _changing = false;
  MadeTrips? _made;

  bool get _once => _days == 1;
  String? get _fare => rideFare(_price.text);
  List<String> get _sorted => _times.toList()..sort();

  @override
  void initState() {
    super.initState();
    final today = dayOf(ref.read(rideNowProvider)());
    _day = widget.day.isBefore(today) ? today : widget.day;
    if (widget.route case final r?) {
      _take(r);
      _ask = _Ask.often;
    }
  }

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  void _take(RideRoute r) {
    _route = r;
    _times = {...r.times};
    // A vehicle off the road cannot go: another one is asked for.
    _vehicle = r.vehicle?.isOffRoad ?? true ? null : r.vehicle;
    _price.text = r.fare ?? '';
  }

  bool _known(_Ask ask) => switch (ask) {
    _Ask.time => _once ? _times.length == 1 : _times.isNotEmpty,
    _Ask.vehicle => _vehicle != null,
    _Ask.price => _fare != null,
    _ => false,
  };

  void _go(_Ask ask) => setState(() {
    _ask = ask;
    error = null;
  });

  /// To the next question that has no answer yet.
  void _next() {
    var i = _changing ? _Ask.look.index : _ask.index + 1;
    while (_known(_Ask.values[i])) {
      i++;
    }
    _changing = false;
    _go(_Ask.values[i]);
  }

  void _back() {
    if (_changing) {
      _changing = false;
      _go(_Ask.look);
    } else {
      _go(_ask == _Ask.look ? _Ask.day : _Ask.values[_ask.index - 1]);
    }
  }

  Future<void> _newRoute() async {
    final made = await pushWithHorizontalTransition<RideRoute>(
      context,
      RouteSteps.add(businessId: widget.businessId),
    );
    if (made == null || !mounted) return;
    ref.invalidate(routesProvider(widget.businessId));
    _take(made);
    _next();
  }

  bool get _routeDiffers {
    final r = _route!;
    return r.vehicle?.id != _vehicle?.id ||
        r.fare != _fare ||
        !(r.times.length == _times.length && _times.containsAll(r.times));
  }

  void _make() {
    final api = ref.read(tripApiProvider(widget.businessId));
    save(
      () async {
        if (_once) {
          await api.add(
            vehicleId: _vehicle!.id,
            route: _route!,
            leaves: timeOn(_day, _times.first),
            fare: _fare!,
          );
          return;
        }
        if (_routeDiffers) {
          await api.correctRoute(_route!.id, {
            'vehicleId': _vehicle!.id,
            'typicalFareGhs': _fare,
            'defaultDepartureTimes': _sorted,
          });
        }
        _made = await api.addMany(_route!.id, first: _day, days: _days!);
      },
      words: () => _once
          ? 'The trip is on sale.'
          : madeWords(_made!, _vehicle?.name ?? 'the vehicle'),
      answer: () => _day,
    );
  }

  @override
  Widget build(BuildContext context) {
    final first =
        _ask == _Ask.route || (_ask == _Ask.often && widget.route != null);
    return AskPage(
      title: _route?.route ?? 'New trip',
      step: _ask.index,
      busy: busy,
      onBack: first ? null : _back,
      children: (tone, look) => switch (_ask) {
        _Ask.route => _askRoute(tone, look),
        _Ask.often => _askOften(tone, look),
        _Ask.day => _askDay(tone, look),
        _Ask.time => _askTime(tone, look),
        _Ask.vehicle => _askVehicle(tone, look),
        _Ask.price => _askPrice(tone, look),
        _Ask.look => _look(tone, look),
      },
    );
  }

  Widget _onward(SettingsLook look, bool said) => StepButtons(
    nextKey: const ValueKey('plan-next'),
    look: look,
    label: 'Next',
    onBack: _back,
    onNext: said ? _next : null,
  );

  List<Widget> _askRoute(AzTwoTone tone, SettingsLook look) => [
    StepQuestion('Where does it go?', look: look),
    ...readRows(
      ref.watch(routesProvider(widget.businessId)),
      tone: tone,
      again: () => ref.invalidate(routesProvider(widget.businessId)),
      rows: (all) {
        final used = byName(all.where((r) => r.used));
        return [
          for (final r in used)
            ChoiceCard(
              key: ValueKey('from-route-${r.id}'),
              tone: tone,
              title: r.route,
              words: r.times.join(', '),
              note: r.fare == null ? null : cedis(r.fare),
              chosen: _route?.id == r.id,
              onTap: () {
                _take(r);
                _next();
              },
            ),
          ChoiceCard(
            key: const ValueKey('from-new-route'),
            tone: tone,
            title: 'A new route',
            words: used.isEmpty
                ? 'Say where you go. It is kept for the next time.'
                : '',
            chosen: false,
            onTap: _newRoute,
          ),
        ];
      },
    ),
    const SizedBox(height: 12),
  ];

  List<Widget> _askOften(AzTwoTone tone, SettingsLook look) => [
    StepQuestion('How often?', look: look),
    for (final (days, title) in const [
      (1, 'Once'),
      (7, 'Every day for a week'),
      (14, 'Every day for two weeks'),
    ])
      ChoiceCard(
        key: ValueKey('often-$days'),
        tone: tone,
        title: title,
        chosen: _days == days,
        onTap: () {
          _days = days;
          _next();
        },
      ),
    const SizedBox(height: 12),
  ];

  List<Widget> _askDay(AzTwoTone tone, SettingsLook look) => [
    StepQuestion(_once ? 'Which day?' : 'From which day?', look: look),
    StepDays(
      tone: tone,
      chosen: _day,
      onChosen: (d) => setState(() => _day = d),
    ),
    _onward(look, true),
  ];

  List<Widget> _askTime(AzTwoTone tone, SettingsLook look) => [
    StepQuestion(
      _once ? 'When does it leave?' : 'At what times does it leave?',
      look: look,
      under: _once ? null : 'Tap every time of a day.',
    ),
    StepTimes(
      tone: tone,
      known: _route!.times.isEmpty ? usualTimes : _route!.times,
      // The route has several times: one trip leaves at one of them.
      chosen: _once && _times.length > 1 ? const {} : _times,
      onTap: (t) => setState(() {
        _times = _once
            ? {t}
            : _times.contains(t)
            ? _times.difference({t})
            : {..._times, t};
      }),
    ),
    _onward(look, _known(_Ask.time)),
  ];

  List<Widget> _askVehicle(AzTwoTone tone, SettingsLook look) => [
    StepQuestion(
      'Which vehicle goes?',
      look: look,
      under: _route?.vehicle?.isOffRoad ?? false
          ? '${_route!.vehicle!.name} is off the road.'
          : null,
    ),
    VehicleChoices(
      businessId: widget.businessId,
      tone: tone,
      look: look,
      chosen: _vehicle?.id,
      onChosen: (v) {
        _vehicle = v;
        _next();
      },
    ),
    const SizedBox(height: 12),
  ];

  List<Widget> _askPrice(AzTwoTone tone, SettingsLook look) => [
    StepQuestion('What does a seat cost?', look: look),
    StepField(
      key: const ValueKey('plan-price'),
      tone: tone,
      look: look,
      controller: _price,
      label: 'Price',
      prefix: 'GH₵ ',
      keyboard: const TextInputType.numberWithOptions(decimal: true),
      only: [cedisTyped],
      autofocus: true,
      size: 24,
      onChanged: () => setState(() {}),
      onDone: () {
        if (_fare != null) _next();
      },
    ),
    _onward(look, _fare != null),
  ];

  List<Widget> _look(AzTwoTone tone, SettingsLook look) {
    final now = ref.watch(rideNowProvider)();
    final last = _day.add(Duration(days: _days! - 1));
    Widget row(_Ask ask, IconData icon, String title, String value) =>
        SettingsRow(
          key: ValueKey('look-${ask.name}'),
          look: look,
          icon: icon,
          title: title,
          value: value,
          onTap: busy
              ? null
              : () {
                  _changing = true;
                  _go(ask);
                },
        );
    return [
      StepQuestion(
        _once
            ? 'Is this right?'
            : 'Make ${many(_days! * _times.length, 'trip')}?',
        look: look,
        under: _once
            ? 'It goes on sale at once.'
            : 'They go on sale at once. A time that has passed is left out, '
                  'and one when the vehicle is busy.',
        error: error,
        errorKey: const ValueKey('plan-error'),
      ),
      SettingsCard(
        tone: tone,
        children: [
          row(
            _Ask.day,
            HugeIconsStroke.calendar03,
            'Day',
            _once
                ? dayWords(_day, now)
                : '${dayWords(_day, now)} to ${dayWords(last, now)}',
          ),
          row(
            _Ask.time,
            HugeIconsStroke.clock01,
            'Leaves',
            _sorted.join(', '),
          ),
          row(
            _Ask.vehicle,
            HugeIconsStroke.bus01,
            'Vehicle',
            _vehicle!.plate ?? _vehicle!.name,
          ),
          row(
            _Ask.price,
            HugeIconsStroke.money01,
            'Price of a seat',
            cedis(_fare),
          ),
        ],
      ),
      if (!_once && _routeDiffers)
        SettingsNote(
          'These times, this vehicle and this price are also kept on the '
          'route.',
          look: look,
        ),
      StepButtons(
        nextKey: const ValueKey('plan-make'),
        look: look,
        label: _once ? 'Make the trip' : 'Make the trips',
        busy: busy,
        onBack: _back,
        onNext: _make,
      ),
    ];
  }
}

/// "14 trips are on sale. 2 left out: Toyota Voxy was busy."
String madeWords(MadeTrips made, String vehicle) => [
  if (made.count == 0)
    'No trip was made.'
  else
    '${many(made.count, 'trip is', 'trips are')} on sale.',
  if (made.busy > 0) '${made.busy} left out: $vehicle was busy.',
  if (made.passed > 0) '${made.passed} left out: the time had passed.',
].join(' ');
