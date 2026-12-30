import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/chat_profile_provider.dart';
import 'package:azaman/screens/chat/media_viewer_screen.dart';
import 'package:azaman/screens/chat_profile_screen.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages, replaces the native player in widget tests
import 'package:video_player_platform_interface/video_player_platform_interface.dart'
    show DataSource, VideoEvent, VideoPlayerPlatform;

VaultItem _item(
  String type,
  String? url, {
  String source = 'DIRECT',
  String id = 'item',
  DateTime? expiresAt,
}) => VaultItem(
  source: source,
  id: id,
  senderId: 1,
  type: type,
  createdAt: DateTime.utc(2026),
  mediaUrl: url,
  content: 'Caption',
  expiresAt: expiresAt,
);

class _Videos extends VideoPlayerPlatform {
  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => const Stream.empty();
  @override
  Future<void> dispose(int playerId) async {}
}

class _Member extends AuthProvider {
  @override
  User? user;
  @override
  bool get isAuthenticated => user != null;
  @override
  bool sessionUnconfirmed = false;

  void select(String id) {
    user = User.fromJson({
      'id': id,
      'username': id,
      'token': 'test',
      'role': 'USER',
    });
    notifyListeners();
  }
}

class _NoService extends Fake implements ChatProfileService {}

class _GroupGallery extends ChatProfileNotifier {
  _GroupGallery() : super('f', _NoService(), isGroup: true);

  int reads = 0;
  int older = 0;

  @override
  Future<void> primeAll() async {
    reads++;
    state = const ChatProfileState(mediaLoading: true, docsLoading: true);
  }

  void offline() {
    state = const ChatProfileState(mediaError: 'private', docsError: 'private');
  }

  void grant() {
    state = ChatProfileState(
      groupAccess: true,
      mediaItems: [
        VaultItem(
          id: 'group-video',
          groupId: 'f',
          source: 'GROUP',
          type: 'VIDEO',
          mediaUrl: '/group.mp4',
          senderId: 3,
          createdAt: DateTime.utc(2026),
        ),
      ],
      docsHasMore: true,
    );
  }

  @override
  Future<void> loadMoreDocsLinks() async {
    older++;
    state = state.copyWith(
      docsHasMore: false,
      docsLinkItems: [
        VaultItem(
          id: 'group-link',
          groupId: 'f',
          source: 'GROUP',
          type: 'LINK',
          senderId: 3,
          content: 'https://example.org/group',
          createdAt: DateTime.utc(2026),
        ),
      ],
    );
  }

  void revoke() {
    // Even if an old row is still in memory it must no longer be usable.
    state = state.copyWith(groupAccess: false, error: 'private');
  }
}

Future<void> _openGroup(
  WidgetTester tester,
  _Member member,
  _GroupGallery Function() files,
) async {
  final original = VideoPlayerPlatform.instance;
  VideoPlayerPlatform.instance = _Videos();
  addTearDown(() => VideoPlayerPlatform.instance = original);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith((_) => member),
        chatProfileProvider.overrideWith(
          (_, _) => throw StateError('Wrong vault'),
        ),
        groupFilesProvider.overrideWith((_, id) {
          expect(id, 'f');
          return files();
        }),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: GroupFilesTabs(groupId: 'f', account: '1'),
        ),
      ),
    ),
  );
  await tester.pump();
}

class _Gallery extends ChatProfileNotifier {
  _Gallery() : super('f', _NoService()) {
    state = ChatProfileState(
      profile: ChatProfileResponse.fromJson({
        'friendshipId': 'f',
        'friendSince': '2025-01-01',
        'friend': {'id': 3, 'username': 'Ama', 'createdAt': '2025-01-01'},
      }),
      mediaItems: [one, two],
    );
  }

  final one = _item('VIDEO', '/one.mp4', id: 'one');
  final two = _item('VIDEO', '/two.mp4', id: 'two');
  final three = _item('VIDEO', '/three.mp4', id: 'three');

  void updateItems(List<VaultItem> items) {
    state = state.copyWith(mediaItems: items);
  }

  @override
  Future<void> primeAll() async {}
}

Future<void> _viewSecond(
  WidgetTester tester,
  _Gallery gallery,
  _Member account,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 960);
  addTearDown(tester.view.reset);
  final original = VideoPlayerPlatform.instance;
  VideoPlayerPlatform.instance = _Videos();
  addTearDown(() => VideoPlayerPlatform.instance = original);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        chatProfileProvider.overrideWith((_, _) => gallery),
        authProvider.overrideWith((_) => account),
      ],
      child: const MaterialApp(
        home: ChatProfileScreen(friendshipId: 'f', fallbackUsername: 'Ama'),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.bySemanticsLabel('Open video').last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  expect(find.text('2 / 2'), findsOneWidget);
}

