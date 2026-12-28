import 'package:azaman/router/back_aware_route.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The same basket and guarded checkout as the cart route. Keep the store
/// underneath so the customer can pull the basket down to resume browsing.
Future<void> openStoreBag(BuildContext context, {bool external = true}) async {
  if (ModalRoute.isCurrentOf(context) == false) return;
  final tier = azReducedMotion(context)
      ? AzTier.still
      : ProviderScope.containerOf(
          context,
          listen: false,
        ).read(azBaseTierProvider);
  await Navigator.of(context).push<void>(_StoreBagRoute(external, tier));
}

class _StoreBagRoute extends AzPageRoute<void> {
  @override
  bool get opaque => false;

  _StoreBagRoute(bool external, AzTier tier)
    : super(
        transitionDuration: switch (tier) {
          AzTier.full => const Duration(milliseconds: 310),
          AzTier.lite => const Duration(milliseconds: 145),
          AzTier.still => Duration.zero,
        },
        reverseTransitionDuration: switch (tier) {
          AzTier.full => const Duration(milliseconds: 235),
          AzTier.lite => const Duration(milliseconds: 120),
          AzTier.still => Duration.zero,
        },
        pageBuilder: (_, __, ___) => external
            ? const CartScreen.external(fromFloatingBag: true)
            : const CartScreen(fromFloatingBag: true),
        transitionsBuilder: (_, animation, __, child) => switch (tier) {
          AzTier.full => SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(animation),
            child: child,
          ),
          AzTier.lite => FadeTransition(opacity: animation, child: child),
          AzTier.still => child,
        },
      );
}
