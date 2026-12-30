// lib/business_ride/cancel_trip_steps.dart
// =============================================================================
// CANCELLING A TRIP
//
//   why      one tap, or a few words
//   sure     who is told, and what has to be given back, read from the server
//   after    the server's own sentence, everybody whose cash goes back with
//            their phone, and the parcels that still have to travel
//
// Azaman holds none of this money: it is the business that gives it back.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/parcels_screen.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

// The report used to open a trip from a notice can be old. Check the day's
// reservations as well, since the report only counts sold seats.
final _review = FutureProvider.autoDispose.family<TripMoney, (String, Trip)>((
  ref,
  key,
) async {
  final (business, trip) = key;
  final api = ref.watch(tripApiProvider(business));
  const changed = FormatException(
    'The trip changed. Go back and review the trip before cancelling.',
  );
  final leaves = trip.leaves;
  if (leaves == null ||
      !const {
        'SCHEDULED',
        'ACTIVE',
        'BOARDING',
        'DELAYED',
      }.contains(trip.status)) {
    throw changed;
  }
  final day = await api.day(leaves);
  final current = day.where((t) => t.id == trip.id).singleOrNull;
  if (current == null ||
      current.leaves != leaves ||
      current.status != trip.status ||
      current.route != trip.route ||
      current.reserved == null ||
      current.reserved != trip.reserved ||
      current.toTell == null ||
      current.toTell != trip.toTell ||
      current.sold != trip.sold) {
    throw changed;
  }
  final money = await api.money(trip.id);
  if (money.leaves != leaves ||
      money.status != trip.status ||
      money.sold != trip.sold) {
    throw changed;
  }
  return money;
});

class CancelTripSteps extends ConsumerStatefulWidget {
  const CancelTripSteps({
    super.key,
    required this.businessId,
    required this.trip,
  });

  final String businessId;
  final Trip trip;

  @override
  ConsumerState<CancelTripSteps> createState() => _CancelTripStepsState();
}

class _CancelTripStepsState extends ConsumerState<CancelTripSteps> {
  static const _reasons = [
    'The vehicle broke down',
    'Too few passengers',
    'No driver',
    'The road or the weather',
  ];

  final _own = TextEditingController();
  String? _picked;
  bool _sure = false;
  bool _requiresReview = false;
  bool _busy = false;
  String? _error;
  Cancelled? _done;

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  String? get _reason {
    final typed = _own.text.trim();
    return typed.isNotEmpty ? typed : _picked;
  }

