// lib/business_fuel/fuel_board_screen.dart
// =============================================================================
// FUEL AND PRICES: all the stations of one business, the one nobody spoke
// about longest on top.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_fuel/fuel_board_body.dart';
import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/config.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/work/fuel/fuel_requests.dart';

class FuelBoardScreen extends ConsumerWidget {
  const FuelBoardScreen({
    super.key,
    required this.businessId,
    this.clock = DateTime.now,
  });

  final String businessId;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canReceive =
        !AppConfig.demoMode &&
        businessId.isNotEmpty &&
        ref
                .watch(visibleFuelBoardProvider(businessId))
                .valueOrNull
                ?.stops
                .isNotEmpty ==
            true;
    return SettingsPage(
      title: 'Fuel and prices',
      onRefresh: () async {
        if (canReceive) ref.invalidate(fuelRequestsProvider(businessId));
        ref.invalidate(fuelBoardProvider(businessId));
        try {
          await ref.read(fuelBoardProvider(businessId).future);
        } catch (_) {
          // The page says it.
        }
      },
      lower: (context, tone, look) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canReceive)
            FuelRequests.forBoard(
              key: ValueKey('business-fuel-requests-$businessId'),
              businessId: businessId,
              clock: clock,
            ),
          FuelBoardBody(businessId: businessId, tone: tone, clock: clock),
        ],
      ),
    );
  }
}
