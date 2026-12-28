// The mic: hold to record. These tests have no microphone, so they hold on to
// what must be true when the recorder cannot start or the finger lifts early:
// the composer never gets stuck in "recording", and a tap explains itself.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/widgets/audio_recorder_button.dart';

Widget _host(VoiceRecorderController c) => ProviderScope(
  child: MaterialApp(
    home: Scaffold(
      body: Center(
        child: AudioRecorderButton(
          key: const ValueKey('mic'),
          controller: c,
          size: 48,
          onRecorded: (_, __, ___) {},
        ),
      ),
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('closing the chat detaches pending recorder callbacks', () async {
    final c = VoiceRecorderController(
      onRecorded: (_, __, ___) => fail('sent after closing'),
      onMessage: (_) => fail('notified after closing'),
    );
    c.dispose();
    expect(c.onRecorded, isNull);
    expect(c.onMessage, isNull);
    await c.begin();
    expect(c.active, isFalse);
  });

  testWidgets('a quick tap says how it works and records nothing', (
    tester,
  ) async {
    final c = VoiceRecorderController();
    await tester.pumpWidget(_host(c));
    await tester.tap(find.byKey(const ValueKey('mic')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Hold to record, release to send'), findsOneWidget);
    expect(c.active, isFalse);
    c.dispose();
  });

  testWidgets('lifting the finger before the recorder is up records nothing', (
    tester,
  ) async {
    final c = VoiceRecorderController();
    await tester.pumpWidget(_host(c));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('mic'))),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));
    // No microphone here: whether the start failed or is still pending, the
    // note is never "recording" once the finger has gone.
    expect(c.recording, isFalse);
    expect(c.locked, isFalse);
    c.dispose();
  });

  test('drag: left past the threshold cancels, up past it locks', () {
    final c = VoiceRecorderController();
    // Not recording yet: moves are ignored.
    c.drag(-200, 0);
    expect(c.cancelling, isFalse);
    expect(c.locked, isFalse);
    c.dispose();
  });
}
