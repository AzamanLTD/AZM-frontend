// Searching in the chat list finds chats by name, messages by their words and
// people to add, and opens each in its own place.
import 'package:shared_preferences/shared_preferences.dart';
import 'package:azaman/providers/hide_archive_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/friends/friends_hub_screen.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_server_fake.dart';
import '../../support/fixed_tier_support.dart';

class _People extends FriendProvider {
  _People(super.ref) {
    friends = [
      _friend('f1', friend, 'ama_b', 'Ama Boateng', nickname: 'Big Sis'),
      _friend('f2', 3, 'kofi', 'Kofi Mensah', archived: true),
    ];
  }

  static Map<String, dynamic> _friend(
    String id,
    int userId,
    String username,
    String name, {
    String? nickname,
    bool archived = false,
  }) => {
    'friendshipId': id,
    'nickname': nickname,
    'archived': archived,
    'friend': {'id': userId, 'username': username, 'displayName': name},
    'unreadCount': 0,
  };

  bool failing = false;
  bool _read = false;
  List<Map<String, dynamic>> _saved = const [];

  @override
  bool get friendsRead => _read;

  @override
  List<Map<String, dynamic>> get offlineFriends => _saved;

  void showSaved() {
    _saved = friends;
    friends = [];
    friendsFailed = true;
    notifyListeners();
  }

  void confirmEmpty() {
    _read = true;
    friendsFailed = false;
    notifyListeners();
  }

  @override
  Future<void> refreshAll() async {}
  @override
  Future<void> fetchFriends({bool quiet = false}) async {}
  @override
  Future<void> fetchUnreadCount() async {}

  @override
  Future<void> searchUsers(String query) async {
    searchError = failing ? 'no' : null;
    searchResults = [
      if (!failing) ...[
        // A friend is already under Chats; not twice.
        {
          'id': friend,
          'username': 'ama_b',
          'displayName': 'Ama Boateng',
          'friendshipStatus': 'ACCEPTED',
        },
        {'id': 40, 'username': 'amakye', 'displayName': 'Amakye'},
      ],
    ];
    notifyListeners();
  }
}

class _Feed extends StoryFeedNotifier {
  _Feed() {
    state = const AsyncValue.data([]);
  }
  @override
  Future<void> load() async {}
}

