// lib/marketplace/experiences/hotel/guest_booking_answers.dart
// =============================================================================
// WHAT A GUEST ANSWERS ON A BOOKING, the same on its card in Orders & bookings
// and on the stay's own page:
//
//   OtherDatesCard       the business offered other dates: yes or no
//   CancelBookingButton  cancelling, with what happens to the money said first
//
// Nothing says it happened before the server answered, and nothing can be sent
// twice.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/hotel_models.dart' show StayPrice;
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/stay_when.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/plain_error.dart';

/// What saying no to other dates leaves behind.
String keptWithoutOtherDates(ReservationSummary r) =>
    r.status.toUpperCase() == 'PENDING'
    ? 'Your own request still waits for ${r.businessName}.'
    : 'Your booking stays as it was.';

/// What cancelling now does with the money: what comes back from Azaman, what
/// the business keeps, or that the business holds it itself.
String cancelWords(ReservationSummary r, DateTime now) {
  final split = r.isPaidHeld ? r.cancellationSplit(now) : null;
  if (split == null) {
    final told = '${r.businessName} is told you are not coming.';
    final direct = StayPrice.of(ghs: r.directGhs)?.label;
    return direct == null
        ? '$told Azaman holds no money for this booking. If you already sent '
              'them some, ask them to give it back.'
        : '$told You paid them $direct directly, so ask them to give it back. '
              'Azaman does not hold it.';
  }
  final shareBps = r.cancellationShareBps(now);
  final back = split.back?.label;
  final backLine = back == null
      ? 'Nothing comes back to your wallet.'
      : 'You get $back back in your wallet.';
  if (shareBps > 0) {
    final kept = split.kept?.label;
    final pct = shareBps % 100 == 0
        ? '${shareBps ~/ 100}%'
        : '${(shareBps / 100).toStringAsFixed(2)}%';
    final why = r.start != null && !now.isBefore(r.start!)
        ? 'This is on the check-in day'
        : 'This is within ${r.lateCancelHours} hours of the check-in day';
    return '$why, so ${r.businessName} keeps $pct'
        '${kept == null ? '' : ' ($kept)'}. '
        '$backLine '
        'The Azaman fee is not refunded.';
  }
  return '$backLine The Azaman fee is not refunded.';
}

class CancelBookingButton extends ConsumerStatefulWidget {
  const CancelBookingButton({
    super.key,
    required this.booking,
    required this.now,
    required this.color,
  });

  final ReservationSummary booking;
  final DateTime now;
  final Color color;

  @override
  ConsumerState<CancelBookingButton> createState() =>
      _CancelBookingButtonState();
}

class _CancelBookingButtonState extends ConsumerState<CancelBookingButton> {
  bool _busy = false;

  Future<void> _cancel() async {
    if (_busy) return;
    final r = widget.booking;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(r.isStay ? 'Cancel this stay?' : 'Cancel this booking?'),
        content: Text(cancelWords(r, widget.now)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            key: ValueKey('reservation-cancel-confirm-${r.id}'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancel it'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || _busy) return;
    // A paid booking is money: the person proves it is them.
    if (r.isPaidHeld || r.directGhs != null) {
      final proved = await askIfItIsYou(
        context,
        title: 'Confirm it is you',
        reason: 'This cancels a booking you paid for.',
      );
      if (!proved || !mounted || _busy) return;
    }
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(marketplaceBookingServiceProvider).cancelReservation(r.id);
      final back =
          r.isPaidHeld && r.cancellationSplit(widget.now)?.back != null;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            back
                ? 'Cancelled. The money is back in your wallet.'
                : 'Cancelled.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            plainError(e, fallback: 'Could not cancel. Try again.'),
          ),
        ),
      );
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ref.invalidate(myReservationsProvider);
  }

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: widget.color,
      padding: EdgeInsets.zero,
      minimumSize: const Size(48, 48),
    ),
    onPressed: _busy ? null : _cancel,
    child: Text(
      _busy
          ? 'Cancelling…'
          : widget.booking.isStay
          ? 'Cancel stay'
          : 'Cancel booking',
    ),
  );
}

/// The dates the business offered instead, with everything needed to decide.
/// Nothing when it offered none.
class OtherDatesCard extends ConsumerStatefulWidget {
  const OtherDatesCard({
    super.key,
    required this.booking,
    required this.colors,
    required this.fill,
    this.now,
  });

  final ReservationSummary booking;
  final AzamanColors colors;
  final Color fill;
  final DateTime? now;

  @override
  ConsumerState<OtherDatesCard> createState() => _OtherDatesCardState();
}

class _OtherDatesCardState extends ConsumerState<OtherDatesCard> {
  /// The answer on its way: true yes, false no.
  bool? _sending;
  String? _problem;

  /// The server took the answer; the booking is being read again.
  bool _answered = false;

  Future<void> _answer(bool yes, OtherDates offer) async {
    if (_sending != null) return;
    setState(() {
      _sending = yes;
      _problem = null;
    });
    final r = widget.booking;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(marketplaceBookingServiceProvider)
          .answerOtherDates(r.id, accept: yes);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            yes ? 'Booked: ${offer.when.words}.' : keptWithoutOtherDates(r),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = null;
        _problem = plainError(e);
      });
      return;
    }
    if (!mounted) return;
    setState(() => _answered = true);
    ref.invalidate(myReservationsProvider);
  }

  @override
  void didUpdateWidget(OtherDatesCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.booking, widget.booking)) {
      _sending = null;
      _answered = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.booking;
    final offer = r.otherDates;
    if (offer == null || _answered) return const SizedBox.shrink();
    final c = widget.colors;
    final quiet = AzText.bodyS.copyWith(color: c.textSecondary);
    final by = answerWords(offer.answerBy, now: widget.now);
    return Container(
      key: ValueKey('other-dates-${r.id}'),
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(
        color: widget.fill,
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(32),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            offer.when.isRoom
                ? '${r.businessName} offers you other dates'
                : '${r.businessName} offers you another time',
            style: AzText.bodyS.copyWith(
              color: c.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            offer.when.words,
            style: AzText.title.copyWith(
              color: c.textPrimary,
              fontWeight: FontWeight.w800,
              fontFeatures: AzText.tabular,
            ),
          ),
          if (offer.priceWords != null)
            Text(
              '${offer.priceWords} in all',
              style: AzText.body.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w600,
                fontFeatures: AzText.tabular,
              ),
            ),
          if (offer.message != null) ...[
            const SizedBox(height: 6),
            Text('“${offer.message}”', style: quiet),
          ],
          const SizedBox(height: 6),
          Text(
            [
              ?by,
              'If you say no: ${_lower(keptWithoutOtherDates(r))}',
            ].join('. '),
            style: quiet,
          ),
          if (_problem != null) ...[
            const SizedBox(height: 8),
            Text(
              _problem!,
              key: ValueKey('other-dates-problem-${r.id}'),
              style: AzText.bodyS.copyWith(color: c.danger),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(
                key: ValueKey('other-dates-yes-${r.id}'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _sending == null ? () => _answer(true, offer) : null,
                child: Text(
                  _sending == true
                      ? 'Booking…'
                      : offer.when.isRoom
                      ? 'Take these dates'
                      : 'Take this time',
                ),
              ),
              TextButton(
                key: ValueKey('other-dates-no-${r.id}'),
                style: TextButton.styleFrom(
                  foregroundColor: c.textPrimary,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: _sending == null
                    ? () => _answer(false, offer)
                    : null,
                child: Text(_sending == false ? 'Sending…' : 'No, thank you'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _lower(String s) => '${s[0].toLowerCase()}${s.substring(1)}';
