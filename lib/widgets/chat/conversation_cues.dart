import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Business conversations receive a list after a hint or a poll. Keep the
/// first read after an interruption silent, even if the route is visible
/// again by the time the old request finishes. No message bodies are retained.
mixin ConversationCues<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, WidgetsBindingObserver {
  String get cueThread;
  String? _member;
  bool _visible = false;
  bool _baseline = false;
  DateTime? _latest;
  int _window = 0;
  int get cueWindow => _window;

  @override
  void initState() {
    super.initState();
    _member = ref.read(authProvider).user?.id;
    ref.listenManual(authProvider.select((s) => s.user?.id), (_, _) {
      _member = null;
      _silence();
    });
  }

  void _silence() {
    _window++;
    _baseline = false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        ModalRoute.isCurrentOf(context) == true &&
        TickerMode.valuesOf(context).enabled;
    if (_visible && !visible) _silence();
    _visible = visible;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state != AppLifecycleState.resumed) _silence();
  }

  bool _current(int window) =>
      mounted &&
      _member != null &&
      _member == ref.read(authProvider).user?.id &&
      _visible &&
      window == _window &&
      !AppConfig.demoMode &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      ModalRoute.of(context)?.isCurrent == true;

  // A signal received during a request still needs a refresh. Remember
  // its visibility window separately so that a resume or a first load
  // cannot turn historical messages into live alerts.
  bool _refreshQueued = false;
  int? _queuedLiveWindow;

  void queueCueRefresh({required bool live}) {
    _refreshQueued = true;
    _queuedLiveWindow = live && _baseline && _current(_window) ? _window : null;
  }

  /// Null means no refresh. A silent refresh still updates the history.
  bool? takeCueRefresh() {
    if (!_refreshQueued) return null;
    _refreshQueued = false;
    final live = _queuedLiveWindow == _window;
    _queuedLiveWindow = null;
    return live;
  }

  void cueHistory(
    int window,
    Iterable<({String id, bool mine, DateTime at})> rows, {
    required bool live,
  }) {
    if (!_current(window)) return;
    final previous = _latest;
    DateTime? newestIncoming;
    String? incoming;
    for (final row in rows) {
      if (row.id.trim().isEmpty) continue;
      if (_latest == null || row.at.isAfter(_latest!)) _latest = row.at;
      if (!row.mine &&
          (previous == null || row.at.isAfter(previous)) &&
          (newestIncoming == null || row.at.isAfter(newestIncoming))) {
        newestIncoming = row.at;
        incoming = row.id;
      }
    }
    if (live && _baseline && incoming != null) {
      ChatSounds.incoming(threadKey: cueThread, messageId: incoming);
    }
    _baseline = true;
  }

  // A send receipt confirms one message, not all earlier arrivals. Only
  // a history response can advance the time of the last complete read.
  void cueConfirmed(int window, String id) {
    if (!_current(window) || id.trim().isEmpty) return;
    ChatSounds.sent(threadKey: cueThread, messageId: id);
  }
}
