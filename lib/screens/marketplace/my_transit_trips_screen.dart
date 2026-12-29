// lib/screens/marketplace/my_transit_trips_screen.dart
// =============================================================================
// YOUR TRIPS — the passenger's transit bookings (GET /transit/bookings), and
// the way back to each booking's boarding QR on the day.
//
// Passengers can confirm an ID check or report it for review. These actions
// update the boarding record. The app does not move the fare.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/widgets/expiry_countdown.dart';
import 'package:azaman/utils/order_expiry.dart';
import 'package:azaman/utils/held_until.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart';
import 'package:azaman/pay_outside/pay_shop_button.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/ride_memory.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/marketplace/give_up_seat_screen.dart';
import 'package:azaman/screens/marketplace/my_parcels_screen.dart';
import 'package:azaman/business_ride/parcel_request.dart'
    show myParcelRequestsProvider;
import 'package:azaman/business_ride/parcel_data.dart' show myParcelsProvider;
import 'package:azaman/business_ride/trip_data.dart' show dayAndClock;
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_look.dart';
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/marketplace/transit/trip_changed_note.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_state_illustration.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/marketplace/transit/ride_ticket_sheet.dart';
import 'package:azaman/widgets/marketplace/transit/ride_ticket_widgets.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

class MyTransitTripsScreen extends ConsumerWidget {
  const MyTransitTripsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text('Your trips', style: TextStyle(color: colors.textPrimary)),
        backgroundColor: colors.surface,
        iconTheme: IconThemeData(color: colors.textPrimary),
      ),
      body: const MyTransitTripsView(),
    );
  }
}

/// The trips list itself (Your trips, and the hub's Trips tab).
class MyTransitTripsView extends ConsumerStatefulWidget {
  const MyTransitTripsView({super.key, this.includeParcels = true});
  final bool includeParcels;

  @override
  ConsumerState<MyTransitTripsView> createState() => _MyTransitTripsViewState();
}

class _MyTransitTripsViewState extends ConsumerState<MyTransitTripsView> {
  String? _busyId;

  String _messageOf(Object e, String fallback) => e is ApiException
      ? e.message
      : (e is MarketplaceBookingException ? e.message : fallback);

  Future<void> _confirm(TransitBookingSummary t) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyId = t.id);
    try {
      await ref
          .read(marketplaceBookingServiceProvider)
          .confirmIdCheckBoarding(t.id);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Thanks for confirming that you boarded.'),
        ),
      );
      ref.invalidate(myTransitBookingsProvider);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(_messageOf(e, 'Could not confirm. Try again.'))),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _report(TransitBookingSummary t) async {
    final colors = ref.read(themeProvider).colors;
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: colors.surface,
      builder: (_) => _ReportSheet(colors: colors),
    );
    if (reason == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyId = t.id);
    try {
      final already = await ref
          .read(marketplaceBookingServiceProvider)
          .reportIdCheckBoarding(t.id, reason: reason);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            already
                ? 'Already reported. We are looking into it.'
                : 'Reported. We will review the boarding record.',
          ),
        ),
      );
      ref.invalidate(myTransitBookingsProvider);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(_messageOf(e, 'Could not report. Try again.'))),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tone =
        AzTwoToneScope.maybeOf(context) ??
        AzTwoTone.of(ref.watch(themeProvider));
    final colors = tone.lower;
    final trips = ref.watch(myTransitBookingsProvider);
    final moved = ref.watch(movedTripsProvider).valueOrNull ?? const {};
    final parcels = widget.includeParcels
        ? ref.watch(myParcelsProvider).asData?.value.rows ?? const []
        : const [];
    final requests = widget.includeParcels
        ? ref.watch(myParcelRequestsProvider).asData?.value
        : null;
    final showParcels =
        parcels.isNotEmpty ||
        requests?.nextCursor != null ||
        (requests?.rows.isNotEmpty ?? false);
    return trips.when(
      loading: () => ActivitySkeleton(tone: tone),
      error: (e, _) {
        void again() => ref.invalidate(myTransitBookingsProvider);
        final passes = ref.watch(keptPassesProvider).valueOrNull ?? const [];
        if (passes.isNotEmpty) {
          return _KeptPasses(passes: passes, tone: tone, onAgain: again);
        }
        return _Message(
          tone: tone,
          scene: AzStateScene.error,
          title: 'We could not load your trips.',
          action: 'Try again',
          onAction: again,
        );
      },
      data: (items) => items.isEmpty && !showParcels
          ? _Message(
              tone: tone,
              scene: AzStateScene.emptyBox,
              title: 'No trips yet.',
              detail: 'Rides you book appear here.',
            )
          : RefreshIndicator(
              onRefresh: () async {
                try {
                  await Future.wait<Object?>([
                    ref.refresh(myTransitBookingsProvider.future),
                    if (widget.includeParcels) ...[
                      ref.refresh(myParcelsProvider.future),
                      ref.refresh(myParcelRequestsProvider.future),
                    ],
                  ]);
                } catch (_) {
                  // Each section renders its own provider state.
                }
              },
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                itemCount: items.length + (showParcels ? 1 : 0),
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, at) {
                  // Parcels sent or to collect stand above the trips.
                  final i = showParcels ? at - 1 : at;
                  if (i < 0) return MyParcelsRow(tone: tone);
                  return _TripCard(
                    trip: items[i],
                    was: moved[items[i].id],
                    colors: colors,
                    busy: _busyId == items[i].id,
                    onBoardingQr: () => context.push(
                      '/marketplace/transit/boarding/${items[i].id}',
                    ),
                    onOpenTicket: () => showRideTicketSheet(
                      context,
                      trip: items[i],
                      colors: colors,
                      was: moved[items[i].id],
                      onGiveUp: (current) =>
                          pushWithHorizontalTransition<Object?>(
                            context,
                            GiveUpSeatScreen(trip: current),
                          ),
                      onPaid: () => ref.invalidate(myTransitBookingsProvider),
                      onBoardingQr: () => context.push(
                        '/marketplace/transit/boarding/${items[i].id}',
                      ),
                    ),
                    onPaid: () => ref.invalidate(myTransitBookingsProvider),
                    onConfirmBoarding: () => _confirm(items[i]),
                    onReportBoarding: () => _report(items[i]),
                  );
                },
              ),
            ),
    );
  }
}

