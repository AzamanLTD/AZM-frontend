// lib/business_ride/unpaid_seats_screen.dart
// =============================================================================
// SEATS NOT PAID YET: reserved in the app, kept for a while, then on sale
// again. For each: who, which seats, how much, and until when. "Paid here"
// asks how they paid, and that it is you; a seat can be kept until later or
// let go. Nobody confirms their own seats, and a payment that was sent to
// check is answered on its own page.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart' show BillKind;
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

/// The seats that go back on sale next stand first; kept ones last.
List<UnpaidSeats> soonestFirst(List<UnpaidSeats> all) {
  final never = DateTime.utc(9999);
  DateTime when(UnpaidSeats u) => u.until ?? u.leaves ?? never;
  return [...all]..sort(
    (a, b) => a.kept != b.kept
        ? (a.kept ? 1 : -1)
        : when(a).compareTo(when(b)),
  );
}

class UnpaidSeatsScreen extends ConsumerStatefulWidget {
  const UnpaidSeatsScreen({super.key, required this.businessId, this.tripId});

  final String businessId;

  /// Only those of one trip.
  final String? tripId;

  @override
  ConsumerState<UnpaidSeatsScreen> createState() => _UnpaidSeatsScreenState();
}

class _UnpaidSeatsScreenState extends ConsumerState<UnpaidSeatsScreen> {
  /// The one being let go.
  String? _busy;

  Future<void> _again() async {
    ref.invalidate(unpaidSeatsProvider(widget.businessId));
    try {
      await ref.read(unpaidSeatsProvider(widget.businessId).future);
    } catch (_) {
      // The page says it.
    }
  }

  Future<void> _paid(UnpaidSeats u) async {
    await pushWithHorizontalTransition<Object?>(
      context,
      PaidHereSteps(businessId: widget.businessId, seats: u),
    );
    if (mounted) await _again();
  }

  Future<void> _check(UnpaidSeats u) async {
    await context.push(AzRoutes.paymentToCheck(BillKind.seat.wire, u.id));
    if (mounted) await _again();
  }

  Future<void> _letGo(UnpaidSeats u) async {
    if (_busy != null) return;
    final one = u.seats.length == 1;
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Let ${u.seatWords.toLowerCase()} go?',
      message:
          '${u.name} loses the seat${one ? '' : 's'} and is told. Anybody can '
          'book ${one ? 'it' : 'them'} again.',
      confirmLabel: 'Let go',
      cancelLabel: 'Keep',
      destructive: true,
      confirmKey: const ValueKey('let-go-yes'),
    );
    if (yes != true || !mounted) return;
    setState(() => _busy = u.id);
    try {
      await ref.read(tripApiProvider(widget.businessId)).letGo(u.id);
      if (!mounted) return;
      AzamanHaptics.confirm();
      say(context, '${u.seatWords} on sale again.');
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      say(context, plainError(e), problem: true);
    }
    setState(() => _busy = null);
    await _again();
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(unpaidSeatsProvider(widget.businessId));
    final answers = mayRide(ref, widget.businessId, answerSeats);
    return SettingsPage(
      title: 'Not paid yet',
      onRefresh: _again,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          ...readRows(
            read,
            tone: tone,
            again: _again,
            rows: (all) {
              final list = soonestFirst([
                for (final u in all)
                  if (widget.tripId == null || u.tripId == widget.tripId) u,
              ]);
              return [
                if (list.isEmpty)
                  SettingsNote(
                    'Every seat is paid. Seats reserved in the app wait here '
                    'until they are.',
                    look: look,
                  ),
                for (final u in list) ...[
                  _Seats(
                    key: ValueKey('unpaid-${u.id}'),
                    tone: tone,
                    look: look,
                    seats: u,
                    buttons: answers ? _buttons(u, look) : null,
                  ),
                  rideGap,
                ],
              ];
            },
          ),
        ],
      ),
    );
  }

  Widget _buttons(UnpaidSeats u, SettingsLook look) {
    if (u.mine) {
      return Text(
        'You reserved this: somebody else confirms it.',
        style: _quiet(look),
      );
    }
    if (u.proofWaits) {
      return SettingsButton(
        key: ValueKey('check-${u.id}'),
        look: look,
        solid: true,
        label: 'Check their payment',
        onTap: () => _check(u),
      );
    }
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        SettingsButton(
          key: ValueKey('paid-${u.id}'),
          look: look,
          solid: true,
          label: 'Paid here',
          onTap: _busy != null ? null : () => _paid(u),
        ),
        SettingsButton(
          key: ValueKey('let-go-${u.id}'),
          look: look,
          label: 'Let go',
          busy: _busy == u.id,
          onTap: _busy != null ? null : () => _letGo(u),
        ),
      ],
    );
  }
}

