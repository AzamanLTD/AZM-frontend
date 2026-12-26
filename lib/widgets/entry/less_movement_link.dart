import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/movement_choice.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_tier.dart';

/// "Less movement" on the first pages. Only for somebody whose phone asks for
/// less: the opening moves anyway (`az_opening.dart`), so the way to stop it
/// must be in sight. After a tap it offers the movement back.
class LessMovementLink extends ConsumerWidget {
  const LessMovementLink({super.key, required this.color});

  final Color color;

  /// Whether this phone asks for less movement.
  static bool get isNeeded {
    final phone = WidgetsBinding.instance.accessibilityFeatures;
    return phone.disableAnimations || phone.reduceMotion;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!isNeeded) return const SizedBox.shrink();
    final still = azTierOf(context, ref) == AzTier.still;
    return TextButton(
      key: const ValueKey('less-movement'),
      onPressed: () =>
          setMovement(ref, still ? AzTierOverride.full : AzTierOverride.still),
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.standard,
        foregroundColor: color,
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        textStyle: AzText.button.copyWith(
          fontFamily: AzText.uiFamily,
          fontSize: 13,
        ),
      ),
      child: Text(still ? 'Show movement' : 'Less movement'),
    );
  }
}
