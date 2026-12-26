// lib/business_fuel/fuel_board_screen.dart
// =============================================================================
// FUEL AND PRICES: all the stations of one business, the one nobody spoke
// about longest on top.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/business_fuel/fuel_board_body.dart';
import 'package:azaman/business_fuel/fuel_board_data.dart';
import 'package:azaman/screens/settings/settings_kit.dart';

class FuelBoardScreen extends ConsumerWidget {
  const FuelBoardScreen({
    super.key,
    required this.businessId,
    this.clock = DateTime.now,
  });

  final String businessId;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsPage(
    title: 'Fuel and prices',
    onRefresh: () async {
      ref.invalidate(fuelBoardProvider(businessId));
      try {
        await ref.read(fuelBoardProvider(businessId).future);
      } catch (_) {
        // The page says it.
      }
    },
    lower: (context, tone, look) =>
        FuelBoardBody(businessId: businessId, tone: tone, clock: clock),
  );
}