  Future<void> _cancel(TripMoney money) async {
    final business = widget.businessId;
    final trip = widget.trip;
    bool allowed() =>
        mounted &&
        widget.businessId == business &&
        widget.trip == trip &&
        _sure &&
        stillMayRide(ref, business, planTrips);
    if (_busy || !allowed()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (money.sold > 0 || money.owes) {
        final proved = await askIfItIsYou(
          context,
          title: 'Confirm it is you',
          reason: 'This cancels a trip people have tickets for.',
        );
        if (!proved || !allowed()) return;
      }
      final fresh = await ref.refresh(_review((business, trip)).future);
      if (!allowed()) return;
      _requiresReview =
          _requiresReview ||
          money.cancellationReview != null ||
          fresh.cancellationReview != null;
      if (_requiresReview && fresh.cancellationReview == null) {
        throw const FormatException(
          'The trip review is unavailable. Reopen this trip before cancelling.',
        );
      }
      if (!money.sameFigures(fresh)) {
        throw const FormatException(
          'The figures changed. Review them again before cancelling.',
        );
      }
      final done = await ref
          .read(tripApiProvider(business))
          .cancel(
            trip.id,
            reason: _reason!,
            cancellationReview: fresh.cancellationReview,
          );
      if (!mounted) return;
      AzamanHaptics.confirm();
      setState(() => _done = done);
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() => _error = plainError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _done;
    return AskPage(
      title: widget.trip.route,
      step: done != null
          ? 2
          : _sure
          ? 1
          : 0,
      busy: _busy,
      onBack: _sure && done == null
          ? () => setState(() {
              _sure = false;
              _error = null;
            })
          : null,
      children: (tone, look) => done != null
          ? _after(tone, look, done)
          : _sure
          ? _confirm(tone, look)
          : _why(tone, look),
    );
  }

  List<Widget> _why(AzTwoTone tone, SettingsLook look) => [
    StepQuestion('Why is it cancelled?', look: look),
    for (final one in _reasons)
      ChoiceCard(
        key: ValueKey('why-$one'),
        tone: tone,
        title: one,
        chosen: _picked == one && _own.text.trim().isEmpty,
        onTap: () => setState(() {
          _own.clear();
          _picked = one;
        }),
      ),
    StepField(
      key: const ValueKey('why-own'),
      tone: tone,
      look: look,
      controller: _own,
      label: 'Another reason',
      onChanged: () => setState(() {}),
    ),
    StepButtons(
      nextKey: const ValueKey('cancel-next'),
      look: look,
      label: 'Next',
      onNext: _reason == null ? null : () => setState(() => _sure = true),
    ),
  ];

  List<Widget> _confirm(AzTwoTone tone, SettingsLook look) {
    if (!mayRide(ref, widget.businessId, planTrips)) {
      return [
        StepQuestion('You need permission to cancel this trip.', look: look),
      ];
    }
    final provider = _review((widget.businessId, widget.trip));
    final report = ref.watch(provider).unwrapPrevious();
    final people = widget.trip.toTell;
    return [
      StepQuestion(
        'Cancel this trip?',
        look: look,
        under: people == null || !report.hasValue
            ? null
            : people == 0
            ? '${dayAndClock(widget.trip.leaves)}. Nobody has a ticket.'
            : '${dayAndClock(widget.trip.leaves)}. '
                  '${many(people, 'person with a ticket is', 'people with a ticket are')}'
                  ' told at once. This cannot be undone.',
        error: report.hasError ? null : _error,
        errorKey: const ValueKey('cancel-error'),
      ),
      ...readRows(
        report,
        tone: tone,
        again: () {
          setState(() => _error = null);
          ref.invalidate(provider);
        },
        rows: (money) => [
          SettingsCard(
            tone: tone,
            children: [
              if (!money.owes)
                SettingsRow(
                  key: const ValueKey('owed-nothing'),
                  look: look,
                  icon: HugeIconsStroke.checkmarkCircle02,
                  title: 'No money to give back',
                ),
              if (money.hasCash)
                SettingsRow(
                  key: const ValueKey('owed-cash'),
                  look: look,
                  icon: HugeIconsStroke.money01,
                  title: 'Cash to give back',
                  subtitle: 'For tickets sold at the counter',
                  value: cedis(money.cash),
                ),
              if (money.hasDirect)
                SettingsRow(
                  key: const ValueKey('owed-direct'),
                  look: look,
                  icon: HugeIconsStroke.moneySend01,
                  title: 'Payments to give back',
                  subtitle: 'Paid to you by phone or bank',
                  value: cedis(money.direct),
                ),
              if (money.unknown > 0)
                SettingsRow(
                  look: look,
                  icon: HugeIconsStroke.alert02,
                  title:
                      '${many(money.unknown, 'ticket has', 'tickets have')} '
                      'no amount',
                  subtitle: 'Agree with the passenger what goes back',
                ),
            ],
          ),
          if (money.owes)
            SettingsNote(
              'You give this back yourself. Azaman holds none of it.',
              look: look,
            ),
          StepButtons(
            nextKey: const ValueKey('cancel-do'),
            look: look,
            label: 'Cancel the trip',
            busy: _busy,
            onBack: () => setState(() {
              _sure = false;
              _error = null;
            }),
            onNext: () => _cancel(money),
          ),
        ],
      ),
    ];
  }

  List<Widget> _after(AzTwoTone tone, SettingsLook look, Cancelled done) => [
    StepQuestion(
      'The trip is cancelled',
      key: const ValueKey('cancel-done'),
      look: look,
      under: [
        done.words,
        if (done.notReached > 0)
          '${many(done.notReached, 'counter buyer', 'counter buyers')} could '
              'not be told: call them.',
      ].join(' '),
    ),
    if (done.cash.isNotEmpty) ...[
      SettingsGroupTitle(
        'Give back in cash: ${cedis(done.cashTotal)}',
        look: look,
      ),
      SettingsCard(
        tone: tone,
        children: [
          for (final c in done.cash)
            SettingsRow(
              look: look,
              icon: HugeIconsStroke.money01,
              title: c.who,
              subtitle: c.phone ?? 'No phone number',
              value: cedis(c.amount),
            ),
        ],
      ),
    ],
    if (done.parcels.isNotEmpty) ...[
      rideGap,
      SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            key: const ValueKey('cancel-parcels'),
            look: look,
            icon: HugeIconsStroke.package,
            title: '${many(done.parcels.length, 'parcel')} still to travel',
            subtitle:
                'Move ${done.parcels.length == 1 ? 'it' : 'them'} to '
                'another trip',
            onTap: mayRide(ref, widget.businessId, seeParcels)
                ? () => pushWithHorizontalTransition<void>(
                    context,
                    ParcelsScreen(
                      businessId: widget.businessId,
                      trip: widget.trip,
                    ),
                  )
                : null,
          ),
        ],
      ),
    ],
    StepButtons(
      nextKey: const ValueKey('cancel-close'),
      look: look,
      label: 'Done',
      onNext: () => Navigator.of(context).pop(),
    ),
  ];
}
