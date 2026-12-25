// =============================================================================
// YOUR STAY: the guest's own page for one hotel stay.
//
// Opened after booking ("Open your stay" on the arrival sheet) and from the
// stay's card in Orders & bookings, at /stays/:reservationId. It reads the
// guest's reservations (GET /api/marketplace/reservations/me) and shows the
// one asked for, on the app's two-tone frame (AzTwoToneFrame, with the stay
// doodles on the upper tone):
//
//   upper tone: the hotel, the room, the dates and nights, the guests, where
//     the stay stands, and the check-in QR when it can be shown (from 24
//     hours before check-in, once confirmed);
//   lower tone: what the stay costs in its own currency (cedis for a cedi
//     stay, never 0 for an unknown price), what was paid and where that money
//     is, and what cancelling would cost.
//
// Nothing here is invented: no room, price or payment is shown that the
// server did not send.
//
// A digital room key would sit on the upper tone below the check-in QR
// (see [YourStayScreen.keySlot]); none is issued today.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/marketplace/experiences/hotel/guest_booking_answers.dart';
import 'package:azaman/marketplace/experiences/hotel/room_bill_section.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_requests_section.dart';
import 'package:azaman/marketplace/experiences/hotel/stay_timeline_section.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart';
import 'package:azaman/pay_outside/pay_shop_button.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/services/room_bill_service.dart';
import 'package:azaman/services/stay_request_service.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

/// Where a stay stands, in the guest's words.
String stayStatusLabel(ReservationSummary r) =>
    switch (r.status.toUpperCase()) {
      'PENDING' => 'Requested',
      'CONFIRMED' => 'Confirmed',
      'CHECKED_IN' => 'Checked in',
      'CHECKED_OUT' || 'COMPLETED' => 'Checked out',
      'CANCELLED_CUSTOMER' || 'CANCELLED_BUSINESS' => 'Cancelled',
      'NO_SHOW' => 'Missed',
      _ => r.status,
    };

/// What the guest can expect next, or null when there is nothing to add.
String? stayNextStep(ReservationSummary r, DateTime now) {
  switch (r.status.toUpperCase()) {
    case 'PENDING':
      return '${r.businessName} has not confirmed your stay yet. '
          'You will be told when they do.';
    case 'CONFIRMED':
      if (r.canShowCheckInQr(now)) {
        return 'Show this QR at the front desk to check in.';
      }
      return 'Your check-in QR opens 24 hours before check-in.';
    case 'CHECKED_IN':
      return 'You are checked in. Enjoy your stay.';
    case 'CHECKED_OUT':
    case 'COMPLETED':
      return 'You have checked out. Thank you for staying.';
    case 'CANCELLED_BUSINESS':
      return '${r.businessName} cancelled this stay.';
    case 'CANCELLED_CUSTOMER':
      return 'You cancelled this stay.';
    case 'NO_SHOW':
      return 'This stay was marked as missed.';
  }
  return null;
}

/// The hotel's cancellation terms for this stay in one sentence, or null
/// when the stay can no longer be cancelled.
String? stayTermsLine(ReservationSummary r, DateTime now) {
  if (!r.canCancel(now)) return null;
  String pct(int bps) =>
      bps % 100 == 0 ? '${bps ~/ 100}%' : '${(bps / 100).toStringAsFixed(2)}%';
  final parts = <String>[];
  if (r.lateCancelBps > 0 && r.lateCancelHours > 0) {
    parts.add(
      'Cancel within ${r.lateCancelHours} hours of check-in and '
      '${r.businessName} keeps ${pct(r.lateCancelBps)} of the stay price.',
    );
  }
  if (r.noShowBps > 0) {
    parts.add('Not arriving costs ${pct(r.noShowBps)}.');
  }
  if (parts.isEmpty) {
    if (r.directGhs != null) {
      return 'You can cancel before check-in. You paid ${r.businessName} '
          'directly, so ask them to give it back.';
    }
    return r.paidPrice == null
        ? 'You can cancel for free before check-in.'
        : 'You can cancel before check-in and get the stay price back.';
  }
  if (r.paidPrice != null) parts.add('The Azaman fee is not refunded.');
  return parts.join(' ');
}

