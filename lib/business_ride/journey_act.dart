// lib/business_ride/journey_act.dart
// =============================================================================
// THE NEXT TAP OF A JOURNEY, for whoever drives it or takes the tickets, the
// owner too: say "I am here", start boarding, the coach has left, we have
// arrived. The taps themselves are on the crew's own trip page, which keeps
// them on the phone until there is a signal; this opens it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/providers/ride_crew_controller.dart';
import 'package:azaman/screens/marketplace/ride_crew_screen.dart'
    show RideCrewTripScreen;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/ride_crew_service.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/ride/my_journeys.dart';

/// "I am here" is open from 12 hours before the departure to 6 after it.
bool mayCheckIn(DriverJourney j, DateTime now) =>
    !j.datedOnly &&
    !j.isHere &&
    now.isAfter(j.departure.subtract(const Duration(hours: 12))) &&
    now.isBefore(j.departure.add(const Duration(hours: 6)));

/// What the crew taps next on a trip with [status], in the words of the tap.
String? nextTap(String status) => switch (crewNextSteps(status).firstOrNull) {
  'BOARDING' => 'Start boarding',
  'DEPARTED' => 'The coach has left',
  'ARRIVED' => 'We have arrived',
  _ => null,
};

/// Opens the crew's page of one trip of today, for the business it is for:
/// scanning, boarding and the taps, all of them working without a signal.
Future<void> openBoarding(
  BuildContext context,
  String businessId,
  String tripId,
) => pushWithHorizontalTransition<void>(
  context,
  BoardingDoor(businessId: businessId, tripId: tripId),
);

class BoardingDoor extends StatelessWidget {
  const BoardingDoor({
    super.key,
    required this.businessId,
    required this.tripId,
  });

  final String businessId;
  final String tripId;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      rideWorkplaceProvider.overrideWithValue(businessId),
      rideCrewServiceProvider.overrideWith(
        (ref) => RideCrewService(
          ref.watch(apiClientProvider),
          workplaceId: businessId,
        ),
      ),
    ],
    child: _TodaysTrip(tripId: tripId),
  );
}

class _TodaysTrip extends ConsumerStatefulWidget {
  const _TodaysTrip({required this.tripId});

  final String tripId;

  @override
  ConsumerState<_TodaysTrip> createState() => _TodaysTripState();
}

class _TodaysTripState extends ConsumerState<_TodaysTrip> {
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    await ref.read(rideCrewProvider.notifier).load();
    if (mounted) setState(() => _asked = true);
  }

  @override
  Widget build(BuildContext context) {
    final crew = ref.watch(rideCrewProvider);
    if (crew.trip(widget.tripId) != null) {
      return RideCrewTripScreen(tripId: widget.tripId);
    }
    final still = crew.loading || !_asked;
    return SettingsPage(
      title: 'Boarding',
      lower: (context, tone, look) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: still
            ? const Center(child: AzTurning(size: 26))
            : SettingsProblem(
                tone: tone,
                text:
                    crew.loadError ??
                    (crew.offline
                        ? 'No signal, and the passenger list is not on this '
                              'phone yet. Open it once with a signal.'
                        : 'This trip is not on today’s list.'),
                onRetry: _load,
              ),
      ),
    );
  }
}

/// The one button under a journey, or nothing when nothing is next.
class JourneyAct extends ConsumerStatefulWidget {
  const JourneyAct({
    super.key,
    required this.businessId,
    required this.journey,
    required this.look,
    required this.onDone,
  });

  final String businessId;
  final DriverJourney journey;
  final SettingsLook look;

  /// The journeys are read again.
  final VoidCallback onDone;

  @override
  ConsumerState<JourneyAct> createState() => _JourneyActState();
}

class _JourneyActState extends ConsumerState<JourneyAct> {
  bool _busy = false;

  Future<void> _here() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await BusinessApi(ref.read(apiClientProvider), widget.businessId).post(
        '/business-os/transit/drivers/my-schedule/'
        '${inPath(widget.journey.id)}/check-in',
      );
      if (!mounted) return;
      AzamanHaptics.confirm();
      say(context, 'Noted: you are here.');
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      say(context, plainError(e), problem: true);
    }
    setState(() => _busy = false);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final j = widget.journey;
    final now = ref.watch(rideNowProvider)();
    if (mayCheckIn(j, now)) {
      return SettingsButton(
        key: ValueKey('journey-here-${j.id}'),
        look: widget.look,
        solid: true,
        label: 'I am here',
        busy: _busy,
        onTap: _here,
      );
    }
    final tap = nextTap(j.state);
    final trip = j.tripId;
    // The crew's page holds today's trips.
    if (tap == null ||
        trip == null ||
        dayOf(j.departure) != dayOf(now) ||
        !mayRide(ref, widget.businessId, runBoarding) ||
        !mayRide(ref, widget.businessId, seeRiders)) {
      return const SizedBox.shrink();
    }
    return SettingsButton(
      key: ValueKey('journey-next-${j.id}'),
      look: widget.look,
      solid: true,
      label: 'Next: $tap',
      onTap: () async {
        await openBoarding(context, widget.businessId, trip);
        if (mounted) widget.onDone();
      },
    );
  }
}

/// The journeys of the person looking, above the trips of the day: an owner
/// who drives sees their own, as an employee does. Nothing when there are none.
class OwnJourneys extends ConsumerWidget {
  const OwnJourneys({
    super.key,
    required this.businessId,
    required this.tone,
    required this.look,
  });

  final String businessId;
  final AzTwoTone tone;
  final SettingsLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(ownJourneysProvider(businessId)).valueOrNull;
    if (mine == null || mine.isEmpty) return const SizedBox.shrink();
    void again() {
      ref.invalidate(ownJourneysProvider(businessId));
      readTripsAgain(ref);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          tone: tone,
          children: [
            for (final j in mine.take(2))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingsRow(
                      key: ValueKey('journey-${j.id}'),
                      look: look,
                      icon: HugeIconsStroke.steering,
                      title: 'You ${j.drives ? 'drive' : 'are the conductor'}',
                      subtitle:
                          '${j.route}, ${dayAndClock(j.departure)}'
                          '${j.isHere ? ' · you are here' : ''}',
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                      child: JourneyAct(
                        businessId: businessId,
                        journey: j,
                        look: look,
                        onDone: again,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        rideGap,
      ],
    );
  }
}

/// The person's own journeys here. Read with the same door as in Work.
final ownJourneysProvider = FutureProvider.autoDispose
    .family<List<DriverJourney>, String>(
      (ref, businessId) => ref.watch(
        driverJourneysProvider((
          businessId: businessId,
          employeeId: '',
        )).future,
      ),
    );
