// lib/business_ride/parcel_steps.dart
// =============================================================================
// WHAT IS DONE WITH A PARCEL, one question at a time: take one in, hand it over
// by the code, say why it is returned or not found, correct its price, and move
// it to another trip. The code is shown to the desk once, when it is made.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/parcel_request.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart' show ApiException;
import 'package:azaman/business_ride/parcel_data.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/work/ride/ride_live_data.dart' show ridePhoneOk;

/// A day, and the trips of it that have not left.
class TripChoices extends ConsumerWidget {
  const TripChoices({
    super.key,
    required this.businessId,
    required this.tone,
    required this.look,
    required this.day,
    required this.onDay,
    required this.chosen,
    required this.onChosen,
    this.except,
    this.station,
  });

  final String businessId;
  final AzTwoTone tone;
  final SettingsLook look;
  final DateTime day;
  final ValueChanged<DateTime> onDay;
  final String? chosen;
  final ValueChanged<Trip> onChosen;
  final String? except;
  final String? station;

  bool _connects(Trip trip, DateTime now) {
    if (station == null) return true;
    String terminal(String text) =>
        text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    return const {'SCHEDULED', 'BOARDING', 'DELAYED'}.contains(trip.status) &&
        trip.leaves?.isAfter(now) == true &&
        terminal(trip.from) == terminal(station!) &&
        terminal(trip.to) != terminal(trip.from) &&
        trip.to != '—';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (businessId, dayKey(day));
    final now = ref.watch(rideNowProvider)();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepDays(tone: tone, chosen: day, onChosen: onDay),
        rideGap,
        ...readRows(
          ref.watch(dayTripsProvider(key)),
          tone: tone,
          again: () => ref.invalidate(dayTripsProvider(key)),
          rows: (all) {
            final open = [
              for (final t in all)
                if (t.waits && t.id != except && _connects(t, now)) t,
            ];
            return [
              for (final t in open)
                ChoiceCard(
                  key: ValueKey('onto-${t.id}'),
                  tone: tone,
                  title: '${clock(t.leaves)}  ${t.route}',
                  words: t.vehicle?.name ?? '',
                  chosen: chosen == t.id,
                  onTap: () => onChosen(t),
                ),
              if (open.isEmpty)
                SettingsNote(
                  station == null
                      ? 'No trip leaves on this day.'
                      : 'No onward departure from $station on this day.',
                  look: look,
                ),
            ];
          },
        ),
      ],
    );
  }
}

