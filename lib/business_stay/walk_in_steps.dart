// lib/business_stay/walk_in_steps.dart
// =============================================================================
// SOMEBODY WALKS IN AND TAKES A ROOM NOW, one question at a time:
//
//   who      a name, or their AZM-ID when they have Azaman
//   phone    only without an account, and it may stay empty
//   long     nights, or for the day when this hotel lets rooms for the day
//   people   how many
//   room     only rooms that are clean, empty and free for all of it, with
//            what the stay costs
//   deposit  what they paid now, if anything
//
// The room is theirs when the server says so. When it was taken meanwhile the
// page goes back to the rooms and says why.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_bits.dart' show PersonPicture;
import 'package:azaman/business_stay/desk_data.dart';
import 'package:azaman/business_stay/room_data.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/hotel_staff_service.dart'
    show frontDeskDayProvider;
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

enum _Ask { who, phone, long, people, room, deposit }

class WalkInSteps extends ConsumerStatefulWidget {
  const WalkInSteps({super.key, required this.businessId, this.today});

  final String businessId;

  /// Ghana's day; now, unless a test fixes it.
  final DateTime? today;

  @override
  ConsumerState<WalkInSteps> createState() => _WalkInStepsState();
}

class _WalkInStepsState extends ConsumerState<WalkInSteps> {
  final _name = TextEditingController();
  final _azm = TextEditingController();
  final _phone = TextEditingController();
  final _nightsTyped = TextEditingController();
  final _people = TextEditingController();
  final _deposit = TextEditingController();

  _Ask _step = _Ask.who;
  bool _byAccount = false;
  GuestAccount? _account;

  /// For the day; else the nights typed or tapped.
  bool _forDay = false;
  RoomForStay? _room;
  Future<List<RoomForStay>>? _rooms;
  bool _busy = false;
  bool _checkDesk = false;
  String? _error;

  late final DateTime _today = widget.today ?? ghanaToday();
  DeskApi get _api => ref.read(deskApiProvider(widget.businessId));

  int? get _nights => int.tryParse(_nightsTyped.text);
  int? get _guests => int.tryParse(_people.text);

  @override
  void dispose() {
    for (final c in [_name, _azm, _phone, _nightsTyped, _people, _deposit]) {
      c.dispose();
    }
    super.dispose();
  }

  HotelChoices? get _choices =>
      ref.read(hotelChoicesProvider(widget.businessId)).valueOrNull;

  StayWhen get _when => _forDay
      ? StayWhen.day(_today, from: null, until: _choices?.dayUntil)
      : StayWhen.nights(
          _today,
          DateTime(_today.year, _today.month, _today.day + _nights!),
        );

  /// The questions in the order they come; the phone only without an account.
  List<_Ask> get _order => [
    for (final a in _Ask.values)
      if (a != _Ask.phone || !_byAccount) a,
  ];

  bool get _answered => switch (_step) {
    _Ask.who =>
      _byAccount
          ? _account != null || _azm.text.trim().isNotEmpty
          : _name.text.trim().isNotEmpty,
    _Ask.phone => true,
    _Ask.long => _forDay || ((_nights ?? 0) >= 1 && (_nights ?? 0) <= 60),
    _Ask.people => (_guests ?? 0) >= 1 && (_guests ?? 0) <= 50,
    _Ask.room => _room != null,
    _Ask.deposit => _deposit.text.trim().isEmpty || _paid != null,
  };

  String? get _paid {
    final typed = twoPlaces(_deposit.text);
    return typed != null && double.parse(typed) > 0 ? typed : null;
  }

  void _show(_Ask step, {String? error}) => setState(() {
    _error = error;
    _step = step;
    if (step == _Ask.room) {
      _room = null;
      _rooms = _api.roomsFor(_when, people: _guests);
    }
  });

  void _back() => _show(_order[_order.indexOf(_step) - 1]);

