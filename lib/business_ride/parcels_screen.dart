// lib/business_ride/parcels_screen.dart
// =============================================================================
// PARCELS: those that need another trip first, then what is at the station, on
// the coach and on the way, then what is over. One can be found by its number.
// A parcel's own page has the next thing to do on top and what happened below.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:azaman/business_ride/parcel_request.dart';
import 'package:azaman/business_ride/request_pages.dart';
import 'package:azaman/business_ride/parcel_data.dart';
import 'package:azaman/business_ride/parcel_steps.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

class ParcelsScreen extends ConsumerStatefulWidget {
  const ParcelsScreen({
    super.key,
    required this.businessId,
    this.trip,
    this.requestTripId,
  }) : assert(trip == null || requestTripId == null);

  /// A station notice opens only pending requests for this departure.
  final String? requestTripId;

  final String businessId;

  /// Only those that go with this trip.
  final Trip? trip;

  @override
  ConsumerState<ParcelsScreen> createState() => _ParcelsScreenState();
}

class _ParcelsScreenState extends ConsumerState<ParcelsScreen> {
  final _number = TextEditingController();
  bool _showAllRequests = false;
  bool _looking = false;
  String? _notFound;

  /// How many of the ones that are over are shown.
  static const _oldest = 20;

  (String, String?) get _key =>
      (widget.businessId, widget.requestTripId ?? widget.trip?.id);

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _again() async {
    ref.invalidate(deskRequestsProvider(_key));
    if (widget.requestTripId != null) {
      ref.invalidate(handsProvider(widget.businessId));
      return;
    }
    ref.invalidate(parcelsProvider(_key));
    try {
      await ref.read(parcelsProvider(_key).future);
    } catch (_) {
      // The page says it.
    }
  }

  Future<void> _go(Widget page) async {
    await pushWithHorizontalTransition<Object?>(context, page);
    if (mounted) await _again();
  }

  Future<void> _open(Parcel p) =>
      _go(ParcelScreen(businessId: widget.businessId, parcelId: p.id));

  Future<void> _find() async {
    if (_looking || _number.text.trim().isEmpty) return;
    setState(() {
      _looking = true;
      _notFound = null;
    });
    Parcel? found;
    String? why;
    try {
      found = await ref
          .read(parcelApiProvider(widget.businessId))
          .find(_number.text);
      why = found == null ? 'No parcel has this number.' : null;
    } catch (e) {
      why = plainError(e);
    }
    if (!mounted) return;
    setState(() {
      _looking = false;
      _notFound = why;
    });
    if (found != null) {
      _number.clear();
      await _open(found);
    } else {
      AzamanHaptics.warn();
    }
  }