/// The number and the code, right after they were made.
class CodeToGive extends StatelessWidget {
  const CodeToGive({
    super.key,
    required this.tone,
    required this.look,
    required this.made,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final NewCode made;

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(color: look.quietInk, fontSize: 14);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          tone: tone,
          children: [
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Text('Write this number on the parcel', style: quiet),
                  SelectableText(
                    made.parcel.number ?? '—',
                    key: const ValueKey('parcel-number'),
                    style: TextStyle(
                      color: look.ink,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Code to collect it', style: quiet),
                  SelectableText(
                    made.code,
                    key: const ValueKey('parcel-code'),
                    style: TextStyle(
                      color: look.ink,
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 6,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        SettingsNote(
          'You see this code only now. Give it to the sender: '
          '${made.parcel.receiver} says it to collect the parcel.',
          look: look,
        ),
      ],
    );
  }
}

enum _Ask { trip, what, weight, sender, receiver, price, done }

/// Taking a parcel in.
class TakeInSteps extends ConsumerStatefulWidget {
  const TakeInSteps({
    super.key,
    required this.businessId,
    this.trip,
    this.request,
  }) : assert(trip == null || request == null);

  final ParcelRequest? request;

  final String businessId;

  /// Already known when it starts from a trip.
  final Trip? trip;

  @override
  ConsumerState<TakeInSteps> createState() => _TakeInStepsState();
}

class _TakeInStepsState extends ConsumerState<TakeInSteps> {
  final _what = TextEditingController();
  final _kilos = TextEditingController();
  final _sender = TextEditingController();
  final _senderPhone = TextEditingController();
  final _receiver = TextEditingController();
  final _receiverPhone = TextEditingController();
  final _price = TextEditingController();
  late Trip? _trip = widget.trip;
  late DateTime _day = dayOf(ref.read(rideNowProvider)());
  late _Ask _ask = _first;
  bool _fragile = false;
  String? _size;
  bool _busy = false;
  String? _error;
  NewCode? _made;
  bool _recheck = false;
  late final String? _requestId;
  late final String? _initialTrip;

  bool _agreed = false;
  bool _declining = false;
  String? _reason;
  late final String? _openedBy;
  late final String _business;
  _Ask get _first => widget.request != null
      ? _Ask.weight
      : widget.trip == null
      ? _Ask.trip
      : _Ask.what;

  @override
  void initState() {
    super.initState();
    _openedBy = ref.read(authProvider).user?.id;
    _business = widget.businessId;
    _requestId = widget.request?.id;
    _initialTrip = widget.request?.transitTripId ?? widget.trip?.id;
    ref.listenManual(authProvider.select((s) => s.user?.id), (_, _) {
      _made = null;
      _recheck = true;
    });
    final request = widget.request;
    if (request == null) return;
    _what.text = request.description;
    _kilos.text = request.weightKg.toString();
    _sender.text = request.senderName;
    _senderPhone.text = request.senderPhone;
    _receiver.text = request.receiverName;
    _receiverPhone.text = request.receiverPhone;
    _fragile = request.fragile;
  }

  @override
  void dispose() {
    for (final c in [
      _what,
      _kilos,
      _sender,
      _senderPhone,
      _receiver,
      _receiverPhone,
      _price,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _of(TextEditingController c) => c.text.trim();

  double? get _weight {
    final kilos = double.tryParse(_of(_kilos));
    return kilos == null || !kilos.isFinite || kilos <= 0 || kilos > 5000
        ? null
        : kilos;
  }

  bool get _said => switch (_ask) {
    _Ask.trip => _trip != null,
    _Ask.what => _of(_what).isNotEmpty,
    _Ask.weight => _weight != null,
    _Ask.sender =>
      _of(_sender).isNotEmpty &&
          (_of(_senderPhone).isEmpty || ridePhoneOk(_of(_senderPhone))),
    _Ask.receiver =>
      _of(_receiver).isNotEmpty && ridePhoneOk(_of(_receiverPhone)),
    _Ask.price =>
      twoPlaces(_of(_price)) != null && (widget.request == null || _agreed),
    _Ask.done => true,
  };

  void _go(_Ask ask) => setState(() {
    _ask = ask;
    _error = null;
  });

  void _next() {
    if (!_said || _busy) return;
    if (_ask == _Ask.price) {
      _save();
    } else if (widget.request != null && _ask == _Ask.weight) {
      _go(_Ask.price);
    } else {
      _go(_Ask.values[_ask.index + 1]);
    }
  }

  void _back() {
    _agreed = false;
    _go(widget.request == null ? _Ask.values[_ask.index - 1] : _Ask.weight);
  }

  Future<void> _save() async {
    if (_busy || _recheck || !_allowed() || _ask != _Ask.price || !_said) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final made = await ref.read(parcelApiProvider(_business)).takeIn({
        if (widget.request != null) 'parcelRequestId': widget.request!.id,
        'transitTripId': widget.request?.transitTripId ?? _trip!.id,
        'description': _of(_what),
        'weightKg': _weight,
        if (_size != null) 'size': _size!.toUpperCase(),
        'fragile': _fragile,
        'senderName': _of(_sender),
        if (_of(_senderPhone).isNotEmpty) 'senderPhone': _of(_senderPhone),
        'receiverName': _of(_receiver),
        'receiverPhone': _of(_receiverPhone),
        'priceGhs': twoPlaces(_of(_price)),
      });
      if (!mounted) return;
      if (_recheck || !_allowed()) {
        setState(() {
          _busy = false;
          _recheck = true;
        });
        return;
      }
      AzamanHaptics.confirm();
      setState(() {
        _busy = false;
        _made = made;
        _ask = _Ask.done;
      });
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        // Only a definite refusal can leave this intake ready to correct.
        if (e is ApiException &&
            e.statusCode >= 400 &&
            e.statusCode < 500 &&
            e.statusCode != 408 &&
            e.statusCode != 401 &&
            e.statusCode != 403) {
          _error = plainError(e);
        } else {
          _recheck = true;
        }
      });
    }
  }

  bool _allowed() {
    final access = ref.read(handsProvider(_business));
    return widget.businessId == _business &&
        widget.request?.id == _requestId &&
        (widget.request?.transitTripId ?? widget.trip?.id) == _initialTrip &&
        ref.read(authProvider).user?.id == _openedBy &&
        !access.isLoading &&
        !access.hasError &&
        access.asData?.value.can('transit.cargo.manage') == true;
  }

  Future<void> _decline() async {
    final reason = _reason;
    if (_busy || !_declining || reason == null || !_allowed()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(parcelApiProvider(_business))
          .decline(widget.request!, reason);
      if (!mounted) return;
      if (_allowed()) {
        AzamanHaptics.confirm();
        Navigator.of(context).pop();
      } else {
        setState(() => _busy = false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            'Decline not confirmed. Go back to the queue and check the request before trying again.';
      });
    }
  }

  void _inspect() => setState(() {
    _declining = false;
    _reason = null;
    _error = null;
  });

  @override
  Widget build(BuildContext context) {
    ref.watch(authProvider.select((s) => s.user?.id));
    ref.watch(handsProvider(_business));
    if (!_allowed() || _recheck) {
      return SettingsPage(
        title: widget.request == null ? 'Parcel' : 'Parcel requests',
        lower: (context, tone, look) => SettingsNote(
          !_allowed()
              ? 'Access changed. Reopen your workplace.'
              : 'Go back and check the waybill list before taking this parcel in again.',
          look: look,
        ),
      );
    }
    if (_declining) {
      final request = widget.request!;
      return AskPage(
        title: 'Decline request',
        step: _Ask.values.length,
        busy: _busy,
        onBack: _inspect,
        children: (tone, look) => [
          StepQuestion(
            'Why decline this parcel?',
            look: look,
            under:
                '${request.description} · ${request.origin} → ${request.destination}\nThe sender will see your reason. This closes the request.',
            error: _error,
          ),
          for (final entry in parcelDeclineReasons.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                selected: _reason == entry.key,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: SettingsButton(
                    key: ValueKey('parcel-reason-${entry.key}'),
                    label: entry.value,
                    look: look,
                    solid: _reason == entry.key,
                    onTap: _busy
                        ? null
                        : () => setState(() => _reason = entry.key),
                  ),
                ),
              ),
            ),
          StepButtons(
            nextKey: const ValueKey('parcel-confirm-decline'),
            look: look,
            busy: _busy,
            label: 'Confirm decline',
            onBack: _inspect,
            onNext: _reason == null || _busy || _error != null
                ? null
                : _decline,
          ),
        ],
      );
    }
    return AskPage(
      title: widget.request != null
          ? 'Inspect parcel'
          : _trip?.route ?? 'New parcel',
      step: _ask.index,
      busy: _busy,
      onBack: _ask == _first || _ask == _Ask.done ? null : _back,
      children: (tone, look) => _ask == _Ask.done
          ? [
              StepQuestion('The parcel is taken in', look: look),
              CodeToGive(tone: tone, look: look, made: _made!),
              StepButtons(
                nextKey: const ValueKey('parcel-done'),
                look: look,
                label: 'Done',
                onNext: () => Navigator.of(context).pop(),
              ),
            ]
          : [
              ..._question(tone, look),
              if (_ask == _Ask.trip)
                const SizedBox(height: 12)
              else
                StepButtons(
                  nextKey: const ValueKey('parcel-next'),
                  look: look,
                  label: _ask == _Ask.price ? 'Take the parcel' : 'Next',
                  busy: _busy,
                  onBack: _ask == _first ? null : _back,
                  onNext: _said ? _next : null,
                ),
              if (widget.request != null && _ask == _Ask.weight)
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: SettingsButton(
                    key: const ValueKey('parcel-decline'),
                    label: 'Decline request',
                    look: look,
                    ink: look.danger,
                    onTap: _busy
                        ? null
                        : () => setState(() {
                            _declining = true;
                            _error = null;
                          }),
                  ),
                ),
            ],
    );
  }

  List<Widget> _question(AzTwoTone tone, SettingsLook look) {
    StepQuestion ask(String text, [String? under]) => StepQuestion(
      text,
      look: look,
      under: under,
      error: _error,
      errorKey: const ValueKey('parcel-error'),
    );
    Widget field(
      String key,
      TextEditingController controller,
      String label, {
      bool first = false,
      bool last = false,
      TextInputType? keyboard,
      TextCapitalization capitals = TextCapitalization.words,
      List<TextInputFormatter>? only,
      String? prefix,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: StepField(
        key: ValueKey(key),
        tone: tone,
        look: look,
        controller: controller,
        label: label,
        prefix: prefix,
        autofocus: first,
        keyboard: keyboard,
        capitals: capitals,
        only: only,
        onChanged: () => setState(() {
          _error = null;
          _agreed = false;
        }),
        onDone: last ? _next : null,
      ),
    );
    const number = TextInputType.numberWithOptions(decimal: true);
    return switch (_ask) {
      _Ask.trip => [
        ask('Which trip does it go with?'),
        TripChoices(
          businessId: widget.businessId,
          tone: tone,
          look: look,
          day: _day,
          onDay: (d) => setState(() => _day = d),
          chosen: _trip?.id,
          onChosen: (t) {
            _trip = t;
            _next();
          },
        ),
      ],
      _Ask.what => [
        ask('What is it?'),
        field(
          'parcel-what',
          _what,
          'A bag of clothes',
          first: true,
          last: true,
          capitals: TextCapitalization.sentences,
        ),
        StepChips(
          tone: tone,
          keyName: 'parcel',
          all: const ['Small', 'Medium', 'Large'],
          chosen: (s) => _size == s,
          onTap: (s) => setState(() => _size = s),
        ),
        StepChips(
          tone: tone,
          keyName: 'parcel',
          all: const ['It breaks easily'],
          chosen: (_) => _fragile,
          onTap: (_) => setState(() => _fragile = !_fragile),
        ),
      ],
      _Ask.weight => [
        if (widget.request case final r?) ...[
          ask(
            '${r.origin} → ${r.destination}',
            '${dayAndClock(r.departureAt.toUtc())} · Ghana time',
          ),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.package,
                title: r.description,
                subtitle:
                    '${r.size.toLowerCase()}${r.fragile ? ' · Fragile' : ''}',
              ),
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.user,
                title: 'From ${r.senderName}',
                subtitle: r.senderPhone,
              ),
              SettingsRow(
                look: look,
                icon: HugeIconsStroke.user,
                title: 'For ${r.receiverName}',
                subtitle: r.receiverPhone,
              ),
            ],
          ),
          SettingsNote(
            'Check the contents and contacts with the sender. Enter the measured weight below.',
            look: look,
          ),
          rideGap,
        ] else
          ask('How heavy is it?', 'About right is enough.'),
        field(
          'parcel-kilos',
          _kilos,
          'Kilos',
          first: widget.request == null,
          last: true,
          keyboard: number,
          only: [cedisTyped],
        ),
      ],
      _Ask.sender => [
        ask('Who sends it?', 'With a phone number they can follow it.'),
        field('parcel-sender', _sender, 'Name', first: true),
        field(
          'parcel-sender-phone',
          _senderPhone,
          'Phone number, if they have one',
          keyboard: TextInputType.phone,
          last: true,
        ),
      ],
      _Ask.receiver => [
        ask('Who collects it?'),
        field('parcel-receiver', _receiver, 'Name', first: true),
        field(
          'parcel-receiver-phone',
          _receiverPhone,
          'Phone number',
          keyboard: TextInputType.phone,
          last: true,
        ),
      ],
      _Ask.price => [
        ask(
          'What does it cost?',
          widget.request == null
              ? 'The price is written down. You take the money yourself.'
              : '${_what.text} · ${_kilos.text} kg. Agree the price in person. This does not record payment.',
        ),
        field(
          'parcel-price',
          _price,
          'Price',
          prefix: 'GH₵ ',
          first: true,
          last: true,
          keyboard: number,
          only: [cedisTyped],
        ),
        if (widget.request != null)
          SettingsCard(
            tone: tone,
            children: [
              SettingsSwitchRow(
                key: const ValueKey('parcel-agreed'),
                tone: tone,
                look: look,
                icon: HugeIconsStroke.package,
                title:
                    'I inspected the parcel and the sender agreed to this price',
                value: _agreed,
                onChanged: _busy || twoPlaces(_of(_price)) == null
                    ? null
                    : (v) => setState(() => _agreed = v),
              ),
            ],
          ),
      ],
      _Ask.done => const [],
    };
  }
}

