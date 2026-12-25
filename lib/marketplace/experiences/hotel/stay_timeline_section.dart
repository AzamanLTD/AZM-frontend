// =============================================================================
// YOUR STAY, AT A GLANCE: the stay as three steps (the room bill has its own card below), each saying only what the
// server has confirmed.
//
//   Arrive   the check-in day, and the hotel's early check-in when asked for
//            (Pending until the front desk opens it, then on the room bill);
//   Requests what was asked of housekeeping and where it stands;
//   Leave    the check-out day, and late checkout once it is on the bill.
//
// It reads what the screen already loads (the extras, the room bill and the
// requests of /api/stays/:id/...), so every guest on the stay sees it, not
// only the guest who booked. A check-in or check-out time the hotel never
// gave shows "—". A day stay is one day between two hours. Nothing here
// animates.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/stay_request_models.dart';
import 'package:azaman/services/stay_request_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// How sure the app is of a step: only the server's word makes it confirmed.
enum StayStepState { none, pending, confirmed }

class StayStep {
  final String id;
  final IconData icon;
  final String title;
  final String detail;
  final String? chip;
  final StayStepState state;

  const StayStep({
    required this.id,
    required this.icon,
    required this.title,
    required this.detail,
    this.chip,
    this.state = StayStepState.none,
  });
}

final _day = DateFormat('EEE d MMM');

String _cedis(StayPrice? p) => p?.ghs == null ? '—' : p!.label;

/// Whether a stay's status means the guest has not arrived yet.
bool _beforeArrival(String status) =>
    status == 'PENDING' || status == 'CONFIRMED';

/// The steps of a stay from what the server has sent. A null [extras],
/// [bill] or [requests] means it has not loaded (or failed): that step shows
/// "—", never a guess.
List<StayStep> buildStayTimeline(
  ReservationSummary stay, {
  StayExtras? extras,
  List<StayRequest>? requests,
}) {
  final status = stay.status.toUpperCase();
  final start = stay.start?.toLocal();
  final end = stay.end?.toLocal();
  final steps = <StayStep>[];

  // Arrive ------------------------------------------------------------------
  final early = extras?.earlyCheckIn;
  final arrived = !_beforeArrival(status);
  final day = stay.forDay ? stay.when : null;
  final hours = day?.from != null && day?.until != null;
  var arriveDetail = hours
      ? 'The room is yours from ${day!.from} to ${day.until}.'
      : stay.checkInTime != null
      ? 'Check-in from ${stay.checkInTime}.'
      : 'Check-in time: —';
  var arriveChip = arrived ? 'Checked in' : null;
  var arriveState = arrived ? StayStepState.confirmed : StayStepState.none;
  if (status == 'PENDING') {
    arriveDetail = 'The hotel has not confirmed this stay yet.';
    arriveChip = 'Pending';
    arriveState = StayStepState.pending;
  } else if (early != null && early.taken && !arrived) {
    if (early.takenStatus == 'POSTED') {
      arriveDetail =
          'Early check-in from ${early.time}, ${_cedis(early.takenPrice)} '
          'on your room bill.';
      arriveChip = 'On your bill';
      arriveState = StayStepState.confirmed;
    } else {
      arriveDetail =
          'Early check-in from ${early.time} asked. Waiting for the front '
          'desk. ${_cedis(early.takenPrice)} goes on the bill when it opens.';
      arriveChip = 'Pending';
      arriveState = StayStepState.pending;
    }
  } else if (early != null && !arrived) {
    arriveDetail =
        'Early check-in from ${early.time} is offered at '
        '${_cedis(early.price)}.';
  } else if (arrived) {
    arriveDetail = 'You are in the room.';
  }
  steps.add(
    StayStep(
      id: 'arrive',
      icon: HugeIconsStroke.key01,
      title: 'Arrive ${start == null ? '—' : _day.format(start)}',
      detail: arriveDetail,
      chip: arriveChip,
      state: arriveState,
    ),
  );

  // Requests ----------------------------------------------------------------
  if (status == 'CHECKED_IN') {
    final open = requests?.where((r) => !r.done).length;
    steps.add(
      StayStep(
        id: 'requests',
        icon: HugeIconsStroke.message01,
        title: 'Requests',
        detail: open == null
            ? '—'
            : open == 0
            ? (requests!.isEmpty ? 'Nothing asked yet.' : 'All done.')
            : '$open with the hotel, not done yet.',
        chip: open != null && open > 0 ? 'Pending' : null,
        state: open != null && open > 0
            ? StayStepState.pending
            : StayStepState.none,
      ),
    );
  }

  // Leave -------------------------------------------------------------------
  final late = extras?.lateCheckout;
  final left = status == 'CHECKED_OUT' || status == 'COMPLETED';
  final outBy = day != null ? day.until : stay.checkOutTime;
  var leaveDetail = outBy == null
      ? 'Check-out time: —'
      : 'Please leave the room by $outBy.';
  String? leaveChip = left ? 'Checked out' : null;
  var leaveState = left ? StayStepState.confirmed : StayStepState.none;
  if (late != null && late.taken && !left) {
    leaveDetail =
        'Late checkout until ${late.time}, ${_cedis(late.takenPrice)} on '
        'your room bill.';
    leaveChip = 'On your bill';
    leaveState = StayStepState.confirmed;
  } else if (late != null && !left && status == 'CHECKED_IN') {
    leaveDetail =
        'Late checkout until ${late.time} is offered at '
        '${_cedis(late.price)}.';
  } else if (left) {
    leaveDetail = 'Thank you for staying.';
  }
  steps.add(
    StayStep(
      id: 'leave',
      icon: HugeIconsStroke.logout01,
      title: day?.until != null
          ? 'Leave at ${day!.until}'
          : 'Leave ${end == null ? '—' : _day.format(end)}',
      detail: leaveDetail,
      chip: leaveChip,
      state: leaveState,
    ),
  );
  return steps;
}

