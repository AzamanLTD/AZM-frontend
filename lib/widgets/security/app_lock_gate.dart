// =============================================================================
// AZAMAN — THE LOCK IN FRONT OF THE APP
//
// Sits above the navigator, so it covers every page, sheet and dialog. What is
// underneath stays mounted: a half-typed message is there after the unlock, and
// the keyboard comes back to the field it was on.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/app_lock.dart';
import 'package:azaman/services/webrtc_service.dart';
import 'package:azaman/widgets/security/app_lock_page.dart';

/// Whether a call in this state must stay in front of the lock.
bool callStaysInFront(CallState? state) => switch (state) {
  CallState.ringing ||
  CallState.incoming ||
  CallState.connecting ||
  CallState.connected ||
  CallState.reconnecting => true,
  _ => false,
};

/// The state of the call on this phone, or null when there is none.
final liveCallStateProvider = StreamProvider<CallState?>((ref) {
  final calls = ref.watch(webrtcServiceProvider);
  final states = StreamController<CallState?>();
  states.add(calls.currentCall?.state);
  // The same object is updated in place, so the state stream speaks for every
  // later step and the call stream for a new or ended call.
  final a = calls.activeCall.listen((c) => states.add(c?.state));
  final b = calls.callState.listen(states.add);
  ref.onDispose(() {
    a.cancel();
    b.cancel();
    states.close();
  });
  return states.stream;
});

class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate>
    with WidgetsBindingObserver {
  late final AppLock _lock = ref.read(appLockProvider);

  /// Where the person was typing when the lock came down.
  FocusNode? _typingIn;
  bool _covered = false;

  @override
  void initState() {
    super.initState();
    // Registered before the router's own observer, because this widget is above
    // it: a back press reaches the lock first.
    WidgetsBinding.instance.addObserver(this);
    final auth = ref.read(authProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow(auth);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _follow(AuthProvider auth) => unawaited(
    _lock.identity(
      auth.user?.id.toString(),
      signedOut: auth.status == AuthStatus.unauthenticated,
    ),
  );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.paused ||
          AppLifecycleState.hidden ||
          AppLifecycleState.detached:
        _lock.left();
      case AppLifecycleState.resumed:
        _lock.returned();
      case AppLifecycleState.inactive:
        // A call banner, the notification shade: still here.
        break;
    }
  }

  // ── Back leaves the app; it never moves a page behind the lock ────────────

  @override
  Future<bool> didPopRoute() async {
    if (!_lock.covers) return false;
    await SystemNavigator.pop();
    return true;
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) => _lock.covers;

  @override
  void handleCommitBackGesture() {
    if (_lock.covers) unawaited(SystemNavigator.pop());
  }

  void _coverChanged(bool covered) {
    if (covered == _covered) return;
    _covered = covered;
    if (covered) {
      final typing = FocusManager.instance.primaryFocus;
      _typingIn = typing is FocusScopeNode ? null : typing;
      _typingIn?.unfocus();
      return;
    }
    final back = _typingIn;
    _typingIn = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && back?.context != null && !_lock.covers) {
        back!.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthProvider>(authProvider, (_, next) => _follow(next));
    ref.listen<AsyncValue<CallState?>>(
      liveCallStateProvider,
      (_, next) => _lock.onCall = callStaysInFront(next.valueOrNull),
    );
    final lock = ref.watch(appLockProvider);
    final covers = lock.covers;
    _coverChanged(covers);
    // The wrappers are always there: adding them only when locked would build
    // the app underneath again and lose everything on it.
    return Stack(
      fit: StackFit.expand,
      children: [
        TickerMode(
          enabled: !covers,
          child: ExcludeFocus(
            excluding: covers,
            child: ExcludeSemantics(
              excluding: covers,
              child: IgnorePointer(ignoring: covers, child: widget.child),
            ),
          ),
        ),
        if (covers)
          Positioned.fill(
            child: lock.asks
                ? const _LockPageHost(key: ValueKey('app-lock'))
                : ColoredBox(color: ref.watch(themeProvider).colors.surface),
          ),
      ],
    );
  }
}

/// The lock is above the app's navigator, so it brings its own: text fields
/// and page frames look for one.
class _LockPageHost extends ConsumerWidget {
  const _LockPageHost({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => HeroControllerScope.none(
    child: Navigator(
      onGenerateRoute: (_) => PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => AppLockPage(
          onProved: () => ref.read(appLockProvider).unlock(),
          onSignOut: () => ref.read(authProvider).logout(),
        ),
      ),
    ),
  );
}