/// The receiver says the code.
class HandOverSteps extends ConsumerStatefulWidget {
  const HandOverSteps({
    super.key,
    required this.businessId,
    required this.parcel,
  });

  final String businessId;
  final Parcel parcel;

  @override
  ConsumerState<HandOverSteps> createState() => _HandOverStepsState();
}

class _HandOverStepsState extends ConsumerState<HandOverSteps> {
  final _code = TextEditingController();
  late final String? _openedBy;
  late final String _business;
  late Parcel _parcel;
  bool _busy = false;
  bool _retryRead = false;
  String? _error;
  String? _stop;
  int? _tries;

  @override
  void initState() {
    super.initState();
    _openedBy = ref.read(authProvider).user?.id;
    _business = widget.businessId;
    _parcel = widget.parcel;
  }

  bool get _byCode => _parcel.hasCode && !_parcel.blocked;
  bool get _allowed =>
      widget.businessId == _business &&
      _parcel.businessId == _business &&
      widget.parcel.id == _parcel.id &&
      ref.read(authProvider).user?.id == _openedBy &&
      stillMayRide(ref, _business, workParcels);

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  // A grant can be revoked or reloaded while a write is in flight. Do not
  // show success, keep a code around, or unlock the old form on a later grant.
  bool _stillReviewing() {
    if (_allowed) return true;
    _code.clear();
    setState(() {
      _busy = false;
      _stop = 'Access changed. Reopen your workplace.';
    });
    return false;
  }

