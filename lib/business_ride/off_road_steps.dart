// lib/business_ride/off_road_steps.dart
// =============================================================================
// OFF THE ROAD, AND A REPAIR
//
// Taking a vehicle off the road cancels nothing by itself. The server answers
// which coming trips have passengers, and each is moved to another vehicle,
// cancelled, or kept, one tap at a time. The server reports which passengers
// it could reach.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/trip_bits.dart'
    show mayRide, stillMayRide, planTrips;
import 'package:azaman/business_ride/trip_data.dart' show tripApiProvider;
import 'package:azaman/business_ride/vehicle_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/ride/ride_live_data.dart' show RideLiveService;

/// Ghana keeps UTC all year, so a trip's time is read as it is sent.
final tripTime = DateFormat('EEE d MMM, HH:mm');

class OffRoadSteps extends ConsumerStatefulWidget {
  const OffRoadSteps({
    super.key,
    required this.businessId,
    required this.vehicle,
  });

  final String businessId;
  final Vehicle vehicle;

  @override
  ConsumerState<OffRoadSteps> createState() => _OffRoadStepsState();
}

class _OffRoadStepsState extends ConsumerState<OffRoadSteps> {
  /// Trips that still wait for an answer. Null until the vehicle is off.
  List<ComingTrip>? _left;

  /// The trip whose new vehicle is being chosen.
  ComingTrip? _moving;
  bool _busy = false;
  String? _error;

  static const _fleet = ['transit.fleet.manage'];

  VehicleApi get _api => ref.read(vehicleApiProvider(widget.businessId));