void main() {
  testWidgets('an unconfirmed session cannot even start a group read', (
    tester,
  ) async {
    final member = _Member()
      ..select('1')
      ..sessionUnconfirmed = true;
    await _openGroup(
      tester,
      member,
      () => throw StateError('Access before confirmation'),
    );
    expect(
      find.text('These group files are no longer available.'),
      findsOneWidget,
    );
    expect(find.byType(TabBar), findsNothing);
  });

  testWidgets(
    'group files wait for access, retry, page and close on account change',
    (tester) async {
      final member = _Member()..select('1');
      final gallery = _GroupGallery();
      await _openGroup(tester, member, () => gallery);
      expect(gallery.reads, 1);
      expect(find.byType(TabBar), findsNothing);
      gallery.offline();
      await tester.pump();
      expect(find.textContaining('private'), findsNothing);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(gallery.reads, 2);
      gallery.grant();
      await tester.pump();
      expect(find.bySemanticsLabel('Open video'), findsOneWidget);
      expect(tester.widget<TabBar>(find.byType(TabBar)).tabs, hasLength(2));
      await tester.tap(find.text('Docs & Links'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show older documents and links'));
      await tester.pump();
      expect(gallery.older, 1);
      expect(find.text('https://example.org/group'), findsOneWidget);
      member.select('2');
      await tester.pump();
      expect(find.text('https://example.org/group'), findsNothing);
      expect(find.byType(TabBar), findsNothing);
      expect(gallery.reads, 2);
    },
  );

  testWidgets('group membership loss withdraws the viewer and stops export', (
    tester,
  ) async {
    final gallery = _GroupGallery();
    await _openGroup(tester, _Member()..select('1'), () => gallery);
    gallery.grant();
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Open video'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    final screen = tester.widget<MediaViewerScreen>(
      find.byType(MediaViewerScreen),
    );
    expect(screen.items.single.url, endsWith('/group.mp4'));
    expect(screen.canExport!(screen.items.single), isTrue);
    gallery.revoke();
    expect(screen.canExport!(screen.items.single), isFalse);
    await tester.pump();
    expect(find.byType(MediaViewerScreen), findsNothing);
    expect(find.text('This media is no longer available.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.text('These group files are no longer available.'),
      findsOneWidget,
    );
    expect(find.textContaining('private'), findsNothing);
    expect(find.byType(TabBar), findsNothing);
  });

  test('expired media never reaches the shared gallery', () {
    expect(
      sharedChatGallery([
        _item('IMAGE', '/past.jpg', expiresAt: DateTime.utc(2000)),
        _item('VIDEO', '/past.mp4', expiresAt: DateTime.utc(2000)),
      ]),
      isEmpty,
    );
  });

  testWidgets(
    'adding a page preserves the open order and removals keep the selected media',
    (tester) async {
      final gallery = _Gallery();
      await _viewSecond(tester, gallery, _Member()..select('1'));
      final viewer = find.byType(MediaViewerScreen);
      gallery.updateItems([gallery.one, gallery.two, gallery.three]);
      await tester.pump();
      expect(find.text('2 / 2'), findsOneWidget);
      gallery.updateItems([gallery.two, gallery.three]);
      await tester.pump();
      final screen = tester.widget<MediaViewerScreen>(viewer);
      expect(screen.initialIndex, 0);
      expect(screen.items.single.url, endsWith('/two.mp4'));
      expect(screen.canExport!(screen.items.single), isTrue);
      gallery.updateItems([gallery.three]);
      expect(screen.canExport!(screen.items.single), isFalse);
      await tester.pump();
      expect(viewer, findsNothing);
      expect(find.text('This media is no longer available.'), findsOneWidget);
    },
  );

  testWidgets(
    'changing account hides the open media without dismissing another route',
    (tester) async {
      final account = _Member()..select('1');
      await _viewSecond(tester, _Gallery(), account);
      final viewer = find.byType(MediaViewerScreen);
      final screen = tester.widget<MediaViewerScreen>(viewer);
      showDialog<void>(
        context: tester.element(viewer),
        builder: (_) => const AlertDialog(title: Text('Another dialog')),
      );
      await tester.pump();
      account.select('2');
      expect(screen.canExport!(screen.items.last), isFalse);
      await tester.pump();
      expect(find.text('Another dialog'), findsOneWidget);
      expect(viewer, findsNothing);
      expect(find.text('This media is no longer available.'), findsOneWidget);
    },
  );

  test(
    'profile gallery keeps order and ticket markers while skipping unsupported files',
    () {
      final items = sharedChatGallery([
        _item('IMAGE', '/media/one.jpg'),
        _item('DOCUMENT', '/media/notes.pdf'),
        _item('IMAGE', null),
        _item('VIDEO', 'https://example.org/two.mp4?x=1', source: 'TICKET'),
        _item('IMAGE', '//other.example/path'),
        _item('IMAGE', 'file:///photo'),
      ]);
      expect(items, hasLength(2));
      expect(items.first.media.url, endsWith('/media/one.jpg'));
      expect(items.first.ticket, isFalse);
      expect(items.last.media.url, 'https://example.org/two.mp4?x=1');
      expect(items.last.ticket, isTrue);
      expect(items.last.media.caption, 'Caption');
    },
  );
  test('shared links open only web addresses with a host', () {
    for (final invalid in [
      '',
      'file:///document',
      '//example.org',
      'mailto:name@example.org',
      'https://user@example.org',
      'https:invalid',
    ]) {
      expect(sharedWebLink(invalid), isNull);
    }
    expect(sharedWebLink(' https://example.org/path ')?.host, 'example.org');
  });
}
