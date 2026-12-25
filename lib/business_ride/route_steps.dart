// lib/business_ride/route_steps.dart
// =============================================================================
// A ROUTE THE BUSINESS RUNS AGAIN AND AGAIN. Adding asks one thing after the
// other: where, how long, at what times, with which vehicle, for how much.
// Only the two places are needed; the rest can wait. Correcting opens the one
// thing that was tapped. Trips already made stay as they are.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart' show Json;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_change_steps.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/business_ride/vehicle_data.dart' show Vehicle;
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// What can be asked about a route, in the order it is asked.
enum RouteAsk { places, length, times, vehicle, price }

/// Leaves with the route as the server keeps it.
class RouteSteps extends ConsumerStatefulWidget {
  const RouteSteps.add({super.key, required this.businessId})
    : route = null,
      only = null;

  const RouteSteps.correct({
    super.key,
    required this.businessId,
    required RideRoute this.route,
    required RouteAsk this.only,
  });

  final String businessId;
  final RideRoute? route;

  /// The one thing being corrected.
  final RouteAsk? only;

  @override
  ConsumerState<RouteSteps> createState() => _RouteStepsState();
}

class _RouteStepsState extends ConsumerState<RouteSteps> with SavesOnce {
  late final RideRoute? _was = widget.route;
  late final _from = TextEditingController(text: _was?.from);
  late final _to = TextEditingController(text: _was?.to);
  late final _hours = TextEditingController(
    text: _was?.minutes == null ? null : '${_was!.minutes! ~/ 60}',
  );
  late final _minutes = TextEditingController(
    text: _was?.minutes == null ? null : '${_was!.minutes! % 60}',
  );
  late final _price = TextEditingController(text: _was?.fare);
  late final Set<String> _times = {...?_was?.times};
  late Vehicle? _vehicle = _was?.vehicle;
  late RouteAsk _ask = widget.only ?? RouteAsk.places;
  RideRoute? _saved;

  bool get _adding => _was == null;

