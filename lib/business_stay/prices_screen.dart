// lib/business_stay/prices_screen.dart
// =============================================================================
// WHAT THE ROOMS COST, the way this hotel prices.
//
// Each hotel decides for itself. Two switches say whether it has a weekend
// price and whether it lets rooms for the day; what is off is nowhere on this
// page, and guests never see it. Below them each type of room with its prices,
// then the nights that cost something else.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_stay/price_steps.dart';
import 'package:azaman/business_stay/room_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class PricesScreen extends ConsumerStatefulWidget {
  const PricesScreen({super.key, required this.businessId});

  final String businessId;

  @override
  ConsumerState<PricesScreen> createState() => _PricesScreenState();
}

class _PricesScreenState extends ConsumerState<PricesScreen> {
  /// The switch that is being saved.
  String? _saving;
  String? _failed;
  String? _problem;

  String get _id => widget.businessId;

  void _readAgain() {
    ref.invalidate(hotelChoicesProvider(_id));
    ref.invalidate(roomsProvider(_id));
    ref.invalidate(specialNightsProvider(_id));
  }

  void _go(Widget page) => pushWithHorizontalTransition<void>(context, page);

  Future<void> _choose(String what, Json said) async {
    if (_saving != null) return;
    setState(() {
      _saving = what;
      _failed = null;
    });
    try {
      await ref.read(roomApiProvider(_id)).choose(said);
      ref.invalidate(hotelChoicesProvider(_id));
      await ref.read(hotelChoicesProvider(_id).future);
      if (mounted) AzamanHaptics.confirm();
    } catch (e) {
      if (mounted) {
        AzamanHaptics.warn();
        _failed = what;
        _problem = plainError(e);
      }
    }
    if (mounted) setState(() => _saving = null);
  }

  /// Rooms for the day need their hours first, so turning it on asks for them.
  void _day(HotelChoices c, bool on) => on
      ? _go(DayHoursSteps(businessId: _id, choices: c))
      : _choose('day', {'dayStayOn': false});

