// lib/business_ride/trip_change_steps.dart
// =============================================================================
// CHANGING A TRIP THAT HAS NOT LEFT: another time, another vehicle, another
// price. Who will be told is said before the tap, and how many heard after it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/business_ride/vehicle_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// "4 passengers and the crew are told."
String whoHears(Trip trip) {
  final tickets = trip.toTell ?? 0;
  final crew = trip.crew.isNotEmpty;
  if (tickets == 0) {
    return crew
        ? 'Nobody has a ticket yet. The crew is told.'
        : 'Nobody has a ticket yet, so nobody has to be told.';
  }
  final who = many(tickets, 'person with a ticket', 'people with a ticket');
  return crew
      ? '$who and the crew are told at once.'
      : '$who ${tickets == 1 ? 'is' : 'are'} told at once.';
}

/// A time of day to tap: the ones already known, and the clock for any other.
class StepTimes extends StatelessWidget {
  const StepTimes({
    super.key,
    required this.tone,
    required this.known,
    required this.chosen,
    required this.onTap,
  });

  final AzTwoTone tone;
  final List<String> known;
  final Set<String> chosen;

  /// With the time as "08:00".
  final ValueChanged<String> onTap;

  static const _other = 'Another time';

  @override
  Widget build(BuildContext context) {
    final all = {...known, ...chosen}.toList()..sort();
    return StepChips(
      tone: tone,
      keyName: 'time',
      all: [...all, _other],
      chosen: chosen.contains,
      onTap: (one) async {
        if (one != _other) {
          onTap(one);
          return;
        }
        final at = await askTime(context, all.isEmpty ? '07:00' : all.last);
        if (at != null && !chosen.contains(at)) onTap(at);
      },
    );
  }
}

/// Times to start from when a route has none of its own.
const usualTimes = ['05:00', '06:00', '07:00', '09:00', '12:00', '15:00'];

/// [day] at "08:00".
DateTime timeOn(DateTime day, String time) {
  final parts = time.split(':');
  return DateTime.utc(
    day.year,
    day.month,
    day.day,
    int.parse(parts.first),
    int.parse(parts.last),
  );
}

/// Leaves with the new departure.
class MoveTripSteps extends ConsumerStatefulWidget {
  const MoveTripSteps({
    super.key,
    required this.businessId,
    required this.trip,
  });

  final String businessId;
  final Trip trip;

  @override
  ConsumerState<MoveTripSteps> createState() => _MoveTripStepsState();
}

class _MoveTripStepsState extends ConsumerState<MoveTripSteps> with SavesOnce {
  late final DateTime? _was = widget.trip.leaves;
  late DateTime _day = dayOf(_was ?? ref.read(rideNowProvider)());
  late String? _time = _was == null ? null : clock(_was);
  Told? _told;

  DateTime? get _to => _time == null ? null : timeOn(_day, _time!);

  void _save(DateTime to) => save(
    () async => _told = await ref
        .read(tripApiProvider(widget.businessId))
        .move(widget.trip.id, to),
    words: () => 'Now ${dayAndClock(to)}. ${_told?.words ?? ''}'.trim(),
    answer: () => to,
  );

  @override
  Widget build(BuildContext context) {
    final to = _to;
    final changed = to != null && to != _was;
    return AskPage(
      title: widget.trip.route,
      step: 0,
      busy: busy,
      children: (tone, look) => [
        StepQuestion(
          'When does it leave?',
          look: look,
          under: 'Now ${dayAndClock(_was)}. The arrival moves along.',
          error: error,
          errorKey: const ValueKey('move-error'),
        ),
        StepDays(
          tone: tone,
          chosen: _day,
          onChosen: (d) => setState(() {
            _day = d;
            error = null;
          }),
        ),
        const SizedBox(height: 14),
        StepTimes(
          tone: tone,
          known: [if (_was != null) clock(_was)],
          chosen: {?_time},
          onTap: (t) => setState(() {
            _time = t;
            error = null;
          }),
        ),
        if (changed)
          SettingsNote(
            '${dayAndClock(to)} instead of ${dayAndClock(_was)}. '
            '${whoHears(widget.trip)}',
            key: const ValueKey('move-hears'),
            look: look,
          ),
        StepButtons(
          nextKey: const ValueKey('move-save'),
          look: look,
          label: 'Change the time',
          busy: busy,
          onNext: changed ? () => _save(to) : null,
        ),
      ],
    );
  }
}

/// Leaves with the id the trip has from now on.
class ChangeVehicleSteps extends ConsumerStatefulWidget {
  const ChangeVehicleSteps({
    super.key,
    required this.businessId,
    required this.trip,
  });

  final String businessId;
  final Trip trip;

  @override
  ConsumerState<ChangeVehicleSteps> createState() => _ChangeVehicleStepsState();
}

