import 'dart:async';
import 'package:azaman/screens/chat/media_viewer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages, replaces native playback in a widget test
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    show
        DataSource,
        VideoEvent,
        VideoEventType,
        VideoPlayerPlatform,
        VideoViewOptions;

class _Players extends VideoPlayerPlatform {
  final players = <StreamController<VideoEvent>>[];
  final playing = <int>{};
  final started = <int>[];
  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async {
    players.add(StreamController<VideoEvent>(onCancel: () async {}));
    return players.length;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) =>
      players[playerId - 1].stream;
  void ready(int id) => players[id - 1].add(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 12),
      size: const Size(300, 500),
    ),
  );
  @override
  Future<void> dispose(int playerId) async {
    playing.remove(playerId);
    await players[playerId - 1].close();
  }

  @override
  Future<void> play(int playerId) async {
    playing.add(playerId);
    started.add(playerId);
  }

  @override
  Future<void> pause(int playerId) async => playing.remove(playerId);
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.black);
}

Future<_Players> _open(WidgetTester t) async {
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  final saved = VideoPlayerPlatform.instance;
  final players = _Players();
  VideoPlayerPlatform.instance = players;
  addTearDown(() => VideoPlayerPlatform.instance = saved);
  await t.pumpWidget(
    const MaterialApp(
      home: MediaViewerScreen(
        heroTag: 'gallery',
        items: [
          MediaViewerItem(url: 'https://example.invalid/1.mp4', type: 'VIDEO'),
          MediaViewerItem(url: 'https://example.invalid/2.mp4', type: 'VIDEO'),
        ],
      ),
    ),
  );
  await t.pump();
  expect(players.players, hasLength(1));
  return players;
}

void main() {
  testWidgets('a partial swipe never starts the video on the next page', (
    t,
  ) async {
    final p = await _open(t);
    p.ready(1);
    await t.pump();
    final drag = await t.startGesture(const Offset(650, 280));
    await drag.moveBy(const Offset(-140, 0));
    await t.pump();
    await drag.moveBy(const Offset(-40, 0));
    await t.pump();
    expect(p.players, hasLength(1));
    expect(p.playing, {1});
    await drag.moveBy(const Offset(-430, 0));
    await t.pump();
    await drag.up();
    await t.pump();
    expect(p.playing, isEmpty);
    p.ready(2);
    await t.pump();
    expect(p.playing, {2});
    await t.pumpWidget(const SizedBox());
    await t.pump();
    expect(p.playing, isEmpty);
  });
  testWidgets(
    'an interrupted video does not start behind a route or on return',
    (t) async {
      final p = await _open(t);
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await t.pump();
      p.ready(1);
      await t.pump();
      expect(p.started, isEmpty);
      nav.pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(p.started, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('playback stops on background and stays quiet on resume', (
    t,
  ) async {
    final p = await _open(t);
    p.ready(1);
    await t.pump();
    expect(p.playing, {1});
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(p.playing, isEmpty);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(p.started, [1]);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('a failed clip offers retry in place with a fresh player', (
    t,
  ) async {
    final p = await _open(t);
    p.players.first.addError(
      PlatformException(code: 'offline', message: 'connection lost'),
    );
    await t.pump();
    await t.pump();
    await t.tap(find.textContaining('Try again'));
    await t.pump();
    expect(p.players, hasLength(2));
    p.ready(2);
    await t.pump();
    expect(p.playing, {2});
    await t.pumpWidget(const SizedBox());
  });
}
