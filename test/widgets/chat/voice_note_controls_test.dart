import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/widgets/chat_media_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Session extends AuthProvider {
  String member = 'first';

  @override
  User get user => User(
    id: member,
    username: member,
    email: 'member@example.org',
    token: 'token',
    role: 'USER',
    availableBalance: 0,
  );

  void switchTo(String next) {
    member = next;
    notifyListeners();
  }
}

class _Player extends Fake implements AudioPlayer {
  final states = StreamController<PlayerState>.broadcast();
  final positions = StreamController<Duration>.broadcast();
  final seeks = <Duration>[];
  final speeds = <double>[];
  bool failSource = false;
  bool failSeek = false;
  int resumes = 0;
  int pauses = 0;
  Completer<void>? loading;
  @override
  Stream<Duration> get onPositionChanged => positions.stream;
  @override
  Stream<PlayerState> get onPlayerStateChanged => states.stream;
  @override
  Future<void> setSource(Source source) async {
    if (failSource) throw StateError('Audio unavailable');
    await loading?.future;
  }

  @override
  Future<void> pause() async {
    pauses++;
    states.add(PlayerState.paused);
  }

  @override
  Future<void> resume() async {
    resumes++;
    states.add(PlayerState.playing);
  }

  @override
  Future<Duration?> getDuration() async => const Duration(seconds: 100);
  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    if (failSeek) throw StateError('Cannot seek');
  }

  @override
  Future<void> setPlaybackRate(double playbackRate) async =>
      speeds.add(playbackRate);
  @override
  Future<void> dispose() async {
    await Future.wait([states.close(), positions.close()]);
  }
}