  /// Runs [act], then [done] with its answer when the server said yes.
  Future<void> _ask<T>(
    Future<T> Function() act,
    void Function(T answer) done,
  ) async {
    if (_busy) return;
    if (!stillMayRide(ref, widget.businessId, _fleet) ||
        (_left != null && !stillMayRide(ref, widget.businessId, planTrips))) {
      setState(() => _error = 'You no longer have permission to do this.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final T answer;
    try {
      answer = await act();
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
    setState(() => _busy = false);
    done(answer);
  }

  void _off() =>
      _ask(() => _api.setOnRoad(widget.vehicle.id, onRoad: false), (left) {
        if (left.withPassengers.isNotEmpty) {
          setState(() => _left = left.withPassengers);
          return;
        }
        say(context, '${widget.vehicle.name} is off the road.');
        Navigator.of(context).pop();
      });

  void _settled(ComingTrip trip, String words) {
    say(context, words);
    setState(() {
      _moving = null;
      _left = [
        for (final t in _left!)
          if (t.id != trip.id) t,
      ];
    });
    if (_left!.isEmpty) Navigator.of(context).pop();
  }

  void _move(ComingTrip trip, Vehicle to) => _ask(
    () => ref
        .read(tripApiProvider(widget.businessId))
        .changeVehicle(trip.id, to.id, reason: 'The vehicle is off the road'),
    (result) => _settled(
      trip,
      [
        'The trip goes with ${to.name}.',
        if (result.told.words.isNotEmpty) result.told.words,
        if (result.seatsMoved > 0) 'Seat changes: ${result.seatsMoved}.',
      ].join(' '),
    ),
  );

  Future<void> _cancel(ComingTrip trip) async {
    final many = trip.passengers;
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Cancel this trip?',
      message:
          '${many == 1 ? '1 passenger is' : '$many passengers are'} told. '
          'Money they paid you has to go back.',
      confirmLabel: 'Cancel the trip',
      cancelLabel: 'Keep it',
    );
    if (yes != true || !mounted) return;
    await _ask(
      () => _api.cancelTrip(trip.id),
      (words) => _settled(trip, words ?? 'The trip is cancelled.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = _left;
    final fleet = mayRide(ref, widget.businessId, _fleet);
    final trips = mayRide(ref, widget.businessId, planTrips);
    return PopScope(
      canPop: !_busy && _moving == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy) setState(() => _moving = null);
      },
      child: SettingsPage(
        title: widget.vehicle.name,
        lower: (context, tone, look) => StepSlider(
          step: left == null
              ? 0
              : _moving == null
              ? 1
              : 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: !fleet
                ? [
                    SettingsNote(
                      'You need permission to manage the fleet.',
                      look: look,
                    ),
                  ]
                : left == null
                ? _first(look)
                : _moving == null || !trips
                ? _trips(tone, look, left, trips)
                : _vehicles(tone, look, _moving!),
          ),
        ),
      ),
    );
  }

  Widget _question(SettingsLook look, String text, [String? under]) =>
      StepQuestion(
        text,
        look: look,
        under: under,
        error: _error,
        errorKey: const ValueKey('off-error'),
      );

  List<Widget> _first(SettingsLook look) => [
    _question(
      look,
      'Take it off the road?',
      'Nobody can plan a new trip with it. Trips that already have passengers '
          'are shown next, and you decide each one.',
    ),
    StepButtons(
      nextKey: const ValueKey('off-do'),
      look: look,
      label: 'Take off the road',
      busy: _busy,
      onNext: _off,
    ),
  ];

  List<Widget> _trips(
    AzTwoTone tone,
    SettingsLook look,
    List<ComingTrip> left,
    bool may,
  ) {
    final one = left.length == 1;
    return [
      _question(
        look,
        one ? '1 trip has passengers' : '${left.length} trips have passengers',
        may
            ? 'It is off the road. What happens to '
                  '${one ? 'this trip' : 'these trips'}?'
            : 'It is off the road. Somebody who plans the trips has to move '
                  'or cancel ${one ? 'this one' : 'these'}.',
      ),
      for (final t in left)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SettingsCard(
            tone: tone,
            dividers: false,
            children: [
              TripLine(look: look, trip: t),
              if (may)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: SettingsButton(
                          key: ValueKey('off-move-${t.id}'),
                          look: look,
                          solid: true,
                          label: 'Move',
                          onTap: _busy
                              ? null
                              : () => setState(() {
                                  _error = null;
                                  _moving = t;
                                }),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SettingsButton(
                          key: ValueKey('off-cancel-${t.id}'),
                          look: look,
                          label: 'Cancel trip',
                          onTap: _busy ? null : () => _cancel(t),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      StepButtons(
        nextKey: const ValueKey('off-keep'),
        look: look,
        label: one ? 'Keep it as it is' : 'Keep them as they are',
        busy: _busy,
        onNext: () => Navigator.of(context).pop(),
      ),
    ];
  }

  List<Widget> _vehicles(AzTwoTone tone, SettingsLook look, ComingTrip trip) {
    final all = ref.watch(vehiclesProvider(widget.businessId));
    final others = [
      for (final v in all.valueOrNull ?? const <Vehicle>[])
        if (v.id != widget.vehicle.id &&
            v.onRoad == true &&
            (v.seats ?? 0) >= trip.passengers)
          v,
    ];
    return [
      _question(look, 'Which vehicle goes instead?'),
      if (all.hasError && others.isEmpty)
        SettingsProblem(
          tone: tone,
          text: plainError(all.error),
          onRetry: () => ref.invalidate(vehiclesProvider(widget.businessId)),
        )
      else if (others.isEmpty && !all.isLoading)
        SettingsNote(
          trip.passengers == 1
              ? 'No other vehicle is on the road.'
              : 'No other vehicle on the road has room for '
                    '${trip.passengers} passengers.',
          look: look,
        ),
      for (final v in others)
        ChoiceCard(
          key: ValueKey('off-to-${v.id}'),
          tone: tone,
          title: v.name,
          words: v.plateAndSeats,
          chosen: false,
          onTap: () => _move(trip, v),
        ),
      if (_busy) const LinearProgressIndicator(minHeight: 2),
      const SizedBox(height: 12),
      SettingsButton(
        look: look,
        label: 'Back',
        onTap: _busy ? null : () => setState(() => _moving = null),
      ),
    ];
  }
}

/// A trip in one line: from where to where, when, how many passengers.
class TripLine extends StatelessWidget {
  const TripLine({super.key, required this.look, required this.trip});

  final SettingsLook look;
  final ComingTrip trip;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${trip.from} to ${trip.to}',
            style: TextStyle(
              color: look.ink,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            [
              trip.leaves == null ? '—' : tripTime.format(trip.leaves!),
              trip.passengers == 1
                  ? '1 passenger'
                  : '${trip.passengers} passengers',
            ].join(' · '),
            style: TextStyle(color: look.quietInk, fontSize: 13),
          ),
        ],
      ),
    ),
  );
}

/// What is wrong with it. One sentence, and it is on the repair list.
class RepairStep extends ConsumerStatefulWidget {
  const RepairStep({
    super.key,
    required this.businessId,
    required this.vehicle,
  });

  final String businessId;
  final Vehicle vehicle;

  @override
  ConsumerState<RepairStep> createState() => _RepairStepState();
}

class _RepairStepState extends ConsumerState<RepairStep> {
  final _what = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _what.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || _what.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await RideLiveService(
        ref.read(apiClientProvider),
        workplaceId: widget.businessId,
      ).reportMaintenance(widget.vehicle.id, _what.text);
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
    say(
      context,
      'The repair is on the list. The vehicle is still on the road.',
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: SettingsPage(
      title: widget.vehicle.name,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StepQuestion(
            'What needs repair?',
            look: look,
            error: _error,
            errorKey: const ValueKey('repair-error'),
          ),
          StepField(
            key: const ValueKey('repair-what'),
            tone: tone,
            look: look,
            controller: _what,
            autofocus: true,
            lines: 4,
            label: 'For example, the front brakes',
            onChanged: () => setState(() => _error = null),
          ),
          StepButtons(
            nextKey: const ValueKey('repair-save'),
            look: look,
            label: 'Save',
            busy: _busy,
            onNext: _what.text.trim().isEmpty ? null : _save,
          ),
        ],
      ),
    ),
  );
}
