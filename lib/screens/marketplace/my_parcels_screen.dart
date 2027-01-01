// lib/screens/marketplace/my_parcels_screen.dart
// =============================================================================
// THE PARCELS SOMEBODY SENT OR COLLECTS: where each one is, and the code the
// receiver says to get it. They are found by the phone number a person has
// proved is theirs, so there is nothing to add here.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/step_kit.dart' show StepQuestion;
import 'package:azaman/business_ride/parcel_data.dart';
import 'package:azaman/business_ride/parcel_request.dart';
import 'package:azaman/business_ride/parcels_screen.dart' show ParcelHistory;
import 'package:azaman/business_ride/request_pages.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/business_ride/trip_data.dart' show dayAndClock, many;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';

String _where(MyParcel p) =>
    '${p.iCollect ? 'From ${p.sender}' : 'To ${p.receiver}'} · ${p.words}';

/// Above somebody's trips. Nothing when they have no parcel, or when the
/// parcels did not come: the trips are what the page is for.
class MyParcelsRow extends ConsumerWidget {
  const MyParcelsRow({super.key, required this.tone});

  final AzTwoTone tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waybills = ref.watch(myParcelsProvider).asData?.value;
    final all = waybills?.rows ?? const <MyParcel>[];
    final first = ref.watch(myParcelRequestsProvider).asData?.value;
    final pending =
        first?.rows.where((r) => r.status == 'REQUESTED').length ?? 0;
    final more = first?.nextCursor != null || waybills?.nextCursor != null;
    if (all.isEmpty && (first?.rows.isEmpty ?? true) && !more) {
      return const SizedBox.shrink();
    }
    final open = [...all.where((p) => !p.state.over)];
    final one =
        !more &&
            (first?.rows.isEmpty ?? false) &&
            all.length == 1 &&
            open.length == 1
        ? open.first
        : null;
    return SettingsCard(
      tone: tone,
      children: [
        SettingsRow(
          key: const ValueKey('my-parcels'),
          look: SettingsLook.of(tone),
          icon: HugeIconsStroke.package,
          title: one?.what ?? 'Parcels',
          subtitle: more || (pending == 0 && (first?.rows.isNotEmpty ?? false))
              ? 'View requests and waybills'
              : pending > 0
              ? '${many(pending, 'request')} awaiting inspection'
              : one != null
              ? _where(one)
              : open.isEmpty
              ? 'View waybill history'
              : many(open.length, 'active parcel'),
          onTap: () => pushWithHorizontalTransition<void>(
            context,
            one == null
                ? const MyParcelsScreen()
                : MyParcelScreen(parcelId: one.id),
          ),
        ),
      ],
    );
  }
}

class MyParcelsScreen extends ConsumerWidget {
  const MyParcelsScreen({super.key, this.requestId});

