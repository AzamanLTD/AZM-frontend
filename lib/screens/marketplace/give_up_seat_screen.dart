// lib/screens/marketplace/give_up_seat_screen.dart
// =============================================================================
// A PASSENGER GIVES UP THEIR SEATS. What happens with the money is said before
// the tap, and what the server did after it. All seats of one ticket go back
// together. Whoever paid the operator directly settles it with them: Azaman
// never had that money.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/business_kit/step_kit.dart';
import 'package:azaman/business_ride/trip_bits.dart' show AskPage;
import 'package:azaman/business_ride/trip_data.dart' show dayAndClock;
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/widgets/marketplace/transit/ask_operator.dart';

class GiveUpSeatScreen extends ConsumerStatefulWidget {
  const GiveUpSeatScreen({super.key, required this.trip});

  final TransitBookingSummary trip;

  @override
  ConsumerState<GiveUpSeatScreen> createState() => _GiveUpSeatScreenState();
}

class _GiveUpSeatScreenState extends ConsumerState<GiveUpSeatScreen> {
  bool _busy = false;
  String? _error;
  GivenUpSeats? _done;

  TransitBookingSummary get _trip => widget.trip;
  bool get _paid => !(_trip.payment == 'UNPAID');

  ({String title, String? under}) get _money {
    final amount = AzMoney.ghsExact(_trip.amountGhs);
    return switch (_trip.payment) {
      'PAID_DIRECT' => (
        title: 'You paid the operator ${amount ?? 'your fare'}',
        under: 'Azaman holds none of this money. Ask the operator about it.',
      ),
      'UNPAID' => (
        title: 'You have not paid',
        under: 'No money has to come back.',
      ),
      'HELD' => (title: 'Your fare comes back to you', under: amount),
      _ => (title: 'Ask the operator about your money', under: null),
    };
  }

  Future<void> _giveUp() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    if (_paid) {
      final proved = await askIfItIsYou(
        context,
        title: 'Confirm it is you',
        reason: 'This gives up a seat that is paid.',
      );
      if (!mounted) return;
      if (!proved) {
        setState(() => _busy = false);
        return;
      }
    }
    try {
      final done = await ref
          .read(marketplaceBookingServiceProvider)
          .giveUpSeats(_trip.id);
      ref.invalidate(myTransitBookingsProvider);
      if (!mounted) return;
      AzamanHaptics.confirm();
      setState(() {
        _busy = false;
        _done = done;
      });
    } catch (e) {
      if (!mounted) return;
      AzamanHaptics.warn();
      setState(() {
        _busy = false;
        _error = e is MarketplaceBookingException ? e.message : plainError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _done;
    final asks = canAskOperator(
      businessId: _trip.businessProfileId,
      tripId: _trip.tripId,
      operatorName: _trip.operatorName,
    );
    return AskPage(
      title: '${_trip.origin} to ${_trip.destination}',
      step: done == null ? 0 : 1,
      busy: _busy,
      children: (tone, look) => [
        if (done == null) ...[
          StepQuestion(
            'Give up your seat?',
            look: look,
            under:
                '${dayAndClock(_trip.departureAt?.toLocal())}, '
                '${_trip.operatorName ?? 'the operator'}. Somebody else can '
                'book it then.',
            error: _error,
            errorKey: const ValueKey('give-up-error'),
          ),
          SettingsCard(
            tone: tone,
            children: [
              SettingsRow(
                key: const ValueKey('give-up-money'),
                look: look,
                icon: HugeIconsStroke.money01,
                title: _money.title,
                subtitle: _money.under,
              ),
            ],
          ),
          SettingsNote(
            'Every seat on this ticket goes back. To keep some of them, ask '
            'the operator first.',
            look: look,
          ),
          StepButtons(
            nextKey: const ValueKey('give-up-yes'),
            look: look,
            label: 'Give it up',
            busy: _busy,
            onNext: _giveUp,
          ),
        ] else ...[
          StepQuestion(
            'You gave ${done.seats.length > 1 ? 'the seats' : 'the seat'} up',
            key: const ValueKey('give-up-done'),
            look: look,
            under: done.paidDirectly
                ? '${_trip.operatorName ?? 'The operator'} was told that you '
                      'had paid '
                      '${AzMoney.ghsExact(done.paidGhs) ?? 'them'}. Ask them '
                      'about it.'
                : done.refundGhs != null
                ? '${AzMoney.ghsExact(done.refundGhs) ?? 'Your fare'} came '
                      'back to you.'
                : 'There is nothing more to do.',
          ),
          StepButtons(
            nextKey: const ValueKey('give-up-close'),
            look: look,
            label: 'Done',
            onNext: () => Navigator.of(context).pop(true),
          ),
        ],
        if (asks)
          SettingsButton(
            key: const ValueKey('give-up-ask'),
            look: look,
            label: 'Ask the operator',
            onTap: _busy
                ? null
                : () => askOperator(
                    context,
                    businessId: _trip.businessProfileId!,
                    tripId: _trip.tripId!,
                    operatorName: _trip.operatorName!,
                    origin: _trip.origin,
                    destination: _trip.destination,
                    departureAt: _trip.departureAt,
                  ),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}
