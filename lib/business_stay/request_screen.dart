// lib/business_stay/request_screen.dart
// =============================================================================
// ONE REQUEST THAT WAITS: what is asked, by whom, and until when it must be
// answered. Accept is one tap; no asks for a reason the guest will read; other
// dates (another day, for a room by the day) are offered with their price.
//
// While the guest thinks about other dates there is nothing to accept: the
// offer can be taken back. A request that was answered or closed says so.
// Opened from the front desk, from Work and from the notice about it.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:azaman/business_kit/business_api.dart';
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_bits.dart' show PersonPicture;
import 'package:azaman/business_people/people_data.dart'
    show Hands, handsProvider;
import 'package:azaman/business_stay/desk_data.dart';
import 'package:azaman/business_stay/request_steps.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart'
    show FrontDeskOf;
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class RequestScreen extends ConsumerStatefulWidget {
  const RequestScreen({
    super.key,
    required this.businessId,
    required this.requestId,
  });

  final String businessId;
  final String requestId;

  @override
  ConsumerState<RequestScreen> createState() => _RequestScreenState();
}

class _RequestScreenState extends ConsumerState<RequestScreen> {
  /// What is being sent: 'accept' or 'back'.
  String? _busy;
  String? _error;

  String get _id => widget.businessId;

  void _readAgain() => ref.invalidate(waitingProvider(_id));

