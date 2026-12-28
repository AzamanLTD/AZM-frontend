// lib/business_stay/request_steps.dart
// =============================================================================
// SAYING NO, OR SOMETHING ELSE, to a request that waits.
//
//   DeclineStep   why not, in words the guest reads
//   OfferSteps    which other dates (another day, for a room by the day) and
//                 what they cost, then a word to the guest if there is one
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_stay/desk_data.dart';
import 'package:azaman/business_stay/room_data.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/security/step_slider.dart';

// The editor is a separate route. Its original arguments can outlive the
// request and the member's permission to answer it.
bool _canAnswer(
  WidgetRef ref,
  String business,
  StayRequest request, {
  bool listen = false,
}) {
  final rights = handsProvider(business);
  final queue = waitingProvider(business);
  final hands = (listen ? ref.watch(rights) : ref.read(rights)).asData?.value;
  final rows = (listen ? ref.watch(queue) : ref.read(queue)).asData?.value;
  return hands != null &&
      answerRights.any(hands.can) &&
      rows != null &&
      rows.any(
        (r) =>
            r.id == request.id &&
            !r.forGuest &&
            r.roomId == request.roomId &&
            r.asks == request.asks &&
            r.price == request.price,
      );
}

Future<void> _answer(
  WidgetRef ref,
  String business,
  Future<void> Function(DeskApi) send,
) async {
  try {
    await send(ref.read(deskApiProvider(business)));
  } on ApiException catch (e) {
    if (ref.context.mounted &&
        e is! SessionUnconfirmedException &&
        const {401, 403, 404, 409, 410}.contains(e.statusCode)) {
      ref.invalidate(handsProvider(business));
      ref.invalidate(waitingProvider(business));
    }
    rethrow;
  }
}

Widget _unavailable() => SettingsPage(
  title: 'Request',
  lower: (context, tone, look) => const Padding(
    padding: EdgeInsets.all(24),
    child: Text('Go back to check whether this request is still available.'),
  ),
);

class DeclineStep extends ConsumerStatefulWidget {
  const DeclineStep({
    super.key,
    required this.businessId,
    required this.request,
  });

  final String businessId;
  final StayRequest request;

  @override
  ConsumerState<DeclineStep> createState() => _DeclineStepState();
}

class _DeclineStepState extends ConsumerState<DeclineStep>
    with SavesOnce<DeclineStep> {
  static const _stay = [
    'We are full on those dates',
    'We are closed on those dates',
    'The room is being repaired',
  ];
  static const _other = [
    'We are full at that time',
    'We are closed at that time',
  ];

  final _why = TextEditingController();

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  void _send() {
    if (!_canAnswer(ref, widget.businessId, widget.request)) return;
    final why = _why.text.trim();
    if (why.isEmpty) return;
    save(
      () => _answer(
        ref,
        widget.businessId,
        (api) => api.decline(widget.request.id, reason: why),
      ),
      done: '${widget.request.guest} is told, with your reason.',
      after: () => ref.invalidate(waitingProvider(widget.businessId)),
    );
  }

  @override
  Widget build(BuildContext context) =>
      !_canAnswer(ref, widget.businessId, widget.request, listen: true)
      ? _unavailable()
      : PopScope(
          canPop: !busy,
          child: SettingsPage(
            title: 'Decline',
            lower: (context, tone, look) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StepQuestion(
                  'Why not?',
                  look: look,
                  under: '${widget.request.guest} reads this.',
                  error: error,
                  errorKey: const ValueKey('decline-error'),
                ),
                StepChips(
                  tone: tone,
                  keyName: 'decline-why',
                  all: widget.request.isRoom ? _stay : _other,
                  chosen: (w) => w == _why.text.trim(),
                  onTap: (w) => setState(() => _why.text = w),
                ),
                const SizedBox(height: 12),
                StepField(
                  key: const ValueKey('decline-words'),
                  tone: tone,
                  look: look,
                  controller: _why,
                  label: 'Or your own words',
                  onChanged: () => setState(() => error = null),
                  onDone: _send,
                ),
                StepButtons(
                  nextKey: const ValueKey('decline-send'),
                  look: look,
                  label: 'Decline the request',
                  busy: busy,
                  onNext: _why.text.trim().isEmpty ? null : _send,
                ),
              ],
            ),
          ),
        );
}

/// What the room costs for the dates being offered.
typedef _Priced = ({String? price, String? why});

class OfferSteps extends ConsumerStatefulWidget {
  const OfferSteps({
    super.key,
    required this.businessId,
    required this.request,
    this.today,
  });

  /// Ghana's day; now, unless a test fixes it.
  final DateTime? today;
  final String businessId;
  final StayRequest request;

  @override
  ConsumerState<OfferSteps> createState() => _OfferStepsState();
}

