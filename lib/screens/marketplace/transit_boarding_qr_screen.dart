// lib/screens/marketplace/transit_boarding_qr_screen.dart
// =============================================================================
// THE BOARDING QR — the passenger's signed code for one transit booking.
//
// The operator scans it to board the passenger (POST /transit/boarding), and
// that QR boarding is what releases the passenger's paid fare to the operator
// when the trip completes: a paid booking cannot be boarded any other way.
//
// The code exists only inside the boarding window (an hour either side of
// departure) and each one lives at most 30 minutes; outside the window the
// backend says when it opens or that it closed, and this screen says so.
//
// A station often has no signal: the code last opened on this phone is shown
// until it ends, and after that the ticket's number for the crew to look up.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_ride/trip_data.dart' show dayAndClock;
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/ride_memory.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/checkin_qr_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/marketplace/transit/ride_ticket_widgets.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/doodles/az_doodle_wallpaper.dart';

class TransitBoardingQrScreen extends ConsumerWidget {
  const TransitBoardingQrScreen({super.key, required this.bookingId});

  final String bookingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AzTwoTone.of(ref.watch(themeProvider)).page;
    final code = ref.watch(transitBoardingCodeProvider(bookingId));
    // Where the coach is, from the same booking list as Your trips. Absent
    // until that list has loaded; the code works without it.
    final booking = ref
        .watch(myTransitBookingsProvider)
        .valueOrNull
        ?.where((b) => b.id == bookingId)
        .firstOrNull;
    final me = ref.watch(authProvider.select((a) => a.user?.azamanId));
    // Kept as soon as it came, and again once the ticket's number is known.
    ref.listen(transitBoardingCodeProvider(bookingId), (_, next) {
      if (next case AsyncData(:final value)) {
        keepPass(bookingId, value, booking, owner: me);
      }
    });
    ref.listen(myTransitBookingsProvider, (_, next) {
      final code = ref.read(transitBoardingCodeProvider(bookingId));
      final ticket = next.valueOrNull
          ?.where((b) => b.id == bookingId)
          .firstOrNull;
      if (ticket == null) return;
      if (code case AsyncData(:final value)) {
        keepPass(bookingId, value, ticket, owner: me);
      }
    });
    final kept = ref.watch(keptPassProvider(bookingId)).valueOrNull;
    // What the server itself refused is never answered with an older code.
    final refused = switch (code.error) {
      ApiException(:final statusCode) => statusCode < 500,
      _ => false,
    };
    final fresh = code is AsyncData<TransitBoardingCode>;
    // A code that ended helps only once a new one could not be had.
    final helps =
        kept != null &&
        (!code.isLoading || kept.worksAt(ref.watch(rideMemoryNowProvider)()));
    if (helps && !fresh && !refused) {
      return _KeptPage(
        bookingId: bookingId,
        pass: kept,
        colors: colors,
        waiting: code.isLoading,
      );
    }
    String time(DateTime d) => MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(d.toLocal()));

    return AzTwoTonePage(
      title: 'Boarding pass',
      doodles: DoodlePage.marketplace,
      body: Center(
        child: code.when(
          loading: () => const AzTurning(size: 28),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  HugeIconsStroke.clock01,
                  size: 48,
                  color: colors.textTertiary,
                ),
                const SizedBox(height: 14),
                Text(
                  // The backend's own words: when the window opens, or that it
                  // closed. Nothing is invented here.
                  e is ApiException ? e.message : plainError(e),
                  key: const ValueKey('boarding-qr-unavailable'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textPrimary, fontSize: 15),
                ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () =>
                      ref.invalidate(transitBoardingCodeProvider(bookingId)),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
          data: (c) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (booking != null) ...[
                  RideTripStatusStrip(
                    journey: booking.journey,
                    colors: colors,
                    keyPrefix: 'boarding-qr-status',
                    showTrack: false,
                  ),
                  const SizedBox(height: 18),
                ],
                Text(
                  'Show this to the driver or mate',
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  booking?.isPaidToOperator ?? false
                      ? 'Scanning it boards you. Paid to the operator.'
                      : booking?.owesOperator ?? false
                      ? 'Scanning it boards you. Still to pay the operator: '
                            '${AzMoney.ghsExact(booking?.amountGhs) ?? '—'}.'
                      : 'Scanning it boards you. Your fare goes to the operator when the trip ends.',
                  key: const ValueKey('boarding-qr-payment'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 22),
                CheckInCode(payload: c.qrPayload),
                const SizedBox(height: 16),
                if (c.expiresAt != null)
                  Text(
                    'This code works until ${time(c.expiresAt!)}, also without '
                    'a signal. Tap New code after that.',
                    key: const ValueKey('boarding-qr-expiry'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.textTertiary, fontSize: 12),
                  ),
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: () =>
                      ref.invalidate(transitBoardingCodeProvider(bookingId)),
                  icon: const Icon(HugeIconsStroke.refresh, size: 18),
                  label: const Text('New code'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The pass opened earlier, for a station without a signal.
class _KeptPage extends ConsumerWidget {
  const _KeptPage({
    required this.bookingId,
    required this.pass,
    required this.colors,
    required this.waiting,
  });

  final String bookingId;
  final KeptPass pass;
  final AzamanColors colors;

  /// A new code is being asked for.
  final bool waiting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final works = pass.worksAt(ref.watch(rideMemoryNowProvider)());
    final until = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(pass.until.toLocal()));
    final azamanId = ref.watch(authProvider.select((a) => a.user?.azamanId));
    final quiet = TextStyle(
      color: colors.textSecondary,
      fontSize: 14,
      height: 1.4,
    );
    final big = TextStyle(
      color: colors.textPrimary,
      fontSize: 20,
      fontWeight: FontWeight.w800,
    );
    return AzTwoTonePage(
      title: 'Boarding pass',
      doodles: DoodlePage.marketplace,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                works
                    ? 'Show this to the driver or mate'
                    : 'Say these numbers to the driver or mate',
                textAlign: TextAlign.center,
                style: big.copyWith(fontSize: 18),
              ),
              const SizedBox(height: 6),
              Text(
                works
                    ? 'You opened this code before. It works until $until, '
                          'also without a signal.'
                    : 'A new code did not come, and yours ended at $until. '
                          'They find you by these.',
                key: const ValueKey('boarding-kept'),
                textAlign: TextAlign.center,
                style: quiet,
              ),
              if (works) ...[
                const SizedBox(height: 22),
                CheckInCode(payload: pass.qr),
              ],
              const SizedBox(height: 18),
              if (pass.route case final route?)
                Text(
                  [
                    route,
                    if (pass.leaves case final at?) dayAndClock(at.toLocal()),
                  ].join(', '),
                  textAlign: TextAlign.center,
                  style: quiet,
                ),
              if (pass.ref case final number?) ...[
                const SizedBox(height: 10),
                Text('Ticket', style: quiet),
                SelectableText(number, style: big),
              ],
              if (azamanId != null && azamanId.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('Your AZM-ID', style: quiet),
                SelectableText(azamanId, style: big),
              ],
              const SizedBox(height: 10),
              if (waiting)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: AzTurning(size: 22),
                )
              else
                TextButton.icon(
                  onPressed: () =>
                      ref.invalidate(transitBoardingCodeProvider(bookingId)),
                  icon: const Icon(HugeIconsStroke.refresh, size: 18),
                  label: const Text('New code'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