  @override
  Widget build(BuildContext context) {
    final queueOnly = widget.requestTripId != null;
    final account = ref.watch(authProvider.select((s) => s.user?.id));
    final read = queueOnly ? null : ref.watch(parcelsProvider(_key));
    final access = ref.watch(handsProvider(widget.businessId));
    final works =
        !access.isLoading &&
        !access.hasError &&
        access.asData?.value.can('transit.cargo.manage') == true;
    final trip = widget.trip;
    final requests = works && (trip == null || trip.waits)
        ? ref.watch(deskRequestsProvider(_key))
        : null;
    return SettingsPage(
      title: queueOnly ? 'Parcel requests' : 'Parcels',
      onRefresh: _again,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (queueOnly && !works)
            if (access.isLoading)
              const LinearProgressIndicator()
            else
              SettingsProblem(
                tone: tone,
                text: 'Could not confirm parcel intake access here.',
                onRetry: _again,
              ),
          if (requests != null) ...[
            ...requests.when<List<Widget>>(
              skipLoadingOnRefresh: false,
              loading: () => const [LinearProgressIndicator()],
              error: (e, _) => [
                SettingsProblem(
                  tone: tone,
                  text: 'Could not load parcel requests. ${plainError(e)}',
                  onRetry: _again,
                ),
              ],
              data: (first) => [
                if (queueOnly && first.rows.isEmpty && first.nextCursor == null)
                  SettingsNote(
                    'No requests awaiting inspection on this trip.',
                    look: look,
                  ),
                RequestPages(
                  first: first,
                  look: look,
                  read: (cursor) => ref
                      .read(parcelApiProvider(widget.businessId))
                      .requests(tripId: _key.$2, cursor: cursor),
                  items: (page) => _requests(tone, look, page),
                ),
              ],
            ),
            if (!queueOnly)
              SettingsButton(
                key: const ValueKey('parcel-add'),
                look: look,
                solid: true,
                icon: HugeIconsStroke.add01,
                label: 'Take a parcel in',
                onTap: () =>
                    _go(TakeInSteps(businessId: widget.businessId, trip: trip)),
              ),
            rideGap,
          ],
          if (works && !queueOnly && trip == null)
            _LimitsEditor(
              key: ValueKey((widget.businessId, account)),
              businessId: widget.businessId,
              look: look,
              tone: tone,
            ),
          if (!queueOnly && trip == null) ...[
            Row(
              children: [
                Expanded(
                  child: StepField(
                    key: const ValueKey('parcel-find'),
                    tone: tone,
                    look: look,
                    controller: _number,
                    label: 'Number on the parcel',
                    capitals: TextCapitalization.characters,
                    onChanged: () => setState(() => _notFound = null),
                    onDone: _find,
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  key: const ValueKey('parcel-find-go'),
                  tooltip: 'Find the parcel',
                  onPressed: _looking ? null : _find,
                  icon: _looking
                      ? const AzTurning(size: 20)
                      : Icon(HugeIconsStroke.search01, color: look.groundInk),
                ),
              ],
            ),
            if (_notFound case final why?)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    why,
                    key: const ValueKey('parcel-not-found'),
                    style: TextStyle(
                      color: look.danger,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 6),
          ],
          if (read != null)
            ...readRows(
              read,
              tone: tone,
              again: _again,
              rows: (all) => _list(tone, look, all, works),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  List<Widget> _requests(
    AzTwoTone tone,
    SettingsLook look,
    ParcelRequestPage page,
  ) {
    final all = page.rows;
    if (all.isEmpty) return const [];
    return [
      SettingsGroupTitle('Awaiting inspection', look: look),
      SettingsCard(
        tone: tone,
        children: [
          for (final request in _showAllRequests ? all : all.take(3))
            SettingsRow(
              key: ValueKey('inspect-${request.id}'),
              look: look,
              icon: HugeIconsStroke.package,
              title: '${request.origin} → ${request.destination}',
              subtitle:
                  '${dayAndClock(request.departureAt.toUtc())} · '
                  '${request.senderName} · ${request.description}',
              onTap: () => _go(
                TakeInSteps(businessId: widget.businessId, request: request),
              ),
            ),
        ],
      ),
      if (all.length > 3)
        SettingsButton(
          look: look,
          label: _showAllRequests
              ? 'Show fewer'
              : page.nextCursor == null
              ? 'See all ${all.length} requests'
              : 'Show this page',
          onTap: () => setState(() => _showAllRequests = !_showAllRequests),
        ),
      rideGap,
    ];
  }

  List<Widget> _list(
    AzTwoTone tone,
    SettingsLook look,
    List<Parcel> all,
    bool works,
  ) {
    if (all.isEmpty) {
      return [
        SettingsNote(
          widget.trip == null
              ? 'No parcels yet. The ones you take in show here until they are '
                    'handed over.'
              : 'No parcels on this trip.',
          look: look,
        ),
      ];
    }
    final stranded = [...all.where((p) => p.needsTrip)];
    List<Parcel> at(ParcelState s) => [
      for (final p in all)
        if (p.state == s && !p.needsTrip) p,
    ];
    return [
      if (stranded.isNotEmpty) ...[
        SettingsGroupTitle('Need another trip', look: look),
        _card(tone, look, stranded),
        if (works) ...[
          const SizedBox(height: 10),
          SettingsButton(
            key: const ValueKey('parcels-stranded'),
            look: look,
            solid: true,
            label: 'Move ${stranded.length == 1 ? 'it' : 'them all'}',
            onTap: () => _go(
              MoveParcelsSteps(
                businessId: widget.businessId,
                parcels: stranded,
              ),
            ),
          ),
        ],
      ],
      for (final s in const [
        ParcelState.way,
        ParcelState.coach,
        ParcelState.station,
        ParcelState.lost,
        ParcelState.unknown,
      ])
        if (at(s) case final these when these.isNotEmpty) ...[
          SettingsGroupTitle(s.words, look: look),
          _card(tone, look, these),
        ],
      if (all.where((p) => p.state.over) case final over
          when over.isNotEmpty) ...[
        SettingsGroupTitle('Finished', look: look),
        _card(tone, look, over.take(_oldest).toList()),
        if (over.length > _oldest)
          SettingsNote('Older ones are found by their number.', look: look),
      ],
    ];
  }

  Widget _card(AzTwoTone tone, SettingsLook look, List<Parcel> parcels) =>
      SettingsCard(
        tone: tone,
        children: [
          for (final p in parcels)
            SettingsRow(
              key: ValueKey('parcel-${p.id}'),
              look: look,
              icon: HugeIconsStroke.package,
              title: '${p.what}, for ${p.receiver}',
              subtitle: widget.trip == null ? p.trip : p.number,
              value: p.state.over ? p.state.words : null,
              onTap: () => _open(p),
            ),
        ],
      );
}

class ParcelScreen extends ConsumerStatefulWidget {
  const ParcelScreen({
    super.key,
    required this.businessId,
    required this.parcelId,
  });

  final String businessId;
  final String parcelId;

  @override
  ConsumerState<ParcelScreen> createState() => _ParcelScreenState();
}

class _ParcelScreenState extends ConsumerState<ParcelScreen> {
  bool _busy = false;
  late final String? _openedBy;

  @override
  void initState() {
    super.initState();
    _openedBy = ref.read(authProvider).user?.id;
  }

  bool get _sameAccount => ref.read(authProvider).user?.id == _openedBy;
  bool get _allowed =>
      _sameAccount && stillMayRide(ref, widget.businessId, workParcels);

  /// A code made a moment ago: shown until the page is left.
  NewCode? _code;

  (String, String) get _key => (widget.businessId, widget.parcelId);
  ParcelApi get _api => ref.read(parcelApiProvider(widget.businessId));

  Future<void> _again() async {
    ref.invalidate(parcelProvider(_key));
    try {
      await ref.read(parcelProvider(_key).future);
    } catch (_) {
      // The page says it.
    }
  }

  Future<void> _go(Widget page) async {
    if (_busy || !_allowed) return;
    final key = _key;
    await pushWithHorizontalTransition<Object?>(context, page);
    if (mounted && _key == key && _sameAccount) await _again();
  }

  Future<void> _renew(Parcel parcel) => _do(() async {
    // Even when the new reply is lost the old code might have been revoked.
    _code = null;
    final key = _key;
    final made = await _api.newCode(parcel);
    if (mounted && _allowed && key == _key) _code = made;
  }, null);

  Future<void> _review(
    Parcel parcel,
    HandoverReview review, {
    required bool followUp,
  }) async {
    if (_busy) return;
    final confirmed = await AzamanConfirmSheet.show(
      context,
      title: followUp ? 'Flag this handover?' : 'Finish reviewing the record?',
      message:
          '${parcel.number ?? parcel.what} · ${review.words}\n'
          'This records your review for the team. It does not verify the collector’s identity or change delivery.',
      confirmLabel: followUp ? 'Flag for follow-up' : 'I checked the record',
      cancelLabel: 'Not now',
      confirmKey: const ValueKey('parcel-review-confirm'),
    );
    if (!mounted || confirmed != true || !_allowed) return;
    await _do(
      () => _api.review(parcel.id, review, followUp: followUp),
      followUp ? 'Flagged for follow-up.' : 'Review recorded.',
    );
  }

  Future<void> _do(Future<void> Function() act, String? done) async {
    if (_busy || !_allowed) return;
    final key = _key;
    setState(() => _busy = true);
    try {
      await act();
      if (!mounted || _key != key || !_allowed) return;
      AzamanHaptics.confirm();
      if (done != null) say(context, done);
    } catch (e) {
      if (!mounted || _key != key || !_allowed) return;
      AzamanHaptics.warn();
      say(context, plainError(e), problem: true);
    } finally {
      if (mounted && _key == key && _sameAccount) await _again();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(authProvider.select((s) => s.user?.id)) != _openedBy) {
      return SettingsPage(
        title: 'Parcel',
        lower: (context, tone, look) =>
            SettingsNote('Reopen your workplace to check parcels.', look: look),
      );
    }
    final read = ref.watch(parcelProvider(_key));
    final works =
        mayRide(ref, widget.businessId, workParcels) &&
        !read.isLoading &&
        !read.hasError;
    return SettingsPage(
      title: read.valueOrNull?.parcel.number ?? 'Parcel',
      onRefresh: _again,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (read.hasError)
            SettingsProblem(
              tone: tone,
              text: 'Check the parcel again before continuing.',
              onRetry: _again,
            )
          else
            ...readRows(
              read,
              tone: tone,
              again: _again,
              rows: (one) => _about(tone, look, one.parcel, one.steps, works),
            ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  List<Widget> _about(
    AzTwoTone tone,
    SettingsLook look,
    Parcel p,
    List<ParcelStep> steps,
    bool works,
  ) {
    final id = widget.businessId;
    Widget act(String key, String label, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SettingsButton(
        key: ValueKey(key),
        look: look,
        solid: true,
        label: label,
        busy: _busy,
        onTap: onTap,
      ),
    );
    void move() => _go(MoveParcelsSteps(businessId: id, parcels: [p]));
    final moves =
        works && !_busy && !p.state.over && p.state != ParcelState.lost;
    return [
      StepQuestion(
        p.what,
        look: look,
        under: [
          p.needsTrip
              ? 'It needs another trip'
              : p.canTransfer
              ? 'Arrived at ${p.arrivalStation}'
              : p.state.words,
          if (p.state == ParcelState.way &&
              steps.where((s) => !s.priceEvent).lastOrNull?.words == 'Arrived')
            'arrived',
          if (p.fragile) 'breaks easily',
        ].join(' · '),
      ),
      if (_code case final made?
          when works &&
              !_busy &&
              !p.state.over &&
              p.hasCode &&
              !p.blocked &&
              made.parcel.id == p.id &&
              made.parcel.businessId == p.businessId &&
              made.parcel.tripId == p.tripId &&
              made.parcel.number == p.number &&
              made.parcel.state == p.state &&
              made.parcel.updatedAt == p.updatedAt) ...[
        CodeToGive(tone: tone, look: look, made: made),
        rideGap,
      ],
      if (works) ...[
        if (p.needsTrip)
          act('parcel-move-first', 'Choose another trip', move)
        else if (!p.reviewed && !p.state.over)
          SettingsProblem(
            tone: tone,
            text: 'Check this trip before changing the parcel.',
            onRetry: _again,
          )
        else if (p.state == ParcelState.station &&
            p.next.contains(ParcelState.coach))
          act(
            'parcel-load',
            'It is on the coach',
            () => _do(() => _api.step(p, ParcelState.coach), 'On the coach.'),
          )
        else if (p.canHandOver)
          act(
            'parcel-hand',
            'Hand it over',
            () => _go(HandOverSteps(businessId: id, parcel: p)),
          ),
      ],
      if (works && p.state == ParcelState.coach && !p.needsTrip) ...[
        SettingsNote(
          'It goes along by itself when the crew tap that the coach has left.',
          look: look,
        ),
        rideGap,
      ],
      SettingsCard(
        tone: tone,
        children: [
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.user,
            title: 'For ${p.receiver}',
            subtitle: p.receiverPhone ?? 'No phone number',
          ),
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.user,
            title: 'From ${p.sender}',
            subtitle: p.senderPhone ?? 'No phone number',
          ),
          SettingsRow(
            key: const ValueKey('parcel-trip'),
            look: look,
            icon: HugeIconsStroke.bus01,
            title: p.route,
            subtitle: dayAndClock(p.leaves),
            onTap: moves ? move : null,
          ),
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.package,
            title: 'Weight',
            value: p.kilos ?? '—',
          ),
          SettingsRow(
            key: const ValueKey('parcel-price-row'),
            look: look,
            icon: HugeIconsStroke.money01,
            title: 'Price',
            value: cedis(p.price),
            onTap: works && !_busy && p.canPrice
                ? () => _go(ParcelPriceStep(businessId: id, parcel: p))
                : null,
          ),
        ],
      ),
      if (works && !p.state.over) ...[
        rideGap,
        SettingsCard(
          tone: tone,
          children: [
            if (p.canTransfer)
              SettingsRow(
                key: const ValueKey('parcel-transfer'),
                look: look,
                icon: HugeIconsStroke.bus01,
                title: 'Transfer to another coach',
                subtitle:
                    'Receive at ${p.arrivalStation} and choose the next trip',
                onTap: _busy ? null : move,
              ),
            if (p.state == ParcelState.coach)
              SettingsRow(
                key: const ValueKey('parcel-unload'),
                look: look,
                icon: HugeIconsStroke.arrowLeft01,
                title: 'It is not on the coach',
                onTap: _busy
                    ? null
                    : () => _do(
                        () => _api.step(p, ParcelState.station),
                        'Back at the station.',
                      ),
              ),
            SettingsRow(
              key: const ValueKey('parcel-new-code'),
              look: look,
              icon: HugeIconsStroke.key01,
              title: p.hasCode ? 'Make a new code' : 'Make a code',
              subtitle: p.blocked
                  ? 'Too many wrong codes were given'
                  : p.hasCode
                  ? 'The old one stops working'
                  : null,
              onTap: _busy || !p.reviewed ? null : () => _renew(p),
            ),
            if (p.reviewed && p.next.contains(ParcelState.returned))
              SettingsRow(
                key: const ValueKey('parcel-return'),
                look: look,
                icon: HugeIconsStroke.arrowTurnBackward,
                title: 'It goes back to the sender',
                onTap: _busy
                    ? null
                    : () => _go(
                        ParcelReasonSteps(
                          businessId: id,
                          parcel: p,
                          to: ParcelState.returned,
                        ),
                      ),
              ),
            if (p.reviewed && p.next.contains(ParcelState.lost))
              SettingsRow(
                key: const ValueKey('parcel-lost'),
                look: look,
                icon: HugeIconsStroke.alert02,
                danger: true,
                title: 'We cannot find it',
                onTap: _busy
                    ? null
                    : () => _go(
                        ParcelReasonSteps(
                          businessId: id,
                          parcel: p,
                          to: ParcelState.lost,
                        ),
                      ),
              ),
          ],
        ),
      ],
      if (p.review case final review?) ...[
        SettingsGroupTitle('Handover record', look: look),
        SettingsCard(
          tone: tone,
          children: [
            SettingsRow(
              look: look,
              icon: HugeIconsStroke.package,
              title: review.words,
              subtitle: switch (review.state) {
                'CHECKED' => 'Reviewed',
                'FOLLOW_UP' => 'Needs follow-up',
                _ => 'Waiting for another team member to review',
              },
            ),
            if (works && review.independent && review.state != 'CHECKED') ...[
              SettingsRow(
                key: const ValueKey('parcel-review'),
                look: look,
                icon: HugeIconsStroke.checkmarkCircle02,
                title: review.state == 'FOLLOW_UP'
                    ? 'Resolve follow-up'
                    : 'Mark record reviewed',
                onTap: _busy ? null : () => _review(p, review, followUp: false),
              ),
              if (review.state == 'PENDING')
                SettingsRow(
                  key: const ValueKey('parcel-follow-up'),
                  look: look,
                  icon: HugeIconsStroke.alert02,
                  title: 'Flag for follow-up',
                  onTap: _busy
                      ? null
                      : () => _review(p, review, followUp: true),
                ),
            ],
          ],
        ),
      ],
      SettingsGroupTitle('What happened', look: look),
      ParcelHistory(
        tone: tone,
        look: look,
        steps: works
            ? steps
            : steps.where((s) => !s.priceEvent).toList(growable: false),
      ),
    ];
  }
}

/// What happened to a parcel, the latest on top.
class ParcelHistory extends StatelessWidget {
  const ParcelHistory({
    super.key,
    required this.tone,
    required this.look,
    required this.steps,
  });

  final AzTwoTone tone;
  final SettingsLook look;
  final List<ParcelStep> steps;

  @override
  Widget build(BuildContext context) => steps.isEmpty
      ? SettingsNote('Nothing is written down yet.', look: look)
      : SettingsCard(
          tone: tone,
          children: [
            for (final (i, s) in steps.reversed.indexed)
              SettingsRow(
                look: look,
                icon: i == 0
                    ? HugeIconsStroke.checkmarkCircle02
                    : HugeIconsStroke.clock01,
                title: s.words,
                subtitle: [
                  dayAndClock(s.at),
                  ?s.confirmation,
                  ?s.by,
                  ?s.note,
                ].join(' · '),
              ),
          ],
        );
}

class _LimitsEditor extends ConsumerStatefulWidget {
  const _LimitsEditor({
    super.key,
    required this.businessId,
    required this.look,
    required this.tone,
  });
  final String businessId;
  final SettingsLook look;
  final AzTwoTone tone;
  @override
  ConsumerState<_LimitsEditor> createState() => _LimitsEditorState();
}

class _LimitsEditorState extends ConsumerState<_LimitsEditor> {
  final kg = TextEditingController();
  String? size, error;
  bool open = false, busy = false, fragile = false;

  @override
  void dispose() {
    kg.dispose();
    super.dispose();
  }

  Future<void> submit({required bool save}) async {
    if (busy) return;
    final value = kg.text.trim();
    final weight = double.tryParse(value);
    if (save &&
        value.isNotEmpty &&
        (weight == null || !weight.isFinite || weight <= 0 || weight > 5000)) {
      setState(
        () => error =
            'Enter a weight above zero and up to 5000 kg, or leave it blank.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await ref
          .read(parcelApiProvider(widget.businessId))
          .limits(
            save
                ? {
                    'maxWeightKg': weight,
                    'maxSize': size,
                    'allowFragile': fragile,
                  }
                : null,
          );
      if (!mounted) return;
      setState(() {
        kg.text = result['maxWeightKg']?.toString() ?? '';
        size = result['maxSize'] as String?;
        fragile = result['allowFragile'] as bool;
        open = !save;
      });
      if (save) say(context, 'Parcel limits saved.');
    } catch (_) {
      if (mounted) {
        setState(
          () => error = save
              ? 'Save not confirmed. Reopen parcel limits to check.'
              : 'Could not load parcel limits. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsButton(
          key: const ValueKey('parcel-limits'),
          look: look,
          label: open ? 'Close parcel limits' : 'Parcel limits',
          busy: busy && !open,
          onTap: busy
              ? null
              : () {
                  if (open) {
                    setState(() {
                      open = false;
                      error = null;
                    });
                  } else {
                    submit(save: false);
                  }
                },
        ),
        if (open)
          AbsorbPointer(
            absorbing: busy,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsNote(
                  'For all departures, including requests awaiting inspection. Leave the weight blank for no extra limit.',
                  look: look,
                ),
                StepField(
                  key: const ValueKey('parcel-limit-kg'),
                  tone: widget.tone,
                  look: look,
                  controller: kg,
                  label: 'Maximum kg per parcel',
                  keyboard: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: () => setState(() => error = null),
                ),
                SettingsGroupTitle('Maximum size', look: look),
                StepChips(
                  tone: widget.tone,
                  keyName: 'limit-size',
                  all: const ['Any', 'Small', 'Medium', 'Large'],
                  chosen: (s) => (size ?? 'ANY') == s.toUpperCase(),
                  onTap: (s) => setState(
                    () => size = s == 'Any' ? null : s.toUpperCase(),
                  ),
                ),
                SwitchListTile(
                  title: Text(
                    'Accept fragile parcels',
                    style: TextStyle(color: look.ink),
                  ),
                  value: fragile,
                  onChanged: (v) => setState(() => fragile = v),
                ),
                SettingsButton(
                  key: const ValueKey('parcel-limits-save'),
                  look: look,
                  label: 'Save parcel limits',
                  busy: busy,
                  onTap: busy ? null : () => submit(save: true),
                ),
              ],
            ),
          ),
        if (error case final message?) SettingsNote(message, look: look),
        rideGap,
      ],
    );
  }
}
