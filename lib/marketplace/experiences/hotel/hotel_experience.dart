// =============================================================================
// YOUR STAY — the guest's own page for one hotel stay.
//
// Opened after booking ("Open your stay" on the arrival sheet) and from the
// stay's card in Orders & bookings, at /stays/:reservationId. It reads the
// guest's reservations (GET /api/marketplace/reservations/me) and shows the
// one asked for:
//
//   upper panel (the mode's white or black): the hotel, the room, the dates
//     and nights, the guests, where the stay stands, and the check-in QR
//     when it can be shown (from 24 hours before check-in, once confirmed);
//   lower area (the card colour): what the stay costs in its own currency
//     (cedis for a cedi stay, never 0 for an unknown price), what was paid
//     and where that money is, and what cancelling would cost.
//
// Nothing here is invented: no room, price or payment is shown that the
// server did not send. The room bill (charges posted to the room) and
// requests (towels, housekeeping, the front desk) join this page when the
// server has them; until then the page shows only the stay itself.
//
// A digital room key would sit in the upper panel beside the check-in QR
// (see [YourStayScreen.keySlot]); none is issued today.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:intl/intl.dart';

import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';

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
    return r.paidPrice == null
        ? 'You can cancel for free before check-in.'
        : 'You can cancel before check-in and get the stay price back.';
  }
  if (r.paidPrice != null) parts.add('The Azaman fee is not refunded.');
  return parts.join(' ');
}

class YourStayScreen extends ConsumerWidget {
  final String reservationId;

  /// The clock, for tests; null is now.
  final DateTime? now;

  /// Where a digital room key would show, beside the check-in QR. Null: no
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
    final theme = ref.watch(themeProvider);
    final dark = theme.colors.isDark;
    final panel = homePanelColors(theme);
    final lower = homeLowerColors(theme);
    final list = ref.watch(myReservationsProvider);
    final stay = list.valueOrNull
        ?.where((r) => r.id == reservationId)
        .firstOrNull;

    Widget message(String text, {VoidCallback? retry}) => _Message(
      key: const Key('your-stay-message'),
      text: text,
      colors: panel,
      retry: retry,
    );

