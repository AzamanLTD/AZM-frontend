// lib/business_goods/offer_steps.dart
// =============================================================================
// AN OFFER ON ONE PRODUCT, IN TWO QUESTIONS: how much comes off, and from when
// until when. It starts by itself and ends by itself.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_goods/goods_data.dart';
import 'package:azaman/business_goods/goods_screen.dart' show readGoodsAgain;
import 'package:azaman/business_goods/offer_data.dart';
import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_stay/room_data.dart' show ghanaToday;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/offer_words.dart';
import 'package:azaman/widgets/security/step_slider.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:intl/intl.dart';

class OfferSteps extends ConsumerStatefulWidget {
  const OfferSteps({super.key, required this.businessId, required this.good});

  final String businessId;
  final Good good;

  @override
  ConsumerState<OfferSteps> createState() => _OfferStepsState();
}

class _OfferStepsState extends ConsumerState<OfferSteps> with SavesOnce {
  static const _percent = 'Percent';
  static const _amount = 'Cedis';
  static const _long = {'3 days': 3, '1 week': 7, '1 month': 30};

  final _much = TextEditingController();
  String _kind = _percent;
  bool _when = false;

  /// The first day, when it is not today; it begins at midnight.
  DateTime? _from;

  /// The last day; it ends at midnight.
  DateTime? _until;

  @override
  void dispose() {
    _much.dispose();
    super.dispose();
  }

  Good get _good => widget.good;
  bool get _isPercent => _kind == _percent;

  /// "36.00" for a percent that can be used, else null.
  String? get _now =>
      _isPercent ? withPercentOff(_good.price, _much.text) : null;

  String? get _off => _isPercent ? null : ownerCediPriceText(_much.text);

  bool get _tooMuch {
    final off = double.tryParse(_off ?? '');
    final price = double.tryParse(_good.price ?? '');
    return off != null && price != null && off >= price;
  }

  bool get _ready => _isPercent ? _now != null : _off != null && !_tooMuch;

  DateTime get _first => _from ?? ghanaToday();

  static String _day(DateTime d) => DateFormat('EEE d MMM').format(d);

  void _changed(VoidCallback change) => setState(() {
    error = null;
    change();
  });

  Future<DateTime?> _ask(DateTime start, DateTime earliest) => showDatePicker(
    context: context,
    initialDate: start.isBefore(earliest) ? earliest : start,
    firstDate: earliest,
    lastDate: DateTime(earliest.year + 2, earliest.month, earliest.day),
  );

  Future<void> _askFrom() async {
    final today = ghanaToday();
    final day = await _ask(_first, today);
    if (day == null || !mounted) return;
    _changed(() {
      _from = day.isAfter(today) ? day : null;
      if (_until?.isBefore(day) ?? false) _until = null;
    });
  }

  Future<void> _askUntil() async {
    final day = await _ask(_until ?? _first, _first);
    if (day != null && mounted) _changed(() => _until = day);
  }

  DateTime _lastOf(int days) =>
      DateTime(_first.year, _first.month, _first.day + days - 1);

  void _start() {
    final until = _until;
    if (until == null) return;
    final from = _from;
    save(
      () => ref
          .read(goodsApiProvider(widget.businessId))
          .startOffer(
            _good,
            percent: _isPercent ? _much.text.trim() : null,
            amount: _off,
            // Ghana keeps the world's own clock, so its midnight is UTC's.
            from: from == null
                ? DateTime.now()
                : DateTime.utc(from.year, from.month, from.day),
            until: DateTime.utc(until.year, until.month, until.day, 23, 59, 59),
          ),
      done: from == null
          ? 'The offer is on.'
          : 'The offer starts on ${_day(from)}.',
      after: () {
        ref.invalidate(offersProvider(widget.businessId));
        readGoodsAgain(ref, widget.businessId);
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !_when,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !busy) _changed(() => _when = false);
    },
    child: SettingsPage(
      title: _good.name,
      lower: (context, tone, look) => StepSlider(
        step: _when ? 1 : 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _when ? _whenStep(tone, look) : _muchStep(tone, look),
        ),
      ),
    ),
  );

  List<Widget> _muchStep(AzTwoTone tone, SettingsLook look) => [
    StepQuestion(
      'How much comes off?',
      look: look,
      under: _isPercent
          ? 'Every piece costs less while the offer is on.'
          : 'It comes off once in an order, however many they buy.',
      error: _tooMuch ? 'It must be less than ${cedis(_good.price)}.' : null,
      errorKey: const ValueKey('offer-error'),
    ),
    StepChips(
      tone: tone,
      keyName: 'offer-kind',
      all: const [_percent, _amount],
      chosen: (k) => k == _kind,
      onTap: (k) => _changed(() {
        if (k != _kind) _much.clear();
        _kind = k;
      }),
    ),
    const SizedBox(height: 12),
    StepField(
      key: const ValueKey('offer-much'),
      tone: tone,
      look: look,
      controller: _much,
      label: _isPercent ? 'Percent, for example 20' : 'Amount',
      prefix: _isPercent ? null : 'GH₵ ',
      size: 24,
      autofocus: true,
      keyboard: const TextInputType.numberWithOptions(decimal: true),
      only: [
        _isPercent
            ? FilteringTextInputFormatter.allow(RegExp(r'^\d{0,2}(\.\d{0,2})?'))
            : cedisTyped,
      ],
      onChanged: () => _changed(() {}),
      onDone: _ready ? () => _changed(() => _when = true) : null,
    ),
    if (_now case final now?)
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
        child: Semantics(
          liveRegion: true,
          child: Text(
            '${cedis(_good.price)} becomes ${cedis(now)}',
            key: const ValueKey('offer-becomes'),
            style: TextStyle(
              color: look.ink,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    StepButtons(
      nextKey: const ValueKey('offer-next'),
      look: look,
      label: 'Next',
      onNext: _ready ? () => _changed(() => _when = true) : null,
    ),
  ];

  List<Widget> _whenStep(AzTwoTone tone, SettingsLook look) => [
    StepQuestion(
      'From when until when?',
      look: look,
      under:
          '${_isPercent ? offPercentWords(_much.text) : offAmountWords(_off)}'
          '. It ends by itself at the end of the last day.',
      error: error,
      errorKey: const ValueKey('offer-error'),
    ),
    SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          key: const ValueKey('offer-from'),
          look: look,
          icon: HugeIconsStroke.calendar03,
          title: 'From',
          value: _from == null ? 'Now' : _day(_from!),
          onTap: busy ? null : _askFrom,
        ),
        SettingsRow(
          key: const ValueKey('offer-until'),
          look: look,
          icon: HugeIconsStroke.calendar03,
          title: 'Last day',
          value: _until == null ? 'Choose' : _day(_until!),
          onTap: busy ? null : _askUntil,
        ),
      ],
    ),
    const SizedBox(height: 12),
    StepChips(
      tone: tone,
      keyName: 'offer-long',
      all: [..._long.keys],
      chosen: (w) => _until == _lastOf(_long[w]!),
      onTap: (w) {
        if (!busy) _changed(() => _until = _lastOf(_long[w]!));
      },
    ),
    StepButtons(
      nextKey: const ValueKey('offer-start'),
      look: look,
      label: 'Start the offer',
      busy: busy,
      onBack: () => _changed(() => _when = false),
      onNext: _until == null ? null : _start,
    ),
  ];
}
