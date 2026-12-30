import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../providers/sensory_provider.dart';
import 'foreground_alert.dart';

enum ChatCue { sent, reaction, incoming }

enum CueOutcome {
  waiting('Waiting for confirmation.'),
  unconfirmed('The server did not confirm this action.'),
  repeated('No new message was confirmed.'),
  quietChat('The conversation was muted or no longer open.'),
  disabled('Sounds were off.'),
  background('The app was in the background.'),
  busy('Other audio was active.'),
  delayed('Confirmation arrived late.'),
  grouped('Combined with the previous sound.'),
  requested('Playback was requested.'),
  unavailable('The audio player failed.');

  const CueOutcome(this.message);
  final String message;
}

enum SoundCheck {
  requested,
  disabled,
  busy,
  unavailable,
  silent,
  vibrate,
  muted,
  interruptions,
}

/// Short feedback for confirmed actions and arrivals. The message is authoritative
/// even when a platform, a preference or a busy microphone prevents playback.
abstract final class ChatSounds {
  static final _players = <ChatCue, AudioPlayer>{};
  // The generic respectSilence preset selects the phone's ringtone stream.
  // Use the notification volume for chat feedback and leave music playing.
  // Ambient already mixes on iOS and follows the silent switch.
  static final _context = AudioContext(
    android: const AudioContextAndroid(
      usageType: AndroidUsageType.notification,
      contentType: AndroidContentType.sonification,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
  );
  static final _busy = Set<Object>.identity();
  static final _recent = <(ChatCue, String?, String), DateTime>{};
  static final _last = <ChatCue, DateTime>{};

  // Diagnostics for a manual Settings check only. Never keep the message,
  // chat, sender or emoji. A preview cannot replace the last live result.
  static final _outcomes = <ChatCue, (DateTime, CueOutcome)>{};

  static void note(ChatCue cue, CueOutcome outcome) {
    if (cue == ChatCue.incoming) return;
    _outcomes[cue] = (DateTime.now(), outcome);
  }

  static DateTime waiting(ChatCue cue) {
    final marker = DateTime.now();
    _outcomes[cue] = (marker, CueOutcome.waiting);
    return marker;
  }

  static void unconfirmed(ChatCue cue, DateTime? marker) =>
      finishWaiting(cue, marker, CueOutcome.unconfirmed);

  // A late receipt must not replace a newer Settings diagnostic or a
  // different account's result.
  static void finishWaiting(ChatCue cue, DateTime? marker, CueOutcome outcome) {
    if (marker != null && identical(_outcomes[cue]?.$1, marker)) {
      note(cue, outcome);
    }
  }

  static CueOutcome? lastOutcome(ChatCue cue) {
    final item = _outcomes[cue];
    if (item == null ||
        DateTime.now().difference(item.$1).abs() > const Duration(minutes: 5)) {
      return null;
    }
    return item.$2;
  }

  static void sessionChanged() {
    _outcomes.clear();
    _last.clear();
    _recent.clear();
  }

  @visibleForTesting
  static Future<void> Function(ChatCue cue)? debugPlayer;

  static void sent({
    required String threadKey,
    required String messageId,
    DateTime? attempt,
  }) {
    if (messageId.trim().isNotEmpty) {
      _cue(ChatCue.sent, threadKey, messageId, attempt: attempt);
    }
  }

  static void incoming({String? messageId, String? threadKey}) =>
      _cue(ChatCue.incoming, threadKey, messageId);

  static void reaction({
    String? threadKey,
    String? messageId,
    DateTime? attempt,
  }) => _cue(ChatCue.reaction, threadKey, messageId, attempt: attempt);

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

  static void _cue(
    ChatCue cue,
    String? thread,
    String? id, {
    DateTime? attempt,
  }) {
    final now = DateTime.now();
    if (id != null && id.trim().isNotEmpty) {
      // A push and a socket event can arrive in either order. Record a
      // silenced arrival too so that the second path cannot replay it later.
      final key = (cue, thread, id);
      _recent.removeWhere(
        (_, time) => now.difference(time).abs() > const Duration(minutes: 5),
      );
      if (_recent.containsKey(key)) {
        // A bare echo is silent. A second attempt that receives an old
        // receipt must also stop reporting that it is still waiting.
        finishWaiting(cue, attempt, CueOutcome.repeated);
        return;
      }
      if (_recent.length >= 256) _recent.remove(_recent.keys.first);
      _recent[key] = now;
    }
    if (!_audible) {
      note(
        cue,
        !AzSensory.soundEnabled
            ? CueOutcome.disabled
            : _busy.isNotEmpty
            ? CueOutcome.busy
            : CueOutcome.background,
      );
      return;
    }
    final prior = _last[cue];
    if (prior != null &&
        now.difference(prior).abs() < const Duration(milliseconds: 150)) {
      note(cue, CueOutcome.grouped);
      return;
    }
    _last[cue] = now;
    final pending = _outcomes[cue]?.$1;
    unawaited(
      _play(cue, now).then((result) {
        if (!identical(_last[cue], now) ||
            !identical(_outcomes[cue]?.$1, pending)) {
          return;
        }
        note(cue, switch (result) {
          SoundCheck.requested => CueOutcome.requested,
          SoundCheck.busy => CueOutcome.busy,
          _ => CueOutcome.unavailable,
        });
      }),
    );
  }

  /// Preview the same clip and volume policy without creating a message or
  /// consuming a chat's deduplication key. A player can confirm a request,
  /// but only the listener can tell whether the device produced sound.
  static Future<SoundCheck> checkSentSound() => _check(ChatCue.sent);

  static Future<SoundCheck> checkReactionSound() => _check(ChatCue.reaction);

  static Future<SoundCheck> _check(ChatCue cue) async {
    if (!AzSensory.soundEnabled) return SoundCheck.disabled;
    if (!_audible) return SoundCheck.busy;
    final result = await _play(cue, _last[cue]);
    if (result != SoundCheck.requested ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return result;
    }
    // Never inspect the phone on a real send. The hint is for the person
    // who tapped the settings preview, and stays on the device.
    try {
      final mode = await const MethodChannel('azaman/phone')
          .invokeMethod<String>('sentSoundHint')
          .timeout(const Duration(milliseconds: 500));
      return switch (mode) {
        'silent' => SoundCheck.silent,
        'vibrate' => SoundCheck.vibrate,
        'muted' => SoundCheck.muted,
        'interruptions' => SoundCheck.interruptions,
        _ => result,
      };
    } on Exception {
      return result;
    }
  }

  static Future<SoundCheck> _play(ChatCue cue, DateTime? marker) async {
    bool current() => _audible && _last[cue] == marker;
    try {
      final override = debugPlayer;
      if (override != null) {
        await override(cue);
        return SoundCheck.requested;
      }
      if (cue == ChatCue.incoming && await ForegroundAlert.handledByPhone()) {
        return SoundCheck.requested;
      }
      if (!current()) return SoundCheck.busy;
      final path = 'audio/${cue.name}.wav';
      final started = Stopwatch()..start();
      try {
        if (!await _playSource(cue, AssetSource(path), current)) {
          return SoundCheck.busy;
        }
      } catch (_) {
        // Android's asset player uses a temporary file. If its cached path
        // failed, try the bundled bytes once with a fresh player and the
        // same notification policy. Never retry a delayed or silenced cue.
        if (kIsWeb ||
            defaultTargetPlatform != TargetPlatform.android ||
            cue == ChatCue.incoming ||
            !current() ||
            started.elapsedMilliseconds > 800) {
          return SoundCheck.unavailable;
        }
        final bytes = await rootBundle.load('assets/$path');
        if (!current() || started.elapsedMilliseconds > 800) {
          return SoundCheck.unavailable;
        }
        if (!await _playSource(
          cue,
          BytesSource(Uint8List.sublistView(bytes)),
          current,
        )) {
          return SoundCheck.busy;
        }
      }
      return SoundCheck.requested;
    } catch (_) {
      // Sound must never cancel, retry or delay the user's action.
      return SoundCheck.unavailable;
    }
  }

  static Future<bool> _playSource(
    ChatCue cue,
    Source source,
    bool Function() current,
  ) async {
    final player = _players.putIfAbsent(cue, _newPlayer);
    try {
      // Android ignores play for an identical clip that is already playing.
      // A second confirmed send can arrive after the throttle but before
      // the previous clip finishes. Restart only this cue, never other audio.
      if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android &&
          cue != ChatCue.incoming &&
          player.state == PlayerState.playing) {
        await player.stop();
        if (!current() || !identical(_players[cue], player)) return false;
      }
      await player.play(source, ctx: _context);
      if (!_audible) await player.stop();
      return true;
    } catch (_) {
      // A failed native player must not silence every subsequent message.
      if (identical(_players[cue], player)) {
        _players.remove(cue);
        try {
          await player.dispose();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static AudioPlayer Function() _newPlayer = AudioPlayer.new;

  @visibleForTesting
  static void setFactoryForTesting(AudioPlayer Function() create) {
    _newPlayer = create;
  }

  @visibleForTesting
  static void setPlayerForTesting(ChatCue cue, AudioPlayer player) {
    _players[cue] = player;
  }

  @visibleForTesting
  static void resetForTesting() {
    debugPlayer = null;
    _newPlayer = AudioPlayer.new;
    _players.clear();
    sessionChanged();
    _busy.clear();
  }
}
