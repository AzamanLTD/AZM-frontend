import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat/chat_message_list.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/chat_media_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  bool failPause = false;
  bool failRelease = false;
  bool failCleanup = false;
  @override
  PlayerState state = PlayerState.stopped;
  int stops = 0;
  int resumes = 0;
  int pauses = 0;
  int disposals = 0;
  Completer<void>? loading;
  Completer<void>? resuming;
  Completer<void>? pausing;
  Completer<void>? disposing;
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
    if (pausing != null) await pausing!.future;
    if (failPause) throw StateError('Cannot pause');
    states.add(PlayerState.paused);
  }

  @override
  Future<void> resume() async {
    resumes++;
    if (resuming != null) await resuming!.future;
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
  Future<void> stop() async {
    stops++;
    if (failRelease || state == PlayerState.disposed) {
      throw StateError('Cannot stop');
    }
    states.add(PlayerState.stopped);
  }

  @override
  Future<void> dispose() async {
    disposals++;
    if (failRelease) throw StateError('Cannot dispose');
    if (disposing != null) await disposing!.future;
    state = PlayerState.disposed;
    await Future.wait([states.close(), positions.close()]);
    if (failCleanup) throw StateError('Listener cleanup failed');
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
  final replay = find.byTooltip('Replay voice note');

  ChatMessage note(
    int n, {
    String sender = 'peer',
    bool mine = false,
    String? url,
    MessageStatus status = MessageStatus.delivered,
    int? minute,
    bool deleted = false,
    bool expired = false,
  }) => ChatMessage(
    id: 'm$n',
    localId: 'm$n',
    senderId: sender,
    isMe: mine,
    text: '',
    kind: MessageKind.audio,
    mediaUrl: url ?? '/uploads/chat/audio/m$n.m4a',
    timestamp: DateTime.utc(2026, 12, 1, 0, minute ?? n),
    status: status,
    isDeleted: deleted,
    expiresAt: expired ? DateTime.utc(2000) : null,
  );

  late List<_Player> players;
  late List<ChatMessage> rows;
  Future<void> thread(
    WidgetTester tester, {
    bool saveData = false,
    double height = 340,
    Completer<void>? loadingNext,
  }) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({});
    players = [];
    final theme = ThemeProvider();
    final controller = ScrollController();
    addTearDown(theme.dispose);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => session),
          fetchLessProvider.overrideWithValue(saveData),
          voiceNotePlayerFactory.overrideWithValue(() {
            final next = _Player();
            if (players.isNotEmpty) next.loading = loadingNext;
            players.add(next);
            return next;
          }),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: height,
              child: StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return ChatMessageList(
                    controller: controller,
                    messages: rows,
                    hasMore: false,
                    padding: EdgeInsets.zero,
                    tone: ChatTone.of(theme),
                    itemBuilder: (_, i) {
                      final n = rows[i];
                      return ChatMediaBubble(
                        key: ValueKey(n.id),
                        isMe: n.isMe,
                        payload: ChatMediaPayload(
                          messageId: n.id,
                          type: 'AUDIO',
                          duration: 100,
                          url: n.mediaUrl,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inNote(int n, Finder child) =>
      find.descendant(of: find.byKey(ValueKey('m$n')), matching: child);

  testWidgets('a compact voice note leaves space between its waveform bars', (
    t,
  ) async {
    await show(t);
    expect(t.getSize(find.byType(ChatMediaBubble)).height, 48);
    expect(t.getSize(wave).width, greaterThan(100));
    expect(t.getSize(wave).height, 48);
    final bars = find.descendant(of: wave, matching: find.byType(Container));
    expect(bars.evaluate().length, inInclusiveRange(14, 19));
    final left = t.getRect(bars.at(0));
    expect(t.getRect(bars.at(1)).left - left.right, greaterThanOrEqualTo(3));
    expect(t.getRect(bars.last).right, closeTo(t.getRect(wave).right, 1));
    expect(t.getSize(find.byTooltip('Playback speed')).height, 48);
  });

  testWidgets(
    'a failed pause under a covered chat retires the player and preserves the cue',
    (tester) async {
      await show(tester);
      final navigator = Navigator.of(tester.element(wave));
      final old = player..failPause = true;
      await tester.tap(play);
      await tester.pumpAndSettle();
      old.positions.add(const Duration(seconds: 17));
      await tester.pumpAndSettle();
      expect(find.text('0:17'), findsOneWidget);
      unawaited(
        navigator.push<void>(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        ),
      );
      await tester.pumpAndSettle();
      expect(old.pauses, 1);
      expect(old.disposals, 1);
      expect(old.states.isClosed, isTrue);
      player = _Player();
      navigator.pop();
      await tester.pumpAndSettle();
      expect(play, findsOneWidget);
      expect(created, 1);
      expect(old.resumes, 1);
      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(created, 2);
      expect(player.seeks, [const Duration(seconds: 17)]);
      expect(player.resumes, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('switching notes waits for disposal when pause fails', (
    tester,
  ) async {
    rows = [note(2), note(1)];
    await thread(tester);
    await tester.tap(inNote(1, play));
    await tester.pumpAndSettle();
    final release = Completer<void>();
    final old = players.single
      ..failPause = true
      ..disposing = release;
    await tester.tap(inNote(2, play));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(old.pauses, 1);
    expect(old.disposals, 1);
    expect(old.states.isClosed, isFalse);
    expect(players.skip(1).map((p) => p.resumes), everyElement(0));
    release.complete();
    await tester.pumpAndSettle();
    expect(old.states.isClosed, isTrue);
    expect(old.resumes, 1);
    expect(players, hasLength(2));
    expect(players.last.resumes, 1);
    expect(inNote(1, play), findsOneWidget);
    expect(inNote(2, find.byTooltip('Pause voice note')), findsOneWidget);
  });

  testWidgets(
    'rapid note switches wait for the old pause and only start the last selection',
    (tester) async {
      rows = [note(3), note(2), note(1)];
      await thread(tester);
      await tester.tap(inNote(1, play));
      await tester.pumpAndSettle();
      final paused = Completer<void>();
      final old = players.single..pausing = paused;
      await tester.tap(inNote(2, play));
      await tester.pump();
      expect(old.pauses, 1);
      await tester.tap(inNote(3, play));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(players.skip(1).map((p) => p.resumes), everyElement(0));
      paused.complete();
      await tester.pumpAndSettle();
      expect(old.pauses, 1);
      expect(old.resumes, 1);
      expect(players.where((p) => p.resumes > 0), hasLength(2));
      expect(inNote(1, play), findsOneWidget);
      expect(inNote(2, play), findsOneWidget);
      expect(inNote(3, find.byTooltip('Pause voice note')), findsOneWidget);
    },
  );

  testWidgets('visible incoming notes continue in order at the chosen speed', (
    tester,
  ) async {
    rows = [note(3), note(2), note(1)];
    await thread(tester);
    await tester.tap(inNote(1, find.byTooltip('Playback speed')));
    await tester.pumpAndSettle();
    await tester.tap(inNote(1, play));
    await tester.pumpAndSettle();
    expect(players, hasLength(1));
    for (var n = 1; n <= 3; n++) {
      expect(players, hasLength(n));
      expect(players.last.resumes, 1);
      expect(players.last.speeds.last, 1.5);
      expect(inNote(n, find.byTooltip('Pause voice note')), findsOneWidget);
      players.last.states.add(PlayerState.completed);
      await tester.pumpAndSettle();
      expect(inNote(n, replay), findsOneWidget);
    }
    await tester.tap(inNote(1, replay));
    await tester.pumpAndSettle();
    players.first.states.add(PlayerState.completed);
    await tester.pumpAndSettle();
    expect(players[1].resumes, 1, reason: 'Do not replay a heard neighbour.');
    session.switchTo('second');
    await tester.pumpAndSettle();
    expect(replay, findsNothing);
    expect(play, findsNWidgets(3));
  });

  testWidgets('a row cached below the visible chat never starts playing', (
    tester,
  ) async {
    rows = [note(2), note(1)];
    await thread(tester, height: 72);
    await tester.ensureVisible(inNote(1, play));
    await tester.pumpAndSettle();
    expect(inNote(2, play), findsOneWidget);
    expect(inNote(2, play).hitTestable(), findsNothing);
    await tester.tap(inNote(1, play));
    await tester.pumpAndSettle();
    players.single.states.add(PlayerState.completed);
    await tester.pumpAndSettle();
    expect(inNote(1, replay), findsOneWidget);
    expect(players, hasLength(1));
  });

  testWidgets(
    'losing the previous row during native resume pauses the continuation',
    (tester) async {
      final loading = Completer<void>();
      final resuming = Completer<void>();
      rows = [note(2), note(1)];
      await thread(tester, loadingNext: loading);
      await tester.tap(inNote(1, play));
      await tester.pumpAndSettle();
      players.single.states.add(PlayerState.completed);
      await tester.pump();
      await tester.pump();
      final second = players.last..resuming = resuming;
      loading.complete();
      await tester.pump();
      expect(second.resumes, 1);
      rebuild(() => rows = [note(2)]);
      await tester.pump();
      resuming.complete();
      await tester.pumpAndSettle();
      expect(second.pauses, 1);
      expect(inNote(2, play), findsOneWidget);
    },
  );

  testWidgets('a pending continuation stops when the chat is covered', (
    tester,
  ) async {
    final loading = Completer<void>();
    rows = [note(2), note(1)];
    await thread(tester, loadingNext: loading);
    await tester.tap(inNote(1, play));
    await tester.pumpAndSettle();
    players.single.states.add(PlayerState.completed);
    await tester.pump();
    await tester.pump();
    expect(players, hasLength(2));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      nav.push<void>(MaterialPageRoute(builder: (_) => const Scaffold())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    loading.complete();
    await tester.pumpAndSettle();
    nav.pop();
    await tester.pumpAndSettle();
    expect(players.last.resumes, 0);
    expect(inNote(2, play), findsOneWidget);
  });

  for (final stop in [
    'other sender',
    'own reply',
    'pending',
    'expired',
    'deleted',
    'gap',
    'external',
    'data saver',
    'paused',
    'backgrounded',
    'late arrival',
  ]) {
    testWidgets('voice playback does not advance after $stop', (tester) async {
      final second = switch (stop) {
        'other sender' => note(2, sender: 'other'),
        'own reply' => note(2, mine: true),
        'pending' => note(2, status: MessageStatus.sending),
        'expired' => note(2, expired: true),
        'deleted' => note(2, deleted: true),
        'gap' => note(2, minute: 9),
        'external' => note(2, url: 'https://example.org/track.mp3'),
        _ => note(2),
      };
      rows = [if (stop != 'late arrival') second, note(1)];
      await thread(tester, saveData: stop == 'data saver');
      await tester.tap(inNote(1, play));
      await tester.pumpAndSettle();
      final first = players.single;
      expect(first.resumes, 1);
      if (stop == 'paused') {
        await tester.tap(inNote(1, find.byTooltip('Pause voice note')));
      } else if (stop == 'backgrounded') {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      } else if (stop == 'late arrival') {
        rebuild(() => rows = [second, ...rows]);
      }
      await tester.pumpAndSettle();
      if (!first.states.isClosed) first.states.add(PlayerState.completed);
      await tester.pumpAndSettle();
      expect(players, hasLength(1));
      if (stop == 'paused' || stop == 'backgrounded') {
        expect(replay, findsNothing);
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
  }

  testWidgets(
    'a failed shutdown blocks another note until the player can be retired',
    (tester) async {
      rows = [note(2), note(1)];
      await thread(tester);
      await tester.tap(inNote(1, play));
      await tester.pumpAndSettle();
      final old = players.single
        ..failPause = true
        ..failRelease = true;
      await tester.tap(inNote(2, play));
      await tester.pumpAndSettle();
      expect(old.stops, greaterThan(0));
      expect(players.skip(1).map((p) => p.resumes), everyElement(0));
      expect(find.textContaining('Could not play'), findsOneWidget);
      old.failRelease = false;
      await tester.tap(inNote(2, play));
      await tester.pumpAndSettle();
      expect(old.states.isClosed, isTrue);
      expect(players.last.resumes, 1);
    },
  );

  testWidgets('listener cleanup after release never blocks subsequent notes', (
    tester,
  ) async {
    rows = [note(2), note(1)];
    await thread(tester);
    await tester.tap(inNote(1, play));
    await tester.pumpAndSettle();
    final old = players.single
      ..failPause = true
      ..failCleanup = true;
    await tester.tap(inNote(2, play));
    await tester.pumpAndSettle();
    expect(old.state, PlayerState.disposed);
    expect(old.stops, 0);
    expect(players.last.resumes, 1);
  });

  for (final clear in [false, true]) {
    testWidgets('pre-play cue survives row recycling (cleared: $clear)', (
      tester,
    ) async {
      await show(tester);
      Future<void> recycle() async {
        rebuild(() => inList = false);
        await tester.pump();
        rebuild(() => inList = true);
        await tester.pump();
      }

      final bounds = tester.getRect(wave);
      await tester.tapAt(bounds.centerLeft + Offset(bounds.width * .25, 0));
      await tester.pump();
      await recycle();
      expect(find.text('0:25'), findsOneWidget);
      if (clear) {
        await tester.tapAt(tester.getRect(wave).centerLeft);
        await tester.pump();
        await recycle();
        expect(find.text('1:40'), findsOneWidget);
      }
      expect(created, 0);
      await tester.tap(play);
      await tester.pumpAndSettle();
      expect(player.seeks, clear ? isEmpty : [const Duration(seconds: 25)]);
      expect(player.resumes, 1);
    });
  }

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
    await tester.pumpAndSettle();
    expect(replay, findsOneWidget);
    rebuild(() => inList = false);
    await tester.pump();
    rebuild(() => inList = true);
    await tester.pump();
    expect(find.text('1:40'), findsOneWidget);
    expect(replay, findsOneWidget);
    rebuild(() => source = 'https://example.org/replacement');
    await tester.pump();
    expect(replay, findsNothing);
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