  @override
  void dispose() {
    for (final c in [_from, _to, _hours, _minutes, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  int? get _length {
    final h = int.tryParse(_hours.text.trim()) ?? 0;
    final m = int.tryParse(_minutes.text.trim()) ?? 0;
    final all = h * 60 + m;
    return all == 0 ? null : all;
  }

  /// Whether what is asked now has an answer.
  bool get _said => switch (_ask) {
    RouteAsk.places =>
      _from.text.trim().isNotEmpty && _to.text.trim().isNotEmpty,
    RouteAsk.length => _length != null,
    RouteAsk.times => _times.isNotEmpty,
    RouteAsk.vehicle => _vehicle != null,
    RouteAsk.price => rideFare(_price.text) != null,
  };

  Json _fieldsOf(RouteAsk ask) => switch (ask) {
    RouteAsk.places => {
      'origin': _from.text.trim(),
      'destination': _to.text.trim(),
      'name': '${_from.text.trim()} to ${_to.text.trim()}',
    },
    RouteAsk.length => {'typicalDurationMins': ?_length},
    RouteAsk.times => {
      if (_times.isNotEmpty) 'defaultDepartureTimes': _times.toList()..sort(),
    },
    RouteAsk.vehicle => {'vehicleId': ?_vehicle?.id},
    RouteAsk.price => {'typicalFareGhs': ?rideFare(_price.text)},
  };

  void _next() {
    if (busy) return;
    if (_adding && _ask != RouteAsk.values.last) {
      setState(() {
        _ask = RouteAsk.values[_ask.index + 1];
        error = null;
      });
      return;
    }
    final api = ref.read(tripApiProvider(widget.businessId));
    save(
      () async => _saved = _adding
          ? await api.addRoute({
              for (final a in RouteAsk.values) ..._fieldsOf(a),
            })
          : await api.correctRoute(_was!.id, _fieldsOf(_ask)),
      done: _adding ? 'The route is on your list.' : 'Saved.',
      answer: () => _saved,
    );
  }

  void _back() => setState(() {
    _ask = RouteAsk.values[_ask.index - 1];
    error = null;
  });

  @override
  Widget build(BuildContext context) {
    final first = !_adding || _ask == RouteAsk.places;
    return AskPage(
      title: _adding ? 'New route' : _was!.route,
      step: _ask.index,
      busy: busy,
      onBack: first ? null : _back,
      children: (tone, look) => [
        ..._question(tone, look),
        StepButtons(
          nextKey: const ValueKey('route-next'),
          look: look,
          label: !_adding
              ? 'Save'
              : _ask == RouteAsk.values.last
              ? 'Save the route'
              : _said || _ask == RouteAsk.places
              ? 'Next'
              : 'Not now',
          busy: busy,
          onBack: first ? null : _back,
          onNext: _said || (_adding && _ask != RouteAsk.places) ? _next : null,
        ),
      ],
    );
  }

  void _changed() => setState(() => error = null);

  void _onward() {
    if (_said) _next();
  }

  List<Widget> _question(AzTwoTone tone, SettingsLook look) {
    StepQuestion ask(String text, [String? under]) => StepQuestion(
      text,
      look: look,
      under: under,
      error: error,
      errorKey: const ValueKey('route-error'),
    );
    const later = 'You can say it later.';
    return switch (_ask) {
      RouteAsk.places => [
        ask('Where does it go?', 'The town and the station, as people say it.'),
        StepField(
          key: const ValueKey('route-from'),
          tone: tone,
          look: look,
          controller: _from,
          label: 'From',
          capitals: TextCapitalization.words,
          autofocus: true,
          onChanged: _changed,
        ),
        const SizedBox(height: 10),
        StepField(
          key: const ValueKey('route-to'),
          tone: tone,
          look: look,
          controller: _to,
          label: 'To',
          capitals: TextCapitalization.words,
          onChanged: _changed,
          onDone: _onward,
        ),
      ],
      RouteAsk.length => [
        ask(
          'How long does it take?',
          'Passengers see when they arrive.${_adding ? ' $later' : ''}',
        ),
        Row(
          children: [
            for (final (key, field, label) in [
              ('route-hours', _hours, 'Hours'),
              ('route-minutes', _minutes, 'Minutes'),
            ]) ...[
              if (field == _minutes) const SizedBox(width: 10),
              Expanded(
                child: StepField(
                  key: ValueKey(key),
                  tone: tone,
                  look: look,
                  controller: field,
                  label: label,
                  keyboard: TextInputType.number,
                  only: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(2),
                  ],
                  autofocus: field == _hours,
                  size: 20,
                  onChanged: _changed,
                  onDone: field == _minutes ? _onward : null,
                ),
              ),
            ],
          ],
        ),
      ],
      RouteAsk.times => [
        ask(
          'At what times does it leave?',
          'Tap every usual time of a day.${_adding ? ' $later' : ''}',
        ),
        StepTimes(
          tone: tone,
          known: usualTimes,
          chosen: _times,
          onTap: (t) => setState(() {
            if (!_times.remove(t)) _times.add(t);
            error = null;
          }),
        ),
      ],
      RouteAsk.vehicle => [
        ask('Which vehicle usually goes?', _adding ? later : null),
        VehicleChoices(
          businessId: widget.businessId,
          tone: tone,
          look: look,
          chosen: _vehicle?.id,
          onChosen: (v) => setState(() {
            _vehicle = v;
            error = null;
          }),
        ),
      ],
      RouteAsk.price => [
        ask('What does a seat cost?', _adding ? later : null),
        StepField(
          key: const ValueKey('route-price'),
          tone: tone,
          look: look,
          controller: _price,
          label: 'Price',
          prefix: 'GH₵ ',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          only: [cedisTyped],
          autofocus: true,
          size: 24,
          onChanged: _changed,
          onDone: _onward,
        ),
      ],
    };
  }
}