    return Scaffold(
      key: const Key('your-stay'),
      backgroundColor: homeLowerFill(dark, theme.cardVariant),
      body: stay != null
          ? RefreshIndicator(
              onRefresh: () => ref.refresh(myReservationsProvider.future),
              child: _StayView(
                stay: stay,
                panel: panel,
                lower: lower,
                panelFill: homePanelFill(dark),
                now: now ?? DateTime.now(),
                keySlot: keySlot,
              ),
            )
          : ColoredBox(
              color: homePanelFill(dark),
              child: SafeArea(
                child: Column(
                  children: [
                    _TopBar(colors: panel),
                    Expanded(
                      child: list.isLoading
                          ? Center(
                              child: CircularProgressIndicator(
                                color: panel.textSecondary,
                                strokeWidth: 2,
                              ),
                            )
                          : list.hasError
                          ? message(
                              'Could not load your stay.',
                              retry: () =>
                                  ref.invalidate(myReservationsProvider),
                            )
                          : message('This stay is not in your bookings.'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final AzamanColors colors;
  final Widget? trailing;

  const _TopBar({required this.colors, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
      child: Row(
        children: [
          IconButton(
            key: const Key('your-stay-back'),
            tooltip: 'Back',
            icon: Icon(HugeIconsStroke.arrowLeft01, color: colors.textPrimary),
            onPressed: () => context.canPop() ? context.pop() : context.go('/'),
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  final AzamanColors colors;
  final VoidCallback? retry;

  const _Message({
    super.key,
    required this.text,
    required this.colors,
    this.retry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AzSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(HugeIconsStroke.hotel01, size: 32, color: colors.textTertiary),
            const SizedBox(height: AzSpace.md),
            Text(
              text,
              textAlign: TextAlign.center,
              style: AzText.body.copyWith(color: colors.textSecondary),
            ),
            if (retry != null) ...[
              const SizedBox(height: AzSpace.sm),
              TextButton(onPressed: retry, child: const Text('Try again')),
            ],
          ],
        ),
      ),
    );
  }
}

class _StayView extends StatelessWidget {
  final ReservationSummary stay;
  final AzamanColors panel;
  final AzamanColors lower;
  final Color panelFill;
  final DateTime now;
  final Widget Function(ReservationSummary stay)? keySlot;

  const _StayView({
    required this.stay,
    required this.panel,
    required this.lower,
    required this.panelFill,
    required this.now,
    required this.keySlot,
  });

  @override
  Widget build(BuildContext context) {
    final r = stay;
    final terms = stayTermsLine(r, now);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      children: [
        _UpperPanel(
          stay: r,
          colors: panel,
          fill: panelFill,
          now: now,
          keySlot: keySlot,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AzSpace.lg,
            AzSpace.xl,
            AzSpace.lg,
            AzSpace.xxxl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Section(
                key: const Key('your-stay-payment'),
                title: 'Payment',
                colors: lower,
                children: [
                  _Row(
                    label: r.nights > 0
                        ? 'Stay · ${r.nights} ${r.nights == 1 ? 'night' : 'nights'}'
                        : 'Stay',
                    value: r.price?.label ?? 'No price set',
                    colors: lower,
                    valueKey: const Key('your-stay-price'),
                  ),
                  if (r.paidTotal != null && r.paidTotal != r.paidPrice)
                    _Row(
                      label: 'Paid with the fee',
                      value: r.paidTotal!.label,
                      colors: lower,
                    ),
                  const SizedBox(height: AzSpace.xs),
                  Text(
                    r.paymentLine ??
                        'Nothing paid in the app. You pay ${r.businessName} at the hotel.',
                    key: const Key('your-stay-payment-line'),
                    style: AzText.bodyS.copyWith(
                      color: lower.textSecondary,
                      fontFeatures: AzText.tabular,
                    ),
                  ),
                ],
              ),
              if (terms != null) ...[
                const SizedBox(height: AzSpace.md),
                _Section(
                  key: const Key('your-stay-terms'),
                  title: 'If plans change',
                  colors: lower,
                  children: [
                    Text(
                      terms,
                      style: AzText.bodyS.copyWith(color: lower.textSecondary),
                    ),
                  ],
                ),
              ],
              if (r.bizId != null && r.bizId!.isNotEmpty) ...[
                const SizedBox(height: AzSpace.md),
                OutlinedButton.icon(
                  key: const Key('your-stay-hotel'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: lower.textPrimary,
                    side: BorderSide(color: lower.border),
                    shape: const RoundedRectangleBorder(
                      borderRadius: AzRadius.brMd,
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
        ),
      ],
    );
  }
}

class _UpperPanel extends StatelessWidget {
  final ReservationSummary stay;
  final AzamanColors colors;
  final Color fill;
  final DateTime now;
  final Widget Function(ReservationSummary stay)? keySlot;

  const _UpperPanel({
    required this.stay,
    required this.colors,
    required this.fill,
    required this.now,
    required this.keySlot,
  });

  static final _day = DateFormat('EEE d MMM');

  @override
  Widget build(BuildContext context) {
    final r = stay;
    final start = r.start?.toLocal();
    final end = r.end?.toLocal();
    final next = stayNextStep(r, now);
    final key = keySlot?.call(r);
    return Container(
      key: const Key('your-stay-panel'),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(AzRadius.xxl),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TopBar(
              colors: colors,
              trailing: Container(
                key: const Key('your-stay-status'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: colors.softSurface,
                  borderRadius: AzRadius.brPill,
                ),
                child: Text(
                  stayStatusLabel(r),
                  style: AzText.label.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AzSpace.lg,
                AzSpace.xs,
                AzSpace.lg,
                AzSpace.xl,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.businessName,
                    style: AzText.bodyL.copyWith(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AzSpace.xxs),
                  Text(
                    r.roomNumber != null && r.roomNumber!.isNotEmpty
                        ? 'Room ${r.roomNumber}'
                        : 'Your stay',
                    key: const Key('your-stay-room'),
                    style: AzText.display.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (_roomDetail(r) case final detail?) ...[
                    const SizedBox(height: AzSpace.xxs),
                    Text(
                      detail,
                      style: AzText.body.copyWith(color: colors.textSecondary),
                    ),
                  ],
                  const SizedBox(height: AzSpace.lg),
                  _Dates(
                    checkIn: start == null ? '—' : _day.format(start),
                    checkOut: end == null ? '—' : _day.format(end),
                    nights: r.nights,
                    colors: colors,
                  ),
                  const SizedBox(height: AzSpace.md),
                  Row(
                    children: [
                      Icon(
                        HugeIconsStroke.userGroup,
                        size: 16,
                        color: colors.textTertiary,
                      ),
                      const SizedBox(width: AzSpace.xs),
                      Expanded(
                        child: Text(
                          '${r.partySize} ${r.partySize == 1 ? 'guest' : 'guests'}'
                          '${r.reservationRef.isEmpty ? '' : ' · ${r.reservationRef}'}',
                          style: AzText.bodyS.copyWith(
                            color: colors.textSecondary,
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
                      style: AzText.bodyS.copyWith(color: colors.textSecondary),
                    ),
                  ],
                  if (r.canShowCheckInQr(now)) ...[
                    const SizedBox(height: AzSpace.md),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const Key('your-stay-qr'),
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.textPrimary,
                          foregroundColor: fill,
                          shape: const RoundedRectangleBorder(
                            borderRadius: AzRadius.brMd,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () => context.push(
                          '/marketplace/booking/checkin-qr/${r.id}',
                        ),
                        icon: const Icon(HugeIconsStroke.qrCode01, size: 20),
                        label: const Text('Show check-in QR'),
                      ),
                    ),
                  ],
                  if (key != null) ...[const SizedBox(height: AzSpace.sm), key],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Deluxe · Floor 2", or null when the server named neither.
  static String? _roomDetail(ReservationSummary r) {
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
}

class _Dates extends StatelessWidget {
  final String checkIn;
  final String checkOut;
  final int nights;
  final AzamanColors colors;

  const _Dates({
    required this.checkIn,
    required this.checkOut,
    required this.nights,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    Widget day(String label, String value, Key key) => Expanded(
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
            key: key,
            style: AzText.title.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(AzSpace.md),
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: AzRadius.brLg,
      ),
      child: Row(
        children: [
          day('CHECK-IN', checkIn, const Key('your-stay-check-in')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AzSpace.sm),
            child: Column(
              children: [
                Icon(
                  HugeIconsStroke.calendar03,
                  size: 16,
                  color: colors.textTertiary,
                ),
                if (nights > 0)
                  Text(
                    '$nights ${nights == 1 ? 'night' : 'nights'}',
                    style: AzText.caption.copyWith(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          day('CHECK-OUT', checkOut, const Key('your-stay-check-out')),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final AzamanColors colors;
  final List<Widget> children;

  const _Section({
    super.key,
    required this.title,
    required this.colors,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AzSpace.lg),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: AzRadius.brXl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: AzText.title.copyWith(
              color: colors.textPrimary,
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

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final AzamanColors colors;
  final Key? valueKey;

  const _Row({
    required this.label,
    required this.value,
    required this.colors,
    this.valueKey,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AzSpace.xxs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AzText.body.copyWith(color: colors.textSecondary),
            ),
          ),
          Text(
            value,
            key: valueKey,
            style: AzText.body.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
              fontFeatures: AzText.tabular,
            ),
          ),
        ],
      ),
    );
  }
}
