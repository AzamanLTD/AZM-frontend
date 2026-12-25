// =============================================================================
// AZAMAN — BOOKING SUCCESS SHEET
// Phase 11.1.2 — booking confirmation celebration bottom sheet.
// Shows after a successful transit seat booking with route info, seat count,
// departure time, and total fare. Reusable for hotel bookings too.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'package:azaman/pay_outside/outside_payment_api.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/services/az_sound.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/held_until.dart';
import 'package:azaman/widgets/az_paid_drop.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:azaman/widgets/seal/az_seal.dart';
import 'package:hugeicons_pro/hugeicons.dart';

class BookingSuccessSheet extends ConsumerWidget {
  final String bookingRef;
  final int seatCount;
  final double totalFare;
  final String route;
  final DateTime departureTime;

  /// Optional Level-5 keepsake (boarding pass, key card) rendered between
  /// the success header and the detail rows.
  final Widget? keepsake;

  /// The booking exists but the operator has not confirmed it yet (the
  /// backend creates transit bookings PENDING). The sheet then says
  /// "reserved", not "confirmed", and celebrates quietly.
  final bool pending;

  /// What left the wallet (fare + fee) when the seats were paid in the
  /// booking request. Shown as "Paid"; without it the row is the fare.
  final double? paidTotalUsdc;

  /// What left the cedi wallet ("162.00"), for a trip priced in cedis.
  /// Takes the place of [paidTotalUsdc] when present.
  final String? paidTotalGhs;

  /// Seats reserved without paying in the app: the passenger pays the
  /// operator. The sheet then says so and shows [fareGhs] as what is owed.
  final bool payOperator;

  /// The cedi fare owed to the operator ("300.00"); "—" when unknown.
  final String? fareGhs;

  /// Until when the seats are kept if the operator has not confirmed them.
  final DateTime? heldUntil;

  /// The confirmed booking whose boarding pass can be shown right now. When
  /// it is set the main button opens the ticket's QR code, so the rider is one
  /// tap from the code after paying instead of three.
  final String? ticketBookingId;

  /// The reserved booking to pay the operator for. The main button then goes
  /// to their account details.
  final String? payBookingId;

  /// Wire for the panel weight's own scroll view (see [show]). Null keeps
  /// the whisper layout: content-sized, no scrolling.
  final ScrollController? scrollController;

  const BookingSuccessSheet({
    super.key,
    required this.bookingRef,
    required this.seatCount,
    required this.totalFare,
    required this.route,
    required this.departureTime,
    this.keepsake,
    this.scrollController,
    this.pending = false,
    this.paidTotalUsdc,
    this.paidTotalGhs,
    this.ticketBookingId,
    this.payOperator = false,
    this.fareGhs,
    this.heldUntil,
    this.payBookingId,
  });

  /// Convenience method to show the sheet.
  // NEW-B: Whisper weight. classify() says so — a celebration confirmation with
  // a fixed four-row receipt and two actions. It is not scrollable and it is
  // comfortably under the 45% ceiling, so it gets no detent and no handle: a
  // receipt the user must drag open is a receipt they never read.
  static Future<void> show(
    BuildContext context, {
    required String bookingRef,
    required int seatCount,
    required double totalFare,
    required String route,
    required DateTime departureTime,
    Widget? keepsake,
    bool pending = false,
    double? paidTotalUsdc,
    String? paidTotalGhs,
    String? ticketBookingId,
    bool payOperator = false,
    String? fareGhs,
    DateTime? heldUntil,
    String? payBookingId,
  }) {
    if (pending) {
      AzamanHaptics.success();
    } else {
      AzamanHaptics.celebration();
      AzSound.success();
    }
    if (keepsake == null && !pending) {
      // Receipt-only: a fixed four-row confirmation — a whisper, as before.
      // (The pending variant carries an extra explanatory line, so like the
      // keepsake variant it opens as a scrolling panel.)
      return AzamanSheet.showWhisper<void>(
        context,
        builder: (_) => BookingSuccessSheet(
          bookingRef: bookingRef,
          seatCount: seatCount,
          totalFare: totalFare,
          route: route,
          departureTime: departureTime,
          pending: pending,
          paidTotalUsdc: paidTotalUsdc,
          paidTotalGhs: paidTotalGhs,
          ticketBookingId: ticketBookingId,
        ),
      );
    }
    // With a keepsake the receipt is content-tall. The sheet grammar's own
    // rule: a whisper taller than its ceiling "has become a panel and
    // should say so" — so it opens as a panel and scrolls instead of
    // overflowing on a small phone.
    return AzamanSheet.showPanel<void>(
      context,
      builder: (sheetContext, scrollController) => BookingSuccessSheet(
        bookingRef: bookingRef,
        seatCount: seatCount,
        totalFare: totalFare,
        route: route,
        departureTime: departureTime,
        keepsake: keepsake,
        scrollController: scrollController,
        pending: pending,
        paidTotalUsdc: paidTotalUsdc,
        paidTotalGhs: paidTotalGhs,
        ticketBookingId: ticketBookingId,
        payOperator: payOperator,
        fareGhs: fareGhs,
        heldUntil: heldUntil,
        payBookingId: payBookingId,
      ),
    );
  }

  bool get _pays => payOperator && (payBookingId?.isNotEmpty ?? false);

