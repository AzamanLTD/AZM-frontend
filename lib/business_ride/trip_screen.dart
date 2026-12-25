// lib/business_ride/trip_screen.dart
// =============================================================================
// ONE TRIP: how full it is and what comes next, then the daily acts (boarding,
// passengers, a ticket at the counter, parcels), who works on it, and what can
// be changed about it. Every row is there only for somebody who may use it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/cancel_trip_steps.dart';
import 'package:azaman/business_ride/counter_screen.dart';
import 'package:azaman/business_ride/crew_steps.dart';
import 'package:azaman/business_ride/fleet_screen.dart' show VehiclePicture;
import 'package:azaman/business_ride/journey_act.dart';
import 'package:azaman/business_ride/parcels_screen.dart';
import 'package:azaman/business_ride/passengers_screen.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_change_steps.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/business_ride/unpaid_seats_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class TripScreen extends ConsumerStatefulWidget {
  const TripScreen({
    super.key,
    required this.businessId,
    required this.tripId,
    this.day,
  });

  final String businessId;
  final String tripId;

  /// The day it leaves. Null when only the trip is known, as from a notice.
  final DateTime? day;

  @override
  ConsumerState<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends ConsumerState<TripScreen> {
  late String _id = widget.tripId;
  late DateTime? _day = widget.day;
  bool _sending = false;

  String get _biz => widget.businessId;

  Future<T?> _go<T>(Widget page) async {
    final answer = await pushWithHorizontalTransition<T>(context, page);
    if (mounted) readTripsAgain(ref);
    return answer;
  }

  Future<void> _move(Trip trip) async {
    final to = await _go<DateTime>(
      MoveTripSteps(businessId: _biz, trip: trip),
    );
    if (to != null && mounted) setState(() => _day = dayOf(to));
  }

  Future<void> _vehicle(Trip trip) async {
    // Another vehicle makes it a new trip for the server; this page follows.
    final id = await _go<String>(
      ChangeVehicleSteps(businessId: _biz, trip: trip),
    );
    if (id != null && mounted) setState(() => _id = id);
  }

  Future<void> _takeOff(Crew c) async {
    if (_sending) return;
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Take ${c.name} off this trip?',
      message: c.isOwner
          ? 'The trip then has no ${c.job.toLowerCase()} until you add one.'
          : '${c.name} is told.',
      confirmLabel: 'Take off',
      cancelLabel: 'Keep',
      confirmKey: const ValueKey('crew-off-yes'),
    );
    if (yes != true || !mounted) return;
    setState(() => _sending = true);
    try {
      await ref.read(tripApiProvider(_biz)).removeCrew(c.id);
      if (mounted) {
        AzamanHaptics.confirm();
        say(context, '${c.name} is off this trip.');
      }
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        say(context, plainError(e), problem: true);
      }
    }
    if (!mounted) return;
    setState(() => _sending = false);
    readTripsAgain(ref);
  }

  Widget _wait(Object? error, VoidCallback again) => SettingsPage(
    title: 'Trip',
    lower: (context, tone, look) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: error == null
          ? const Center(child: AzTurning(size: 26))
          : SettingsProblem(
              tone: tone,
              text: plainError(error),
              onRetry: again,
            ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    var day = _day;
    if (day == null) {
      final key = (_biz, _id);
      final read = ref.watch(tripMoneyProvider(key));
      final leaves = read.valueOrNull?.leaves;
      if (leaves == null) {
        return _wait(
          read.hasError
              ? read.error
              : read.hasValue
              ? 'This trip has no departure.'
              : null,
          () => ref.invalidate(tripMoneyProvider(key)),
        );
      }
      day = dayOf(leaves);
    }
    final key = (_biz, dayKey(day));
    final read = ref.watch(dayTripsProvider(key));
    final trip = read.valueOrNull?.where((t) => t.id == _id).firstOrNull;
    if (trip == null) {
      return _wait(
        read.hasError
            ? read.error
            : read.isLoading
            ? null
            : 'This trip is not here any more.',
        () => ref.invalidate(dayTripsProvider(key)),
      );
    }
    final now = ref.watch(rideNowProvider)();
    final today = trip.leaves != null && dayOf(trip.leaves!) == dayOf(now);
    final plans = mayRide(ref, _biz, planTrips) && trip.waits;
    final prices = plans;
    final crews = mayRide(ref, _biz, crewTrips) && trip.waits;
    final riders = mayRide(ref, _biz, seeRiders);
    final boards =
        riders && today && !trip.over && mayRide(ref, _biz, runBoarding);
    final sells = trip.waits && mayRide(ref, _biz, sellSeats);
    final parcels = mayRide(ref, _biz, seeParcels);
    final unpaid = mayRide(ref, _biz, seeUnpaid)
        ? [
            for (final u
                in ref.watch(unpaidSeatsProvider(_biz)).valueOrNull ??
                    const <UnpaidSeats>[])
              if (u.tripId == trip.id) u,
          ]
        : const <UnpaidSeats>[];
    return SettingsPage(
      title: trip.route,
      onRefresh: () async {
        readTripsAgain(ref);
        try {
          await ref.read(dayTripsProvider(key).future);
        } catch (_) {
          // What was read before stays on the page.
        }
      },
      upper: (context, tone, look) => _Head(tone: tone, trip: trip, now: now),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (trip.cancelled)
            SettingsNote(
              'This trip is cancelled. Nobody can book it.',
              look: look,
            ),
          if (unpaid.isNotEmpty) ...[
            SettingsReminder(
              key: const ValueKey('trip-unpaid'),
              look: look,
              icon: HugeIconsStroke.clock01,
              title:
                  '${many(unpaid.fold(0, (n, u) => n + u.seats.length), 'seat')}'
                  ' not paid yet',
              subtitle: soonestFirst(unpaid).first.backWords,
              onTap: () => _go<void>(
                UnpaidSeatsScreen(businessId: _biz, tripId: trip.id),
              ),
            ),
            rideGap,
          ],
          if (boards) ...[
            SettingsButton(
              key: const ValueKey('trip-boarding'),
              look: look,
              solid: true,
              icon: HugeIconsStroke.qrCode,
              label: nextTap(trip.status) ?? 'Boarding',
              onTap: () async {
                await openBoarding(context, _biz, trip.id);
                if (mounted) readTripsAgain(ref);
              },
            ),
            rideGap,
          ],
          if (riders || sells || parcels) ...[
            SettingsCard(
              tone: tone,
              children: [
                if (riders)
                  SettingsRow(
                    key: const ValueKey('trip-riders'),
                    look: look,
                    icon: HugeIconsStroke.userGroup,
                    title: 'Passengers',
                    value: many(trip.passengers, 'seat'),
                    onTap: () => _go<void>(
                      PassengersScreen(businessId: _biz, trip: trip),
                    ),
                  ),
                if (sells)
                  SettingsRow(
                    key: const ValueKey('trip-sell'),
                    look: look,
                    icon: HugeIconsStroke.ticket01,
                    title: 'Sell a ticket',
                    value: trip.left == null ? null : '${trip.left} left',
                    onTap: () =>
                        _go<void>(CounterScreen(businessId: _biz, trip: trip)),
                  ),
                if (parcels)
                  SettingsRow(
                    key: const ValueKey('trip-parcels'),
                    look: look,
                    icon: HugeIconsStroke.package,
                    title: 'Parcels',
                    onTap: () =>
                        _go<void>(ParcelsScreen(businessId: _biz, trip: trip)),
                  ),
              ],
            ),
            rideGap,
          ],
          SettingsCard(
            tone: tone,
            children: [
              if (trip.crew.isEmpty && !crews)
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.user,
                  title: 'Nobody works on it yet',
                ),
              for (final c in trip.crew)
                SettingsRow(
                  key: ValueKey('crew-${c.id}'),
                  look: look,
                  icon: HugeIconsStroke.user,
                  title: c.name,
                  subtitle: c.isHere ? '${c.job} · is here' : c.job,
                  value: crews ? 'Take off' : null,
                  onTap: crews ? () => _takeOff(c) : null,
                ),
              if (crews && !trip.crew.any((c) => c.drives))
                SettingsRow(
                  key: const ValueKey('crew-add-driver'),
                  look: look,
                  icon: HugeIconsStroke.userAdd01,
                  title: 'Choose a driver',
                  onTap: () => _go<void>(
                    CrewSteps(businessId: _biz, trip: trip, drives: true),
                  ),
                ),
              if (crews)
                SettingsRow(
                  key: const ValueKey('crew-add-conductor'),
                  look: look,
                  icon: HugeIconsStroke.userAdd01,
                  title: trip.crew.any((c) => !c.drives)
                      ? 'Add another conductor'
                      : 'Add a conductor',
                  onTap: () => _go<void>(
                    CrewSteps(businessId: _biz, trip: trip, drives: false),
                  ),
                ),
            ],
          ),
          rideGap,
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('trip-time'),
                look: look,
                icon: HugeIconsStroke.clock01,
                title: 'Leaves',
                value: dayAndClock(trip.leaves),
                onTap: plans ? () => _move(trip) : null,
              ),
              SettingsRow(
                key: const ValueKey('trip-vehicle'),
                look: look,
                icon: HugeIconsStroke.bus01,
                title: 'Vehicle',
                subtitle: trip.vehicle?.isOffRoad ?? false
                    ? 'It is off the road: choose another one'
                    : null,
                value: trip.vehicle == null
                    ? '—'
                    : trip.vehicle!.plate ?? trip.vehicle!.name,
                onTap: plans ? () => _vehicle(trip) : null,
              ),
              SettingsRow(
                key: const ValueKey('trip-price'),
                look: look,
                icon: HugeIconsStroke.money01,
                title: 'Price of a seat',
                value: cedis(trip.fare),
                onTap: prices
                    ? () => _go<void>(
                        TripPriceStep(businessId: _biz, trip: trip),
                      )
                    : null,
              ),
              if (plans)
                SettingsRow(
                  key: const ValueKey('trip-cancel'),
                  look: look,
                  icon: HugeIconsStroke.cancelCircle,
                  danger: true,
                  title: 'Cancel this trip',
                  onTap: () => _go<void>(
                    CancelTripSteps(businessId: _biz, trip: trip),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// The vehicle, the time it leaves, where it is and how full.
class _Head extends StatelessWidget {
  const _Head({required this.tone, required this.trip, required this.now});

  final AzTwoTone tone;
  final Trip trip;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final upper = tone.upper;
    final quiet = TextStyle(
      color: upper.textPrimary,
      fontSize: 14.5,
      height: 1.4,
    );
    return MergeSemantics(
      child: Column(
        children: [
          if (trip.vehicle case final v?)
            ExcludeSemantics(
              child: Opacity(
                opacity: trip.cancelled ? 0.5 : 1,
                child: VehiclePicture(vehicle: v, width: 170, height: 98),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            clock(trip.leaves),
            style: TextStyle(
              color: upper.textPrimary,
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
            ),
          ),
          Text(
            [
              if (trip.leaves case final at?) dayWords(at, now),
              trip.state,
              if (trip.arrives case final at?) 'arrives ${clock(at)}',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: quiet,
          ),
          if (trip.late case final why?)
            Text(why, textAlign: TextAlign.center, style: quiet),
          Text(
            trip.seatWords,
            textAlign: TextAlign.center,
            style: quiet.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
