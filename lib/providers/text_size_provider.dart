// =============================================================================
// TEXT SIZE — the phone's own, unless the person picked one here.
//
// Applied once, above every page (lib/main.dart), so sheets and pages alike
// follow it. The size is null until something is chosen: the phone decides.
// =============================================================================

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The sizes offered, smallest first, and how each is said aloud.
const kTextSizes = <(double, String)>[
  (0.9, 'Small'),
  (1.0, 'Normal'),
  (1.15, 'Large'),
  (1.3, 'Larger'),
  (1.5, 'Largest'),
];

/// The step nearest to [scale].
int nearestTextSize(double scale) {
  var best = 0;
  for (var i = 1; i < kTextSizes.length; i++) {
    if ((kTextSizes[i].$1 - scale).abs() <
        (kTextSizes[best].$1 - scale).abs()) {
      best = i;
    }
  }
  return best;
}

class TextSizeNotifier extends Notifier<double?> {
  static const kKey = 'az_text_size';

  /// A choice made while the stored one is still being read wins.
  bool _chosen = false;

  @override
  double? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getDouble(kKey);
      if (_chosen || stored == null) return;
      state = kTextSizes[nearestTextSize(stored)].$1;
    } catch (_) {
      // Not readable: the phone's own size, as before.
    }
  }

  /// Null follows the phone again.
  Future<void> set(double? scale) async {
    _chosen = true;
    state = scale;
    final prefs = await SharedPreferences.getInstance();
    if (scale == null) {
      await prefs.remove(kKey);
    } else {
      await prefs.setDouble(kKey, scale);
    }
  }
}

final textSizeProvider = NotifierProvider<TextSizeNotifier, double?>(
  TextSizeNotifier.new,
);

/// Gives everything under it the chosen text size.
class AzTextSizeScope extends ConsumerWidget {
  const AzTextSizeScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = ref.watch(textSizeProvider);
    final media = MediaQuery.of(context);
    // The same tree either way: turning it on must not rebuild the app's state.
    return MediaQuery(
      data: scale == null
          ? media
          : media.copyWith(textScaler: TextScaler.linear(scale)),
      child: child,
    );
  }
}