/// "Deluxe King · Floor 2", or null when the server named neither.
String? stayRoomDetail(ReservationSummary r) {
  final type = r.roomType;
  final words = type == null || type.isEmpty
      ? null
      : type
            .toLowerCase()
            .split('_')
            .where((w) => w.isNotEmpty)
            .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
            .join(' ');
  final floor = switch (r.roomFloor) {
    null => null,
    0 => 'Ground floor',
    final f => 'Floor $f',
  };
  final parts = [?words, ?floor];
  return parts.isEmpty ? null : parts.join(' · ');
}

class YourStayScreen extends ConsumerWidget {
  final String reservationId;

  /// The clock, for tests; null is now.
  final DateTime? now;

  /// Where a digital room key would show, below the check-in QR. Null: no
  /// key (none is issued today).
  final Widget Function(ReservationSummary stay)? keySlot;

  const YourStayScreen({
    super.key,
    required this.reservationId,
    this.now,
    this.keySlot,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(myReservationsProvider);
    final stay = list.valueOrNull
        ?.where((r) => r.id == reservationId)
        .firstOrNull;
    final clock = now ?? DateTime.now();
    Future<void> refresh() async {
      // The room bill reloads with the stay.
      ref.invalidate(roomBillProvider(reservationId));
      ref.invalidate(stayRequestsProvider(reservationId));
      ref.invalidate(stayExtrasProvider(reservationId));
      ref.invalidate(myReservationsProvider);
      await ref.read(myReservationsProvider.future);
    }

    if (stay == null) {
      return AzTwoToneFrame(
        key: const Key('your-stay'),
        doodles: DoodlePage.stay,
        title: 'Your stay',
        onRefresh: refresh,
        upper: (context, tone) => _Message(
          key: const Key('your-stay-message'),
          loading: list.isLoading,
          text: list.hasError
              ? 'Could not load your stay.'
              : 'This stay is not in your bookings.',
          retry: list.hasError
              ? () => ref.invalidate(myReservationsProvider)
              : null,
          tone: tone,
        ),
        lower: (context, tone) => const SizedBox(height: AzSpace.xl),
      );
    }

    return AzTwoToneFrame(
      key: const Key('your-stay'),
      doodles: DoodlePage.stay,
      title: stay.businessName,
      titleKey: const Key('your-stay-title'),
      onRefresh: refresh,
      upper: (context, tone) =>
          _Upper(stay: stay, tone: tone, now: clock, keySlot: keySlot),
      lower: (context, tone) => _Lower(stay: stay, tone: tone, now: clock),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final bool loading;
  final AzTwoTone tone;
  final VoidCallback? retry;

  const _Message({
    super.key,
    required this.text,
    required this.loading,
    required this.tone,
    this.retry,
  });

  @override
  Widget build(BuildContext context) {
    final c = tone.upper;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      child: Center(
        child: loading
            ? CircularProgressIndicator(color: c.textSecondary, strokeWidth: 2)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    HugeIconsStroke.hotel01,
                    size: 32,
                    color: c.textTertiary,
                  ),
                  const SizedBox(height: AzSpace.md),
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: AzText.body.copyWith(color: c.textSecondary),
                  ),
                  if (retry != null) ...[
                    const SizedBox(height: AzSpace.sm),
                    TextButton(
                      onPressed: retry,
                      child: const Text('Try again'),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _Upper extends StatelessWidget {
  final ReservationSummary stay;
  final AzTwoTone tone;
  final DateTime now;
  final Widget Function(ReservationSummary stay)? keySlot;

  const _Upper({
    required this.stay,
    required this.tone,
    required this.now,
    required this.keySlot,
  });

  static final _day = DateFormat('EEE d MMM');

  @override
  Widget build(BuildContext context) {
    final r = stay;
    final c = tone.upper;
    final start = r.start?.toLocal();
    final end = r.end?.toLocal();
    final next = stayNextStep(r, now);
    final detail = stayRoomDetail(r);
    final key = keySlot?.call(r);
    return Padding(
      key: const Key('your-stay-panel'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  r.roomNumber != null && r.roomNumber!.isNotEmpty
                      ? 'Room ${r.roomNumber}'
                      : 'Your stay',
                  key: const Key('your-stay-room'),
                  style: AzText.display.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                key: const Key('your-stay-status'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: ShapeDecoration(
                  color: tone.chipFill,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: Text(
                  stayStatusLabel(r),
                  style: AzText.label.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (detail != null) ...[
            const SizedBox(height: AzSpace.xxs),
            Text(detail, style: AzText.body.copyWith(color: c.textSecondary)),
          ],
          if (r.isTesting) ...[
            const SizedBox(height: AzSpace.xs),
            TestingTag(ink: c.textPrimary),
          ],
          const SizedBox(height: AzSpace.lg),
          Container(
            padding: const EdgeInsets.all(AzSpace.md),
            decoration: ShapeDecoration(
              color: tone.chipFill,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(32),
              ),
            ),
            child: Row(
              children: r.forDay
                  ? [
                      _Day(
                        label: 'FOR THE DAY',
                        value: r.when!.words,
                        valueKey: const Key('your-stay-for-day'),
                        colors: c,
                      ),
                      Icon(
                        HugeIconsStroke.sun03,
                        size: 20,
                        color: c.textTertiary,
                      ),
                    ]
                  : [
                      _Day(
                        label: 'CHECK-IN',
                        value: start == null ? '—' : _day.format(start),
                        valueKey: const Key('your-stay-check-in'),
                        colors: c,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AzSpace.sm,
                        ),
                        child: Column(
                          children: [
                            Icon(
                              HugeIconsStroke.moon02,
                              size: 16,
                              color: c.textTertiary,
                            ),
                            if (r.nights > 0)
                              Text(
                                '${r.nights} ${r.nights == 1 ? 'night' : 'nights'}',
                                style: AzText.caption.copyWith(
                                  color: c.textSecondary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                          ],
                        ),
                      ),
                      _Day(
                        label: 'CHECK-OUT',
                        value: end == null ? '—' : _day.format(end),
                        valueKey: const Key('your-stay-check-out'),
                        colors: c,
                      ),
                    ],
            ),
          ),
          const SizedBox(height: AzSpace.md),
          Row(
            children: [
              Icon(HugeIconsStroke.userGroup, size: 16, color: c.textTertiary),
              const SizedBox(width: AzSpace.xs),
              Expanded(
                child: Text(
                  '${r.partySize} ${r.partySize == 1 ? 'guest' : 'guests'}'
                  '${r.reservationRef.isEmpty ? '' : ' · ${r.reservationRef}'}',
                  style: AzText.bodyS.copyWith(
                    color: c.textSecondary,
                    fontFeatures: AzText.tabular,
                  ),
                ),
              ),
            ],
          ),
          if (next != null) ...[
            const SizedBox(height: AzSpace.md),
            Text(
              next,
              key: const Key('your-stay-next'),
              style: AzText.bodyS.copyWith(color: c.textSecondary),
            ),
          ],
          if (r.canShowCheckInQr(now)) ...[
            const SizedBox(height: AzSpace.md),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('your-stay-qr'),
                style: FilledButton.styleFrom(
                  backgroundColor: c.textPrimary,
                  foregroundColor: tone.upperFill,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () =>
                    context.push('/marketplace/booking/checkin-qr/${r.id}'),
                icon: const Icon(HugeIconsStroke.qrCode01, size: 20),
                label: const Text('Show check-in QR'),
              ),
            ),
          ],
          if (key != null) ...[const SizedBox(height: AzSpace.sm), key],
        ],
      ),
    );
  }
}

class _Day extends StatelessWidget {
  final String label;
  final String value;
  final Key valueKey;
  final dynamic colors;

  const _Day({
    required this.label,
    required this.value,
    required this.valueKey,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AzText.eyebrow.copyWith(color: colors.textTertiary),
          ),
          const SizedBox(height: AzSpace.xxs),
          Text(
            value,
            key: valueKey,
            style: AzText.title.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _Lower extends ConsumerWidget {
  final ReservationSummary stay;
  final AzTwoTone tone;
  final DateTime now;

  const _Lower({required this.stay, required this.tone, required this.now});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = stay;
    final c = tone.lower;
    final terms = stayTermsLine(r, now);
    final state = r.paymentState;
    final fee = r.paidFee;
    final paid = r.paidPrice != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (r.otherDates != null) ...[
            OtherDatesCard(
              booking: r,
              colors: c,
              fill: tone.lowerCard,
              now: now,
            ),
            const SizedBox(height: AzSpace.md),
          ],
          // The stay as steps, each marked pending until the server confirms.
          if (stayHasTimeline(r)) StayTimelineSection(stay: r, tone: tone),
          // From check-in: the stay's one bill, live (room_bill_section).
          if (stayMayHaveRoomBill(r)) RoomBillSection(stay: r, tone: tone),
          // Ask the hotel, stay longer, message the front desk.
          if (stayHasServices(r)) StayServicesSection(stay: r, tone: tone),
          _Section(
            key: const Key('your-stay-payment'),
            title: 'Payment',
            tone: tone,
            children: [
              _Line(
                label: r.forDay
                    ? 'Room for the day'
                    : r.nights > 0
                    ? 'Stay · ${r.nights} ${r.nights == 1 ? 'night' : 'nights'}'
                    : 'Stay',
                note: state,
                noteKey: const Key('your-stay-payment-state'),
                value: r.price?.label ?? 'No price set',
                valueKey: const Key('your-stay-price'),
                tone: tone,
              ),
              if (paid && fee != null)
                _Line(
                  label: 'Azaman fee',
                  value: fee.label,
                  valueKey: const Key('your-stay-fee'),
                  tone: tone,
                ),
              if (paid && fee != null && r.paidTotal != null) ...[
                Divider(height: 18, thickness: 1, color: c.divider),
                _Line(
                  label: 'Total paid',
                  value: r.paidTotal!.label,
                  valueKey: const Key('your-stay-total'),
                  strong: true,
                  tone: tone,
                ),
              ],
              if (!paid) ...[
                const SizedBox(height: AzSpace.xs),
                Text(
                  r.directLine ??
                      (r.canPayDirect
                          ? 'Pay ${r.businessName} at the hotel, or now from '
                                'your own MoMo or bank.'
                          : 'Nothing paid in the app. You pay '
                                '${r.businessName} at the hotel.'),
                  key: const Key('your-stay-payment-line'),
                  style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
                ),
                if (r.canPayDirect) ...[
                  const SizedBox(height: AzSpace.md),
                  PayShopButton(
                    key: const Key('your-stay-pay'),
                    kind: BillKind.stay,
                    id: r.id,
                    label: 'Pay ${r.price!.label}',
                    colors: c,
                    onBack: () => ref.invalidate(myReservationsProvider),
                  ),
                ],
              ],
            ],
          ),
          if (terms != null) ...[
            const SizedBox(height: AzSpace.md),
            _Section(
              key: const Key('your-stay-terms'),
              title: 'If plans change',
              tone: tone,
              children: [
                Text(
                  terms,
                  style: AzText.bodyS.copyWith(color: tone.lowerSecondaryInk),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: CancelBookingButton(
                    key: const Key('your-stay-cancel'),
                    booking: r,
                    now: now,
                    color: c.danger,
                  ),
                ),
              ],
            ),
          ],
          if (r.bizId != null && r.bizId!.isNotEmpty) ...[
            const SizedBox(height: AzSpace.md),
            OutlinedButton.icon(
              key: const Key('your-stay-hotel'),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.textPrimary,
                side: BorderSide(color: c.border),
                shape: ContinuousRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: () => context.push('/business/${r.bizId}'),
              icon: const Icon(HugeIconsStroke.store01, size: 18),
              label: Text('Open ${r.businessName}'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final AzTwoTone tone;
  final List<Widget> children;

  const _Section({
    super.key,
    required this.title,
    required this.tone,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AzSpace.lg),
      decoration: ShapeDecoration(
        color: tone.lowerCard,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(40),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: AzText.title.copyWith(
              color: tone.lower.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AzSpace.sm),
          ...children,
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final String label;
  final String value;
  final String? note;
  final Key? valueKey;
  final Key? noteKey;
  final bool strong;
  final AzTwoTone tone;

  const _Line({
    required this.label,
    required this.value,
    required this.tone,
    this.note,
    this.valueKey,
    this.noteKey,
    this.strong = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = tone.lower;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AzSpace.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: AzText.body.copyWith(
                    color: strong ? c.textPrimary : tone.lowerSecondaryInk,
                    fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (note != null)
                  Text(
                    note!,
                    key: noteKey,
                    style: AzText.caption.copyWith(
                      color: tone.lowerSecondaryInk,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            value,
            key: valueKey,
            style: AzText.body.copyWith(
              color: c.textPrimary,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w700,
              fontFeatures: AzText.tabular,
            ),
          ),
        ],
      ),
    );
  }
}
