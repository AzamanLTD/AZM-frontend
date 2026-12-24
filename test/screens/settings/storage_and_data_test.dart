// Storage and data: sizes are the measured ones or say they are not known, a
// clear measures again, and the two mobile data choices really hold fetching
// back.

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/storage_screen.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/utils/lighter_picture.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/chat_media_bubble.dart';
import 'package:azaman/widgets/stories/viewer/story_viewer_screen.dart';

const _mb = 1024 * 1024;
const _mobile = [ConnectivityResult.mobile];
const _wifi = [ConnectivityResult.wifi];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Override network(List<ConnectivityResult> now) =>
      networkKindProvider.overrideWith((ref) => Stream.value(now));

  Future<void> pump(
    WidgetTester tester,
    Widget home,
    List<Override> overrides,
  ) async {
    final theme = ThemeProvider();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [themeProvider.overrideWith((ref) => theme), ...overrides],
        child: MaterialApp(home: home),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
  }

  group('the page', () {
    testWidgets('shows what was measured and measures again after a clear', (
      tester,
    ) async {
      var cleared = false;
      await pump(tester, const StorageScreen(), [
        phoneStorageProvider.overrideWith(
          (ref) async => cleared
              ? const PhoneStorage(
                  chat: 0,
                  stories: 0,
                  pictures: 0,
                  total: 37 * _mb,
                )
              : const PhoneStorage(
                  chat: 214 * _mb,
                  stories: 61 * _mb,
                  pictures: 280 * _mb,
                  total: 312 * _mb,
                ),
        ),
        clearSavedPicturesProvider.overrideWithValue(() async {
          cleared = true;
          return 280 * _mb;
        }),
      ]);
      expect(find.text('312 MB on this phone'), findsOneWidget);
      expect(find.text('Chat pictures 214 MB'), findsOneWidget);
      expect(find.text('Stories 61 MB'), findsOneWidget);
      expect(find.text('Other 37 MB'), findsOneWidget);

      await tester.tap(find.text('Clear 280 MB'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Freed 280.0 MB of storage.'), findsOneWidget);
      expect(find.text('37 MB on this phone'), findsOneWidget);
      expect(find.text('There are none on this phone.'), findsOneWidget);
    });

    testWidgets('a size that is not known is not shown as nothing', (
      tester,
    ) async {
      final answer = Completer<PhoneStorage>();
      await pump(tester, const StorageScreen(), [
        phoneStorageProvider.overrideWith((ref) => answer.future),
      ]);
      expect(find.text('Measuring…'), findsOneWidget);
      answer.completeError(StateError('no folder'));
      await tester.pump();
      await tester.pump();
      expect(
        find.text('We could not measure what is on this phone.'),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
      expect(find.textContaining('0 KB'), findsNothing);
    });

    testWidgets('both choices are kept', (tester) async {
      await pump(tester, const StorageScreen(), [
        phoneStorageProvider.overrideWith(
          (ref) async => throw StateError('no folder'),
        ),
      ]);
      await tester.tap(find.text('Use less data'));
      await tester.tap(find.text('Wi-Fi only'));
      await tester.pump(const Duration(milliseconds: 300));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(UseLessDataNotifier.kKey), isTrue);
      expect(prefs.getString(ChatPicturesNotifier.kKey), 'wifiOnly');
      expect(
        find.text('On mobile data, tap a picture to load it.'),
        findsOneWidget,
      );
    });
  });

  test('saved pictures are told apart by where they came from', () {
    const store = 'https://res.cloudinary.com/x/image/upload/v1/azaman';
    final sizes = {'a': 10, 'b': 5, 'c': 3};
    expect(
      splitPictures([
        (url: '$store/chat/images/1.jpg', file: 'a'),
        (url: '$store/stories/1.jpg', file: 'b'),
        (url: '$store/users/avatars/1.jpg', file: 'c'),
        (url: '$store/chat/images/2.jpg', file: 'gone'),
      ], (f) => sizes[f] ?? 0),
      (chat: 10, stories: 5),
    );
  });

  test('sizes in words', () {
    expect(sizeWords(0), '0 KB');
    expect(sizeWords(1500), '2 KB');
    expect(sizeWords(3 * _mb ~/ 2), '1.5 MB');
    expect(sizeWords(312 * _mb), '312 MB');
    expect(sizeWords(1536 * _mb), '1.5 GB');
  });

  test('a smaller copy is asked for only where the store can make one', () {
    const base = 'https://res.cloudinary.com/x/image/upload/';
    expect(
      lighterPictureUrl('${base}v17/azaman/chat/images/1.jpg', 700),
      '${base}c_limit,w_720,q_auto:eco/v17/azaman/chat/images/1.jpg',
    );
    expect(
      lighterPictureUrl('${base}v17/a.jpg', 5000),
      '${base}c_limit,w_1080,q_auto:eco/v17/a.jpg',
    );
    expect(lighterPictureUrl('${base}w_100,h_100/v17/a.jpg', 700), isNull);
    expect(lighterPictureUrl('${base}s--abc--/v17/a.jpg', 700), isNull);
    expect(lighterPictureUrl('https://elsewhere.example/a.jpg', 700), isNull);
    expect(
      lighterPictureUrl('https://res.cloudinary.com/x/video/upload/a.mp4', 700),
      isNull,
    );
  });

  test('only a phone on its own network counts as mobile data', () {
    expect(onMobileData(_mobile), isTrue);
    expect(
      onMobileData([ConnectivityResult.mobile, ConnectivityResult.vpn]),
      isTrue,
    );
    expect(
      onMobileData([ConnectivityResult.mobile, ConnectivityResult.wifi]),
      isFalse,
    );
    expect(onMobileData(_wifi), isFalse);
    expect(onMobileData(const []), isFalse);
  });

  group('use less data', () {
    const url = 'https://res.cloudinary.com/x/image/upload/v1/a.jpg';
    Future<String> asked(
      WidgetTester tester,
      List<ConnectivityResult> now,
    ) async {
      SharedPreferences.setMockInitialValues({UseLessDataNotifier.kKey: true});
      await pump(
        tester,
        const AzamanNetworkImage(imageUrl: url, width: 200, height: 200),
        [network(now)],
      );
      return tester
          .widget<CachedNetworkImage>(find.byType(CachedNetworkImage).first)
          .imageUrl;
    }

    testWidgets('fetches a smaller copy on mobile data', (tester) async {
      expect(await asked(tester, _mobile), contains('q_auto:eco'));
    });

    testWidgets('and the picture itself on Wi-Fi', (tester) async {
      expect(await asked(tester, _wifi), url);
    });

    testWidgets('a story video waits for a tap and the story stands still', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({UseLessDataNotifier.kKey: true});
      StoryItem item(String id, String type) => StoryItem(
        id: id,
        mediaUrl: 'https://cdn.example.com/$id',
        mediaType: type,
        durationSeconds: 5,
        boosted: false,
        seen: false,
        createdAt: DateTime(2026, 10, 1),
      );
      final container = ProviderContainer(
        overrides: [
          network(_mobile),
          themeProvider.overrideWith((ref) => ThemeProvider()),
        ],
      );
      addTearDown(container.dispose);
      container.listen(fetchLessProvider, (_, _) {});
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(container.read(fetchLessProvider), isTrue);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: StoryViewerScreen(
              heroTag: null,
              groups: [
                StoryGroup(
                  authorId: 7,
                  authorUsername: 'ama',
                  hasUnseen: true,
                  isBoosted: false,
                  stories: [item('v.mp4', 'VIDEO'), item('p.jpg', 'IMAGE')],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Tap to play'), findsOneWidget);
      // Well past the five seconds: it has not moved on by itself.
      await tester.pump(const Duration(seconds: 8));
      expect(find.text('Tap to play'), findsOneWidget);

      await tester.tap(find.text('Tap to play'));
      await tester.pump();
      expect(find.text('Tap to play'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('pictures in chats', () {
    const photo = ChatMediaPayload(
      type: 'IMAGE',
      url: 'https://cdn.example.com/a.jpg',
      size: 240 * 1024,
      width: 900,
      height: 1200,
    );
    Future<void> show(
      WidgetTester tester,
      ChatPictures choice,
      List<ConnectivityResult> now, {
      bool saved = false,
    }) {
      SharedPreferences.setMockInitialValues({
        ChatPicturesNotifier.kKey: choice.name,
      });
      return pump(
        tester,
        const Scaffold(
          body: Center(child: ChatMediaBubble(payload: photo, isMe: false)),
        ),
        [
          network(now),
          pictureSavedProvider.overrideWith((ref, url) async => saved),
        ],
      );
    }

    final waiting = find.byKey(const ValueKey('chat_photo_waiting'));
    final picture = find.byType(CachedNetworkImage);

    testWidgets('Wi-Fi only waits on mobile data, and a tap loads it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await show(tester, ChatPictures.wifiOnly, _mobile);
      expect(waiting, findsOneWidget);
      expect(picture, findsNothing);
      expect(find.text('Tap to load, 240.0 KB'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Photo, 240.0 KB, not loaded. Tap to load'),
        findsOneWidget,
      );
      await tester.tap(waiting);
      await tester.pump();
      expect(waiting, findsNothing);
      expect(picture, findsOneWidget);
      handle.dispose();
    });

    testWidgets('Wi-Fi only loads on Wi-Fi', (tester) async {
      await show(tester, ChatPictures.wifiOnly, _wifi);
      expect(picture, findsOneWidget);
    });

    testWidgets('Off waits on Wi-Fi too', (tester) async {
      await show(tester, ChatPictures.off, _wifi);
      expect(waiting, findsOneWidget);
    });

    testWidgets('one that is on the phone already is shown', (tester) async {
      await show(tester, ChatPictures.off, _mobile, saved: true);
      expect(picture, findsOneWidget);
    });
  });
}
