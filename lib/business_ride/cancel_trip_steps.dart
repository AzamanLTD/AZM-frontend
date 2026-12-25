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
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // Tickets that were paid mean money to give back: only the person does it.
    if ((money.sold ?? 0) > 0 || money.owes) {
      final proved = await askIfItIsYou(
        context,
        title: 'Confirm it is you',
        reason: 'This cancels a trip people have tickets for.',
      );
      if (!mounted) return;
      if (!proved) {
        setState(() => _busy = false);
        return;
      }
    }
    try {
      final done = await ref
          .read(tripApiProvider(widget.businessId))
          .cancel(widget.trip.id, reason: _reason!);
      if (!mounted) return;
      AzamanHaptics.confirm();
      setState(() {
        _busy = false;
        _done = done;
      });
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        _error = plainError(e);
      });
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
    final key = (widget.businessId, widget.trip.id);
    final people = widget.trip.toTell ?? 0;
    return [
      StepQuestion(
        'Cancel this trip?',
        look: look,
        under: people == 0
            ? '${dayAndClock(widget.trip.leaves)}. Nobody has a ticket.'
            : '${dayAndClock(widget.trip.leaves)}. '
                  '${many(people, 'person with a ticket is', 'people with a ticket are')}'
                  ' told at once. This cannot be undone.',
        error: _error,
        errorKey: const ValueKey('cancel-error'),
      ),
      ...readRows(
        ref.watch(tripMoneyProvider(key)),
        tone: tone,
        again: () => ref.invalidate(tripMoneyProvider(key)),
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
