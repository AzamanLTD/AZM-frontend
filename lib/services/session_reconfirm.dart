import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/connectivity_service.dart';

/// Checks a session that was opened while the server could not be reached.
///
/// The start-up page asks first. Only when nobody answered it does this begin.
/// It asks again when the network is back, when the person returns to the app
/// and every [retryEvery]. It stops at the first real answer. Nothing runs
/// when the session was confirmed at start-up.
class SessionReconfirm {
  SessionReconfirm({
    required WidgetRef ref,
    required this.onConfirmed,
    required this.onRefused,
  }) : _ref = ref;

  static const retryEvery = Duration(seconds: 30);

  final WidgetRef _ref;
  final VoidCallback onConfirmed;
  final VoidCallback onRefused;

  ProviderSubscription<AsyncValue<bool>>? _network;
  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  bool _asking = false;
  bool _stopped = false;

  void start() {
    final auth = _ref.read(authProvider);
    if (!auth.sessionUnconfirmed) return;
    final asked = auth.confirming;
    if (asked == null) return _watch();
    asked.whenComplete(() {
      if (!_stopped && auth.sessionUnconfirmed && auth.user != null) _watch();
    });
  }

  void _watch() {
    _network = _ref.listenManual(connectivityProvider, (_, next) {
      if (next.valueOrNull == true) unawaited(_ask());
    });
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_ask()));
    _timer = Timer.periodic(retryEvery, (_) => unawaited(_ask()));
  }

  Future<void> _ask() async {
    if (_asking || _stopped) return;
    _asking = true;
    final auth = _ref.read(authProvider);
    final kept = await auth.confirmSession();
    _asking = false;
    if (_stopped) return;
    if (!kept) {
      stop();
      onRefused();
    } else if (!auth.sessionUnconfirmed) {
      stop();
      onConfirmed();
    }
  }

  void stop() {
    _stopped = true;
    _network?.close();
    _lifecycle?.dispose();
    _timer?.cancel();
  }
}
