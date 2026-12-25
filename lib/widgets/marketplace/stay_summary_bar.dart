// =============================================================================
// STAY SUMMARY BAR — the hotel vertical's persistent slot (TASK-015)
//
// The blueprint sets persistentTray: false for hotels — there is no cart. The
// persistent bottom slot instead carries the stay arithmetic: selected room,
// the stay total (tabular money figures), and the Reserve CTA. "Same slot,
// different semantics."
//
// The total is the server's quote for the room and dates when the caller has
// one (per-night pricing: weekend rates and overrides), never nights x base
// rate passed off as exact. The CTA requests the stay: the hotel confirms it
// and it is paid at the hotel ([note]).
//
// Money is cedis first (the hotel's own rate), USDC only for a room with no
// cedi rate, and an unknown price says so; never 0. The total changes with a
// short cross-fade (none under reduced motion), finite and test-safe.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/widgets/az_loading.dart';

class StaySummaryBar extends StatelessWidget {
  final HotelRoom? room;
  final DateTime? checkIn;
  final DateTime? checkOut;
  final int nights;
  final bool isBooking;
  final VoidCallback onReserve;
  final AzamanColors colors;

  /// The server's exact total for the room and dates (stay quote): cedis
  /// first, else USDC. Null: no quote yet (the room's nightly rate is shown).
  final StayPrice? quotedTotal;

  /// The quote is loading: no total shown, the CTA waits.
  final bool pricing;

  /// The room cannot be booked for these dates (quote said so).
  final String? unavailableReason;

  final VoidCallback? onChooseDates, onChooseRoom;
  final String ctaLabel;
  final bool cediOnly;

  /// A room for the day: [checkIn] is the day, and there are no nights.
  final bool forDay;

  /// One line under the total, e.g. where the stay is paid.
  final String? note;

  const StaySummaryBar({
    super.key,
    required this.room,
    required this.checkIn,
    required this.checkOut,
    required this.nights,
    required this.isBooking,
    required this.onReserve,
    required this.colors,
    this.onChooseDates,
    this.onChooseRoom,
    this.quotedTotal,
    this.pricing = false,
    this.unavailableReason,
    this.ctaLabel = 'Request stay',
    this.cediOnly = false,
    this.forDay = false,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final dated = forDay
        ? checkIn != null
        : checkIn != null && checkOut != null && nights > 0;
    final needsDates = (forDay ? !dated : nights <= 0) && onChooseDates != null;
    final needsRoom =
        !needsDates &&
        onChooseRoom != null &&
        (room == null || !room!.isBookable || unavailableReason != null);
    final next = needsDates
        ? onChooseDates
        : needsRoom
        ? onChooseRoom
        : null;
    final canBook =
        room != null &&
        room!.isBookable &&
        dated &&
        !isBooking &&
        !pricing &&
        unavailableReason == null;
    // The quote's total, else the room's nightly rate as a rate (never
    // nights x rate passed off as a total), else "No price set". Never 0.
    final nightly = room?.nightly;
    final length = forDay
        ? 'for the day'
        : '$nights night${nights == 1 ? '' : 's'}';
    final totalText =
        (forDay ? !dated : nights == 0) ||
            room == null ||
            (cediOnly && (quotedTotal ?? nightly)?.isCedi != true)
        ? '—'
        : pricing
        ? 'Pricing…'
        : quotedTotal != null
        ? '${quotedTotal!.label} · $length'
        : nightly != null
        ? '${nightly.label} ${room!.per}'
        : 'No price set';

    // SafeArea so the bar rides above the floating nav band (the pushed
    // page publishes the band in its bottom padding).
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(
          AzSpace.lg,
          AzSpace.sm,
          AzSpace.lg,
          AzSpace.lg,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AzSpace.lg,
          vertical: AzSpace.md,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: AzRadius.brXxl,
          border: Border.all(color: colors.divider.withValues(alpha: 0.6)),
        ),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      needsDates
                          ? (forDay
                                ? 'The day you come'
                                : 'Check-in and check-out')
                          : room == null
                          ? (needsRoom ? length : 'Choose a room and dates')
                          : '${room!.displayType} · Room ${room!.roomNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.bodyS.copyWith(color: colors.textSecondary),
                    ),
                    const SizedBox(height: AzSpace.xxs),
                    Semantics(
                      liveRegion: true,
                      label: 'Stay total $totalText',
                      child: AnimatedSwitcher(
                        duration: AzMotion.of(context).travel
                            ? MotionTokens.control
                            : Duration.zero,
                        // One line: a long total shrinks rather than wraps.
                        child: FittedBox(
                          key: ValueKey(totalText),
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            totalText,
                            key: const ValueKey('stay-summary-total'),
                            style: AzText.title.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (unavailableReason != null ||
                        (next == null && note != null)) ...[
                      const SizedBox(height: 2),
                      Text(
                        unavailableReason ?? note!,
                        key: const ValueKey('stay-summary-note'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.caption.copyWith(
                          color: unavailableReason != null
                              ? colors.warning
                              : colors.textTertiary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AzSpace.md),
              Container(
                height: 48,
                constraints: BoxConstraints(maxWidth: box.maxWidth * .66),
                child: FilledButton(
                  onPressed: isBooking || pricing
                      ? null
                      : next ??
                            (canBook
                                ? () {
                                    AzamanHaptics.confirm();
                                    onReserve();
                                  }
                                : null),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.accent,
                    foregroundColor: colors.accent.computeLuminance() > .18
                        ? Colors.black
                        : Colors.white,
                    disabledBackgroundColor: colors.softSurface,
                    disabledForegroundColor: colors.textTertiary,
                    shape: const RoundedRectangleBorder(
                      borderRadius: AzRadius.brMd,
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
                  ),
                  child: isBooking
                      ? const AzTurning(size: 18, color: Colors.white)
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            needsDates
                                ? (forDay ? 'Choose a day' : 'Choose dates')
                                : needsRoom
                                ? 'Find a room'
                                : ctaLabel,
                            style: AzText.button,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
