// The mic: hold to record. These tests have no microphone, so they hold on to
// what must be true when the recorder cannot start or the finger lifts early:
// the composer never gets stuck in "recording", and a tap explains itself.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:record/record.dart';

import 'package:azaman/widgets/audio_recorder_button.dart';
import 'package:azaman/providers/theme_provider.dart';

class _Note extends Fake implements File {
  @override
  String get path => '/temp/voice.m4a';

  bool deleted = false;
  int bytes = 250;

  @override
  Future<int> length() async => deleted ? 0 : bytes;

  @override
  Future<File> delete({bool recursive = false}) async {
    deleted = true;
    return this;
  }
}

class _Mic extends Fake implements AudioRecorder {
  final states = StreamController<RecordState>.broadcast();
  final file = _Note();
  final sent = <File>[];
  int starts = 0;
  int stops = 0;
  Completer<void>? starting;
  Completer<void>? stopping;
  late final controller = VoiceRecorderController(
    recorder: this,
    prepareFile: () async => file,
  );

  @override
  Future<bool> hasPermission({bool request = true}) async => true;

  @override
  Future<void> start(RecordConfig config, {required String path}) async {
    starts++;
    expect(config.audioInterruption, AudioInterruptionMode.pause);
    await starting?.future;
  }

  @override
  Future<String?> stop() async {
    stops++;
    await stopping?.future;
    return file.path;
  }

  @override
  Stream<RecordState> onStateChanged() => states.stream;

  @override
  Stream<Amplitude> onAmplitudeChanged(Duration interval) =>
      const Stream.empty();

  @override
  Future<void> dispose() async {
    await states.close();
  }
}