void main() {
  late _Player player;
  late _Session session;
  late int created;
  setUp(() {
    player = _Player();
    session = _Session();
    created = 0;
  });
  late StateSetter rebuild;
  late String source;
  late String messageId;
  late bool inList;
  late bool visible;
  Future<void> show(WidgetTester tester) async {
    source = 'https://example.org/audio';
    visible = true;
    messageId = 'note';
    inList = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => session),
          voiceNotePlayerFactory.overrideWithValue(() {
            created++;
            return player;
          }),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 210,
                child: StatefulBuilder(
                  builder: (context, setState) {
                    rebuild = setState;
                    if (!inList) return const SizedBox.shrink();
                    return TickerMode(
                      enabled: visible,
                      child: ChatMediaBubble(
                        isMe: false,
                        payload: ChatMediaPayload(
                          messageId: messageId,
                          type: 'AUDIO',
                          duration: 100,
                          url: source,
                          waveformPeaks: List.filled(50, 50),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  final wave = find.byKey(const ValueKey('voice_note_waveform'));
  final play = find.byTooltip('Play voice note');
  testWidgets('recycling restores a cue only until playback completes', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(play);
    await tester.pumpAndSettle();
    player.positions.add(const Duration(seconds: 37));
    await tester.pumpAndSettle();
    expect(find.text('0:37'), findsOneWidget);
    rebuild(() => inList = false);
    await tester.pump();
    expect(player.states.isClosed, isTrue);
    player = _Player();
    rebuild(() => inList = true);
    await tester.pumpAndSettle();
    expect(find.text('0:37'), findsOneWidget);
    expect(created, 1);
    await tester.tap(play);
    await tester.pumpAndSettle();
    expect(player.seeks, [const Duration(seconds: 37)]);
    expect(player.resumes, 1);
    player.states.add(PlayerState.completed);
    await tester.pump();
    rebuild(() => inList = false);
    await tester.pump();
    rebuild(() => inList = true);
    await tester.pump();
    expect(find.text('1:40'), findsOneWidget);
  });

  testWidgets('a cue belongs to the exact message and audio source', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(play);
    await tester.pumpAndSettle();
    player.positions.add(const Duration(seconds: 19));
    await tester.pump();
    rebuild(() => messageId = 'other');
    await tester.pump();
    expect(find.text('1:40'), findsOneWidget);
    rebuild(() {
      messageId = 'note';
      source = 'https://example.org/replaced';
    });
    await tester.pump();
    expect(find.text('1:40'), findsOneWidget);
    expect(created, 1);
  });

  testWidgets('an unsupported resume seek allows a retry from the beginning', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(play);
    await tester.pumpAndSettle();
    player.positions.add(const Duration(seconds: 12));
    await tester.pump();
    rebuild(() => inList = false);
    await tester.pump();
    player = _Player()..failSeek = true;
    rebuild(() => inList = true);
    await tester.pump();
    await tester.tap(play);
    await tester.pumpAndSettle();
    expect(player.seeks, [const Duration(seconds: 12)]);
    expect(player.resumes, 0);
    await tester.tap(play);
    await tester.pumpAndSettle();
    expect(player.seeks, [const Duration(seconds: 12)]);
    expect(player.resumes, 1);
  });

  testWidgets(
    'cue is relative to the waveform, and play applies the cue and speed',
    (tester) async {
      await show(tester);
      final bounds = tester.getRect(wave);
      expect(bounds.height, 48);
      await tester.tapAt(bounds.centerLeft + Offset(bounds.width * .25, 0));
      await tester.pump();
      expect(find.text('0:25'), findsOneWidget);
      await tester.tap(find.byTooltip('Playback speed'));
      await tester.pump();
      expect(created, 0);
      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(player.seeks, [const Duration(seconds: 25)]);
      expect(player.speeds, [1.5]);
      expect(player.resumes, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(player.pauses, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    },
  );
  testWidgets(
    'drag previews locally and commits one seek, cancellation commits none',
    (tester) async {
      await show(tester);
      await tester.tap(play);
      await tester.pumpAndSettle();
      final bounds = tester.getRect(wave);
      for (final cancel in [true, false]) {
        final gesture = await tester.startGesture(
          bounds.centerLeft + const Offset(1, 0),
        );
        await gesture.moveBy(const Offset(24, 0));
        await gesture.moveTo(bounds.center);
        await tester.pump();
        expect(player.seeks, isEmpty);
        expect(find.text('0:50'), findsOneWidget);
        if (cancel) {
          await gesture.cancel();
        } else {
          await gesture.up();
        }
        await tester.pump();
      }
      expect(player.seeks, [const Duration(seconds: 50)]);
    },
  );
  testWidgets('backgrounding during source preparation prevents a late start', (
    tester,
  ) async {
    await show(tester);
    player.loading = Completer<void>();
    await tester.tap(play);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    player.loading!.complete();
    await tester.pumpAndSettle();
    expect(player.resumes, 0);
  });

  for (final preparing in [true, false]) {
    testWidgets(
      'switching accounts retires playback and clears cues (loading: $preparing)',
      (tester) async {
        await show(tester);
        final old = player;
        if (preparing) old.loading = Completer<void>();
        await tester.tap(play);
        await tester.pump();
        await tester.pump();
        if (!preparing) {
          old.positions.add(const Duration(seconds: 21));
          await tester.pump();
          expect(find.text('0:21'), findsOneWidget);
        }
        player = _Player();
        session.switchTo('second');
        await tester.pumpAndSettle();
        expect(old.states.isClosed, isTrue);
        old.loading?.complete();
        await tester.pumpAndSettle();
        expect(old.resumes, preparing ? 0 : 1);
        expect(find.text('1:40'), findsOneWidget);
        expect(created, 1);
        await tester.tap(play);
        await tester.pumpAndSettle();
        expect(player.resumes, 1);
        expect(player.seeks, isEmpty);
        session.switchTo('first');
        await tester.pumpAndSettle();
        expect(find.text('1:40'), findsOneWidget);
      },
    );

    testWidgets(
      'replacing a voice source retires its player (loading: $preparing)',
      (tester) async {
        await show(tester);
        final old = player;
        if (preparing) old.loading = Completer<void>();
        await tester.tap(play);
        await tester.pump();
        await tester.pump();
        expect(old.resumes, preparing ? 0 : 1);
        player = _Player();
        rebuild(() => source = 'https://example.org/next');
        await tester.pump();
        expect(old.states.isClosed, isTrue);
        expect(play, findsOneWidget);
        await tester.tap(play);
        await tester.pumpAndSettle();
        old.loading?.complete();
        await tester.pumpAndSettle();
        expect(old.resumes, preparing ? 0 : 1);
        expect(player.resumes, 1);
        expect(player.pauses, 0);
        expect(created, 2);
      },
    );

    testWidgets(
      'hiding a mounted chat tab pauses audio (loading: $preparing)',
      (tester) async {
        await show(tester);
        if (preparing) player.loading = Completer<void>();
        await tester.tap(play);
        await tester.pump();
        await tester.pump();
        expect(player.resumes, preparing ? 0 : 1);
        rebuild(() => visible = false);
        await tester.pump();
        expect(player.pauses, 1);
        rebuild(() => visible = true);
        await tester.pump();
        player.loading?.complete();
        await tester.pumpAndSettle();
        expect(player.resumes, preparing ? 0 : 1);
        expect(play, findsOneWidget);
      },
    );

    testWidgets(
      'covering chat pauses voice notes during ${preparing ? "loading" : "playback"}',
      (tester) async {
        await show(tester);
        if (preparing) player.loading = Completer<void>();
        final navigator = Navigator.of(tester.element(wave));
        await tester.tap(play);
        await tester.pump();
        await tester.pump();
        expect(player.resumes, preparing ? 0 : 1);
        unawaited(
          navigator.push<void>(
            MaterialPageRoute<void>(builder: (_) => const Scaffold()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(player.pauses, 1);
        navigator.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        player.loading?.complete();
        await tester.pumpAndSettle();
        expect(player.resumes, preparing ? 0 : 1);
        expect(play, findsOneWidget);
      },
    );
  }

  testWidgets(
    'source failure offers an inline retry without opening another app',
    (tester) async {
      await show(tester);
      player.failSource = true;
      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(
        find.text('Could not play this voice note. Tap play to retry.'),
        findsOneWidget,
      );
      expect(player.resumes, 0);
      player.failSource = false;
      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(player.resumes, 1);
    },
  );
}