  Future<void> _act(
    String what,
    Future<void> Function(DeskApi api) act,
    String done,
  ) async {
    if (_busy != null) return;
    final hands = ref.read(handsProvider(_id)).asData?.value;
    final rows = ref.read(waitingProvider(_id)).asData?.value;
    if (hands == null ||
        !answerRights.any(hands.can) ||
        rows == null ||
        !rows.any(
          (r) => r.id == widget.requestId && r.forGuest == (what == 'back'),
        )) {
      return;
    }
    setState(() {
      _busy = what;
      _error = null;
    });
    try {
      await act(ref.read(deskApiProvider(_id)));
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = null;
        _error = plainError(e);
      });
      // Somebody else may have answered it or our rights may have changed.
      ref.invalidate(handsProvider(_id));
      _readAgain();
      return;
    }
    if (!mounted) return;
    AzamanHaptics.confirm();
    _readAgain();
    say(context, done);
    Navigator.of(context).maybePop(true);
  }

  Future<void> _step(Widget page) async {
    final done = await pushWithHorizontalTransition<Object?>(context, page);
    if (!mounted) return;
    _readAgain();
    if (done == true) Navigator.of(context).maybePop(true);
  }

  Future<void> _takeBack(StayRequest r) async {
    final yes = await AzamanConfirmSheet.show(
      context,
      title: 'Take the other dates back?',
      message:
          '${r.guest} can no longer choose them. The first request waits for '
          'your answer again.',
      confirmLabel: 'Take them back',
      cancelLabel: 'Leave them',
    );
    if (yes == true && mounted) {
      await _act(
        'back',
        (api) => api.takeBack(r.id),
        'The other dates are taken back.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(waitingProvider(_id));
    final hands = ref.watch(handsProvider(_id)).asData?.value;
    final may = hands != null && answerRights.any(hands.can);
    final all = read.asData?.value;
    StayRequest? found;
    for (final r in all ?? const <StayRequest>[]) {
      if (r.id == widget.requestId) found = r;
    }
    final r = found;
    return SettingsPage(
      title: 'Request',
      onRefresh: () async {
        ref.invalidate(handsProvider(_id));
        _readAgain();
        try {
          await ref.read(waitingProvider(_id).future);
        } catch (_) {
          // The page says it.
        }
      },
      upper: r == null ? null : (context, tone, look) => _who(tone, look, r),
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (all == null)
            read.hasError
                ? SettingsProblem(
                    tone: tone,
                    text: plainError(read.error),
                    onRetry: _readAgain,
                  )
                : const Padding(
                    padding: EdgeInsets.symmetric(vertical: 60),
                    child: Center(child: AzTurning(size: 26)),
                  )
          else if (r == null)
            ..._over(look, hands)
          else ...[
            ..._facts(tone, look, r),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    key: const ValueKey('request-error'),
                    style: TextStyle(
                      color: look.danger,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            if (may) ..._answers(look, r),
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  /// The notice was about a request that is settled, or a stay that never
  /// waited. A hotel's guests are at the front desk.
  List<Widget> _over(SettingsLook look, Hands? hands) => [
    StepQuestion(
      'Nothing waits for you here',
      look: look,
      under: 'This one is confirmed, declined or closed already.',
    ),
    if (hands != null &&
        hands.kind == 'HOSPITALITY' &&
        hands.can('hotel.front_desk.manage'))
      SettingsButton(
        key: const ValueKey('request-desk'),
        look: look,
        solid: true,
        label: 'Open the front desk',
        onTap: () => pushWithHorizontalTransition<void>(
          context,
          FrontDeskOf(businessId: _id),
        ),
      ),
  ];

  Widget _who(AzTwoTone tone, SettingsLook look, StayRequest r) {
    final until = r.forGuest
        ? r.other == null
              ? 'Waiting for the guest to pay'
              : 'Waiting for the guest'
        : answerWords(r.answerBy);
    return Row(
      children: [
        PersonPicture(name: r.guest, picture: r.picture, size: 60),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                r.guest,
                style: TextStyle(
                  color: tone.upper.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (until != null)
                Text(
                  until,
                  key: const ValueKey('request-until'),
                  style: TextStyle(
                    color: look.upperQuietInk,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _facts(AzTwoTone tone, SettingsLook look, StayRequest r) => [
    SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          key: const ValueKey('request-when'),
          look: look,
          icon: r.when?.forDay ?? false
              ? HugeIconsStroke.sun03
              : HugeIconsStroke.calendar03,
          title: r.when?.words ?? '—',
          subtitle: r.people == null
              ? null
              : r.people == 1
              ? '1 guest'
              : '${r.people} guests',
        ),
        if (r.room != null)
          SettingsRow(look: look, icon: HugeIconsStroke.bed, title: r.room!),
        if (r.isRoom || r.price != null)
          SettingsRow(
            key: const ValueKey('request-price'),
            look: look,
            icon: HugeIconsStroke.tag01,
            title: 'They pay',
            value: cedis(r.price),
          ),
        if (r.phone case final phone?)
          SettingsRow(
            key: const ValueKey('request-call'),
            look: look,
            icon: HugeIconsStroke.call,
            title: 'Call them',
            value: phone,
            onTap: () => launchUrl(Uri(scheme: 'tel', path: phone)),
          ),
        if (r.note case final note?)
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.message01,
            title: 'They wrote',
            subtitle: note,
          ),
      ],
    ),
    if (r.other case final other?) ...[
      const SizedBox(height: 14),
      SettingsGroupTitle('You offered', look: look),
      SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            key: const ValueKey('request-offered'),
            look: look,
            icon: HugeIconsStroke.calendar03,
            title: other.when.words,
            subtitle: other.message,
            value: other.priceWords,
          ),
        ],
      ),
    ],
  ];

  List<Widget> _answers(SettingsLook look, StayRequest r) {
    final still = _busy == null;
    final day = r.when?.forDay ?? false;
    return [
      const SizedBox(height: 18),
      if (!r.forGuest)
        SettingsButton(
          key: const ValueKey('request-accept'),
          look: look,
          solid: true,
          label: 'Accept',
          busy: _busy == 'accept',
          onTap: still
              ? () => _act(
                  'accept',
                  (api) => api.accept(r.id),
                  '${r.guest} is told that you accepted.',
                )
              : null,
        )
      else if (r.other != null)
        SettingsButton(
          key: const ValueKey('request-take-back'),
          look: look,
          label: 'Take the other dates back',
          busy: _busy == 'back',
          onTap: still ? () => _takeBack(r) : null,
        ),
      const SizedBox(height: 10),
      // Another date is a room's own question; a table or an appointment is
      // answered yes or no here.
      if (r.isRoom && !r.forGuest && r.when != null)
        if (r.hasAzaman) ...[
          SettingsButton(
            key: const ValueKey('request-offer'),
            look: look,
            label: day ? 'Offer another day' : 'Offer other dates',
            onTap: still
                ? () => _step(OfferSteps(businessId: _id, request: r))
                : null,
          ),
          const SizedBox(height: 10),
        ] else
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SettingsNote(
              'This guest has no Azaman account. Call them about other dates.',
              look: look,
            ),
          ),
      SettingsButton(
        key: const ValueKey('request-decline'),
        look: look,
        label: 'Decline',
        onTap: still
            ? () => _step(DeclineStep(businessId: _id, request: r))
            : null,
      ),
    ];
  }
}
