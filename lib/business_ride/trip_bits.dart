// lib/business_ride/trip_bits.dart
// Small pieces the pages about trips, routes and parcels share: a page that
// asks one thing after another, the choice of a day, and a read that is still
// coming or did not come. What every business page shares is in
// business_kit/step_kit.dart.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// Whether the person looking holds one of [rights] here. Unknown is no.
bool mayRide(WidgetRef ref, String businessId, List<String> rights) {
  final hands = ref.watch(handsProvider(businessId)).asData?.value;
  return hands != null && rights.any(hands.can);
}

/// Check again after a confirmation sheet, a route return or a queued tap.
bool stillMayRide(WidgetRef ref, String businessId, List<String> rights) {
  final hands = ref.read(handsProvider(businessId)).asData?.value;
  return hands != null && rights.any(hands.can);
}

const sellSeats = ['transit.counter.sell'];
const planTrips = ['transit.trips.manage'];
const answerSeats = ['transit.counter.sell', 'transit.trips.manage'];
const seeUnpaid = [
  'transit.counter.sell',
  'transit.trips.manage',
  'transit.manifests.view',
];
const crewTrips = ['transit.drivers.manage'];
const seeRiders = ['transit.manifests.view'];
const runBoarding = ['transit.manifests.manage', 'transit.trips.manage'];
const seeParcels = ['transit.cargo.view'];
const workParcels = ['transit.cargo.manage'];

/// One question at a time on one page. The back key goes to the question
/// before; while something is being saved it does nothing.
class AskPage extends StatelessWidget {
  const AskPage({
    super.key,
    required this.title,
    required this.step,
    required this.children,
    this.busy = false,
    this.onBack,
  });

  final String title;

  /// Which question it is; a larger number slides in from the right.
  final int step;
  final List<Widget> Function(AzTwoTone tone, SettingsLook look) children;
  final bool busy;

  /// To the question before. Null on the first one.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && onBack == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !busy) onBack?.call();
    },
    child: SettingsPage(
      title: title,
      lower: (context, tone, look) => StepSlider(
        step: step,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children(tone, look),
        ),
      ),
    ),
  );
}

/// The rows of a read, or that it is coming, or what went wrong. What was read
/// before stays while it is read again.
List<Widget> readRows<T>(
  AsyncValue<T> read, {
  required AzTwoTone tone,
  required VoidCallback again,
  required List<Widget> Function(T data) rows,
}) => read.when(
  skipLoadingOnRefresh: true,
  skipLoadingOnReload: true,
  skipError: true,
  loading: () => const [
    Padding(
      padding: EdgeInsets.symmetric(vertical: 48),
      child: Center(child: AzTurning(size: 26)),
    ),
  ],
  error: (e, _) => [
    SettingsProblem(tone: tone, text: plainError(e), onRetry: again),
  ],
  data: rows,
);

/// A day from the calendar, or null when none was chosen.
Future<DateTime?> askRideDay(
  BuildContext context, {
  required DateTime now,
  required DateTime from,
  bool past = false,
}) async {
  final today = dayOf(now);
  final first = past ? today.subtract(const Duration(days: 365)) : today;
  final last = today.add(const Duration(days: 365));
  DateTime plain(DateTime d) => DateTime(d.year, d.month, d.day);
  final day = await showDatePicker(
    context: context,
    initialDate: plain(from.isBefore(first) ? first : from),
    firstDate: plain(first),
    lastDate: plain(last),
  );
  return day == null ? null : dayOf(day);
}

/// Today and the six days after it, and the calendar for any other.
class StepDays extends ConsumerWidget {
  const StepDays({
    super.key,
    required this.tone,
    required this.chosen,
    required this.onChosen,
  });

  final AzTwoTone tone;
  final DateTime? chosen;
  final ValueChanged<DateTime> onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(rideNowProvider)();
    final days = {
      for (var i = 0; i < 7; i++)
        dayWords(dayOf(now).add(Duration(days: i)), now): dayOf(
          now,
        ).add(Duration(days: i)),
    };
    final picked = chosen;
    final far = picked != null && !days.containsValue(picked)
        ? dayWords(picked, now)
        : null;
    const other = 'Another day';
    return StepChips(
      tone: tone,
      keyName: 'day',
      all: [...days.keys, ?far, other],
      chosen: (one) =>
          picked != null &&
          (days[one] == picked || (far != null && one == far)),
      onTap: (one) async {
        if (days[one] case final day?) {
          onChosen(day);
          return;
        }
        final day = await askRideDay(
          context,
          now: now,
          from: picked ?? dayOf(now),
        );
        if (day != null) onChosen(day);
      },
    );
  }
}

/// Room above the first card, and between two.
const rideGap = SizedBox(height: 14);
