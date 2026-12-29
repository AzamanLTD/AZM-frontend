// lib/business_ride/passengers_screen.dart
// THE PASSENGERS OF A TRIP, on any day: who is on board, who still pays, and
// the counter tickets, which can be shown again. Letting people on is on the
// crew's boarding page, which works without a signal; this opens it on the
// day itself.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_ride/counter_screen.dart';
import 'package:azaman/business_ride/journey_act.dart';
import 'package:azaman/business_ride/trip_bits.dart';
import 'package:azaman/business_ride/trip_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/widgets/nav_transitions.dart';

class PassengersScreen extends ConsumerStatefulWidget {
  const PassengersScreen({
    super.key,
    required this.businessId,
    required this.trip,
  });

  final String businessId;
  final Trip trip;

  @override
  ConsumerState<PassengersScreen> createState() => _PassengersScreenState();
}

class _PassengersScreenState extends ConsumerState<PassengersScreen> {
  (String, String) get _key => (widget.businessId, widget.trip.id);

  Future<void> _again() async {
    if (!stillMayRide(ref, widget.businessId, seeRiders)) return;
    ref.invalidate(ridersProvider(_key));
    try {
      await ref.read(ridersProvider(_key).future);
    } catch (_) {
      // The page says it.
    }
  }

  static String _about(Rider r) => [
    'Seat${r.seats.length == 1 ? '' : 's'} '
        '${r.seats.isEmpty ? '—' : r.seats.join(', ')}',
    if (r.fromCounter) 'ticket from the counter',
    if (r.paid == false) 'not paid yet',
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    if (!mayRide(ref, widget.businessId, seeRiders)) {
      return SettingsPage(
        title: 'Passengers',
        lower: (_, _, look) => SettingsNote(
          'You need permission to see the passenger list.',
          look: look,
        ),
      );
    }
    final trip = widget.trip;
    final read = ref.watch(ridersProvider(_key));
    final now = ref.watch(rideNowProvider)();
    final sells = mayRide(ref, widget.businessId, sellSeats);
    final boards =
        !trip.over &&
        trip.leaves != null &&
        dayOf(trip.leaves!) == dayOf(now) &&
        mayRide(ref, widget.businessId, runBoarding);
    return SettingsPage(
      title: 'Passengers',
      onRefresh: _again,
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 16),
          if (boards) ...[
            SettingsButton(
              key: const ValueKey('riders-board'),
              look: look,
              solid: true,
              icon: HugeIconsStroke.qrCode,
              label: 'Let people on',
              onTap: () async {
                if (!stillMayRide(ref, widget.businessId, seeRiders) ||
                    !stillMayRide(ref, widget.businessId, runBoarding)) {
                  return;
                }
                await openBoarding(context, widget.businessId, trip.id);
                if (mounted) await _again();
              },
            ),
            rideGap,
          ],
          ...readRows(
            read,
            tone: tone,
            again: _again,
            rows: (all) {
              if (all.isEmpty) {
                return [
                  SettingsNote(
                    'Nobody has a ticket yet. Everybody who books in the app '
                    'or buys at the counter shows here.',
                    look: look,
                  ),
                ];
              }
              final riders = [...all]
                ..sort((a, b) {
                  if (a.boarded != b.boarded) return a.boarded ? 1 : -1;
                  return (a.name ?? '').compareTo(b.name ?? '');
                });
              final seats = riders.fold(0, (n, r) => n + r.seats.length);
              final on = riders
                  .where((r) => r.boarded)
                  .fold(0, (n, r) => n + r.seats.length);
              return [
                SettingsGroupTitle('$on of $seats on board', look: look),
                SettingsCard(
                  tone: tone,
                  children: [
                    for (final r in riders)
                      SettingsRow(
                        key: ValueKey('rider-${r.id}'),
                        look: look,
                        icon: r.boarded
                            ? HugeIconsStroke.checkmarkCircle02
                            : HugeIconsStroke.user,
                        title: r.name ?? 'No name',
                        subtitle: _about(r),
                        value: r.boarded
                            ? 'On board'
                            : r.missed
                            ? 'Not there'
                            : null,
                        onTap: r.fromCounter && sells
                            ? () => pushWithHorizontalTransition<void>(
                                context,
                                TicketAgainPage(
                                  businessId: widget.businessId,
                                  bookingId: r.id,
                                  leaves: trip.leaves,
                                ),
                              )
                            : null,
                      ),
                  ],
                ),
              ];
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
