import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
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
  bool get cueMemberUnchanged => _member != null;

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

  // Consult cached friendship preferences without fetching the inbox.
  bool quietFriend(String friendshipId) {
    if (!ref.exists(friendProvider)) return false;
    for (final row in ref.read(friendProvider).friends) {
      if ((row['friendshipId'] ?? row['id'])?.toString() == friendshipId) {
        return row['muted'] == true ||
            row['archived'] == true ||
            row['blockedByMe'] == true;
      }
    }
    return false;
  }

  DateTime? beginSendCue({bool reaction = false}) =>
      _member == null || AppConfig.demoMode
      ? null
      : ChatSounds.waiting(reaction ? ChatCue.reaction : ChatCue.sent);

  // Only a history read can advance the last complete read time. A receipt
  // settles one attempt, including a rejected or interrupted one. Null
  // means no matching confirmation. An empty ID means an existing message
  // was returned and the new action must not replay its sound.
  void finishSendCue(
    int window,
    DateTime? attempt,
    String? id, {
    bool reaction = false,
    bool quiet = false,
  }) {
    final cue = reaction ? ChatCue.reaction : ChatCue.sent;
    if (attempt == null) return;
    if (quiet || !_current(window)) {
      ChatSounds.finishWaiting(cue, attempt, CueOutcome.quietChat);
    } else if (id == null) {
      ChatSounds.unconfirmed(cue, attempt);
    } else if (id.trim().isEmpty) {
      ChatSounds.finishWaiting(cue, attempt, CueOutcome.repeated);
    } else if (DateTime.now().difference(attempt).abs() >=
        const Duration(seconds: 30)) {
      ChatSounds.finishWaiting(cue, attempt, CueOutcome.delayed);
    } else if (reaction) {
      ChatSounds.reaction(
        threadKey: cueThread,
        messageId: id,
        attempt: attempt,
      );
    } else {
      ChatSounds.sent(threadKey: cueThread, messageId: id, attempt: attempt);
    }
  }
}