class _OfferStepsState extends ConsumerState<OfferSteps>
    with SavesOnce<OfferSteps> {
  final _words = TextEditingController();
  int _step = 0;
  StayWhen? _dates;
  Future<_Priced>? _priced;

  bool get _day => widget.request.when!.forDay;

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<_Priced> _read(StayWhen when) async {
    final rooms = await ref
        .read(deskApiProvider(widget.businessId))
        .roomsFor(when);
    for (final r in rooms) {
      if (r.room.id == widget.request.roomId) {
        return (price: r.price, why: r.bookable ? null : r.why);
      }
    }
    return (price: null, why: null);
  }

  Future<void> _pick() async {
    final today = widget.today ?? ghanaToday();
    final last = DateTime(today.year + 1, today.month, today.day);
    final asked = widget.request.when!;
    final before = _dates;
    StayWhen? when;
    if (_day) {
      final first = before?.first ?? asked.first;
      final day = await showDatePicker(
        context: context,
        firstDate: today,
        lastDate: last,
        initialDate: first.isBefore(today)
            ? today
            : first.isAfter(last)
            ? last
            : first,
        helpText: 'Which day?',
      );
      if (day != null) {
        when = StayWhen.day(day, from: asked.from, until: asked.until);
      }
    } else {
      final range = await showDateRangePicker(
        context: context,
        firstDate: today,
        lastDate: last,
        initialDateRange: before == null
            ? null
            : DateTimeRange(start: before.first, end: before.last!),
        helpText: 'They come and they leave',
        saveText: 'Done',
      );
      if (range != null && range.end.isAfter(range.start)) {
        when = StayWhen.nights(
          DateUtils.dateOnly(range.start),
          DateUtils.dateOnly(range.end),
        );
      } else if (range != null && mounted) {
        setState(() => error = 'They must leave after the day they come.');
        return;
      }
    }
    final chosen = when;
    if (chosen == null || !mounted) return;
    setState(() {
      error = null;
      _dates = chosen;
      _priced = widget.request.roomId == null ? null : _read(chosen);
    });
  }

  void _send() {
    if (!_canAnswer(ref, widget.businessId, widget.request)) return;
    final when = _dates;
    if (when == null) return;
    final words = _words.text.trim();
    save(
      () => _answer(
        ref,
        widget.businessId,
        (api) => api.offer(
          widget.request.id,
          when,
          message: words.isEmpty ? null : words,
        ),
      ),
      done:
          '${widget.request.guest} is asked. You are told when they '
          'answer.',
      after: () => ref.invalidate(waitingProvider(widget.businessId)),
    );
  }

  @override
  Widget build(BuildContext context) =>
      !_canAnswer(ref, widget.businessId, widget.request, listen: true)
      ? _unavailable()
      : PopScope(
          canPop: !busy && _step == 0,
          onPopInvokedWithResult: (popped, _) {
            if (!popped && !busy) setState(() => _step = 0);
          },
          child: SettingsPage(
            title: _day ? 'Another day' : 'Other dates',
            lower: (context, tone, look) => StepSlider(
              step: _step,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _step == 0
                    ? [
                        StepQuestion(
                          _day
                              ? 'Which day can you offer?'
                              : 'Which dates can you offer?',
                          look: look,
                          under:
                              'They asked for ${widget.request.when!.words}.',
                          error: error,
                          errorKey: const ValueKey('offer-error'),
                        ),
                        SettingsCard(
                          tone: tone,
                          children: [
                            SettingsRow(
                              key: const ValueKey('offer-dates'),
                              look: look,
                              icon: HugeIconsStroke.calendar03,
                              title: _dates?.words ?? (_day ? 'Day' : 'Dates'),
                              value: _dates == null ? 'Choose' : null,
                              onTap: _pick,
                            ),
                          ],
                        ),
                        if (_priced != null)
                          FutureBuilder<_Priced>(
                            future: _priced,
                            builder: (context, snap) => SettingsNote(
                              snap.connectionState != ConnectionState.done
                                  ? 'Looking up the price…'
                                  : snap.hasError
                                  ? 'The price did not come: '
                                        '${plainError(snap.error)}'
                                  : _cost(snap.requireData),
                              key: const ValueKey('offer-price'),
                              look: look,
                            ),
                          ),
                        StepButtons(
                          nextKey: const ValueKey('offer-next'),
                          look: look,
                          label: 'Next',
                          onNext: _dates == null
                              ? null
                              : () => setState(() {
                                  error = null;
                                  _step = 1;
                                }),
                        ),
                      ]
                    : [
                        StepQuestion(
                          'Anything to say to ${widget.request.guest}?',
                          look: look,
                          under: '${_dates!.words}. You can leave this empty.',
                          error: error,
                          errorKey: const ValueKey('offer-error'),
                        ),
                        StepField(
                          key: const ValueKey('offer-words'),
                          tone: tone,
                          look: look,
                          controller: _words,
                          label: 'Your words',
                          lines: 3,
                          onChanged: () => setState(() => error = null),
                        ),
                        StepButtons(
                          nextKey: const ValueKey('offer-send'),
                          look: look,
                          label: _day ? 'Offer this day' : 'Offer these dates',
                          busy: busy,
                          onBack: () => setState(() {
                            error = null;
                            _step = 0;
                          }),
                          onNext: _send,
                        ),
                      ],
              ),
            ),
          ),
        );

  String _cost(_Priced p) {
    final asked = widget.request.when!;
    final dates = _dates!;
    // Their own request holds the room for the dates they asked.
    final own =
        !dates.first.isAfter(asked.last ?? asked.first) &&
        !(dates.last ?? dates.first).isBefore(asked.first);
    if (p.why != null && !own) return p.why!;
    return p.price == null
        ? 'The price is not known. The hotel’s own price counts.'
        : 'They would pay ${cedis(p.price)}.';
  }
}
