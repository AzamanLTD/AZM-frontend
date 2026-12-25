// On its own because the binding of a test file can be chosen only once.

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/theme/az_motion_host.dart';

void main() {
  test("Flutter's own animations obey the app choice", () {
    final binding = AzWidgetsBinding.ensureInitialized();
    expect(binding, isA<AzWidgetsBinding>());
    expect(AzWidgetsBinding.ensureInitialized(), same(binding));

    // Every controller asks this before it starts.
    AzSensory.apply(const SensoryPreferences());
    expect(SemanticsBinding.instance.disableAnimations, isFalse);
    AzSensory.apply(const SensoryPreferences(forceReduceMotion: true));
    expect(SemanticsBinding.instance.disableAnimations, isTrue);
    AzSensory.apply(const SensoryPreferences());
    expect(SemanticsBinding.instance.disableAnimations, isFalse);
  });
}
