// =============================================================================
// FUEL: the one clock the forecourt art runs on.
//
// Full steps at 30 frames a second, Lite at 6, Still never ticks and hands the
// art a null clock so it paints one frame. The ticker stops with the route
// (TickerMode), so a covered screen costs nothing.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'package:azaman/visual/az_tier.dart';

class FuelClockHost extends StatefulWidget {
  const FuelClockHost({super.key, required this.tier, required this.builder});

  final AzTier tier;

  /// Gets the clock in seconds, or null when the tier is Still.
  final Widget Function(BuildContext context, ValueListenable<double>? clock)
  builder;

  @override
  State<FuelClockHost> createState() => _FuelClockHostState();
}

class _FuelClockHostState extends State<FuelClockHost>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _clock = ValueNotifier<double>(0);
  late final Ticker _ticker = createTicker(_onTick);

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(FuelClockHost old) {
    super.didUpdateWidget(old);
    if (old.tier != widget.tier) _sync();
  }

  void _sync() {
    if (widget.tier == AzTier.still) {
      _ticker.stop();
      _clock.value = 0;
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final fps = widget.tier == AzTier.lite ? 6 : 30;
    _clock.value =
        (elapsed.inMilliseconds / 1000.0 * fps).floorToDouble() / fps;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, widget.tier == AzTier.still ? null : _clock);
}
