import 'dart:async';

import 'package:flutter/foundation.dart';

/// Tells its listeners once a second, for countdowns.
///
/// A repeating AnimationController does this too, but it asks for a frame at
/// the screen's full rate, and every frame draws the whole page again: sixty
/// drawings a second to change one digit. This asks for one.
///
/// A timer does not know when its page is covered, so the owner sets
/// [running] from `TickerMode` in `didChangeDependencies`.
class AzSecondClock extends ChangeNotifier {
  AzSecondClock({this.timeLeft});

  /// What is left on the countdown. When given, ticks fall on its whole
  /// seconds, so the last one lands on the moment it ends.
  final Duration Function()? timeLeft;

  Timer? _timer;
  bool _running = false;

  bool get running => _running;
  set running(bool value) {
    if (value == _running) return;
    _running = value;
    _timer?.cancel();
    _timer = null;
    if (value) _next();
  }

  void _next() {
    const second = Duration(seconds: 1);
    final left = timeLeft?.call() ?? Duration.zero;
    final part = left > Duration.zero
        ? left.inMicroseconds % second.inMicroseconds
        : 0;
    _timer = Timer(part == 0 ? second : Duration(microseconds: part), () {
      notifyListeners();
      if (_running) _next();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _running = false;
    super.dispose();
  }
}
