// =============================================================================
// AZAMAN — STORY VIEWER: PRODUCT TRAY
//
// Story → product continuity for a PUBLIC product shared to a PERSONAL story.
// The product reference travels as a canonical azaman.tech product link in the
// caption (StoryProductLink on StoryItem); the story is never attributed to the
// shop, so this tray is the only product affordance — an "open product" action,
// never a payment. The internal route is already validated against our verified
// domain (marketplaceLocation), so no arbitrary URL is ever opened here.
//
// Like the business tray, the viewer is an IMPERATIVE route on the root
// navigator, so the product page is pushed imperatively with the SAME screen
// the /business/:bizId?product= route builds (app_router.dart) — go_router's
// push would land it BELOW the opaque viewer and leave playback paused.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/azaman_haptics.dart';

class StoryProductTray extends StatelessWidget {
  const StoryProductTray({
    super.key,
    required this.route,
    required this.onPause,
    required this.onResume,
  });

  /// The internal product route, e.g. `/business/BIZ-x?product=y`. Already
  /// validated (StoryItem.productRoute via marketplaceLocation).
  final String route;

  /// The viewer pauses playback while the product page is above it.
  final VoidCallback onPause;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(route);
    final segments = uri?.pathSegments ?? const <String>[];
    final bizId = segments.length >= 2 && segments.first == 'business'
        ? segments[1]
        : null;
    final productId = uri?.queryParameters['product'];
    // Defensive: never render a dead tray if the route is malformed.
    if (bizId == null ||
        bizId.isEmpty ||
        productId == null ||
        productId.isEmpty) {
      return const SizedBox.shrink();
    }

    return SafeArea(
      top: false,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Semantics(
          button: true,
          label: 'Open product',
          child: Material(
            color: Colors.black.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(AzRadius.pill),
            child: InkWell(
              key: const Key('story-open-product'),
              borderRadius: BorderRadius.circular(AzRadius.pill),
              onTap: () {
                AzamanHaptics.selection();
                onPause();
                Navigator.of(context)
                    .push(
                      MaterialPageRoute(
                        builder: (_) => BusinessProfileScreen(
                          bizId: bizId,
                          initialProductId: productId,
                        ),
                      ),
                    )
                    .whenComplete(onResume);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AzSpace.md,
                  vertical: 15,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      HugeIconsStroke.shoppingBag01,
                      color: Colors.white,
                      size: 18,
                    ),
                    const SizedBox(width: AzSpace.sm),
                    Text(
                      'Open product',
                      style: AzText.label.copyWith(color: Colors.amberAccent),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
