// Storage and data: sizes are the measured ones or say they are not known, a
// clear measures again, and the two mobile data choices really hold fetching
// back.

import 'dart:async';
import 'dart:convert';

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
import 'package:azaman/services/chat_media_service.dart' show LinkPreview;
import 'package:azaman/services/phone_storage.dart';
import 'package:azaman/services/sticker_delivery.dart';
import 'package:azaman/widgets/sticker_sheet.dart' show StickerStorage;
import 'package:azaman/services/picture_cache.dart';
import 'package:azaman/utils/picture_size.dart';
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
    testWidgets('sticker controls open on demand and close on account change', (
      tester,
    ) async {
      final owner = ValueNotifier<String?>('member-one');
      addTearDown(owner.dispose);
      var reads = 0;
      await pump(tester, const StorageScreen(), [
        phoneStorageOwnerProvider.overrideWith((ref) {
          owner.addListener(ref.invalidateSelf);
          ref.onDispose(() => owner.removeListener(ref.invalidateSelf));
          return owner.value;
        }),
        phoneStorageProvider.overrideWith(
          (ref) async =>
              const PhoneStorage(chat: 0, stories: 0, pictures: 0, total: 0),
        ),
        installChatStickersProvider.overrideWith((_) async => false),
        stickerPackStorageProvider.overrideWith(
          (_) async => {
            'boys-club': (enabled: false, bytes: 0),
            'resistance-dog': (enabled: false, bytes: 0),
          },
        ),
        stickerStorageInfoProvider.overrideWith((_) async {
          reads++;
          return (enabled: false, bytes: 0);
        }),
      ]);
      final action = find.text('Manage sticker packs');
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      expect(reads, 0);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.byType(StickerStorage), findsOneWidget);
      expect(find.text('Resume downloads'), findsOneWidget);
      expect(reads, 1);
      owner.value = 'member-two';
      await tester.pumpAndSettle();
      expect(find.byType(StickerStorage), findsNothing);
      expect(action, findsOneWidget);
      owner.value = null;
      await tester.pumpAndSettle();
      expect(action, findsNothing);
    });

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

  test(
    'shared files and URL query text cannot inflate chat or story storage',
    () {
      const entries = [
        (url: '/chat/photo', file: 'shared'),
        (url: '/stories/photo', file: 'shared'),
        (url: '/profile?from=/chat/photo', file: 'avatar'),
        (url: '/chat/photo', file: 'chat'),
        (url: '/chat/photo', file: 'chat'),
      ];
      for (final rows in [entries, entries.reversed]) {
        expect(splitPictures(rows, (_) => 10), (chat: 10, stories: 0));
      }
    },
  );

  test('sizes in words', () {
    expect(sizeWords(0), '0 KB');
    expect(sizeWords(1500), '2 KB');
    expect(sizeWords(3 * _mb ~/ 2), '1.5 MB');
    expect(sizeWords(312 * _mb), '312 MB');
    expect(sizeWords(1536 * _mb), '1.5 GB');
  });

  test('saving data asks for half the width and a stronger squeeze', () {
    const base = 'https://res.cloudinary.com/x/image/upload/';
    expect(
      sizedPictureUrl('${base}v17/azaman/chat/images/1.jpg', 900, less: true),
      '${base}c_limit,f_auto,q_auto:eco,w_480/v17/azaman/chat/images/1.jpg',
    );
    for (final whole in [
      '${base}w_100,h_100/v17/a.jpg',
      '${base}s--abc--/v17/a.jpg',
      'https://elsewhere.example/a.jpg',
      'https://res.cloudinary.com/x/video/upload/a.mp4',
    ]) {
      expect(sizedPictureUrl(whole, 700, less: true), whole);
    }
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

    testWidgets('and the usual one on Wi-Fi', (tester) async {
      expect(await asked(tester, _wifi), isNot(contains('q_auto:eco')));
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
    final copy = MemoryImage(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      ),
    );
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
          cachedChatPictureProvider.overrideWith(
            (ref, url) async => saved ? copy : null,
          ),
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
      final local = find.byKey(const ValueKey('chat_photo_saved'));
      expect(local, findsOneWidget);
      final image = tester.widget<Image>(local).image as ResizeImage;
      expect(image.imageProvider, same(copy));
      expect(waiting, findsNothing);
      expect(picture, findsNothing);
    });

    testWidgets(
      'Wi-Fi only waits for a known connection even on the first frame',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          ChatPicturesNotifier.kKey: ChatPictures.wifiOnly.name,
        });
        final stream = StreamController<List<ConnectivityResult>>();
        final scope = ProviderContainer(
          overrides: [networkKindProvider.overrideWith((_) => stream.stream)],
        );
        addTearDown(() async {
          scope.dispose();
          await stream.close();
        });
        expect(scope.read(chatPicturesLoadProvider), isFalse);
        await tester.pump();
        expect(scope.read(chatPicturesProvider), ChatPictures.wifiOnly);
        expect(scope.read(chatPicturesLoadProvider), isFalse);
        for (final kind in [
          ConnectivityResult.none,
          ConnectivityResult.mobile,
          ConnectivityResult.other,
        ]) {
          stream.add([kind]);
          await tester.pump();
          expect(scope.read(chatPicturesLoadProvider), isFalse);
        }
        stream.add(_wifi);
        await tester.pump();
        expect(scope.read(chatPicturesLoadProvider), isTrue);
        stream.add(_mobile);
        await tester.pump();
        expect(scope.read(chatPicturesLoadProvider), isFalse);
        // Flush the standalone container's pending dependency refresh.
        await tester.pump(Duration.zero);
      },
    );

    testWidgets('a first install still loads pictures by default', (
      tester,
    ) async {
      final scope = ProviderContainer();
      addTearDown(scope.dispose);
      expect(scope.read(chatPicturesLoadProvider), isFalse);
      await tester.pump();
      expect(scope.read(chatPicturesLoadProvider), isTrue);
      await tester.pump(Duration.zero);
    });

    testWidgets(
      'saved link preview and unsized photo never fall back to network after a clear',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          ChatPicturesNotifier.kKey: ChatPictures.off.name,
        });
        const url =
            'https://res.cloudinary.com/test/image/upload/v1/chat/test.png';
        var cleared = false;
        await pump(
          tester,
          const Scaffold(
            body: Column(
              children: [
                ChatMediaBubble(
                  isMe: false,
                  payload: ChatMediaPayload(type: 'IMAGE', url: url),
                ),
                ChatMediaBubble(
                  isMe: false,
                  payload: ChatMediaPayload(
                    type: 'LINK',
                    url: 'https://example.com',
                    linkPreview: LinkPreview(
                      url: 'https://example.com',
                      image: url,
                      title: 'Menu',
                    ),
                  ),
                ),
              ],
            ),
          ),
          [
            cachedChatPictureProvider.overrideWith(
              (ref, key) async => cleared ? null : copy,
            ),
          ],
        );
        expect(find.byKey(const ValueKey('chat_link_saved')), findsOneWidget);
        expect(find.byKey(const ValueKey('chat_photo_saved')), findsOneWidget);
        expect(picture, findsNothing);
        cleared = true;
        ProviderScope.containerOf(
          tester.element(find.byType(Scaffold)),
          listen: false,
        ).invalidate(cachedChatPictureProvider);
        await tester.pump();
        await tester.pump();
        expect(find.byKey(const ValueKey('chat_link_saved')), findsNothing);
        expect(waiting, findsOneWidget);
        expect(picture, findsNothing);
      },
    );
  });
}