class _ChangeVehicleStepsState extends ConsumerState<ChangeVehicleSteps>
    with SavesOnce {
  Vehicle? _to;
  ({Told told, String id, int seatsMoved})? _done;

  void _save() => save(
    () async {
      if (!stillMayRide(ref, widget.businessId, planTrips)) {
        throw const FormatException('You need permission to change trips.');
      }
      _done = await ref
          .read(tripApiProvider(widget.businessId))
          .changeVehicle(widget.trip.id, _to!.id);
    },
    words: () => [
      '${_to!.name} goes now.',
      if (widget.trip.passengers > 0) _done!.told.words,
      if (_done!.seatsMoved > 0)
        '${many(_done!.seatsMoved, 'passenger has', 'passengers have')} '
            'another seat.',
    ].join(' '),
    answer: () => _done!.id,
  );

  @override
  Widget build(BuildContext context) {
    final may = mayRide(ref, widget.businessId, planTrips);
    return AskPage(
      title: widget.trip.route,
      step: _to == null ? 0 : 1,
      busy: busy,
      onBack: _to == null
          ? null
          : () => setState(() {
              _to = null;
              error = null;
            }),
      children: (tone, look) => !may
          ? [SettingsNote('You need permission to change trips.', look: look)]
          : _to == null
          ? _which(tone, look)
          : [
              StepQuestion(
                '${_to!.name} instead?',
                look: look,
                under:
                    'Passengers, parcels and crew go with it. '
                    '${whoHears(widget.trip)}',
                error: error,
                errorKey: const ValueKey('swap-error'),
              ),
              if (widget.trip.passengers > 0)
                SettingsNote(
                  'Somebody whose seat is not in this vehicle gets another one '
                  'and is told which.',
                  look: look,
                ),
              StepButtons(
                nextKey: const ValueKey('swap-save'),
                look: look,
                label: 'Change the vehicle',
                busy: busy,
                onBack: () => setState(() {
                  _to = null;
                  error = null;
                }),
                onNext: _save,
              ),
            ],
    );
  }

  List<Widget> _which(AzTwoTone tone, SettingsLook look) => [
    StepQuestion(
      'Which vehicle goes?',
      look: look,
      under: widget.trip.passengers == 0
          ? null
          : 'It needs room for ${many(widget.trip.passengers, 'passenger')}.',
    ),
    VehicleChoices(
      businessId: widget.businessId,
      tone: tone,
      look: look,
      room: widget.trip.passengers,
      except: widget.trip.vehicle?.id,
      chosen: null,
      onChosen: (v) => setState(() => _to = v),
    ),
    const SizedBox(height: 12),
  ];
}

/// The vehicles on the road with room for [room] passengers.
class VehicleChoices extends ConsumerWidget {
  const VehicleChoices({
    super.key,
    required this.businessId,
    required this.tone,
    required this.look,
    required this.chosen,
    required this.onChosen,
    this.room = 0,
    this.except,
  });

  final String businessId;
  final AzTwoTone tone;
  final SettingsLook look;
  final int room;
  final String? except;
  final String? chosen;
  final ValueChanged<Vehicle> onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: readRows(
      ref.watch(vehiclesProvider(businessId)),
      tone: tone,
      again: () => ref.invalidate(vehiclesProvider(businessId)),
      rows: (all) {
        final fit = [
          for (final v in all)
            if (v.id != except && v.onRoad == true && (v.seats ?? 0) >= room) v,
        ];
        return [
          for (final v in fit)
            ChoiceCard(
              key: ValueKey('ride-vehicle-${v.id}'),
              tone: tone,
              title: v.name,
              words: v.plateAndSeats,
              chosen: chosen == v.id,
              onTap: () => onChosen(v),
            ),
          if (fit.isEmpty)
            SettingsNote(
              all.isEmpty
                  ? 'No vehicles yet. Add the first one on the Vehicles page.'
                  : room > 0
                  ? 'No other vehicle on the road has room for them.'
                  : except == null
                  ? 'No vehicle is on the road.'
                  : 'No other vehicle is on the road.',
              look: look,
            ),
        ];
      },
    ),
  );
}

class TripPriceStep extends ConsumerStatefulWidget {
  const TripPriceStep({
    super.key,
    required this.businessId,
    required this.trip,
  });

  final String businessId;
  final Trip trip;

  @override
  ConsumerState<TripPriceStep> createState() => _TripPriceStepState();
}

class _TripPriceStepState extends ConsumerState<TripPriceStep> with SavesOnce {
  late final _price = TextEditingController(text: widget.trip.fare);

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  String? get _fare => rideFare(_price.text);

  void _save() {
    if (_fare case final fare? when fare != widget.trip.fare) {
      save(
        () => ref
            .read(tripApiProvider(widget.businessId))
            .price(widget.trip.id, fare),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AskPage(
    title: widget.trip.route,
    step: 0,
    busy: busy,
    children: (tone, look) => [
      StepQuestion(
        'What does a seat cost?',
        look: look,
        under: widget.trip.passengers == 0
            ? null
            : 'Tickets already sold or reserved keep their price.',
        error: error,
        errorKey: const ValueKey('price-error'),
      ),
      StepField(
        key: const ValueKey('trip-fare'),
        tone: tone,
        look: look,
        controller: _price,
        label: 'Price',
        prefix: 'GH₵ ',
        keyboard: const TextInputType.numberWithOptions(decimal: true),
        only: [cedisTyped],
        autofocus: true,
        size: 24,
        onChanged: () => setState(() => error = null),
        onDone: _save,
      ),
      StepButtons(
        nextKey: const ValueKey('price-save'),
        look: look,
        label: 'Save',
        busy: busy,
        onNext: _fare == null || _fare == widget.trip.fare ? null : _save,
      ),
    ],
  );
}

/// What was typed as a price above nothing, "120.00", or null.
String? rideFare(String typed) {
  final fare = twoPlaces(typed);
  return fare == null || RegExp(r'^0+\.00$').hasMatch(fare) ? null : fare;
}
