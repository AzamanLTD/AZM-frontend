// lib/business_ride/counter_screen.dart
// =============================================================================
// SELLING A TICKET FOR CASH, by the owner or whoever sells here:
//
//   seats     tapped on the vehicle's own plan, with the total below
//   buyer     a name, and a phone number if they have one
//   ticket    the code to scan, to photograph or to send by SMS
//
// The sale, and what happens when no clear answer came, is the same desk the
// counter uses in Work: it never says sold before the server did, and never
// lets a sale of which nothing is known be sold again unchecked.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/screens/marketplace/checkin_qr_screen.dart'
    show CheckInCode;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/ride/ride_live_data.dart';
import 'package:azaman/work/ride/ride_live_section.dart' show RideSeatPlan;
import 'package:azaman/work/shop/shop_data.dart' show ghsText;

final _deskProvider = Provider.autoDispose.family<RideLiveService, String>(
  (ref, businessId) =>
      RideLiveService(ref.watch(apiClientProvider), workplaceId: businessId),
);

/// The seats of one trip, with their prices.
final tripSeatsProvider = FutureProvider.autoDispose
    .family<CounterSeatMap, (String, String)>(
      (ref, key) => ref.watch(_deskProvider(key.$1)).seats(key.$2),
    );

final counterTicketProvider = FutureProvider.autoDispose
    .family<CounterTicket, (String, String)>(
      (ref, key) => ref.watch(_deskProvider(key.$1)).ticket(key.$2),
    );

class CounterScreen extends ConsumerStatefulWidget {
  const CounterScreen({
    super.key,
    required this.businessId,
    required this.trip,
  });

  final String businessId;
  final Trip trip;