  /// The paid figure exactly as the Paid row shows it; null when the sheet
  /// only knows a fare it did not charge (nothing to confirm).
  String? _sealFigure() {
    if (paidTotalGhs != null) return AzMoney.ghsExact(paidTotalGhs);
    if (paidTotalUsdc != null) return '\$${_exact(paidTotalUsdc!)} USDC';
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;

    // NEW-B: the weight owns surface, whisper radius and bottom safe-area, so
    // the old Container and SafeArea are deleted rather than ported. The
    // stagger is where the removed sheet-level fade-in used to live.
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
      child: AzStaggeredColumn(
        children: [
          // A confirmed booking lands with the paid drop; a pending one
          // keeps its quiet pop.
          if (!pending)
            AzPaidDrop(
              key: const ValueKey('booking-paid-drop'),
              // The server confirmed the booking: the Seal, carrying the
              // paid figure only while the money lock allows it.
              child: AzSeal(
                key: const ValueKey('booking-seal'),
                state: AzSealState.confirmed,
                accent: azSealAccent(
                  variant: ref.watch(themeProvider).cardVariant,
                ),
                amountText: azSealAmountText(
                  canViewMoney: ref.watch(moneyAccessProvider).canViewMoney,
                  formatted: _sealFigure(),
                ),
                size: 88,
              ),
            )
          else
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: (pending ? colors.accent : colors.success).withValues(
                  alpha: 0.12,
                ),
                shape: BoxShape.circle,
              ),
              child: Icon(
                pending
                    ? HugeIconsStroke.clock01
                    : HugeIconsSolid.checkmarkCircle02,
                color: pending ? colors.accent : colors.success,
                size: 40,
              ),
            ).animate().scale(
              delay: 100.ms,
              duration: 400.ms,
              curve: Curves.easeOutBack,
            ),

          const SizedBox(height: 20),
          Text(
            pending ? 'Seats reserved' : 'Booking confirmed',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Reference: $bookingRef',
            style: TextStyle(
              fontSize: 14,
              color: colors.textTertiary,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (pending) ...[
            const SizedBox(height: 10),
            Text(
              payOperator
                  ? 'Not paid yet. Pay the operator from your own MoMo or bank '
                        'and show them here. They confirm your seats.'
                  : 'The operator confirms your seats. No charge has been taken.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
            ),
            if (heldUntil != null) ...[
              const SizedBox(height: 6),
              Text(
                '${heldUntilText(context, heldUntil!)}. '
                'If the operator has not confirmed by then, the seats go back '
                'on sale.',
                key: const ValueKey('booking-held-until'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: colors.textPrimary),
              ),
            ],
          ],
          const SizedBox(height: 24),
          if (keepsake != null) ...[keepsake!, const SizedBox(height: 24)],

          // Detail rows
          _detailRow(colors, HugeIconsStroke.route01, 'Route', route),
          _detailRow(
            colors,
            HugeIconsStroke.seatSelector,
            'Seats',
            '$seatCount seat${seatCount == 1 ? '' : 's'}',
          ),
          _detailRow(
            colors,
            HugeIconsStroke.calendar03,
            'Departure',
            '${departureTime.toLocal().day}/${departureTime.toLocal().month} · '
                '${TimeOfDay.fromDateTime(departureTime.toLocal()).format(context)}',
          ),
          _detailRow(
            colors,
            HugeIconsStroke.money01,
            paidTotalGhs != null || paidTotalUsdc != null
                ? 'Paid from wallet'
                : payOperator
                ? 'Pay the operator'
                : 'Total',
            payOperator
                ? (AzMoney.ghsExact(fareGhs) ?? '—')
                : paidTotalGhs != null
                ? (AzMoney.ghsExact(paidTotalGhs) ?? '—')
                : paidTotalUsdc != null
                ? '\$${_exact(paidTotalUsdc!)} USDC'
                : '\$${totalFare.toStringAsFixed(2)} USDC',
          ),

          const SizedBox(height: 24),

          // Action buttons
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'Done',
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () {
                    AzamanHaptics.confirm();
                    Navigator.pop(context);
                    final ticket = ticketBookingId;
                    context.push(
                      _pays
                          ? AzRoutes.payOutside(
                              BillKind.seat.wire,
                              payBookingId!,
                            )
                          : ticket != null && ticket.isNotEmpty
                          ? '/marketplace/transit/boarding/$ticket'
                          : '/bookings?tab=trips',
                    );
                  },
                  child: Text(
                    _pays
                        ? 'Pay the operator'
                        : ticketBookingId != null && ticketBookingId!.isNotEmpty
                        ? 'Show my ticket'
                        : 'View My Trips',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    if (scrollController != null) {
      return SingleChildScrollView(controller: scrollController, child: body);
    }
    return body;
  }

  Widget _detailRow(
    AzamanColors colors,
    IconData icon,
    String label,
    String value,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colors.textTertiary),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: colors.textTertiary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Up to six decimals, at least two (what was actually charged).
String _exact(double v) {
  var s = v.toStringAsFixed(6).replaceFirst(RegExp(r'0+$'), '');
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  final dot = s.indexOf('.');
  if (dot < 0) return '$s.00';
  return s.length - dot - 1 == 1 ? '${s}0' : s;
}
