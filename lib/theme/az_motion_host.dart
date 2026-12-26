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
  bool get disableAnimations => AzSensory.reducesMotion(
    AzSensory.phoneAsks(
      removeAnimations: super.disableAnimations,
      reduceMotion: accessibilityFeatures.reduceMotion,
    ),
  );
}

/// Tells everything below it whether to hold still.
class AzMotionHost extends ConsumerStatefulWidget {
  const AzMotionHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AzMotionHost> createState() => _AzMotionHostState();
}

class _AzMotionHostState extends ConsumerState<AzMotionHost>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AzSensory.opening.addListener(_again);
  }

  @override
  void dispose() {
    AzSensory.opening.removeListener(_again);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _again() => setState(() {});

  /// An iPhone's Reduce Motion is not part of MediaQuery, so it is listened
  /// for here.
  @override
  void didChangeAccessibilityFeatures() => _again();

  @override
  Widget build(BuildContext context) {
    final sensory = ref.watch(sensoryProvider);
    // Watched so that choosing (or leaving) Still is seen at once.
    ref.watch(azTierControllerProvider.select((s) => s.override));
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: AzSensory.reducesMotion(
          AzSensory.phoneAsks(
            removeAnimations: media.disableAnimations,
            reduceMotion:
                WidgetsBinding.instance.accessibilityFeatures.reduceMotion,
          ),
        ),
      ),
      child: AzMotionScope(notifier: sensory, child: widget.child),
    );
  }
}
