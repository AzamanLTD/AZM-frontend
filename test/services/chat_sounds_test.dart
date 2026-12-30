import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _CuePlayer extends Fake implements AudioPlayer {
  final plays = <(Source, AudioContext?)>[];
  bool fail = false;
  bool disposed = false;
  int stops = 0;
  Completer<void>? stopping;

  @override
  PlayerState state = PlayerState.stopped;

  @override
  Future<void> stop() async {
    stops++;
    state = PlayerState.stopped;
    await stopping?.future;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async {
    plays.add((source, ctx));
    if (fail) throw StateError('Player stopped');
    state = PlayerState.playing;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final heard = <ChatCue>[];
  final original = AzSensory.soundEnabled;
  setUp(() {
    heard.clear();
    AzSensory.soundEnabled = true;
    ChatSounds.debugPlayer = (cue) async => heard.add(cue);
  });
  tearDown(() {
    ChatSounds.resetForTesting();
    AzSensory.soundEnabled = original;
  });

  for (final mode in {
    'silent': SoundCheck.silent,
    'vibrate': SoundCheck.vibrate,
    'muted': SoundCheck.muted,
    'interruptions': SoundCheck.interruptions,
    'unknown': SoundCheck.requested,
  }.entries) {
    test(
      'only an explicit sound check reads the Android hint for ${mode.key}',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        const phone = MethodChannel('azaman/phone');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final calls = <String>[];
        messenger.setMockMethodCallHandler(phone, (call) async {
          calls.add(call.method);
          return mode.key;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(phone, null);
          debugDefaultTargetPlatformOverride = null;
        });
        ChatSounds.sent(threadKey: 'team', messageId: 'one');
        await Future<void>.delayed(Duration.zero);
        expect(calls, isEmpty);
        expect(await ChatSounds.checkSentSound(), mode.value);
        expect(calls, ['sentSoundHint']);
        expect(heard, [ChatCue.sent, ChatCue.sent]);
      },
    );
  }

  for (final cue in [ChatCue.sent, ChatCue.reaction]) {
    test(
      'Android restarts a still-playing ${cue.name} after the throttle',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        ChatSounds.debugPlayer = null;
        final player = _CuePlayer()..state = PlayerState.playing;
        ChatSounds.setPlayerForTesting(cue, player);
        void confirm(String id) {
          if (cue == ChatCue.sent) {
            ChatSounds.sent(threadKey: 'friend:a', messageId: id);
          } else {
            ChatSounds.reaction();
          }
        }

        confirm('a');
        expect(player.stops, 1);
        await Future<void>.delayed(Duration.zero);
        expect(player.plays, hasLength(1));
        expect(ChatSounds.lastOutcome(cue), CueOutcome.requested);
        ChatSounds.note(cue, CueOutcome.waiting);
        confirm('b');
        expect(ChatSounds.lastOutcome(cue), CueOutcome.grouped);
        expect(player.stops, 1);
        expect(player.plays, hasLength(1));
      },
    );
  }

  test('a reaction cannot resume after signing out during a restart', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    ChatSounds.debugPlayer = null;
    final player = _CuePlayer()
      ..state = PlayerState.playing
      ..stopping = Completer<void>();
    ChatSounds.setPlayerForTesting(ChatCue.reaction, player);
    ChatSounds.reaction();
    expect(player.stops, 1);
    ChatSounds.sessionChanged();
    player.stopping!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(player.plays, isEmpty);
    expect(ChatSounds.lastOutcome(ChatCue.reaction), isNull);
  });

  test('Android plays bundled chat feedback at notification volume', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    ChatSounds.debugPlayer = null;
    final sent = _CuePlayer();
    final reaction = _CuePlayer();
    ChatSounds.setPlayerForTesting(ChatCue.sent, sent);
    ChatSounds.setPlayerForTesting(ChatCue.reaction, reaction);

    ChatSounds.sent(threadKey: 'friend:a', messageId: 'confirmed');
    ChatSounds.sent(threadKey: 'friend:a', messageId: 'confirmed');
    ChatSounds.reaction();
    for (final (player, path) in [
      (sent, 'audio/sent.wav'),
      (reaction, 'audio/reaction.wav'),
    ]) {
      final (source, context) = player.plays.single;
      expect((source as AssetSource).path, path);
      final key = '${AudioCache.instance.prefix}$path';
      final data = await rootBundle.load(key);
      expect(Uint8List.sublistView(data), File(key).readAsBytesSync());
      expect(
        context!.toJson()['usageType'],
        AndroidUsageType.notification.value,
      );
      expect(context.android.contentType, AndroidContentType.sonification);
      expect(context.android.audioFocus, AndroidAudioFocus.none);
      expect(context.iOS.category, AVAudioSessionCategory.ambient);
      expect(context.iOS.options, isEmpty);
    }
  });

  test(
    'an Android asset failure uses the original bytes once at the same volume',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      ChatSounds.debugPlayer = null;
      final broken = _CuePlayer()..fail = true;
      final next = _CuePlayer();
      ChatSounds.setPlayerForTesting(ChatCue.sent, broken);
      ChatSounds.setFactoryForTesting(() => next);
      expect(await ChatSounds.checkSentSound(), SoundCheck.requested);
      expect(broken.disposed, isTrue);
      final (source, context) = next.plays.single;
      expect(
        (source as BytesSource).bytes,
        File('assets/audio/sent.wav').readAsBytesSync(),
      );
      expect(context, same(broken.plays.single.$2));
      expect(context!.android.usageType, AndroidUsageType.notification);
      expect(context.android.audioFocus, AndroidAudioFocus.none);
    },
  );

  test(
    'failure of both Android sources retires both players without looping',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      ChatSounds.debugPlayer = null;
      final players = <_CuePlayer>[];
      ChatSounds.setFactoryForTesting(() {
        final player = _CuePlayer()..fail = true;
        players.add(player);
        return player;
      });
      expect(await ChatSounds.checkSentSound(), SoundCheck.unavailable);
      expect(players, hasLength(2));
      expect(players.every((player) => player.disposed), isTrue);
      final fresh = _CuePlayer();
      ChatSounds.setFactoryForTesting(() => fresh);
      expect(await ChatSounds.checkSentSound(), SoundCheck.requested);
      expect(fresh.plays.single.$1, isA<AssetSource>());
    },
  );

  test(
    'a sound check preserves silence and never consumes a live confirmation',
    () async {
      AzSensory.soundEnabled = false;
      expect(await ChatSounds.checkSentSound(), SoundCheck.disabled);
      AzSensory.soundEnabled = true;
      final recorder = Object();
      ChatSounds.setBusy(recorder, true);
      expect(await ChatSounds.checkSentSound(), SoundCheck.busy);
      ChatSounds.setBusy(recorder, false);
      expect(heard, isEmpty);
      expect(await ChatSounds.checkSentSound(), SoundCheck.requested);
      ChatSounds.sent(threadKey: 'friend:a', messageId: 'first');
      ChatSounds.sent(threadKey: 'friend:a', messageId: 'first');
      expect(heard, [ChatCue.sent, ChatCue.sent]);
    },
  );

  test('Android, Apple and chat bundle the same incoming sound', () {
    final incoming = File('assets/audio/incoming.wav').readAsBytesSync();
    expect(incoming.length, inInclusiveRange(56000, 57000));
    for (final folder in ['android/app/src/main/res/raw', 'ios/Runner']) {
      expect(File('$folder/azaman_incoming.wav').readAsBytesSync(), incoming);
    }
    for (final cue in ChatCue.values) {
      final bytes = File('assets/audio/${cue.name}.wav').readAsBytesSync();
      expect(String.fromCharCodes(bytes.take(4)), 'RIFF');
      expect(String.fromCharCodes(bytes.skip(8).take(4)), 'WAVE');
    }
  });

  test('muted, recording, call and repeated arrivals stay quiet', () {
    AzSensory.soundEnabled = false;
    ChatSounds.sent(threadKey: 'friend:a', messageId: '1');
    AzSensory.soundEnabled = true;
    ChatSounds.sent(threadKey: 'friend:a', messageId: '1');
    final recorder = Object();
    final call = Object();
    ChatSounds.setBusy(recorder, true);
    ChatSounds.setBusy(call, true);
    ChatSounds.incoming(threadKey: 'friend:a', messageId: '2');
    ChatSounds.setBusy(recorder, false);
    ChatSounds.reaction();
    ChatSounds.setBusy(call, false);
    ChatSounds.incoming(threadKey: 'friend:a', messageId: '2');
    ChatSounds.sent(threadKey: 'friend:a', messageId: '');
    expect(heard, isEmpty);
    ChatSounds.sent(threadKey: 'friend:a', messageId: '3');
    ChatSounds.reaction();
    ChatSounds.incoming(threadKey: 'friend:a', messageId: '4');
    expect(heard, [ChatCue.sent, ChatCue.reaction, ChatCue.incoming]);
  });

  test('only a repeated request settles a pending sound as repeated', () async {
    ChatSounds.sent(threadKey: 'friend:a', messageId: '1');
    await Future<void>.delayed(Duration.zero);
    final attempt = ChatSounds.waiting(ChatCue.sent);
    ChatSounds.sent(threadKey: 'friend:a', messageId: '1');
    expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.waiting);
    ChatSounds.sent(threadKey: 'friend:a', messageId: '1', attempt: attempt);
    expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.repeated);
    expect(heard, [ChatCue.sent]);
  });

  test('delayed notification cannot echo a live message', () async {
    ChatSounds.incoming(threadKey: 'group:g', messageId: '1');
    await Future<void>.delayed(const Duration(milliseconds: 210));
    ChatSounds.incoming(threadKey: 'group:g', messageId: '1');
    ChatSounds.incoming(threadKey: 'friend:f', messageId: '1');
    expect(heard, [ChatCue.incoming, ChatCue.incoming]);
  });

  test(
    'the last live result distinguishes a busy chat from a playback request',
    () async {
      final microphone = Object();
      ChatSounds.setBusy(microphone, true);
      ChatSounds.sent(threadKey: 'friend:a', messageId: '1');
      expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.busy);
      ChatSounds.setBusy(microphone, false);
      ChatSounds.reaction();
      await Future<void>.delayed(Duration.zero);
      expect(ChatSounds.lastOutcome(ChatCue.reaction), CueOutcome.requested);
      expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.busy);
      ChatSounds.sessionChanged();
      expect(ChatSounds.lastOutcome(ChatCue.sent), isNull);
      expect(ChatSounds.lastOutcome(ChatCue.reaction), isNull);
    },
  );

  test(
    'a delayed player cannot leave diagnostics in another account',
    () async {
      final held = Completer<void>();
      ChatSounds.debugPlayer = (_) => held.future;
      ChatSounds.reaction();
      ChatSounds.sessionChanged();
      held.complete();
      await Future<void>.delayed(Duration.zero);
      expect(ChatSounds.lastOutcome(ChatCue.reaction), isNull);
    },
  );

  test('a device playback failure never fails a chat action', () async {
    ChatSounds.debugPlayer = (_) async => throw StateError('unavailable');
    ChatSounds.reaction();
    await Future<void>.delayed(Duration.zero);
    expect(ChatSounds.lastOutcome(ChatCue.reaction), CueOutcome.unavailable);
  });
}