/// Whether the timeline is worth showing: a stay still to come or under way,
/// or just finished. A cancelled or missed stay has no steps.
bool stayHasTimeline(ReservationSummary r) => switch (r.status.toUpperCase()) {
  'PENDING' ||
  'CONFIRMED' ||
  'CHECKED_IN' ||
  'CHECKED_OUT' ||
  'COMPLETED' => true,
  _ => false,
};

class StayTimelineSection extends ConsumerWidget {
  final ReservationSummary stay;
  final AzTwoTone tone;

  const StayTimelineSection({
    super.key,
    required this.stay,
    required this.tone,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = stay.status.toUpperCase();
    // The extras belong to nights: a day stay asks for none.
    final extras = stay.forDay
        ? null
        : ref.watch(stayExtrasProvider(stay.id)).valueOrNull;
    final requests = status == 'CHECKED_IN'
        ? ref.watch(stayRequestsProvider(stay.id)).valueOrNull
        : null;
    final steps = buildStayTimeline(stay, extras: extras, requests: requests);
    final c = tone.lower;
    return Padding(
      padding: const EdgeInsets.only(bottom: AzSpace.md),
      child: Container(
        key: const Key('stay-timeline'),
        padding: const EdgeInsets.all(AzSpace.lg),
        decoration: ShapeDecoration(
          color: tone.lowerCard,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(40),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Your stay at a glance',
              style: AzText.title.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AzSpace.sm),
            for (var i = 0; i < steps.length; i++)
              _StepRow(step: steps[i], tone: tone, last: i == steps.length - 1),
          ],
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  final StayStep step;
  final AzTwoTone tone;
  final bool last;

  const _StepRow({required this.step, required this.tone, required this.last});

  @override
  Widget build(BuildContext context) {
    final c = tone.lower;
    final confirmed = step.state == StayStepState.confirmed;
    final chip = step.chip;
    return IntrinsicHeight(
      key: Key('stay-step-${step.id}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              // A squircle tile, dark when the server confirmed the step.
              Container(
                width: 40,
                height: 40,
                decoration: ShapeDecoration(
                  color: confirmed ? c.textPrimary : tone.lowerTrack,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Icon(
                  step.icon,
                  size: 20,
                  color: confirmed ? tone.lowerCard : c.textPrimary,
                ),
              ),
              if (!last)
                Expanded(child: Container(width: 2, color: tone.lowerTrack)),
            ],
          ),
          const SizedBox(width: AzSpace.sm),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : AzSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AzSpace.xs,
                    runSpacing: AzSpace.xxs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        step.title,
                        style: AzText.body.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (chip != null)
                        Container(
                          key: Key('stay-step-${step.id}-chip'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: ShapeDecoration(
                            color: tone.lowerTrack,
                            shape: ContinuousRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            chip,
                            style: AzText.label.copyWith(
                              color: c.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    step.detail,
                    key: Key('stay-step-${step.id}-detail'),
                    style: AzText.caption.copyWith(
                      color: tone.lowerSecondaryInk,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