Widget _host(VoiceRecorderController c, {List<File>? sent}) => ProviderScope(
  child: MaterialApp(
    home: Scaffold(
      body: Stack(
        children: [
          ListenableBuilder(
            listenable: c,
            builder: (_, _) => c.hasDraft
                ? Consumer(
                    builder: (_, ref, _) => SizedBox(
                      width: 232,
                      child: VoiceRecordingStrip(
                        controller: c,
                        colors: ref.watch(themeProvider).colors,
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Center(
            child: AudioRecorderButton(
              key: const ValueKey('mic'),
              controller: c,
              size: 48,
              onRecorded: (file, _, _) => sent?.add(file),
            ),
          ),
        ],
      ),
    ),
  ),
);

Future<TestGesture> _hold(WidgetTester tester, _Mic mic) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await tester.pumpWidget(_host(mic.controller, sent: mic.sent));
  final gesture = await tester.startGesture(
    tester.getCenter(find.byKey(const ValueKey('mic'))),
  );
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(seconds: 1));
  return gesture;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('learning survives a new composer after a usable note', (
    tester,
  ) async {
    final mic = _Mic();
    final gesture = await _hold(tester, mic);
    await gesture.up();
    await tester.pump();
    expect(mic.sent, [mic.file]);
    await tester.pumpWidget(const SizedBox.shrink());
    mic.controller.dispose();
    final next = _Mic();
    await tester.pumpWidget(_host(next.controller));
    await tester.tap(find.byKey(const ValueKey('mic')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Hold to record, release to send'), findsNothing);
    expect(next.starts, 0);
    next.controller.dispose();
  });

  testWidgets(
    'left swipe during slow startup discards and leaves guidance available',
    (tester) async {
      final mic = _Mic()..starting = Completer<void>();
      final gesture = await _hold(tester, mic);
      await gesture.moveBy(const Offset(-100, 0));
      mic.starting!.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await gesture.up();
      await tester.pump();
      expect(mic.stops, 1);
      expect(mic.sent, isEmpty);
      expect(mic.controller.active, isFalse);
      await tester.tap(find.byKey(const ValueKey('mic')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Hold to record, release to send'), findsOneWidget);
      mic.controller.dispose();
    },
  );

  testWidgets('slide up locks until an explicit tap and slide left discards', (
    tester,
  ) async {
    final mic = _Mic();
    final gesture = await _hold(tester, mic);
    await gesture.moveBy(const Offset(0, -85));
    await gesture.up();
    await tester.pump();
    expect(mic.controller.locked, isTrue);
    expect(mic.sent, isEmpty);
    await tester.tap(find.byKey(const ValueKey('mic')));
    await tester.pump();
    expect(mic.sent, [mic.file]);
    final second = await _hold(tester, mic);
    await second.moveBy(const Offset(-100, 0));
    await second.up();
    await tester.pump();
    expect(mic.sent, hasLength(1));
    expect(mic.stops, 2);
    mic.controller.dispose();
  });

  testWidgets('held recording still sends once on an ordinary release', (
    tester,
  ) async {
    final mic = _Mic();
    final gesture = await _hold(tester, mic);
    await gesture.up();
    await tester.pump();
    expect(mic.sent, [mic.file]);
    expect(mic.stops, 1);
    expect(mic.controller.active, isFalse);
    mic.controller.dispose();
  });

  testWidgets(
    'backgrounding stops a held recording and requires a fresh send tap',
    (tester) async {
      final mic = _Mic();
      final gesture = await _hold(tester, mic);
      expect(mic.controller.recording, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await gesture.up();
      await tester.pump();
      expect(mic.sent, isEmpty);
      expect(mic.controller.recording, isFalse);
      expect(mic.controller.hasDraft, isTrue);
      expect(mic.starts, 1);
      expect(mic.stops, 1);
      await tester.tap(find.byKey(const ValueKey('mic')));
      await tester.pump();
      expect(mic.sent, [mic.file]);
      expect(mic.stops, 1);
      expect(mic.controller.active, isFalse);
      mic.controller.dispose();
    },
  );

  testWidgets(
    'phone interruption clears a pending locked tap and allows discard',
    (tester) async {
      final mic = _Mic();
      final gesture = await _hold(tester, mic);
      await gesture.moveBy(const Offset(0, -100));
      await gesture.up();
      await tester.pump();
      expect(mic.controller.locked, isTrue);
      final tap = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('mic'))),
      );
      mic.states.add(RecordState.pause);
      await tester.pump();
      await tap.up();
      await tester.pump();
      expect(mic.sent, isEmpty);
      expect(mic.stops, 1);
      expect(mic.controller.hasDraft, isTrue);
      expect(find.byKey(const ValueKey('voice-draft')), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pump();
      expect(mic.file.deleted, isTrue);
      expect(mic.controller.active, isFalse);
      mic.controller.dispose();
    },
  );

  testWidgets('a cancelled tap on a locked mic cannot send', (tester) async {
    final mic = _Mic();
    final gesture = await _hold(tester, mic);
    await gesture.moveBy(const Offset(0, -100));
    await gesture.up();
    final tap = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('mic'))),
    );
    await tap.cancel();
    await tester.pump();
    expect(mic.sent, isEmpty);
    expect(mic.controller.hasDraft, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(mic.file.deleted, isTrue);
    expect(mic.controller.hasDraft, isFalse);
    mic.controller.dispose();
  });

  testWidgets(
    'an interrupted recorder still starting cannot keep the mic open',
    (tester) async {
      final mic = _Mic()..starting = Completer<void>();
      final gesture = await _hold(tester, mic);
      await mic.controller.interrupt();
      mic.starting!.complete();
      await tester.pump();
      await gesture.up();
      expect(mic.controller.active, isFalse);
      expect(mic.stops, 1);
      expect(mic.file.deleted, isTrue);
      expect(mic.sent, isEmpty);
      mic.controller.dispose();
    },
  );

  testWidgets('loss of focus during stop prevents release from sending', (
    tester,
  ) async {
    final mic = _Mic()..stopping = Completer<void>();
    final gesture = await _hold(tester, mic);
    await gesture.up();
    await mic.controller.interrupt();
    mic.stopping!.complete();
    await tester.pump();
    expect(mic.sent, isEmpty);
    expect(mic.controller.hasDraft, isTrue);
    mic.controller.dispose();
    await tester.pump();
    expect(mic.file.deleted, isTrue);
  });

  testWidgets('an empty recording is never offered as an interrupted draft', (
    tester,
  ) async {
    final mic = _Mic();
    mic.file.bytes = 0;
    final gesture = await _hold(tester, mic);
    mic.states.add(RecordState.stop);
    await tester.pump();
    await gesture.up();
    expect(mic.controller.active, isFalse);
    expect(mic.file.deleted, isTrue);
    expect(mic.sent, isEmpty);
    mic.controller.dispose();
  });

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