class _Groups extends GroupListNotifier {
  @override
  Future<List<GroupSummary>> build() async => [
    GroupSummary(
      id: 'g1',
      name: 'Amanfro hikers',
      status: 'ACTIVE',
      members: const [],
      updatedAt: DateTime(2025, 12, 1),
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;
  late _People people;

  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    server = FakeChatServer()
      ..add(1, 60)
      ..person = {'id': friend, 'username': 'ama_b'};
    prepareChat();
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> openHub(WidgetTester tester, {AzTier? tier}) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (tier != null) fixedTier(tier),
          authProvider.overrideWith((ref) => SignedInMember()),
          friendProvider.overrideWith((ref) => people = _People(ref)),
          storyFeedProvider.overrideWith((ref) => _Feed()),
          groupListProvider.overrideWith(_Groups.new),
        ],
        child: const MaterialApp(home: FriendsHubScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1500));
    await settle(tester);
  }

  testWidgets(
    'Still expands inbox search immediately without moving the field',
    (tester) async {
      await openHub(tester, tier: AzTier.still);
      await tester.tap(find.byKey(const ValueKey('inbox_search_button')));
      await tester.pump();
      final field = find.byKey(const ValueKey('inbox_search_field'));
      final first = tester.getRect(field);
      expect(first.width, greaterThan(240));
      await settle(tester);
      expect(tester.getRect(field), first);
    },
  );

  Future<void> search(WidgetTester tester, String words) async {
    await openHub(tester);
    await tester.tap(find.byKey(const ValueKey('inbox_search_button')));
    await settle(tester);
    await tester.enterText(find.byType(TextField), words);
    await settle(tester);
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }

  testWidgets(
    'saved friends support Archive and open without payment or swipe actions',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await openHub(tester);
      people.showSaved();
      await settle(tester);
      final saved = find.byKey(const ValueKey('inbox_offline_friend_f1'));
      expect(saved, findsOneWidget);
      expect(find.byKey(const ValueKey('inbox_swipe_friend_f1')), findsNothing);
      expect(find.text('Kofi Mensah'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('inbox_archived_row')));
      await settle(tester);
      expect(saved, findsNothing);
      expect(
        find.byKey(const ValueKey('inbox_offline_friend_f2')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('inbox_swipe_friend_f2')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('inbox_archive_back')));
      await settle(tester);
      await tester.tap(saved);
      await settle(tester);
      final page = tester.widget<FriendChatScreen>(
        find.byType(FriendChatScreen),
      );
      expect(page.friendshipId, 'f1');
      expect(page.startAction, isNull);
      await end(tester);
    },
  );

  testWidgets('a confirmed empty list replaces the saved personal rows', (
    tester,
  ) async {
    await openHub(tester);
    people.showSaved();
    await settle(tester);
    expect(find.text('Big Sis'), findsOneWidget);
    people.confirmEmpty();
    await settle(tester);
    expect(find.text('Big Sis'), findsNothing);
    expect(find.byKey(const ValueKey('inbox_archived_row')), findsNothing);
    expect(find.text('Amanfro hikers'), findsOneWidget);
    await end(tester);
  });

  testWidgets('Hidden Archive stays reachable after reopening Chats', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => SharedPreferences.setMockInitialValues({}));
    await openHub(tester);
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(FriendsHubScreen)),
      listen: false,
    );
    await scope.read(hideArchiveProvider.notifier).set(true);
    await end(tester);
    await openHub(tester);
    expect(find.byKey(const ValueKey('inbox_archived_row')), findsNothing);
    await tester.drag(
      find.byKey(const ValueKey('inbox_scroll')),
      const Offset(0, 142),
    );
    await settle(tester);
    expect(find.text('Kofi Mensah'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('inbox_archive_back')));
    await settle(tester);
    expect(find.text('Big Sis'), findsOneWidget);
    expect(find.byKey(const ValueKey('inbox_archived_row')), findsNothing);
    await end(tester);
  });
  testWidgets(
    'Archive has its own list and returns to Personal after a deliberate pull',
    (tester) async {
      await openHub(tester);
      final list = find.byKey(const ValueKey('inbox_scroll'));
      final archive = find.byKey(const ValueKey('inbox_archived_row'));
      final back = find.byKey(const ValueKey('inbox_archive_back'));
      expect(archive, findsOneWidget);
      expect(find.text('Big Sis'), findsOneWidget);
      expect(find.text('Kofi Mensah'), findsNothing);
      await tester.drag(list, const Offset(0, 44));
      await settle(tester);
      expect(back, findsNothing);
      await tester.drag(list, const Offset(0, 142));
      await settle(tester);
      expect(back, findsOneWidget);
      expect(find.text('Kofi Mensah'), findsOneWidget);
      expect(find.text('Big Sis'), findsNothing);
      await tester.tap(back);
      await settle(tester);
      expect(find.text('Big Sis'), findsOneWidget);
      await tester.tap(archive);
      await settle(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(back, findsNothing);
      await end(tester);
    },
  );

  Finder chat(String key) => find.byKey(ValueKey('search-chat-$key'));

  testWidgets('chats by nickname, real name and group name; a person who is '
      'already a friend is listed once', (tester) async {
    await search(tester, 'ama');
    expect(find.text('Your chats'), findsOneWidget);
    expect(chat('friend-f1'), findsOneWidget);
    expect(chat('group-g1'), findsOneWidget);
    expect(chat('friend-f2'), findsNothing);
    expect(find.byKey(const ValueKey('search-person-2')), findsNothing);
    expect(find.byKey(const ValueKey('search-person-40')), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'big');
    await settle(tester);
    expect(chat('friend-f1'), findsOneWidget);

    // One letter already finds chats on the phone, archived ones too.
    await tester.enterText(find.byType(TextField), 'k');
    await settle(tester);
    expect(chat('friend-f2'), findsOneWidget);
    await end(tester);
  });

  testWidgets('a message found by its words opens the chat at it', (
    tester,
  ) async {
    await search(tester, 'message 7');
    expect(server.searches.single['context'], 'all');
    expect(find.text('Messages'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('search-message-m7')));
    await settle(tester);
    await settle(tester);
    final page = tester.widget<FriendChatScreen>(find.byType(FriendChatScreen));
    expect((page.friendshipId, page.messageId), ('f1', 'm7'));
    expect(
      find.textContaining('Message 7', findRichText: true),
      findsOneWidget,
    );
    await end(tester);
  });

  testWidgets('five messages first, then all of them', (tester) async {
    await search(tester, 'message');
    expect(find.text('Show all 60 messages'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('search-more-messages')),
      120,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('friends_search_results_list')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('search-more-messages')));
    await settle(tester);
    expect(find.text('Show all 60 messages'), findsNothing);
    await end(tester);
  });

  testWidgets('a part that failed says so and hides nothing else', (
    tester,
  ) async {
    await search(tester, 'z');
    server.offline = true;
    people.failing = true;
    await tester.enterText(find.byType(TextField), 'ama');
    await settle(tester);
    expect(chat('friend-f1'), findsOneWidget);
    expect(find.text("Couldn't search your messages."), findsOneWidget);
    expect(find.text("Couldn't look for people."), findsOneWidget);

    server.offline = false;
    people.failing = false;
    await tester.enterText(find.byType(TextField), 'nobody at all');
    await settle(tester);
    expect(find.byKey(const ValueKey('search-person-40')), findsOneWidget);
    await end(tester);
  });
}
