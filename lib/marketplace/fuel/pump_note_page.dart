// Station requests go to the attendant. Studio examples never send a request.
import 'driver_fuel_page.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/storefront/models/store_presentation.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/widgets/fuel_pump_journey.dart';
import 'package:azaman/theme/nav_band_clearance.dart';
import 'package:azaman/widgets/marketplace/testing_tag.dart';

class PumpNotePage extends ConsumerWidget {
  const PumpNotePage({
    super.key,
    required this.businessId,
    this.bizId,
    required this.station,
    required this.title,
    this.isTesting = false,
    this.brand,
    this.design,
    this.asPreview = false,
  });

  final String businessId;
  final String? bizId;
  final BusinessLocation station;
  final String title;
  final bool asPreview;
  final bool isTesting;
  final Color? brand;

  /// The look being tried in the studio. Null reads the one in use.
  final StorePresentation? design;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!asPreview) {
      return DriverFuelPage(
        businessId: businessId,
        bizId: bizId,
        station: station,
        title: title,
        isTesting: isTesting,
      );
    }
    final provider = storefrontExperienceProvider(businessId);
    final trying = design;
    Widget note(StorePresentation? look) => FuelPumpJourney(
      design: look,
      previewStation: asPreview,
      branches: [station],
      brand: brand ?? const Color(0xff103d33),
      retry: () => ref.invalidate(provider),
    );
    return Scaffold(
      appBar: AppBar(
        title: NameWithTestingTag(
          isTesting: isTesting,
          name: Text(
            asPreview && title.trim() == station.label.trim()
                ? (trying?.template == 'pump_ticket'
                      ? 'Pump ticket'
                      : 'Pump board')
                : title,
          ),
        ),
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
