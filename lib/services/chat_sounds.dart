import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../providers/sensory_provider.dart';
import 'foreground_alert.dart';

enum ChatCue { sent, reaction, incoming }

/// Short feedback for confirmed actions and arrivals. The message is authoritative
/// even when a platform, a preference or a busy microphone prevents playback.
abstract final class ChatSounds {
  static final _players = <ChatCue, AudioPlayer>{};
  static final _busy = Set<Object>.identity();
  static final _recent = <(ChatCue, String?, String), DateTime>{};
  static final _last = <ChatCue, DateTime>{};

  @visibleForTesting
  static Future<void> Function(ChatCue cue)? debugPlayer;

  static void sent({required String threadKey, required String messageId}) {
    if (messageId.trim().isNotEmpty) _cue(ChatCue.sent, threadKey, messageId);
  }

  static void incoming({String? messageId, String? threadKey}) =>
      _cue(ChatCue.incoming, threadKey, messageId);

  static void reaction() => _cue(ChatCue.reaction, null, null);

  static void setBusy(Object owner, bool busy) {
    if (busy) {
      if (_busy.add(owner) && _busy.length == 1) {
        for (final player in _players.values) {
          unawaited(player.stop().catchError((Object _) {}));
        }
      }
    } else {
      _busy.remove(owner);
    }
  }

  static bool get _audible {
    final state = WidgetsBinding.instance.lifecycleState;
    return _busy.isEmpty &&
        AzSensory.soundEnabled &&
        (state == null || state == AppLifecycleState.resumed);
  }

  static void _cue(ChatCue cue, String? thread, String? id) {
    final now = DateTime.now();
    if (id != null && id.trim().isNotEmpty) {
      // A push and a socket event can arrive in either order. Record a
      // silenced arrival too so that the second path cannot replay it later.
      final key = (cue, thread, id);
      _recent.removeWhere(
        (_, time) => now.difference(time).abs() > const Duration(minutes: 5),
      );
      if (_recent.containsKey(key)) return;
      if (_recent.length >= 256) _recent.remove(_recent.keys.first);
      _recent[key] = now;
    }
    if (!_audible) return;
    final prior = _last[cue];
    if (prior != null &&
        now.difference(prior).abs() < const Duration(milliseconds: 150)) {
      return;
    }
    _last[cue] = now;
    unawaited(_play(cue, now));
  }

  static Future<void> _play(ChatCue cue, DateTime at) async {
    try {
      final override = debugPlayer;
      if (override != null) {
        await override(cue);
        return;
      }
      if (cue == ChatCue.incoming && await ForegroundAlert.handledByPhone()) {
        return;
      }
      if (!_audible || _last[cue] != at) return;
      final player = _players.putIfAbsent(cue, AudioPlayer.new);
      // Ambient already mixes on iOS. Adding mixWithOthers there is invalid.
      final context = AudioContextConfig(
        respectSilence: true,
        focus: defaultTargetPlatform == TargetPlatform.iOS
            ? AudioContextConfigFocus.gain
            : AudioContextConfigFocus.mixWithOthers,
      ).build();
      await player.play(AssetSource('audio/${cue.name}.wav'), ctx: context);
      if (!_audible) await player.stop();
    } catch (_) {
      // Sound must never cancel, retry or delay the user's action.
    }
  }

  @visibleForTesting
  static void resetForTesting() {
    debugPlayer = null;
    _last.clear();
    _recent.clear();
    _busy.clear();
  }
}