  Future<void> _backToUsual(SpecialNights s, List<SpecialNights> all) async {
    final more = s.type == null && all.any((o) => o != s && o.touches(s));
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Back to the usual price?',
      message:
          '${s.name}, ${s.nights}. '
          '${more ? 'Prices of single types for those nights go too. ' : ''}'
          'Bookings already made keep their price.',
      confirmLabel: 'Usual price',
      cancelLabel: 'Keep it',
    );
    if (yes != true || !mounted) return;
    try {
      await ref
          .read(roomApiProvider(_id))
          .setNights(s.meant, first: s.first, last: s.last);
      if (mounted) say(context, 'Those nights cost the usual price again.');
    } catch (e) {
      if (mounted) say(context, plainError(e), problem: true);
    }
    if (mounted) ref.invalidate(specialNightsProvider(_id));
  }

  @override
  Widget build(BuildContext context) {
    final choices = ref.watch(hotelChoicesProvider(_id));
    final rooms = ref.watch(roomsProvider(_id));
    final c = choices.valueOrNull;
    final all = rooms.valueOrNull;
    return SettingsPage(
      title: 'Prices',
      scrollKey: const PageStorageKey('business-prices'),
      onRefresh: () async {
        _readAgain();
        try {
          await ref.read(hotelChoicesProvider(_id).future);
        } catch (_) {
          // The page says it.
        }
      },
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (c == null || all == null)
            choices.hasError || rooms.hasError
                ? SettingsProblem(
                    tone: tone,
                    text: plainError(choices.error ?? rooms.error),
                    onRetry: _readAgain,
                  )
                : const Padding(
                    padding: EdgeInsets.symmetric(vertical: 60),
                    child: Center(child: AzTurning(size: 26)),
                  )
          else ...[
            ..._switches(tone, look, c),
            ..._every(tone, look, c, all),
            ..._types(tone, look, c, RoomType.of(all)),
            ..._special(tone, look, RoomType.of(all)),
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  List<Widget> _switches(AzTwoTone tone, SettingsLook look, HotelChoices c) => [
    SettingsCard(
      tone: tone,
      children: [
        SettingsSwitchRow(
          key: const ValueKey('price-weekend'),
          look: look,
          tone: tone,
          icon: HugeIconsStroke.calendar03,
          title: 'Weekend price',
          subtitle: c.weekendOn ? null : 'Every night costs the same',
          value: c.weekendOn,
          saving: _saving == 'weekend',
          problem: _failed == 'weekend' ? _problem : null,
          onChanged: (on) => _choose('weekend', {'weekendPriceOn': on}),
        ),
        if (c.weekendOn)
          SettingsRow(
            key: const ValueKey('price-weekend-nights'),
            look: look,
            icon: HugeIconsStroke.moon02,
            title: 'Which nights',
            value: c.nightsWords,
            onTap: () => _go(WeekendNightsStep(businessId: _id, choices: c)),
          ),
        SettingsSwitchRow(
          key: const ValueKey('price-day'),
          look: look,
          tone: tone,
          icon: HugeIconsStroke.sun03,
          title: 'Rooms for the day',
          subtitle: c.dayOn ? null : 'For a guest who leaves the same day',
          value: c.dayOn,
          saving: _saving == 'day',
          problem: _failed == 'day' ? _problem : null,
          onChanged: (on) => _day(c, on),
        ),
        if (c.dayOn)
          SettingsRow(
            key: const ValueKey('price-day-hours'),
            look: look,
            icon: HugeIconsStroke.clock01,
            title: 'From when until when',
            value: '${c.dayFrom ?? '—'} to ${c.dayUntil ?? '—'}',
            onTap: () => _go(DayHoursSteps(businessId: _id, choices: c)),
          ),
        SettingsRow(
          key: const ValueKey('price-times'),
          look: look,
          icon: HugeIconsStroke.key01,
          title: 'Check-in and check-out',
          value: c.checkIn == null && c.checkOut == null
              ? 'Not said'
              : '${c.checkIn ?? '—'}, ${c.checkOut ?? '—'}',
          onTap: () => _go(
            DayHoursSteps(businessId: _id, choices: c, onlyNightTimes: true),
          ),
        ),
      ],
    ),
    if (c.dayOn)
      if (HotelChoices.clash(
            from: c.dayFrom,
            until: c.dayUntil,
            checkIn: c.checkIn,
            checkOut: c.checkOut,
          )
          case final why?)
        Padding(
          key: const ValueKey('price-clash'),
          padding: const EdgeInsets.only(top: 6),
          child: SettingsNote(why, look: look),
        ),
    const SizedBox(height: 14),
  ];

  /// One price for the whole hotel, when it has more than one type of room.
  List<Widget> _every(
    AzTwoTone tone,
    SettingsLook look,
    HotelChoices c,
    List<Room> rooms,
  ) {
    final types = RoomType.of(rooms);
    if (types.length < 2) return const [];
    return [
      SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            key: const ValueKey('price-every'),
            look: look,
            icon: HugeIconsStroke.bed,
            title: 'One price for every room',
            onTap: () => _go(
              PriceStep(
                businessId: _id,
                type: RoomType.every([for (final t in types) ...t.rooms]),
                kinds: [
                  PriceKind.night,
                  if (c.weekendOn) PriceKind.weekend,
                  if (c.dayOn) PriceKind.day,
                ],
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
    ];
  }

  List<Widget> _types(
    AzTwoTone tone,
    SettingsLook look,
    HotelChoices c,
    List<RoomType> types,
  ) => [
    if (types.isEmpty)
      SettingsNote('Add a room first, then set what it costs.', look: look),
    for (final t in types) ...[
      SettingsGroupTitle(
        '${t.name} · ${t.rooms.length == 1 ? '1 room' : '${t.rooms.length} rooms'}',
        look: look,
      ),
      SettingsCard(
        tone: tone,
        children: [
          _price(look, t, PriceKind.night, 'A night', 'Not set'),
          if (c.weekendOn)
            _price(look, t, PriceKind.weekend, 'A weekend night', 'The same'),
          if (c.dayOn)
            _price(look, t, PriceKind.day, 'For the day', 'Not sold'),
        ],
      ),
      const SizedBox(height: 14),
    ],
  ];

  Widget _price(
    SettingsLook look,
    RoomType t,
    PriceKind kind,
    String title,
    String none,
  ) {
    final price = t.price(kind);
    return SettingsRow(
      key: ValueKey('price-${t.type}-${kind.sent}'),
      look: look,
      icon: switch (kind) {
        PriceKind.night => HugeIconsStroke.moon02,
        PriceKind.weekend => HugeIconsStroke.calendar03,
        PriceKind.day => HugeIconsStroke.sun03,
      },
      title: title,
      value: t.differ(kind)
          ? 'Differs by room'
          : price == null
          ? none
          : cedis(price),
      onTap: () => _go(PriceStep(businessId: _id, type: t, kinds: [kind])),
    );
  }

  List<Widget> _special(
    AzTwoTone tone,
    SettingsLook look,
    List<RoomType> types,
  ) {
    if (types.isEmpty) return const [];
    final read = ref.watch(specialNightsProvider(_id));
    final nights = read.valueOrNull;
    return [
      SettingsGroupTitle('Special nights', look: look),
      SettingsCard(
        tone: tone,
        children: [
          if (nights == null && read.hasError)
            SettingsRow(
              look: look,
              icon: HugeIconsStroke.alert02,
              title: 'The special nights did not come',
              subtitle: 'Tap to try again',
              onTap: () => ref.invalidate(specialNightsProvider(_id)),
            ),
          for (final s in nights ?? const <SpecialNights>[])
            SettingsRow(
              key: ValueKey(
                'special-${s.type ?? 'all'}-${sentDay.format(s.first)}',
              ),
              look: look,
              icon: HugeIconsStroke.star,
              title: s.nights,
              subtitle: [s.name, ?s.note].join(' · '),
              value: s.price == null ? 'Differs by room' : cedis(s.price),
              onTap: () => _backToUsual(s, nights!),
            ),
          SettingsRow(
            key: const ValueKey('special-add'),
            look: look,
            icon: HugeIconsStroke.add01,
            title: 'Change the price of some nights',
            subtitle: nights != null && nights.isEmpty
                ? 'A holiday, a festival, a quiet week'
                : null,
            onTap: () => _go(SpecialNightSteps(businessId: _id, types: types)),
          ),
        ],
      ),
    ];
  }
}