  Future<void> _next() async {
    if (!_answered || _busy) return;
    if (_step == _Ask.who && _byAccount && _account == null) {
      return _lookUp();
    }
    if (_step == _Ask.deposit) return _save();
    _show(_order[_order.indexOf(_step) + 1]);
  }

  /// Finds the account and shows who it is; the next tap goes on.
  Future<void> _lookUp() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final searched = _azm.text;
    GuestAccount? who;
    String? error;
    try {
      who = await _api.guestById(searched);
      if (who == null) error = 'Nobody has that AZM-ID. Look at it again.';
    } catch (e) {
      error = plainError(e);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (_azm.text != searched) return;
      _account = who;
      _error = error;
    });
  }

  bool _eligible(RoomForStay r) =>
      r.ready &&
      r.bookable &&
      r.room.id.isNotEmpty &&
      r.room.status == 'AVAILABLE' &&
      !r.room.away &&
      !r.room.guestInside &&
      (r.room.sleeps ?? 0) >= _guests! &&
      (pesewasOf(r.price) ?? 0) > 0;

  Future<void> _save() async {
    final room = _room!;
    final deposit = _paid;
    if (deposit != null && pesewasOf(deposit)! > pesewasOf(room.price)!) {
      setState(
        () => _error = 'The deposit cannot exceed ${cedis(room.price)}.',
      );
      return;
    }
    final phone = _phone.text.trim();
    final guest = _byAccount
        ? WalkInGuest.account(_account!)
        : WalkInGuest.named(
            _name.text.trim(),
            phone: phone.isEmpty ? null : phone,
          );
    setState(() {
      _busy = true;
      _error = null;
    });
    var sent = false;
    try {
      final api = _api;
      final current = await api.roomsFor(_when, people: _guests);
      if (!mounted) return;
      final selected = current
          .where((r) => r.room.id == room.room.id)
          .singleOrNull;
      if (selected == null ||
          !_eligible(selected) ||
          selected.room.number != room.room.number ||
          selected.room.type != room.room.type ||
          selected.price != room.price) {
        setState(() {
          _busy = false;
          _room = null;
          _deposit.clear();
          _rooms = Future.value(current);
          _step = _Ask.room;
          _error =
              'The room or its price changed. Choose again before check-in.';
        });
        return;
      }
      if (deposit != _paid ||
          _api.client != api.client ||
          widget.businessId != api.businessId ||
          (widget.today == null && _today != ghanaToday())) {
        setState(() {
          _busy = false;
          _error = 'The walk-in changed. Review the guest and room again.';
        });
        return;
      }
      sent = true;
      await api.walkIn(
        guest,
        roomId: room.room.id,
        nights: _forDay ? null : _nights,
        people: _guests!,
        deposit: deposit,
        price: room.price!,
        arrivalDay: _today,
      );
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      _busy = false;
      if (sent &&
          (e is! ApiException ||
              e.statusCode < 400 ||
              e.statusCode >= 500 ||
              e.statusCode == 408)) {
        ref.invalidate(roomsProvider(widget.businessId));
        ref.invalidate(frontDeskDayProvider);
        setState(() => _checkDesk = true);
        return;
      }
      final code = e is ApiException ? e.code : null;
      _show(switch (code) {
        'WALK_IN_CHANGED' ||
        'ROOM_NOT_READY' ||
        'ROOM_NOT_FOUND' ||
        'BOOKED' ||
        'BLOCKED' ||
        'TOO_SMALL' ||
        'NO_PRICE' => _Ask.room,
        'INVALID_PHONE' => _byAccount ? _step : _Ask.phone,
        'GUEST_REQUIRED' || 'NAME_TOO_LONG' || 'CUSTOMER_NOT_FOUND' => _Ask.who,
        'DAY_STAY_OFF' || 'DAY_STAY_TOO_LATE' => _Ask.long,
        _ => _step,
      }, error: plainError(e));
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    ref.invalidate(roomsProvider(widget.businessId));
    say(context, '${guest.called} is in ${room.room.name}.');
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    // Whether this hotel lets rooms for the day decides what is asked.
    final choices = ref.watch(hotelChoicesProvider(widget.businessId));
    if (_checkDesk) {
      return SettingsPage(
        title: 'Walk-in',
        lower: (context, tone, look) => Column(
          children: [
            SettingsNote(
              'Check-in could not be confirmed. Check the front desk for ${_room!.room.name} before entering the guest or deposit again.',
              look: look,
            ),
            SettingsButton(
              look: look,
              label: 'Back to desk',
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ],
        ),
      );
    }
    final first = _step == _order.first;
    return PopScope(
      canPop: !_busy && first,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_busy) _back();
      },
      child: SettingsPage(
        title: 'Walk-in',
        lower: (context, tone, look) => StepSlider(
          step: _step.index,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StepQuestion(
                switch (_step) {
                  _Ask.who =>
                    _byAccount ? 'What is their AZM-ID?' : 'Who is the guest?',
                  _Ask.phone => 'Their phone number?',
                  _Ask.long => 'How long do they stay?',
                  _Ask.people => 'How many people?',
                  _Ask.room => 'Which room?',
                  _Ask.deposit => 'Did they pay something now?',
                },
                look: look,
                under: _under,
                error: _error,
                errorKey: const ValueKey('walk-error'),
              ),
              ..._answers(tone, look, choices.valueOrNull),
              StepButtons(
                nextKey: const ValueKey('walk-next'),
                look: look,
                label: switch (_step) {
                  _Ask.who when _byAccount && _account == null => 'Find them',
                  _Ask.deposit => 'Give them ${_room!.room.name}',
                  _ => 'Next',
                },
                busy: _busy,
                onBack: first ? null : _back,
                onNext: _answered ? _next : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? get _under => switch (_step) {
    _Ask.phone => 'You can leave it empty.',
    _Ask.room => [
      _when.length,
      _guests == 1 ? '1 guest' : '$_guests guests',
    ].join(' · '),
    _Ask.deposit =>
      '${_when.length} in ${_room!.room.name} is ${cedis(_room!.price)}. '
          'Leave it empty when they paid nothing yet.',
    _ => null,
  };

  List<Widget> _answers(
    AzTwoTone tone,
    SettingsLook look,
    HotelChoices? choices,
  ) => switch (_step) {
    _Ask.who => [
      if (_byAccount) ...[
        StepField(
          key: const ValueKey('walk-azm'),
          tone: tone,
          look: look,
          controller: _azm,
          label: 'For example AZM-000000123',
          capitals: TextCapitalization.characters,
          onChanged: () => setState(() {
            _account = null;
            _error = null;
          }),
          onDone: _next,
        ),
        if (_account case final who?)
          Padding(
            key: const ValueKey('walk-found'),
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
            child: Row(
              children: [
                PersonPicture(name: who.name, picture: who.picture, size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    who.name,
                    style: TextStyle(
                      color: look.ink,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ] else
        StepField(
          key: const ValueKey('walk-name'),
          tone: tone,
          look: look,
          controller: _name,
          label: 'Their name',
          capitals: TextCapitalization.words,
          onChanged: () => setState(() => _error = null),
          onDone: _next,
        ),
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: SettingsButton(
            key: const ValueKey('walk-account'),
            look: look,
            label: _byAccount ? 'They have no Azaman' : 'They have Azaman',
            onTap: _busy
                ? null
                : () => setState(() {
                    _byAccount = !_byAccount;
                    _account = null;
                    _error = null;
                  }),
          ),
        ),
      ),
    ],
    _Ask.phone => [
      StepField(
        key: const ValueKey('walk-phone'),
        tone: tone,
        look: look,
        controller: _phone,
        label: 'Phone number',
        keyboard: TextInputType.phone,
        onChanged: () => setState(() => _error = null),
        onDone: _next,
      ),
    ],
    _Ask.long => [
      if (choices?.dayOn ?? false)
        ChoiceCard(
          key: const ValueKey('walk-day'),
          tone: tone,
          title: 'For the day',
          words: 'Until ${choices!.dayUntil ?? '—'} today',
          chosen: _forDay,
          onTap: () => setState(() {
            _error = null;
            _forDay = !_forDay;
            _nightsTyped.clear();
          }),
        ),
      StepChips(
        tone: tone,
        keyName: 'walk-nights',
        all: const ['1 night', '2 nights', '3 nights', '4 nights', '7 nights'],
        chosen: (n) => !_forDay && _nights == int.parse(n.split(' ').first),
        onTap: (n) => setState(() {
          _error = null;
          _forDay = false;
          _nightsTyped.text = n.split(' ').first;
        }),
      ),
      const SizedBox(height: 12),
      _number(
        tone,
        look,
        'walk-nights-typed',
        _nightsTyped,
        'Or type nights',
        () {
          _forDay = false;
        },
      ),
    ],
    _Ask.people => [
      StepChips(
        tone: tone,
        keyName: 'walk-people',
        all: const ['1', '2', '3', '4', '5', '6'],
        chosen: (n) => n == _people.text,
        onTap: (n) => setState(() => _people.text = n),
      ),
      const SizedBox(height: 12),
      _number(
        tone,
        look,
        'walk-people-typed',
        _people,
        'Or type the number',
        () {},
      ),
    ],
    _Ask.room => [_roomList(tone, look)],
    _Ask.deposit => [
      StepField(
        key: const ValueKey('walk-deposit'),
        tone: tone,
        look: look,
        controller: _deposit,
        label: 'Paid now',
        prefix: 'GH₵ ',
        size: 24,
        keyboard: const TextInputType.numberWithOptions(decimal: true),
        only: [cedisTyped],
        onChanged: () => setState(() => _error = null),
        onDone: _next,
      ),
    ],
  };

  Widget _number(
    AzTwoTone tone,
    SettingsLook look,
    String key,
    TextEditingController controller,
    String label,
    VoidCallback also,
  ) => StepField(
    key: ValueKey(key),
    tone: tone,
    look: look,
    controller: controller,
    label: label,
    keyboard: TextInputType.number,
    only: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(2),
    ],
    onChanged: () => setState(() {
      _error = null;
      also();
    }),
    onDone: _next,
  );

  Widget _roomList(AzTwoTone tone, SettingsLook look) =>
      FutureBuilder<List<RoomForStay>>(
        future: _rooms,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: Center(child: AzTurning(size: 26)),
            );
          }
          if (snap.hasError) {
            return SettingsProblem(
              tone: tone,
              text: plainError(snap.error),
              onRetry: () => _show(_Ask.room),
            );
          }
          final free = [
            for (final r in snap.requireData)
              if (_eligible(r)) r,
          ];
          if (free.isEmpty) {
            return SettingsNote(
              'No room is clean, empty and free for ${_when.length} and '
              '${_guests == 1 ? '1 guest' : '$_guests guests'}. Try a shorter '
              'stay, or have a room cleaned first.',
              key: const ValueKey('walk-no-rooms'),
              look: look,
            );
          }
          return Column(
            children: [
              for (final r in free)
                ChoiceCard(
                  key: ValueKey('walk-room-${r.room.id}'),
                  tone: tone,
                  title: r.room.name,
                  words: [
                    typeName(r.room.type),
                    r.room.sleepsWords,
                    ?r.room.beds,
                  ].join(' · '),
                  note: cedis(r.price),
                  chosen: _room?.room.id == r.room.id,
                  onTap: () => setState(() {
                    _error = null;
                    _room = r;
                  }),
                ),
            ],
          );
        },
      );
}
