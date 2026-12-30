// The chat profile's error state speaks to the member: a plain sentence and a
// Retry action. Raw exception text never reaches the screen.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/chat_profile_provider.dart';
import 'package:azaman/screens/chat_profile_screen.dart';
import 'package:azaman/services/chat_profile_service.dart';

class _NoService implements ChatProfileService {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ReadyNotifier extends ChatProfileNotifier {
  _ReadyNotifier(String id) : super(id, _NoService()) {
    state = ChatProfileState(
      profile: ChatProfileResponse.fromJson({
        'friendshipId': id,
        'friendSince': '2025-01-01',
        'friend': {'id': 3, 'username': 'Ama', 'createdAt': '2025-01-01'},
      }),
      mediaError: 'offline',
    );
  }
  @override
  Future<void> primeAll() async {}
}

class _FailingNotifier extends ChatProfileNotifier {
  _FailingNotifier(String id, String raw) : super(id, _NoService()) {
    state = ChatProfileState(error: raw);
  }

  int retries = 0;

  @override
  Future<void> primeAll() async {
    retries++;
  }
}

class _PagedNotifier extends _ReadyNotifier {
  _PagedNotifier(super.id) {
    state = state.copyWith(
      mediaHasMore: true,
      docsHasMore: true,
      clearMediaError: true,
      docsLinkItems: [_link('recent')],
    );
  }

  static VaultItem _link(String id) => VaultItem(
    source: 'DIRECT',
    id: id,
    senderId: 3,
    type: 'LINK',
    content: 'https://example.org/$id',
    createdAt: DateTime.utc(2026),
  );

  int mediaCalls = 0;
  int docsCalls = 0;

  void expireDocs() {
    state = state.copyWith(
      docsLinkItems: [
        VaultItem(
          source: 'DIRECT',
          id: 'expired',
          senderId: 3,
          type: 'LINK',
          content: 'https://example.org/expired',
          createdAt: DateTime.utc(1999),
          expiresAt: DateTime.utc(2000),
        ),
      ],
    );
  }

  @override
  Future<void> loadMoreMedia() async {
    mediaCalls++;
    state = state.copyWith(mediaLoadingMore: true, clearMediaError: true);
  }

  void failMedia() {
    state = state.copyWith(mediaLoadingMore: false, mediaError: 'private');
  }

  void finishMedia() {
    state = state.copyWith(
      mediaLoadingMore: false,
      mediaHasMore: false,
      mediaItems: [
        VaultItem(
          source: 'TICKET',
          id: 'v',
          senderId: 3,
          type: 'VIDEO',
          mediaUrl: '/video.mp4',
          createdAt: DateTime.utc(2026),
        ),
      ],
    );
  }

  @override
  Future<void> loadMoreDocsLinks() async {
    if (++docsCalls == 1) {
      state = state.copyWith(docsError: 'private');
      return;
    }
    state = state.copyWith(
      clearDocsError: true,
      docsHasMore: false,
      docsLinkItems: [...state.docsLinkItems, _link('older')],
    );
  }
}

Future<_PagedNotifier> _openPaged(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 960);
  addTearDown(tester.view.reset);
  final notifier = _PagedNotifier('f');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [chatProfileProvider.overrideWith((_, _) => notifier)],
      child: const MaterialApp(
        home: ChatProfileScreen(friendshipId: 'f', fallbackUsername: 'Ama'),
      ),
    ),
  );
  await tester.pump();
  return notifier;
}

