// =============================================================================
// RIDE: THE NEXT DEPARTURE WITH SEATS
//
// The answer to one explicit request from the town picker: the soonest
// departure with seats between two towns, over the days the server lets the
// app look ahead. It shows on the lower area, above the chosen day.
//
// It only informs. "View trip" opens the read-only departure page, which reads
// the trip again; "Operator contact" opens the operator's public page. Dates
// and times are Ghana's, wherever the phone is.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/experiences/transit/ride_board.dart';
import 'package:azaman/marketplace/experiences/transit/ride_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/ride_service.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/widgets/az_message.dart';

/// The next departure with seats for a route. A new route is a new question,
/// so an answer to an earlier one can never show under it.
final rideNextProvider = FutureProvider.autoDispose.family<RideNext, RideQuery>(
  (ref, query) => ref.watch(rideServiceProvider).nextDeparture(query),
);

class RideNextPanel extends ConsumerStatefulWidget {
  final RideQuery query;
  final AzamanColors colors;
  final void Function(RideDeparture departure) onView;
  final VoidCallback onClose;

  const RideNextPanel({
    super.key,
    required this.query,
    required this.colors,
    required this.onView,
    required this.onClose,
  });

  @override
  ConsumerState<RideNextPanel> createState() => _RideNextPanelState();
}

class _RideNextPanelState extends ConsumerState<RideNextPanel> {
  bool _findingContact = false;

  /// The board knows the operator by its internal id; its public page opens by
  /// its public code. Public search gives the code, and only an exact id match
  /// is accepted, never a similar name.
  Future<void> _openContact(RideDeparture d) async {
    setState(() => _findingContact = true);
    String? code;
    var failed = false;
    try {
      final page = await ref
          .read(businessServiceProvider)
          .searchBusinesses(q: d.operatorName, limit: 50);
      code = page.businesses
          .where((b) => b.id == d.businessProfileId && b.bizId.isNotEmpty)
          .firstOrNull
          ?.bizId;
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() => _findingContact = false);
    final current = ref.read(rideNextProvider(widget.query)).valueOrNull;
    if (current?.departure?.id != d.id) return;
    if (code != null) {
      context.push(AzRoutes.businessProfile(code));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      azMessage(
        failed
            ? 'Could not open the operator. Try again.'
            : 'This operator has no public contact page.',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final query = widget.query;
    final route = '${query.from} to ${query.to}';
    final strong = TextStyle(
      color: colors.textPrimary,
      fontSize: AzText.sizeTitle,
      fontWeight: FontWeight.w800,
    );
    final soft = TextStyle(
      color: MediaQuery.highContrastOf(context)
          ? colors.textPrimary
          : colors.textSecondary,
      fontSize: AzText.sizeBody,
    );
    final buttonStyle = OutlinedButton.styleFrom(
      foregroundColor: colors.textPrimary,
      minimumSize: const Size(48, 48),
    );

    List<Widget> found(RideDeparture d) {
      final fare = rideFareText(d.fromGhs);
      final canView = d.notBookableReason != 'NO_SEAT_MAP';
      return [
        Text(rideGhanaTimeText(d.departureAt), style: strong),
        const SizedBox(height: 4),
        Text('${d.origin} to ${d.destination}', style: soft),
        Text(
          '${d.operatorName ?? 'Operator —'} · ${d.vehicleLabel}',
          style: soft,
        ),
        Text(
          '${d.seats.left} seat${d.seats.left == 1 ? '' : 's'} left · '
          '${fare == null ? 'Fare —' : 'from $fare'}',
          style: soft,
        ),
        if (d.isDelayed)
          Text(
            d.delayReason == null || d.delayReason!.isEmpty
                ? 'Delayed'
                : 'Delayed · ${d.delayReason}',
            style: soft,
          ),
        if (!canView) Text('The seat map is not available yet.', style: soft),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (canView)
              OutlinedButton(
                key: const Key('ride-next-view'),
                style: buttonStyle,
                onPressed: () => widget.onView(d),
                child: const Text('View trip'),
              ),
            if (d.operatorName?.trim().isNotEmpty == true)
              OutlinedButton(
                key: const Key('ride-next-contact'),
                style: buttonStyle,
                onPressed: _findingContact ? null : () => _openContact(d),
                child: const Text('Operator contact'),
              ),
          ],
        ),
      ];
    }

    final body = ref
        .watch(rideNextProvider(query))
        .when<List<Widget>>(
          // A refresh never leaves the earlier answer standing as current.
          skipLoadingOnRefresh: false,
          loading: () => [
            Text('Checking the coming days for $route', style: soft),
            const SizedBox(height: 10),
            LinearProgressIndicator(color: colors.textPrimary),
          ],
          error: (e, _) => [
            Text(
              e is RideNextChanged
                  ? 'Departures changed while we were checking.'
                  : 'We could not check the coming days.',
              style: strong,
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              key: const Key('ride-next-retry'),
              style: buttonStyle,
              onPressed: () => ref.invalidate(rideNextProvider(query)),
              child: const Text('Try again'),
            ),
          ],
          data: (next) {
            final d = next.departure;
            if (d != null) return found(d);
            return [
              Text(
                'No departures with seats from $route'
                '${query.businessProfileId == null ? '' : ' with this operator'}'
                ' up to ${rideDayLabel(next.searchedTo)}.',
                style: strong,
              ),
            ];
          },
        );

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('ride-next'),
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 18),
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 14),
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: colors.divider, width: 0.8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Next departure with seats', style: soft)),
                IconButton(
                  key: const Key('ride-next-close'),
                  tooltip: 'Close',
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  onPressed: widget.onClose,
                  icon: Icon(
                    HugeIconsStroke.cancel01,
                    size: 18,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: body,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