TextStyle _quiet(SettingsLook look) =>
    TextStyle(color: look.quietInk, fontSize: 14, height: 1.4);

class _Seats extends StatelessWidget {
  const _Seats({
    super.key,
    required this.tone,
    required this.look,
    required this.seats,
    required this.buttons,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final UnpaidSeats seats;
  final Widget? buttons;

  @override
  Widget build(BuildContext context) {
    final quiet = _quiet(look);
    final strong = quiet.copyWith(
      color: look.ink,
      fontSize: 15.5,
      fontWeight: FontWeight.w700,
    );
    final soon = seats.overdue || (seats.minutesLeft ?? 60) < 10;
    return SettingsCard(
      tone: tone,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      children: [
                        Text(seats.name, style: strong),
                        Text(cedis(seats.owed), style: strong),
                      ],
                    ),
                    Text(seats.seatWords, style: quiet),
                    Text(
                      '${seats.route}, ${dayAndClock(seats.leaves)}',
                      style: quiet,
                    ),
                    if (seats.note case final said?)
                      Text('“$said”', style: quiet),
                    const SizedBox(height: 4),
                    Text(
                      seats.backWords,
                      style: quiet.copyWith(
                        color: soon && !seats.kept ? look.danger : look.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (buttons case final all?) ...[
                const SizedBox(height: 12),
                all,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// How they paid, then that it is you.
class PaidHereSteps extends ConsumerStatefulWidget {
  const PaidHereSteps({
    super.key,
    required this.businessId,
    required this.seats,
  });

  final String businessId;
  final UnpaidSeats seats;

  @override
  ConsumerState<PaidHereSteps> createState() => _PaidHereStepsState();
}

class _PaidHereStepsState extends ConsumerState<PaidHereSteps> with SavesOnce {
  static const _later = 'LATER';

  /// The chosen way, or [_later].
  String? _way;
  bool _asking = false;

  Future<void> _confirm() async {
    final way = _way;
    if (way == null || busy || _asking) return;
    final u = widget.seats;
    final api = ref.read(tripApiProvider(widget.businessId));
    if (way == _later) {
      return save(
        () => api.keepSeats(u.id),
        done: '${u.seatWords} kept until they pay.',
      );
    }
    _asking = true;
    final proved = await askIfItIsYou(
      context,
      title: 'Confirm it is you',
      reason: 'You say that ${u.name} paid ${cedis(u.owed)}.',
    );
    _asking = false;
    if (!proved || !mounted) return;
    await save(
      () => api.paidHere(u.id, way),
      done: 'Paid. ${u.name} was told.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.seats;
    return AskPage(
      title: u.name,
      step: 0,
      busy: busy,
      children: (tone, look) {
        Widget choice(String key, String title, [String words = '']) =>
            ChoiceCard(
              key: ValueKey('way-$key'),
              tone: tone,
              title: title,
              words: words,
              chosen: _way == key,
              onTap: () {
                if (busy) return;
                setState(() {
                  _way = key;
                  error = null;
                });
              },
            );
        return [
          StepQuestion(
            'How did they pay ${cedis(u.owed)}?',
            look: look,
            under: '${u.seatWords}. ${u.route}, ${dayAndClock(u.leaves)}.',
            error: error,
            errorKey: const ValueKey('paid-error'),
          ),
          for (final (key, words) in paidWays) choice(key, words),
          if (!u.kept)
            choice(
              _later,
              'They pay later',
              'The seat stays theirs until they do',
            ),
          StepButtons(
            nextKey: const ValueKey('paid-confirm'),
            look: look,
            label: _way == _later ? 'Keep the seat' : 'It is paid',
            busy: busy,
            onNext: _way == null ? null : _confirm,
          ),
        ];
      },
    );
  }
}