  @override
  ConsumerState<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends ConsumerState<CounterScreen> {
  final _desk = RideCounterDesk();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final Set<String> _picked = {};
  bool _buyer = false;

  (String, String) get _key => (widget.businessId, widget.trip.id);

  @override
  void dispose() {
    _desk.dispose();
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _sell(List<String> seats, int total) async {
    if (_desk.working) return;
    final name = _name.text.trim();
    final sure = await AzamanConfirmSheet.show(
      context,
      title: '${ghsText(total)} in cash received?',
      message:
          'Seat${seats.length == 1 ? '' : 's'} ${seats.join(', ')} for $name. '
          'It is sold at once.',
      confirmLabel: 'Cash received',
      cancelLabel: 'Not yet',
      confirmKey: const ValueKey('cash-yes'),
    );
    if (sure != true || !mounted) return;
    await _desk.sell(
      ref.read(_deskProvider(widget.businessId)),
      tripId: widget.trip.id,
      seats: seats,
      buyerName: name,
      buyerPhone: _phone.text.trim(),
      total: total,
    );
    if (!mounted) return;
    _desk.ticket != null ? AzamanHaptics.confirm() : AzamanHaptics.warn();
    ref.invalidate(tripSeatsProvider(_key));
  }

  Future<void> _check(bool seesRiders) async {
    await _desk.check(
      ref.read(_deskProvider(widget.businessId)),
      canSeeManifest: seesRiders,
    );
    if (mounted) ref.invalidate(tripSeatsProvider(_key));
  }

  void _next() {
    _desk.next();
    _name.clear();
    _phone.clear();
    setState(() {
      _picked.clear();
      _buyer = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final seats = ref.watch(tripSeatsProvider(_key));
    final seesRiders = mayRide(ref, widget.businessId, seeRiders);
    return ListenableBuilder(
      listenable: _desk,
      builder: (context, _) {
        final ticket = _desk.ticket;
        final unsure = _desk.unsure;
        return AskPage(
          title: '${clock(widget.trip.leaves)}  ${widget.trip.route}',
          step: ticket != null
              ? 3
              : unsure != null
              ? 2
              : _buyer
              ? 1
              : 0,
          busy: _desk.working,
          onBack: ticket != null
              ? null
              : unsure != null
              ? () => say(context, 'Check this sale first.', problem: true)
              : _buyer
              ? () => setState(() => _buyer = false)
              : null,
          children: (tone, look) => ticket != null
              ? [
                  StepQuestion('Sold', look: look),
                  TicketToGive(
                    businessId: widget.businessId,
                    tone: tone,
                    look: look,
                    ticket: ticket,
                    leaves: widget.trip.leaves,
                    canText: _phone.text.trim().isNotEmpty,
                  ),
                  StepButtons(
                    nextKey: const ValueKey('sell-next'),
                    look: look,
                    label: 'Next passenger',
                    onNext: _next,
                  ),
                ]
              : unsure != null
              ? _notKnown(look, unsure, seesRiders)
              : readRows(
                  seats,
                  tone: tone,
                  again: () => ref.invalidate(tripSeatsProvider(_key)),
                  rows: (map) => _buyer
                      ? _askBuyer(tone, look, map)
                      : _askSeats(tone, look, map),
                ),
        );
      },
    );
  }

  /// The picked seats that are still free.
  List<String> _mine(CounterSeatMap map) => [
    for (final s in map.seats)
      if (_picked.contains(s.id) && s.free) s.id,
  ];

  List<Widget> _askSeats(
    AzTwoTone tone,
    SettingsLook look,
    CounterSeatMap map,
  ) {
    if (!map.seats.any((s) => !s.space)) {
      return [
        StepQuestion(
          'This vehicle has no seat plan',
          look: look,
          under: 'Draw it once in the business portal, then sell here.',
        ),
      ];
    }
    final mine = _mine(map);
    final total = map.totalFor(mine);
    final lost = mine.length < _picked.length;
    return [
      StepQuestion(
        'Which seats?',
        look: look,
        under: 'Outlined is free. Yellow is reserved. Grey is sold or closed.',
        error: lost
            ? 'A seat you chose was just taken. Choose another one.'
            : mine.isNotEmpty && total == null
            ? 'A seat has no price in cedis. Choose another one.'
            : null,
        errorKey: const ValueKey('seats-error'),
      ),
      RideSeatPlan(
        map: map,
        picked: mine.toSet(),
        colors: tone.page,
        seed: look.solid,
        onSeed: look.onSolid,
        onTap: (id) => setState(() {
          _picked.retainAll(mine);
          if (!_picked.remove(id) && _picked.length < kRideMaxSeatsPerSale) {
            _picked.add(id);
          }
        }),
      ),
      if (mine.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
          child: Text(
            '${many(mine.length, 'seat')}: ${ghsText(total)}',
            key: const ValueKey('sell-total'),
            style: TextStyle(
              color: look.ink,
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      StepButtons(
        nextKey: const ValueKey('sell-buyer'),
        look: look,
        label: 'Next',
        onNext: mine.isEmpty || total == null
            ? null
            : () => setState(() {
                _picked.retainAll(mine);
                _buyer = true;
              }),
      ),
    ];
  }

  List<Widget> _askBuyer(
    AzTwoTone tone,
    SettingsLook look,
    CounterSeatMap map,
  ) {
    final mine = _mine(map);
    final total = mine.length < _picked.length ? null : map.totalFor(mine);
    final phone = _phone.text.trim();
    final badPhone = phone.isNotEmpty && !ridePhoneOk(phone);
    final ready =
        _name.text.trim().isNotEmpty && !badPhone && (total ?? 0) > 0;
    return [
      StepQuestion(
        'Who travels?',
        look: look,
        under:
            'Seat${mine.length == 1 ? '' : 's'} ${mine.join(', ')}, '
            '${ghsText(total)}. With a phone number they hear of a change.',
        error:
            _desk.problem ??
            (total == null
                ? 'A seat you chose was just taken. Go back and choose again.'
                : null),
        errorKey: const ValueKey('sell-error'),
      ),
      StepField(
        key: const ValueKey('sell-name'),
        tone: tone,
        look: look,
        controller: _name,
        label: 'Name',
        capitals: TextCapitalization.words,
        autofocus: true,
        onChanged: () => setState(() {}),
      ),
      const SizedBox(height: 10),
      StepField(
        key: const ValueKey('sell-phone'),
        tone: tone,
        look: look,
        controller: _phone,
        label: 'Phone number, if they have one',
        keyboard: TextInputType.phone,
        onChanged: () => setState(() {}),
        onDone: () {
          if (ready) _sell(mine, total!);
        },
      ),
      if (badPhone && phone.length > 9)
        SettingsNote('That phone number does not look right.', look: look),
      StepButtons(
        nextKey: const ValueKey('sell-cash'),
        look: look,
        label: 'Take the cash',
        busy: _desk.working,
        onBack: () => setState(() => _buyer = false),
        onNext: ready ? () => _sell(mine, total!) : null,
      ),
    ];
  }

  List<Widget> _notKnown(SettingsLook look, UnsureSale u, bool seesRiders) => [
    StepQuestion(
      'We do not know if it was sold',
      key: const ValueKey('sell-unsure'),
      look: look,
      under:
          _desk.checkNote ??
          'No clear answer came for seat ${u.seats.join(', ')}, '
              '${u.buyerName}. Check it before you sell again or give the cash '
              'back.',
    ),
    StepButtons(
      nextKey: const ValueKey('sell-check'),
      look: look,
      label: 'Check this sale',
      busy: _desk.working,
      onNext: () => _check(seesRiders),
    ),
    if (_desk.unsureSold)
      SettingsButton(
        key: const ValueKey('sell-checked'),
        look: look,
        label: 'I looked at the passengers: go on',
        onTap: _desk.working ? null : _next,
      ),
  ];
}

/// The ticket as the passenger takes it along: the code to scan, and both
/// numbers to write down.
class TicketToGive extends ConsumerStatefulWidget {
  const TicketToGive({
    super.key,
    required this.businessId,
    required this.tone,
    required this.look,
    required this.ticket,
    required this.leaves,
    required this.canText,
  });

  final String businessId;
  final AzTwoTone tone;
  final SettingsLook look;
  final CounterTicket ticket;
  final DateTime? leaves;

  /// Whether they gave a phone number.
  final bool canText;

  @override
  ConsumerState<TicketToGive> createState() => _TicketToGiveState();
}

class _TicketToGiveState extends ConsumerState<TicketToGive> {
  bool _busy = false;
  bool _sent = false;

  Future<void> _text() async {
    if (_busy || _sent) return;
    setState(() => _busy = true);
    try {
      final sent = await ref
          .read(tripApiProvider(widget.businessId))
          .textTicket(widget.ticket.bookingId);
      if (!mounted) return;
      _sent = sent;
      sent ? AzamanHaptics.confirm() : AzamanHaptics.warn();
      say(
        context,
        sent
            ? 'The ticket is on its way by SMS.'
            : 'No SMS went out. Let them photograph the code.',
        problem: !sent,
      );
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      say(context, plainError(e), problem: true);
    }
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.ticket;
    final look = widget.look;
    final quiet = TextStyle(color: look.quietInk, fontSize: 14, height: 1.4);
    final big = TextStyle(
      color: look.ink,
      fontSize: 20,
      fontWeight: FontWeight.w800,
    );
    final texts =
        widget.canText &&
        (ref.watch(smsWorksProvider(widget.businessId)).valueOrNull ?? false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          tone: widget.tone,
          children: [
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Text(
                    '${t.origin} to ${t.destination}',
                    textAlign: TextAlign.center,
                    style: big.copyWith(fontSize: 18),
                  ),
                  Text(
                    '${dayAndClock(widget.leaves)} · '
                    'Seat${t.seats.length == 1 ? '' : 's'} '
                    '${t.seats.isEmpty ? '—' : t.seats.join(', ')}',
                    textAlign: TextAlign.center,
                    style: quiet,
                  ),
                  Text(
                    '${t.buyerName ?? '—'} · ${ghsText(t.total)} in cash',
                    textAlign: TextAlign.center,
                    style: quiet,
                  ),
                  if (t.qr case final code?) ...[
                    const SizedBox(height: 14),
                    CheckInCode(
                      key: const ValueKey('ticket-code'),
                      payload: code,
                      size: 190,
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text('Ticket', style: quiet),
                  SelectableText(t.bookingRef, style: big),
                  const SizedBox(height: 6),
                  Text('Code', style: quiet),
                  SelectableText(
                    t.code ?? '—',
                    style: big.copyWith(fontSize: 26, letterSpacing: 4),
                  ),
                ],
              ),
            ),
          ],
        ),
        SettingsNote(
          t.qr == null
              ? 'Write both numbers down for the passenger: they show them to '
                    'get on.'
              : 'Let them photograph the code, or write both numbers down: '
                    'they show it to get on.',
          look: look,
        ),
        if (texts) ...[
          const SizedBox(height: 10),
          SettingsButton(
            key: const ValueKey('ticket-sms'),
            look: look,
            icon: HugeIconsStroke.message01,
            label: _sent ? 'Sent by SMS' : 'Send it by SMS',
            busy: _busy,
            onTap: _sent ? null : _text,
          ),
        ],
      ],
    );
  }
}

/// A counter ticket shown again, for somebody who lost theirs.
class TicketAgainPage extends ConsumerWidget {
  const TicketAgainPage({
    super.key,
    required this.businessId,
    required this.bookingId,
    required this.leaves,
  });

  final String businessId;
  final String bookingId;
  final DateTime? leaves;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (businessId, bookingId);
    return SettingsPage(
      title: 'Ticket',
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          ...readRows(
            ref.watch(counterTicketProvider(key)),
            tone: tone,
            again: () => ref.invalidate(counterTicketProvider(key)),
            rows: (ticket) => [
              TicketToGive(
                businessId: businessId,
                tone: tone,
                look: look,
                ticket: ticket,
                leaves: leaves,
                // The server knows whether there is a number, and says so.
                canText: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
