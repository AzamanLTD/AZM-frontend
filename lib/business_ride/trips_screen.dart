// lib/business_ride/trips_screen.dart
// =============================================================================
// TRIPS: the trips of one day. What waits stands first (seats reserved and not
// paid, with the time they go back on sale), then the person's own journeys,
// then the trips in the order they leave. The routes, the parcels and planning
// a trip are one tap away.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_ride/fleet_screen.dart' show VehiclePicture;
import 'package:azaman/business_ride/parcels_screen.dart';
import 'package:azaman/business_ride/routes_screen.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/business_ride/trip_screen.dart';
import 'package:azaman/business_ride/trip_steps.dart';
import 'package:azaman/business_ride/unpaid_seats_screen.dart';
import 'package:azaman/business_ride/journey_act.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class TripsScreen extends ConsumerStatefulWidget {
  const TripsScreen({super.key, required this.businessId, this.openTrip});

  final String businessId;

  /// A trip a notice was about: opened over the list once.
  final String? openTrip;

  @override
  ConsumerState<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends ConsumerState<TripsScreen> {
  late DateTime _day = dayOf(ref.read(rideNowProvider)());

  String get _biz => widget.businessId;

  @override
  void initState() {
    super.initState();
    if (widget.openTrip case final id? when id.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _go(TripScreen(businessId: _biz, tripId: id));
      });
    }
  }

  Future<void> _go(Widget page) async {
    await pushWithHorizontalTransition<void>(context, page);
    if (mounted) readTripsAgain(ref);
  }

  Future<void> _plan() async {
    final day = await pushWithHorizontalTransition<DateTime>(
      context,
      TripSteps(businessId: _biz, day: _day),
    );
    if (!mounted) return;
    // The list shows the day the new trip is on.
    if (day != null) setState(() => _day = day);
    readTripsAgain(ref);
  }

  Future<void> _refresh() async {
    readTripsAgain(ref);
    ref.invalidate(ownJourneysProvider(_biz));
    ref.invalidate(handsProvider(_biz));
    try {
      await ref.read(dayTripsProvider((_biz, dayKey(_day))).future);
    } catch (_) {
      // The page says it.
    }
  }

  void _turn(int days) =>
      setState(() => _day = _day.add(Duration(days: days)));

  @override
  Widget build(BuildContext context) {
    final trips = ref.watch(dayTripsProvider((_biz, dayKey(_day))));
    final now = ref.watch(rideNowProvider)();
    final plans = mayRide(ref, _biz, planTrips);
    final parcels = mayRide(ref, _biz, seeParcels);
    final unpaid = mayRide(ref, _biz, seeUnpaid)
        ? ref.watch(unpaidSeatsProvider(_biz)).valueOrNull ?? const []
        : const <UnpaidSeats>[];
    return SettingsPage(
      title: 'Trips',
      scrollKey: const PageStorageKey('business-trips'),
      onRefresh: _refresh,
      upper: (context, tone, look) => _DayBar(
        tone: tone,
        words: dayWords(_day, now),
        onBack: () => _turn(-1),
        onNext: () => _turn(1),
        onPick: () async {
          final day = await askRideDay(
            context,
            now: now,
            from: _day,
            past: true,
          );
          if (day != null && mounted) setState(() => _day = day);
        },
      ),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (unpaid.isNotEmpty) ...[
            _UnpaidLine(
              look: look,
              unpaid: unpaid,
              onTap: () => _go(UnpaidSeatsScreen(businessId: _biz)),
            ),
            rideGap,
          ],
          OwnJourneys(businessId: _biz, tone: tone, look: look),
          ...readRows(
            trips,
            tone: tone,
            again: _refresh,
            rows: (all) => [
              if (all.isEmpty)
                SettingsNote(
                  plans
                      ? 'No trips on this day. Make one from a route below.'
                      : 'No trips on this day. They show here once somebody '
                            'plans them.',
                  look: look,
                )
              else
                SettingsCard(
                  tone: tone,
                  children: [
                    for (final t in inOrder(all))
                      TripRow(
                        key: ValueKey('trip-${t.id}'),
                        look: look,
                        trip: t,
                        onTap: () => _go(
                          TripScreen(
                            businessId: _biz,
                            tripId: t.id,
                            day: _day,
                          ),
                        ),
                      ),
                  ],
                ),
              if (plans) ...[
                rideGap,
                SettingsButton(
                  key: const ValueKey('trip-plan'),
                  look: look,
                  solid: true,
                  icon: HugeIconsStroke.add01,
                  label: 'Make a trip',
                  onTap: _plan,
                ),
              ],
            ],
          ),
          rideGap,
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('trips-routes'),
                look: look,
                icon: HugeIconsStroke.location05,
                title: 'Routes',
                subtitle: 'Where you go, the usual price and times',
                onTap: () => _go(RoutesScreen(businessId: _biz)),
              ),
              if (parcels)
                SettingsRow(
                  key: const ValueKey('trips-parcels'),
                  look: look,
                  icon: HugeIconsStroke.package,
                  title: 'Parcels',
                  subtitle: 'Take one in, load it, hand it over',
                  onTap: () => _go(ParcelsScreen(businessId: _biz)),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  /// Boarding and on the road first, then the ones to come, then what is over.
  static List<Trip> inOrder(List<Trip> all) {
    int rank(Trip t) => t.over
        ? 2
        : t.status == 'BOARDING' || t.onRoad
        ? 0
        : 1;
    return [...all]..sort((a, b) {
      final by = rank(a).compareTo(rank(b));
      if (by != 0) return by;
      final x = a.leaves, y = b.leaves;
      return x == null || y == null ? 0 : x.compareTo(y);
    });
  }
}

/// The day being shown, with the day before and the day after beside it.
class _DayBar extends StatelessWidget {
  const _DayBar({
    required this.tone,
    required this.words,
    required this.onBack,
    required this.onNext,
    required this.onPick,
  });

  final AzTwoTone tone;
  final String words;
  final VoidCallback onBack;
  final VoidCallback onNext;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final ink = tone.upper.textPrimary;
    return Row(
      children: [
        IconButton(
          key: const ValueKey('day-back'),
          tooltip: 'The day before',
          onPressed: onBack,
          icon: Icon(HugeIconsStroke.arrowLeft01, color: ink),
        ),
        Expanded(
          child: Semantics(
            button: true,
            hint: 'Choose a day',
            child: InkWell(
              key: const ValueKey('day-pick'),
              customBorder: settingsShape(18),
              onTap: () {
                AzamanHaptics.nav();
                onPick();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Center(
                  child: Text(
                    words,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: ink,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          key: const ValueKey('day-next'),
          tooltip: 'The day after',
          onPressed: onNext,
          icon: Icon(HugeIconsStroke.arrowRight01, color: ink),
        ),
      ],
    );
  }
}

class _UnpaidLine extends StatelessWidget {
  const _UnpaidLine({
    required this.look,
    required this.unpaid,
    required this.onTap,
  });

  final SettingsLook look;
  final List<UnpaidSeats> unpaid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final seats = unpaid.fold(0, (n, u) => n + u.seats.length);
    final next = soonestFirst(unpaid).first;
    return SettingsReminder(
      key: const ValueKey('trips-unpaid'),
      look: look,
      icon: HugeIconsStroke.clock01,
      title: '${many(seats, 'seat')} not paid yet',
      subtitle: next.backWords,
      onTap: onTap,
    );
  }
}

/// One trip on the list: when and where, who drives what, how full it is.
class TripRow extends StatelessWidget {
  const TripRow({
    super.key,
    required this.look,
    required this.trip,
    required this.onTap,
  });

  final SettingsLook look;
  final Trip trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = trip;
    final quiet = TextStyle(color: look.quietInk, fontSize: 13.5, height: 1.35);
    final nobody = t.waits && !t.crew.any((c) => c.drives);
    final said = [
      if (t.status != 'SCHEDULED' && t.status != 'ACTIVE') t.state,
      ?t.late,
    ].join(': ');
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () {
            AzamanHaptics.nav();
            onTap();
          },
          child: Opacity(
            opacity: t.over ? 0.62 : 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 14, 11),
              child: Row(
                children: [
                  if (t.vehicle case final v?)
                    ExcludeSemantics(
                      child: VehiclePicture(vehicle: v, width: 66, height: 44),
                    )
                  else
                    SettingsIcon(HugeIconsStroke.bus01, look: look),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${clock(t.leaves)}  ${t.route}',
                          style: TextStyle(
                            color: look.ink,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(t.seatWords, style: quiet),
                        Text(
                          [
                            t.vehicle?.plate ?? t.vehicle?.name ?? 'Vehicle —',
                            if (t.crew.isNotEmpty)
                              t.crew.map((c) => c.name).join(', '),
                          ].join(' · '),
                          style: quiet,
                        ),
                        if (said.isNotEmpty)
                          Text(
                            said,
                            style: quiet.copyWith(
                              color: t.cancelled ? look.danger : look.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (nobody)
                          Text(
                            'Nobody drives it yet',
                            style: quiet.copyWith(
                              color: look.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(
                    HugeIconsStroke.arrowRight01,
                    size: 16,
                    color: look.quietInk,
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