  void _give() {
    if (_byCode && _code.text.length == 6) _submit(_code.text);
  }

  Future<void> _without() async {
    if (_busy || !_allowed || _stop != null) return;
    final sure = await AzamanConfirmSheet.show(
      context,
      title: 'Hand it over without the code?',
      message:
          'Be sure it is ${_parcel.receiver}. The parcel keeps a note '
          'that no code was given.',
      confirmLabel: 'Hand it over',
      cancelLabel: 'Not now',
      confirmKey: const ValueKey('without-yes'),
    );
    if (mounted && sure == true) await _submit(null);
  }

  Future<void> _submit(String? code) async {
    if (_busy || _stop != null || !_allowed || !_parcel.canHandOver) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final changed = await ref
          .read(parcelApiProvider(_business))
          .handOver(_parcel, code: code);
      if (!mounted || !_stillReviewing()) return;
      AzamanHaptics.confirm();
      say(
        context,
        changed
            ? 'Handed over to ${_parcel.receiver}.'
            : 'This handover was already recorded.',
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted || !_stillReviewing()) return;
      _code.clear();
      AzamanHaptics.warn();
      if (error is ApiException &&
          (error.statusCode == 401 || error.statusCode == 403)) {
        setState(() {
          _stop = 'Access changed. Reopen your workplace.';
          _busy = false;
        });
        ref.invalidate(handsProvider(_business));
        return;
      }
      await _check(error);
    }
  }

  // A connection failure can follow a committed handover. Never resubmit a
  // collection code or switch methods while the answer is in doubt. A wrong
  // code consumes a try and changes the revision, so read that back too.
  Future<void> _check([Object? error]) async {
    if (!_allowed || (_busy && error == null)) return;
    setState(() {
      _busy = true;
      _retryRead = false;
      _stop = 'Checking the waybill…';
    });
    try {
      final now =
          (await ref.read(parcelApiProvider(_business)).open(_parcel.id))
              .parcel;
      if (!mounted || !_stillReviewing()) return;
      final sameLeg =
          now.tripId == _parcel.tripId &&
          now.number == _parcel.number &&
          now.receiver == _parcel.receiver &&
          now.receiverPhone == _parcel.receiverPhone;
      if (!sameLeg) {
        _stop =
            'The trip or receiver changed. Review the new waybill before handing anything over.';
      } else if (now.state == ParcelState.handed) {
        final review = now.review;
        final who = review == null
            ? 'Handover already recorded.'
            : review.independent
            ? 'Another team member recorded this handover.'
            : 'Your handover is already recorded.';
        _stop = [
          who,
          if (review != null) review.words,
          'Do not hand the parcel over again.',
        ].join(' ');
      } else if (error is ApiException &&
          error.code == 'CODE_WRONG' &&
          now.state == _parcel.state &&
          now.canHandOver &&
          now.hasCode &&
          !now.blocked &&
          error.body?['triesLeft'] != 0) {
        final left = error.body?['triesLeft'];
        _tries = left is int && left > 0 && left < 5 ? left : null;
        _parcel = now;
        _error = 'That code is not right.';
        _stop = null;
      } else if (now.blocked) {
        _stop =
            'Too many wrong codes. Go back to the parcel and make a new code.';
      } else if (error is ApiException && error.statusCode < 500) {
        _stop =
            'The handover was refused. Check the parcel again. ${plainError(error)}';
      } else {
        _stop =
            'Handover not confirmed. Check the parcel with your team before you try again.';
      }
    } catch (_) {
      if (!mounted) return;
      _retryRead = true;
      _stop = 'Result unknown. Keep the parcel until you can check its status.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authProvider.select((s) => s.user?.id));
    ref.watch(handsProvider(_business));
    final allowed = _allowed;
    final stop = !allowed
        ? 'Access changed. Reopen your workplace.'
        : !_parcel.canHandOver
        ? 'Open the parcel again to check this trip.'
        : _stop;
    return AskPage(
      title: allowed ? _parcel.number ?? 'Parcel' : 'Parcel',
      step: 0,
      busy: allowed && _busy,
      children: (tone, look) => [
        if (stop != null) ...[
          StepQuestion('Check the parcel', look: look, under: stop),
          if (allowed && _retryRead)
            SettingsButton(
              key: const ValueKey('hand-check'),
              look: look,
              label: 'Check status',
              onTap: _busy ? null : () => _check(),
            ),
          if (!_busy || !allowed)
            SettingsButton(
              key: const ValueKey('hand-back'),
              look: look,
              label: 'Go back',
              onTap: () => Navigator.of(context).pop(),
            ),
        ] else ...[
          StepQuestion(
            _byCode
                ? 'What code does ${_parcel.receiver} say?'
                : 'Hand it over to ${_parcel.receiver}?',
            look: look,
            under: _byCode
                ? _tries == null
                      ? 'Six digits. After five wrong ones a new code is needed.'
                      : _tries == 1
                      ? 'One try left.'
                      : '$_tries tries left.'
                : _parcel.blocked
                ? 'There were too many wrong codes. Go back and make a new one, or hand it over without.'
                : 'This parcel has no code. Go back and make one, or hand it over without.',
            error: _error,
            errorKey: const ValueKey('hand-error'),
          ),
          if (_byCode) ...[
            StepField(
              key: const ValueKey('hand-code'),
              tone: tone,
              look: look,
              controller: _code,
              label: 'Code',
              keyboard: TextInputType.number,
              only: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              autofocus: true,
              size: 28,
              onChanged: () => setState(() => _error = null),
              onDone: _give,
            ),
            StepButtons(
              nextKey: const ValueKey('hand-over'),
              look: look,
              label: 'Hand it over',
              busy: _busy,
              onNext: _code.text.length == 6 ? _give : null,
            ),
          ],
          SettingsButton(
            key: const ValueKey('hand-without'),
            look: look,
            label: _byCode
                ? 'They do not have the code'
                : 'Hand it over without',
            onTap: _busy ? null : _without,
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }
}

/// Returned to the sender, or not found: always with what happened.
class ParcelReasonSteps extends ConsumerStatefulWidget {
  const ParcelReasonSteps({
    super.key,
    required this.businessId,
    required this.parcel,
    required this.to,
  });

  final String businessId;
  final Parcel parcel;
  final ParcelState to;

  @override
  ConsumerState<ParcelReasonSteps> createState() => _ParcelReasonStepsState();
}

class _ParcelReasonStepsState extends ConsumerState<ParcelReasonSteps>
    with SavesOnce {
  final _why = TextEditingController();

  late final String? _openedBy;
  late final String _business;
  bool _checkAgain = false;

  @override
  void initState() {
    super.initState();
    _openedBy = ref.read(authProvider).user?.id;
    _business = widget.businessId;
  }

  bool get _allowed =>
      ref.read(authProvider).user?.id == _openedBy &&
      widget.businessId == _business &&
      widget.parcel.businessId == _business &&
      stillMayRide(ref, _business, workParcels);

  bool get _returned => widget.to == ParcelState.returned;

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_allowed || _checkAgain || busy) return;
    await save(
      () async {
        try {
          await ref
              .read(parcelApiProvider(_business))
              .step(widget.parcel, widget.to, reason: _why.text.trim());
        } catch (_) {
          _checkAgain = true;
          rethrow;
        }
        if (!mounted || !_allowed) {
          _checkAgain = true;
          throw const FormatException(
            'Access changed. Check the parcel again.',
          );
        }
      },
      done: _returned
          ? 'Noted: it goes back to ${widget.parcel.sender}.'
          : 'Noted: it is not found.',
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authProvider.select((s) => s.user?.id));
    ref.watch(handsProvider(_business));
    if (!_allowed || _checkAgain) {
      return SettingsPage(
        title: 'Parcel',
        lower: (context, tone, look) => SettingsNote(
          !_allowed
              ? 'Access changed. Reopen your workplace.'
              : 'Go back to check the parcel before trying again. ${error ?? ''}',
          look: look,
        ),
      );
    }
    final ready = _why.text.trim().length >= 3;
    return AskPage(
      title: widget.parcel.number ?? 'Parcel',
      step: 0,
      busy: busy,
      children: (tone, look) => [
        StepQuestion(
          _returned ? 'Why does it go back?' : 'What happened?',
          look: look,
          under: _returned
              ? 'Sender and receiver are told that it is returned.'
              : 'Sender and receiver are told that you are looking for it.',
          error: error,
          errorKey: const ValueKey('reason-error'),
        ),
        StepChips(
          tone: tone,
          keyName: 'reason',
          all: _returned
              ? const ['Nobody collected it', 'The sender wants it back']
              : const ['Not on the coach', 'Taken by somebody else'],
          chosen: (one) => _why.text.trim() == one,
          onTap: (one) => setState(() => _why.text = one),
        ),
        const SizedBox(height: 12),
        StepField(
          key: const ValueKey('reason-own'),
          tone: tone,
          look: look,
          controller: _why,
          label: 'In your words',
          lines: 3,
          onChanged: () => setState(() => error = null),
        ),
        StepButtons(
          nextKey: const ValueKey('reason-save'),
          look: look,
          label: _returned ? 'It goes back' : 'It is not found',
          busy: busy,
          onNext: ready ? _save : null,
        ),
      ],
    );
  }
}

class ParcelPriceStep extends ConsumerStatefulWidget {
  const ParcelPriceStep({
    super.key,
    required this.businessId,
    required this.parcel,
  });

  final String businessId;
  final Parcel parcel;

  @override
  ConsumerState<ParcelPriceStep> createState() => _ParcelPriceStepState();
}

class _ParcelPriceStepState extends ConsumerState<ParcelPriceStep>
    with SavesOnce {
  late final _price = TextEditingController(text: widget.parcel.price);

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  late final String? _openedBy;
  late final String _business;
  late final Parcel _before;
  bool _recheck = false;

  @override
  void initState() {
    super.initState();
    _openedBy = ref.read(authProvider).user?.id;
    _business = widget.businessId;
    _before = widget.parcel;
    ref.listenManual(authProvider.select((s) => s.user?.id), (_, _) {
      _recheck = true;
    });
  }

  bool get _allowed =>
      ref.read(authProvider).user?.id == _openedBy &&
      widget.businessId == _business &&
      _before.businessId == _business &&
      _before.canPrice &&
      widget.parcel.id == _before.id &&
      widget.parcel.updatedAt == _before.updatedAt &&
      stillMayRide(ref, _business, workParcels);

  void _save() {
    final price = twoPlaces(_price.text);
    if (busy ||
        _recheck ||
        !_allowed ||
        price == null ||
        price == _before.price) {
      return;
    }
    save(() async {
      try {
        await ref.read(parcelApiProvider(_business)).price(_before, price);
        if (!mounted || !_allowed || _recheck) {
          throw const FormatException('Access changed. Reopen your workplace.');
        }
      } catch (_) {
        _recheck = true;
        rethrow;
      }
    }, done: 'The price is ${cedis(price)}.');
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authProvider.select((s) => s.user?.id));
    ref.watch(handsProvider(_business));
    if (!_allowed || _recheck) {
      return SettingsPage(
        title: 'Parcel',
        lower: (context, tone, look) => SettingsNote(
          !_allowed
              ? 'Access changed. Reopen your workplace.'
              : 'Go back to check the price on the waybill before trying again.',
          look: look,
        ),
      );
    }
    final price = twoPlaces(_price.text);
    return AskPage(
      title: widget.parcel.number ?? 'Parcel',
      step: 0,
      busy: busy,
      children: (tone, look) => [
        StepQuestion(
          'What does it cost?',
          look: look,
          error: error,
          errorKey: const ValueKey('price-error'),
        ),
        StepField(
          key: const ValueKey('new-price'),
          tone: tone,
          look: look,
          controller: _price,
          label: 'Price',
          prefix: 'GH₵ ',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          only: [cedisTyped],
          autofocus: true,
          size: 24,
          onChanged: () => setState(() => error = null),
          onDone: _save,
        ),
        StepButtons(
          nextKey: const ValueKey('price-save'),
          look: look,
          label: 'Save',
          busy: busy,
          onNext: price == null || price == widget.parcel.price ? null : _save,
        ),
      ],
    );
  }
}

/// One parcel, or all that were left behind, onto another trip.
class MoveParcelsSteps extends ConsumerStatefulWidget {
  const MoveParcelsSteps({
    super.key,
    required this.businessId,
    required this.parcels,
  });

  final String businessId;
  final List<Parcel> parcels;

  @override
  ConsumerState<MoveParcelsSteps> createState() => _MoveParcelsStepsState();
}

class _MoveParcelsStepsState extends ConsumerState<MoveParcelsSteps>
    with SavesOnce {
  late DateTime _day = dayOf(ref.read(rideNowProvider)());
  Trip? _to;
  late final String? _openedBy;
  late final String _business;
  bool _recheck = false;

  @override
  void initState() {
    super.initState();
    _openedBy = ref.read(authProvider).user?.id;
    _business = widget.businessId;
  }

  bool get _allowed =>
      ref.read(authProvider).user?.id == _openedBy &&
      _business == widget.businessId &&
      stillMayRide(ref, _business, workParcels);

  Future<void> _record(
    Future<void> Function(ParcelApi) operation,
    String done,
  ) async {
    if (busy || !_allowed || _recheck) return;
    await save(() async {
      try {
        await operation(ref.read(parcelApiProvider(_business)));
        if (!mounted || !_allowed) {
          throw const FormatException(
            'Reopen your workplace to check the move.',
          );
        }
      } catch (_) {
        // Do not reuse a stale departure or the waybill list after a lost reply.
        _recheck = true;
        rethrow;
      }
    }, done: done);
  }

  Future<void> _receive() async {
    final next = _to;
    if (busy || next == null || !_allowed || _recheck) return;
    final parcel = widget.parcels.single;
    final sure = await AzamanConfirmSheet.show(
      context,
      title: 'Parcel received at ${parcel.arrivalStation}?',
      message:
          'Check ${parcel.number ?? parcel.what} against the parcel in hand. '
          'It will wait here for the ${dayAndClock(next.leaves)} trip to ${next.to}. '
          'The receiver still needs to collect it.',
      confirmLabel: 'I received the parcel',
      cancelLabel: 'Not yet',
      confirmKey: const ValueKey('parcel-received'),
    );
    if (sure != true || !mounted) return;
    await _record(
      (api) => api.transfer(parcel, next),
      'Received at ${parcel.arrivalStation}. Load it on the next coach.',
    );
  }

  Future<void> _save() async {
    final next = _to;
    if (next == null) return;
    await _record(
      (api) => api.move(widget.parcels, next),
      '${many(widget.parcels.length, 'parcel goes', 'parcels go')} with '
      'the ${clock(next.leaves)} trip.',
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(authProvider.select((s) => s.user?.id));
    ref.watch(handsProvider(_business));
    if (!_allowed || _recheck) {
      return AskPage(
        title: 'Parcels',
        step: 0,
        children: (tone, look) => [
          StepQuestion(
            'Check the parcels again',
            look: look,
            under:
                'Go back to see where each parcel is before choosing a trip.',
            error: _allowed ? error : 'Access changed. Reopen your workplace.',
            errorKey: const ValueKey('move-error'),
          ),
        ],
      );
    }
    final one = widget.parcels.length == 1;
    final transfer = one && widget.parcels.single.canTransfer;
    final station = transfer ? widget.parcels.single.arrivalStation : null;
    return AskPage(
      title: one
          ? widget.parcels.first.number ?? 'Parcel'
          : many(widget.parcels.length, 'parcel'),
      step: 0,
      busy: busy,
      children: (tone, look) => [
        StepQuestion(
          transfer
              ? 'Which trip leaves $station next?'
              : 'Which trip ${one ? 'does it' : 'do they'} go with?',
          look: look,
          under: transfer
              ? 'Choose the agreed connection. Confirm only when you have the parcel.'
              : 'Senders and receivers are told. Load them on the new coach.',
          error: error,
          errorKey: const ValueKey('move-error'),
        ),
        IgnorePointer(
          ignoring: busy,
          child: TripChoices(
            businessId: widget.businessId,
            tone: tone,
            look: look,
            day: _day,
            except: one ? widget.parcels.first.tripId : null,
            station: station,
            onDay: (d) => setState(() {
              _day = d;
              _to = null;
            }),
            chosen: _to?.id,
            onChosen: (t) => setState(() {
              _to = t;
              error = null;
            }),
          ),
        ),
        StepButtons(
          nextKey: const ValueKey('parcels-move'),
          look: look,
          label: transfer
              ? 'Review transfer'
              : one
              ? 'Move it'
              : 'Move them',
          busy: busy,
          onNext: _to == null
              ? null
              : transfer
              ? _receive
              : _save,
        ),
      ],
    );
  }
}