void main() {
  testWidgets('a filtered media page still offers older items and retry', (
    tester,
  ) async {
    final notifier = await _openPaged(tester);
    final older = find.widgetWithText(OutlinedButton, 'Show older media');
    expect(find.text('No shared media yet.'), findsNothing);
    expect(tester.getSize(older).height, greaterThanOrEqualTo(48));
    await tester.tap(older);
    await tester.pump();
    expect(notifier.mediaCalls, 1);
    expect(older, findsNothing);
    notifier.failMedia();
    await tester.pump();
    expect(find.textContaining('private'), findsNothing);
    await tester.tap(find.textContaining('Retry'));
    await tester.pump();
    expect(notifier.mediaCalls, 2);
    notifier.finishMedia();
    await tester.pump();
    expect(older, findsNothing);
    expect(find.text('TICKET'), findsOneWidget);
    expect(find.bySemanticsLabel('Open video from ticket'), findsOneWidget);
    expect(notifier.docsCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('older links stay reachable after every current link expires', (
    tester,
  ) async {
    final notifier = await _openPaged(tester);
    notifier.expireDocs();
    await tester.tap(find.text('Docs & Links'));
    await tester.pumpAndSettle();
    expect(find.text('https://example.org/expired'), findsNothing);
    expect(find.text('No shared documents or links yet.'), findsNothing);
    await tester.tap(find.text('Show older documents and links'));
    await tester.pump();
    await tester.tap(find.textContaining('Retry'));
    await tester.pump();
    expect(find.text('https://example.org/expired'), findsNothing);
    expect(find.text('https://example.org/older'), findsOneWidget);
    expect(notifier.docsCalls, 2);
  });

  testWidgets(
    'a failed docs page keeps prior links and retries only that tab',
    (tester) async {
      final notifier = await _openPaged(tester);
      await tester.tap(find.text('Docs & Links'));
      await tester.pumpAndSettle();
      final older = find.widgetWithText(
        OutlinedButton,
        'Show older documents and links',
      );
      expect(tester.getSize(older).height, greaterThanOrEqualTo(48));
      await tester.tap(older);
      await tester.pump();
      expect(find.text('https://example.org/recent'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      await tester.tap(find.textContaining('Retry'));
      await tester.pump();
      expect(find.text('https://example.org/recent'), findsOneWidget);
      expect(find.text('https://example.org/older'), findsOneWidget);
      expect(older, findsNothing);
      expect(notifier.docsCalls, 2);
      expect(notifier.mediaCalls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'short profile scrolls to accessible tabs and failed media is not empty at $scale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              chatProfileProvider.overrideWith((ref, id) => _ReadyNotifier(id)),
            ],
            child: MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(320, 568),
                  textScaler: TextScaler.linear(scale),
                ),
                child: const ChatProfileScreen(
                  friendshipId: 'f',
                  fallbackUsername: 'Ama',
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final tabs = find.byType(TabBar);
        // With large text the tab strip may begin below the fold.
        final top = scale == 1 ? tester.getTopLeft(tabs).dy : 568.0;
        await tester.dragFrom(const Offset(165, 490), const Offset(0, -460));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(tabs).dy, lessThan(top));
        expect(tester.getSize(tabs).height, greaterThanOrEqualTo(48));
        expect(find.text('Could not load media'), findsOneWidget);
        expect(find.text('No shared media yet.'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('offline failures read as a connection sentence', () {
    expect(
      chatProfileErrorMessage(
        "SocketException: Failed host lookup: 'api.example.com'",
      ),
      'Check your connection and try again.',
    );
  });

  test('anything else reads as a generic sentence, never the raw text', () {
    final shown = chatProfileErrorMessage(
      "Exception: type 'Null' is not a subtype of type 'String'",
    );
    expect(shown, isNot(contains('Exception')));
    expect(shown, isNot(contains('subtype')));
    expect(chatProfileErrorMessage(null), isNotEmpty);
  });

  testWidgets('the error state shows a plain sentence and a working Retry', (
    tester,
  ) async {
    late _FailingNotifier notifier;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          chatProfileProvider.overrideWith((ref, id) {
            return notifier = _FailingNotifier(
              id,
              "SocketException: Failed host lookup: 'api.example.com' "
              '(OS Error: No address associated with hostname, errno = 7)',
            );
          }),
        ],
        child: const MaterialApp(
          home: ChatProfileScreen(
            friendshipId: 'f-1',
            fallbackUsername: 'Bella',
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Could not load profile'), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);
    expect(find.textContaining('SocketException'), findsNothing);
    expect(find.textContaining('errno'), findsNothing);

    final before = notifier.retries;
    await tester.tap(find.byKey(const ValueKey('chat-profile-retry')));
    await tester.pump();
    expect(notifier.retries, before + 1);
  });
}
