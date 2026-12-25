// =============================================================================
// AZAMAN — ONE MOTION SETTING FOR THE WHOLE APP
//
// The app has its own "Reduce motion" choice and its own Still look, beside
// the phone's setting. Flutter itself knows only the phone's: page changes,
// sheets, switches and every short animation read it from the binding, and
// widgets read it from MediaQuery. Both are answered here, so choosing less
// motion in the app does the same as choosing it on the phone.
//
//   * [AzMotionHost] puts the resolved answer into MediaQuery.
//   * [AzWidgetsBinding] gives it to Flutter's own animations, which then
//     finish at once (Flutter runs them at a twentieth of their length).
//
// An animation that measures time instead of decorating (a story's progress,
// a countdown) must be created with `AnimationBehavior.preserve`.
// =============================================================================

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_tier.dart';

/// The app's binding: Flutter's own, with the app's motion choice added.
class AzWidgetsBinding extends WidgetsFlutterBinding {
  static WidgetsBinding? _started;

  /// Starts the binding once. A test or a tool that already started another
  /// one keeps it.
  static WidgetsBinding ensureInitialized() {
    final started = _started;
    if (started != null) return started;
    try {
      return _started = WidgetsBinding.instance;
    } catch (_) {
      return _started = AzWidgetsBinding();
    }
  }

  @override
  bool get disableAnimations =>
      AzSensory.reducesMotion(super.disableAnimations);
}

/// Tells everything below it whether to hold still.
class AzMotionHost extends ConsumerWidget {
  const AzMotionHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sensory = ref.watch(sensoryProvider);
    // Watched so that choosing (or leaving) Still is seen at once.
    ref.watch(azTierControllerProvider.select((s) => s.override));
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: AzSensory.reducesMotion(media.disableAnimations),
      ),
      child: AzMotionScope(notifier: sensory, child: child),
    );
  }
}
