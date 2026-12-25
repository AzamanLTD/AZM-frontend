// lib/marketplace/fuel/pump_note_page.dart
// The note a driver shows the attendant: which pump, which fuel, how much. It
// stays on the phone; nothing is sent and nothing is paid.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/router/top_route_observer.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/widgets/fuel_pump_journey.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

class PumpNotePage extends ConsumerWidget {
  const PumpNotePage({
    super.key,
    required this.businessId,
    required this.station,
    required this.title,
    this.isTesting = false,
    this.brand,
    this.design,
  });

  final String businessId;
  final BusinessLocation station;
  final String title;
  final bool isTesting;
  final Color? brand;

  /// The look being tried in the studio. Null reads the one in use.
  final StorePresentation? design;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    topRouteObserver.labelMarketRoute(ModalRoute.of(context), 'Fuel');
    final provider = storefrontExperienceProvider(businessId);
    final trying = design;
    Widget note(StorePresentation? look) => FuelPumpJourney(
      design: look,
      branches: [station],
      brand: brand ?? const Color(0xff103d33),
      retry: () => ref.invalidate(provider),
    );
    return Scaffold(
      appBar: AppBar(
        title: NameWithTestingTag(isTesting: isTesting, name: Text(title)),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: navBandClearance(context) + kNavBandGap,
          ),
          child:
              trying != null &&
                  StorePresentation.templates['FUEL']!.contains(trying.template)
              ? note(trying)
              : ref
                    .watch(provider)
                    .when(
                      data: (data) =>
                          note(StorePresentation.fromExperience(data, 'FUEL')),
                      loading: () => const LinearProgressIndicator(),
                      // Only the colours are missing: the note works without.
                      error: (_, _) => note(null),
                    ),
        ),
      ),
    );
  }
}
