import 'dart:io';

import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:flutter_test/flutter_test.dart';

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

  test('delayed notification cannot echo a live message', () async {
    ChatSounds.incoming(threadKey: 'group:g', messageId: '1');
    await Future<void>.delayed(const Duration(milliseconds: 210));
    ChatSounds.incoming(threadKey: 'group:g', messageId: '1');
    ChatSounds.incoming(threadKey: 'friend:f', messageId: '1');
    expect(heard, [ChatCue.incoming, ChatCue.incoming]);
  });

  test('a device playback failure never fails a chat action', () async {
    ChatSounds.debugPlayer = (_) async => throw StateError('unavailable');
    ChatSounds.reaction();
    await Future<void>.delayed(Duration.zero);
  });
}