  final String? requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = isParcelId(requestId)
        ? declinedParcelProvider(requestId!)
        : null;
    final selected = target == null ? null : ref.watch(target).unwrapPrevious();
    final pinned = selected?.asData?.value;
    return SettingsPage(
      title: 'Parcels',
      onRefresh: () async {
        try {
          // The two lists finish independently. Keep the refresh indicator
          // active until both have settled, even if one fails first.
          await Future.wait<Object?>([
            if (target != null) ref.refresh(target.future),
            ref.refresh(myParcelRequestsProvider.future),
            ref.refresh(myParcelsProvider.future),
          ]);
        } catch (_) {
          // Each section shows its own error and retry action.
        }
      },
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (pinned != null)
            _RequestCard(
              key: ValueKey('notice-${pinned.id}'),
              request: pinned,
              tone: tone,
            )
          else if (target != null && selected?.hasError == true)
            SettingsProblem(
              tone: tone,
              text: 'Could not verify this parcel request.',
              onRetry: () => ref.invalidate(target),
            ),
          ref
              .watch(myParcelRequestsProvider)
              .when(
                skipLoadingOnRefresh: false,
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => SettingsProblem(
                  tone: tone,
                  text: 'Could not load parcel requests.',
                  onRetry: () => ref.invalidate(myParcelRequestsProvider),
                ),
                data: (first) => RequestPages(
                  first: first,
                  look: look,
                  read: (cursor) =>
                      ref.read(parcelRequestApiProvider).mine(cursor),
                  items: (page) => [
                    if (page.rows.any((r) => r.id != pinned?.id)) ...[
                      SettingsGroupTitle('Requests', look: look),
                      for (final request in page.rows.where(
                        (r) => r.id != pinned?.id,
                      ))
                        _RequestCard(
                          key: ValueKey(request.id),
                          request: request,
                          tone: tone,
                        ),
                      SettingsGroupTitle('Waybills', look: look),
                    ],
                  ],
                ),
              ),
          ...readRows(
            ref.watch(myParcelsProvider).unwrapPrevious(),
            tone: tone,
            again: () => ref.invalidate(myParcelsProvider),
            rows: (first) => [
              if (first.rows.isEmpty)
                SettingsNote(
                  'No waybills yet. One shows here when the operator takes in your parcel '
                  'with your phone number.',
                  look: look,
                )
              else
                RequestPages<WaybillPage>(
                  first: first,
                  label: 'waybills',
                  look: look,
                  read: (cursor) =>
                      readWaybills(ref.read(apiClientProvider), cursor),
                  items: (page) => [
                    if (page.rows.isNotEmpty)
                      SettingsCard(
                        tone: tone,
                        children: [
                          for (final p in page.rows)
                            SettingsRow(
                              key: ValueKey('my-parcel-${p.id}'),
                              look: look,
                              icon: HugeIconsStroke.package,
                              title: p.what,
                              subtitle: _where(p),
                              onTap: () => pushWithHorizontalTransition<void>(
                                context,
                                MyParcelScreen(parcelId: p.id),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class MyParcelScreen extends ConsumerStatefulWidget {
  const MyParcelScreen({super.key, required this.parcelId});

  final String parcelId;

  @override
  ConsumerState<MyParcelScreen> createState() => _WaybillState();
}

class _WaybillState extends ConsumerState<MyParcelScreen>
    with WidgetsBindingObserver {
  bool hidden = false;

  @override
  void initState() {
    super.initState();
    hidden =
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final hide = state != AppLifecycleState.resumed;
    if (hidden == hide) return;
    if (!hide) ref.invalidate(myParcelProvider(widget.parcelId));
    setState(() => hidden = hide);
  }

  @override
  Widget build(BuildContext context) {
    final provider = myParcelProvider(widget.parcelId);
    if (hidden) {
      return SettingsPage(
        title: 'Parcel',
        lower: (_, __, ___) => const SizedBox.shrink(),
      );
    }
    final read = ref.watch(provider).unwrapPrevious();
    void again() => ref.invalidate(provider);
    return SettingsPage(
      title: 'Parcel',
      onRefresh: () async {
        try {
          again();
          await ref.read(provider.future);
        } catch (_) {
          // readRows shows the retry action without retaining the old code.
        }
      },
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...readRows(
            read,
            tone: tone,
            again: again,
            rows: (p) {
              return p == null
                  ? [
                      const SizedBox(height: 16),
                      SettingsProblem(
                        tone: tone,
                        text: 'This parcel is not here any more.',
                        onRetry: again,
                      ),
                    ]
                  : _about(tone, look, p);
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  static List<Widget> _about(AzTwoTone tone, SettingsLook look, MyParcel p) => [
    StepQuestion(p.what, look: look, under: p.words),
    if (p.codeBlocked) ...[
      SettingsNote(
        'The collection code is blocked. Ask the station for a new code, '
        'then pull down to refresh.',
        look: look,
      ),
      rideGap,
    ] else if (p.code case final code?) ...[
      SettingsCard(
        tone: tone,
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                Text(
                  p.iCollect
                      ? 'Say this code to collect it'
                      : 'Give this code to ${p.receiver}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: look.quietInk, fontSize: 14),
                ),
                SelectableText(
                  code,
                  key: const ValueKey('my-parcel-code'),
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
        'Whoever says this code gets the parcel. Tell it to nobody else.',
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
          title: p.iCollect ? 'From ${p.sender}' : 'To ${p.receiver}',
        ),
        SettingsRow(
          look: look,
          icon: HugeIconsStroke.bus01,
          title: p.route,
          subtitle: '${p.operatorName}, ${dayAndClock(p.leaves)}',
        ),
        SettingsRow(
          look: look,
          icon: HugeIconsStroke.package,
          title: 'Number on the parcel',
          value: p.number ?? '—',
        ),
      ],
    ),
    SettingsGroupTitle('What happened', look: look),
    ParcelHistory(tone: tone, look: look, steps: p.steps),
  ];
}

class _RequestCard extends ConsumerStatefulWidget {
  const _RequestCard({super.key, required this.request, required this.tone});
  final ParcelRequest request;
  final AzTwoTone tone;
  @override
  ConsumerState<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends ConsumerState<_RequestCard> {
  bool busy = false;
  String? error;
  Future<void> cancel() async {
    final id = widget.request.id;
    final account = confirmedParcelMember(ref.read(authProvider));
    if (account == null) return;
    if (busy) return;
    final confirmed = await AzamanConfirmSheet.show(
      context,
      title: 'Cancel parcel request?',
      message:
          '${widget.request.origin} → ${widget.request.destination}\n${widget.request.description}',
      confirmLabel: 'Cancel request',
      cancelLabel: 'Keep request',
      destructive: true,
    );
    if (!mounted ||
        confirmed != true ||
        confirmedParcelMember(ref.read(authProvider)) != account ||
        widget.request.id != id ||
        widget.request.status != 'REQUESTED') {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(parcelRequestApiProvider).cancel(id);
      if (mounted) ref.invalidate(myParcelRequestsProvider);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Cancellation unconfirmed. Pull down to check the latest status.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.request;
    final look = SettingsLook.of(widget.tone);
    final words = switch (p.status) {
      'REQUESTED' => 'Bring it to the station for inspection',
      'ACCEPTED' => 'Taken in · See waybills',
      'DECLINED' =>
        'Declined · ${parcelDeclineReasons[p.declineReason] ?? 'Contact the station'}',
      'CANCELLED' => 'Cancelled',
      'EXPIRED' => 'Departure unavailable',
      _ => '—',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SettingsCard(
        tone: widget.tone,
        children: [
          SettingsRow(
            look: look,
            icon: HugeIconsStroke.package,
            title: '${p.origin} → ${p.destination}',
            subtitle: '${dayAndClock(p.departureAt)} · ${p.description}',
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  words,
                  style: TextStyle(
                    color: look.ink,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (error != null)
                  Text(error!, style: TextStyle(color: look.danger)),
                if (p.status == 'DECLINED' || p.status == 'EXPIRED')
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => context.push(
                      AzRoutes.parcelDepartures(p.origin, p.destination),
                    ),
                    child: const Text('Find another departure'),
                  ),
                if (p.status == 'REQUESTED')
                  TextButton(
                    onPressed: busy ? null : cancel,
                    child: Text(
                      busy ? 'Cancelling…' : 'Cancel request',
                      style: TextStyle(color: look.danger),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