/// The trips did not come, as at a station without a signal: the boarding
/// passes opened on this phone are still one tap away.
class _KeptPasses extends StatelessWidget {
  const _KeptPasses({
    required this.passes,
    required this.tone,
    required this.onAgain,
  });

  final List<KeptPass> passes;
  final AzTwoTone tone;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    final look = SettingsLook.of(tone);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        SettingsNote(
          'We could not load your trips. The boarding passes you opened '
          'before are here.',
          look: look,
        ),
        SettingsCard(
          tone: tone,
          children: [
            for (final p in passes)
              SettingsRow(
                key: ValueKey('kept-pass-${p.bookingId}'),
                look: look,
                icon: HugeIconsStroke.ticket01,
                title: p.route ?? 'Boarding pass',
                subtitle: p.leaves == null
                    ? p.ref
                    : dayAndClock(p.leaves!.toLocal()),
                onTap: () => context.push(
                  '/marketplace/transit/boarding/${p.bookingId}',
                ),
              ),
          ],
        ),
        SettingsButton(look: look, label: 'Try again', onTap: onAgain),
      ],
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({
    required this.trip,
    required this.colors,
    required this.onBoardingQr,
    required this.onConfirmBoarding,
    required this.onReportBoarding,
    required this.onOpenTicket,
    required this.onPaid,
    this.was,
    this.busy = false,
  });

  final TransitBookingSummary trip;

  /// When it left before the operator moved it, as this phone showed it.
  final DateTime? was;
  final AzamanColors colors;
  final VoidCallback onBoardingQr;
  final VoidCallback onConfirmBoarding;
  final VoidCallback onReportBoarding;
  final VoidCallback onOpenTicket;
  final VoidCallback onPaid;
  final bool busy;

  String get _statusLabel => tripStatusWord(trip);

  @override
  Widget build(BuildContext context) {
    final when = trip.departureAt == null
        ? null
        : '${MaterialLocalizations.of(context).formatMediumDate(trip.departureAt!.toLocal())} · '
              '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(trip.departureAt!.toLocal()))}';
    return Container(
      key: ValueKey('my-trip-${trip.id}'),
      decoration: ShapeDecoration(
        color: colors.card,
        shape: activitySquircle(22),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The trip itself opens the ticket: the real vehicle, the fare in
          // cedis and where the coach is.
          Semantics(
            button: true,
            label: 'Open ticket, ${trip.origin} to ${trip.destination}',
            child: InkWell(
              key: ValueKey('my-trip-open-${trip.id}'),
              borderRadius: BorderRadius.circular(14),
              onTap: onOpenTicket,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RideVehicleAvatar(trip: trip, colors: colors),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${trip.origin} → ${trip.destination}',
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (when != null) when,
                              if (trip.operatorName != null) trip.operatorName!,
                            ].join(' · '),
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                          if (trip.isTesting) ...[
                            const SizedBox(height: 4),
                            TestingTag(ink: colors.textPrimary),
                          ],
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2, left: 6),
                      child: Icon(
                        HugeIconsStroke.arrowRight01,
                        size: 18,
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          TripChangedNote(
            key: ValueKey('my-trip-changed-${trip.id}'),
            trip: trip,
            was: was,
            colors: colors,
          ),
          // Where the coach is, as the crew tapped it: boarding, late and
          // why, on the road with the arrival, arrived.
          if (trip.isLive || trip.journey?.line != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: RideTripStatusStrip(
                journey: trip.journey,
                colors: colors,
                keyPrefix: 'my-trip-journey-${trip.id}',
                showTrack: trip.isLive,
              ),
            ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Text(
                '$_statusLabel · ${trip.bookingRef}',
                style: TextStyle(
                  color: colors.textTertiary,
                  fontSize: 12,
                  fontFeatures: AzText.tabular,
                ),
              ),
              if (trip.canShowBoardingQr)
                FilledButton.icon(
                  key: ValueKey('my-trip-qr-${trip.id}'),
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: onBoardingQr,
                  icon: const Icon(HugeIconsStroke.qrCode, size: 18),
                  label: const Text('Boarding QR'),
                ),
            ],
          ),
          if (trip.owesOperator)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Still to pay the operator: '
                '${AzMoney.ghsExact(trip.amountGhs) ?? '—'}',
                key: ValueKey('my-trip-owed-${trip.id}'),
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AzText.tabular,
                ),
              ),
            ),
          if (trip.canPayOperator)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: PayShopButton(
                key: ValueKey('my-trip-pay-${trip.id}'),
                kind: BillKind.seat,
                id: trip.id,
                label: 'Pay the operator',
                colors: colors,
                onBack: onPaid,
              ),
            ),
          if (trip.status.toUpperCase() == 'PENDING' && trip.expiresAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    heldUntilText(context, trip.expiresAt!),
                    key: ValueKey('my-trip-held-${trip.id}'),
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                  ExpiryCountdown(
                    expiresAt: trip.expiresAt,
                    label: 'Time left',
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
          if (trip.status.toUpperCase() == 'CANCELLED' &&
              cancelReasonText(trip.cancelReason, booking: true) != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                // Seats are paid to the operator, so only they know whether
                // the money came: this never says it did not.
                trip.cancelReason == 'UNPAID_TIMEOUT' &&
                        trip.payment == 'UNPAID'
                    ? 'Released because the operator did not confirm in '
                          'time. If you already paid them, contact them.'
                    : cancelReasonText(trip.cancelReason, booking: true)!,
                key: ValueKey('my-trip-cancel-reason-${trip.id}'),
                style: TextStyle(color: colors.textSecondary, fontSize: 12),
              ),
            ),
          if (trip.awaitsBoardingAnswer) _answerPanel(context),
          if (trip.isReported)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                'Reported · boarding under review.',
                key: ValueKey('boarding-reported-${trip.id}'),
                style: TextStyle(color: colors.warning, fontSize: 12.5),
              ),
            ),
        ],
      ),
    );
  }

  // Staff boarded this passenger by ID check: was it them?
  Widget _answerPanel(BuildContext context) {
    final at = trip.boardedAt == null
        ? ''
        : ' at ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(trip.boardedAt!.toLocal()))}';
    return Container(
      key: ValueKey('boarding-answer-${trip.id}'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: ShapeDecoration(
        color: colors.textPrimary.withValues(alpha: 0.06),
        shape: activitySquircle(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Boarded by ID check$at',
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '${trip.operatorName ?? 'The operator'} boarded you after checking your ID. Was this you?',
            style: TextStyle(color: colors.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton.tonal(
                key: ValueKey('boarding-yes-${trip.id}'),
                onPressed: busy ? null : onConfirmBoarding,
                child: const Text('Yes, it was me'),
              ),
              TextButton(
                key: ValueKey('boarding-not-me-${trip.id}'),
                style: TextButton.styleFrom(foregroundColor: colors.danger),
                onPressed: busy ? null : onReportBoarding,
                child: const Text('Not me'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Not me": what happened, optional. Returns the text, or null if closed.
class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.colors});
  final AzamanColors colors;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Not you?',
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tell us what happened so we can check the boarding record. Reporting does not reverse a payment.',
            style: TextStyle(color: c.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('boarding-report-reason'),
            controller: _reason,
            maxLength: 500,
            maxLines: 3,
            minLines: 2,
            decoration: const InputDecoration(
              labelText: 'What happened? (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('boarding-report-send'),
              style: FilledButton.styleFrom(backgroundColor: c.danger),
              onPressed: () => Navigator.of(context).pop(_reason.text),
              child: const Text('Report this boarding'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.tone,
    required this.scene,
    required this.title,
    this.detail,
    this.action,
    this.onAction,
  });

  final AzTwoTone tone;
  final AzStateScene scene;
  final String title;
  final String? detail;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: ActivityMessage(
      scene: scene,
      title: title,
      body: detail ?? '',
      tone: tone,
      actionLabel: action,
      onAction: onAction,
    ),
  );
}

/// Where a seat is, in words.
String tripStatusWord(TransitBookingSummary trip) => switch (trip.status
    .toUpperCase()) {
  'CONFIRMED' =>
    trip.isPaidToOperator
        ? 'Paid to the operator · ready to board'
        : trip.owesOperator
        ? 'Confirmed · pay the operator'
        : 'Paid · ready to board',
  'PENDING' => 'Reserved · not paid',
  'IN_PROGRESS' => trip.boardedByIdCheck ? 'On board · ID checked' : 'On board',
  'COMPLETED' => 'Completed',
  'CANCELLED' => 'Cancelled',
  'NO_SHOW' => 'Missed',
  _ => trip.status,
};
