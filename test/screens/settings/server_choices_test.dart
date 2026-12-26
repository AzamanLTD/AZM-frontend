// Notifications, Privacy and Chats: a choice moves when the server has
// answered, says so when it did not go through, and is not there at all on a
// server that does not keep it.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/screens/settings/chats_screen.dart';
import 'package:azaman/screens/settings/choices/notification_choices.dart';
import 'package:azaman/screens/settings/choices/privacy_choices.dart';
import 'package:azaman/screens/settings/choices/server_choices.dart';
import 'package:azaman/screens/settings/kept_chats_screen.dart';
import 'package:azaman/screens/settings/notifications_screen.dart';
import 'package:azaman/screens/settings/privacy_preview.dart';
import 'package:azaman/screens/settings/privacy_screen.dart';
import 'package:azaman/screens/settings/settings_controls.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/screens/settings/settings_upper.dart';
import 'package:azaman/screens/settings_screen.dart' show notificationsWord;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/phone_notices.dart';
import 'package:azaman/services/phone_storage.dart';

class _Server {
  bool hasRoutes = true;

  /// Reads or saves get this instead of an answer.
  int? readStatus;
  int? saveStatus;
  bool saveLost = false;

  /// A save waits for this.
  Completer<void>? hold;

  final sent = <Map<String, dynamic>>[];
  int reads = 0;

  final notifications = <String, dynamic>{
    'pushEnabled': true,
    'kinds': <String, dynamic>{
      'messages': true,
      'friends': true,
      'orders': true,
      'payments': true,
      'work': true,
      'news': false,
    },
    'alwaysOn': ['security'],
    'quietHours': <String, dynamic>{
      'enabled': true,
      'start': '22:00',
      'end': '07:00',
      'timeZone': 'Africa/Accra',
      'allow': <String, dynamic>{'messages': false},
    },
  };
  final privacy = <String, dynamic>{
    'lastSeen': 'FRIENDS',
    'readMarks': true,
    'friendRequests': 'EVERYONE',
    'groupAdds': 'EVERYONE',
    'stories': 'FRIENDS',
  };

  void _merge(Map<String, dynamic> into, Map<String, dynamic> change) {
    for (final MapEntry(:key, :value) in change.entries) {
      final now = into[key];
      if (value is Map<String, dynamic> && now is Map<String, dynamic>) {
        _merge(now, value);
      } else {
        into[key] = value;
      }
    }
  }

  ApiClient get api => ApiClient(
    client: MockClient((request) async {
      http.Response json(Object? body, [int status = 200]) =>
          http.Response(jsonEncode(body), status);
      final path = request.url.path;
      final mine = path.endsWith('/notification-choices')
          ? notifications
          : path.endsWith('/privacy-choices')
          ? privacy
          : null;
      if (mine == null || !hasRoutes) return json({'message': 'No'}, 404);
      if (request.method == 'PUT') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sent.add(body);
        if (hold != null) await hold!.future;
        if (saveStatus != null) {
          return json({'message': 'Not that'}, saveStatus!);
        }
        _merge(mine, jsonDecode(request.body) as Map<String, dynamic>);
        if (saveLost) throw http.ClientException('gone');
      } else {
        reads++;
        if (readStatus != null) return json({'message': 'No'}, readStatus!);
      }
      return json({'success': true, 'data': mine});
    }),
  );
}

class _Door extends PhoneNoticesDoor {
  _Door([this.says = PhoneNotices.allowed]);
  PhoneNotices? says;
  int opened = 0;
  @override
  Future<PhoneNotices?> look() async => says;
  @override
  Future<PhoneNotices?> ask() async => says = PhoneNotices.allowed;
  @override
  Future<bool> openSettings() async {
    opened++;
    return true;
  }
}

class _Friends extends FriendProvider {
  _Friends(super.ref, {this.read = true}) {
    friends = [
      {'friendshipId': 'a', 'username': 'kofi', 'muted': true},
      {'friendshipId': 'b', 'username': 'ama', 'archived': true},
      {'friendshipId': 'c', 'username': 'esi'},
    ];
  }
  bool read;
  Completer<void>? pending;

  @override
  bool get friendsRead => read;
  @override
  bool get friendsFailed => !read;
  @override
  Future<void> fetchFriends() async {}
  @override
  Future<void> setChatPreference(
    String friendshipId, {
    bool? muted,
    bool? archived,
  }) async {
    final i = friends.indexWhere((f) => f['friendshipId'] == friendshipId);
    final before = friends[i];
    friends[i] = {...before, 'muted': ?muted, 'archived': ?archived};
    notifyListeners();
    try {
      await (pending = Completer<void>()).future;
    } catch (_) {
      friends[i] = before;
      notifyListeners();
      rethrow;
    }
  }
}

class _Groups extends GroupListNotifier {
  @override
  Future<List<GroupSummary>> build() async => [
    GroupSummary.fromJson({
      'id': 'g',
      'name': 'Osu football',
      'muted': true,
      'updatedAt': '2026-05-12T09:00:00Z',
    }),
  ];
}

class _Card implements AzamanIdRepository {
  @override
  Future<AzamanIdData> load() async =>
      const AzamanIdData(username: 'kofi', discoverable: true);
  @override
  Future<bool> setDiscoverable(bool enabled) async => enabled;
  @override
  Future<AzamanIdScanned> lookup(String number) => throw UnimplementedError();
}

class _Safety implements SafetyService {
  @override
  Future<List<BlockedPerson>> blocks() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

User _user(String id) => User(
  id: id,
  username: 'efua',
  displayName: 'Efua Sarpong',
  email: '',
  token: 't',
  role: 'USER',
);

late _Friends _friends;

Future<void> _pump(
  WidgetTester tester,
  Widget page,
  _Server server, {
  _Door? door,
  bool online = true,
  bool friendsRead = true,
  double text = 1,
  Size size = const Size(400, 1600),
  String zone = 'Africa/Accra',
  List<String>? started,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        currentUserProvider.overrideWith((ref) => Stream.value(_user('u1'))),
        apiClientProvider.overrideWithValue(server.api),
        azamanIdRepositoryProvider.overrideWithValue(_Card()),
        safetyServiceProvider.overrideWithValue(_Safety()),
        isOnlineProvider.overrideWithValue(online),
        phoneNoticesDoorProvider.overrideWithValue(door ?? _Door()),
        phoneTimeZoneProvider.overrideWith((ref) async => zone),
        startNoticesProvider.overrideWithValue(
          () async => started?.add('started'),
        ),
        phoneStorageProvider.overrideWith(
          (ref) async => const PhoneStorage(
            chat: 214 << 20,
            stories: 0,
            pictures: 0,
            total: 214 << 20,
          ),
        ),
        friendProvider.overrideWith(
          (ref) => _friends = _Friends(ref, read: friendsRead),
        ),
        groupListProvider.overrideWith(_Groups.new),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

/// Lets the answer of a request arrive.
Future<void> _answered(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Finder _key(String key) => find.byKey(ValueKey(key));
SettingsSwitchRow _switch(WidgetTester tester, String key) =>
    tester.widget<SettingsSwitchRow>(_key(key));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Notifications', () {
    testWidgets('a switch moves when the server has answered', (tester) async {
      final server = _Server()..hold = Completer<void>();
      await _pump(tester, const NotificationsScreen(), server);
      expect(find.text('Allowed on this phone'), findsOneWidget);
      expect(find.text('Always on'), findsOneWidget);
      expect(_switch(tester, 'notifications-news').value, isFalse);

      await tester.tap(_key('notifications-news'));
      await _answered(tester);
      expect(server.sent, [
        {
          'kinds': {'news': true},
        },
      ]);
      expect(_switch(tester, 'notifications-news').value, isFalse);
      expect(find.text('Saving…'), findsOneWidget);

      server.hold!.complete();
      await _answered(tester);
      expect(_switch(tester, 'notifications-news').value, isTrue);
      expect(find.text('Saving…'), findsNothing);
    });

    testWidgets('a refused save says what is still true, and tries again', (
      tester,
    ) async {
      final server = _Server()..saveStatus = 400;
      await _pump(tester, const NotificationsScreen(), server);
      await tester.tap(_key('notifications-news'));
      await _answered(tester);
      expect(find.text('Not saved. It is still off.'), findsOneWidget);
      expect(_switch(tester, 'notifications-news').value, isFalse);

      server.saveStatus = null;
      await tester.tap(find.text('Try again'));
      await _answered(tester);
      expect(_switch(tester, 'notifications-news').value, isTrue);
      expect(find.textContaining('Not saved'), findsNothing);
    });

    testWidgets('when the answer is lost, the choices are read again', (
      tester,
    ) async {
      final server = _Server()..saveLost = true;
      await _pump(tester, const NotificationsScreen(), server);
      await tester.tap(_key('notifications-news'));
      await _answered(tester);
      expect(server.reads, 2);
      expect(_switch(tester, 'notifications-news').value, isTrue);
      expect(find.text('Try again'), findsNothing);

      // Neither answered: it is not known, and the page does not guess.
      server.readStatus = 500;
      await tester.tap(_key('notifications-news'));
      await _answered(tester);
      expect(find.text(Choices.maybeNotSaved), findsOneWidget);
    });

    testWidgets('an older server has no such rows', (tester) async {
      await _pump(
        tester,
        const NotificationsScreen(),
        _Server()..hasRoutes = false,
      );
      expect(find.text('Allowed on this phone'), findsOneWidget);
      expect(find.text('Tell me about'), findsNothing);
      expect(find.text('Quiet hours'), findsNothing);
      expect(find.text('We could not load this'), findsNothing);
      expect(
        tester.widget<SettingsUpperCard>(_key('notifications-push')).value,
        isNull,
      );
      expect(find.text('Muted chats'), findsOneWidget);
    });

    testWidgets('a kind the server does not name has no row', (tester) async {
      final server = _Server();
      (server.notifications['kinds'] as Map).remove('work');
      await _pump(tester, const NotificationsScreen(), server);
      expect(find.text('Messages'), findsOneWidget);
      expect(find.text('Work shifts'), findsNothing);
    });

    testWidgets('the words of a message can be kept off the screen', (
      tester,
    ) async {
      final server = _Server();
      await _pump(tester, const NotificationsScreen(), server);
      // This server has no such choice.
      expect(find.text('Show message text'), findsNothing);

      server.notifications['messageText'] = true;
      await _pump(tester, const NotificationsScreen(), server);
      await tester.tap(_key('notifications-messageText'));
      await _answered(tester);
      expect(server.sent, [
        {'messageText': false},
      ]);
      expect(_switch(tester, 'notifications-messageText').value, isFalse);
      expect(find.text('Only who wrote is shown'), findsOneWidget);
    });

    testWidgets('choices that could not be read are not shown as off', (
      tester,
    ) async {
      final server = _Server()..readStatus = 500;
      await _pump(tester, const NotificationsScreen(), server);
      expect(find.text('We could not load this'), findsOneWidget);
      expect(find.byType(SettingsSwitchRow), findsNothing);

      server.readStatus = null;
      await tester.tap(find.text('Try again'));
      await _answered(tester);
      expect(find.text('Messages'), findsOneWidget);
    });

    testWidgets('a phone that blocks Azaman is said, with the way out', (
      tester,
    ) async {
      final door = _Door(PhoneNotices.blocked);
      final started = <String>[];
      await _pump(
        tester,
        const NotificationsScreen(),
        _Server(),
        door: door,
        started: started,
      );
      expect(find.text('Your phone is blocking Azaman'), findsOneWidget);
      await tester.tap(find.text('Open phone settings'));
      await tester.pump();
      expect(door.opened, 1);

      // Allowed there, then back here.
      door.says = PhoneNotices.allowed;
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await _answered(tester);
      expect(find.text('Allowed on this phone'), findsOneWidget);
      expect(started, ['started']);
    });

    testWidgets('a phone that has not asked yet is asked from here', (
      tester,
    ) async {
      await _pump(
        tester,
        const NotificationsScreen(),
        _Server(),
        door: _Door(PhoneNotices.notAsked),
      );
      await tester.tap(find.text('Allow notifications'));
      await _answered(tester);
      expect(find.text('Allowed on this phone'), findsOneWidget);
    });

    testWidgets('offline: it can be read, not changed', (tester) async {
      final server = _Server();
      await _pump(tester, const NotificationsScreen(), server, online: false);
      expect(find.text('You are offline'), findsOneWidget);
      await tester.tap(_key('notifications-news'));
      await tester.tap(_key('notifications-push'));
      await tester.pump();
      expect(server.sent, isEmpty);
    });

    testWidgets('with notifications off, only Security is promised', (
      tester,
    ) async {
      final server = _Server()..notifications['pushEnabled'] = false;
      await _pump(tester, const NotificationsScreen(), server);
      expect(find.textContaining('only Security reaches you'), findsOneWidget);
      await tester.tap(_key('notifications-news'));
      await tester.pump();
      expect(server.sent, isEmpty);
    });

    testWidgets('quiet hours are sent with the time zone of the phone', (
      tester,
    ) async {
      final server = _Server();
      await _pump(
        tester,
        const NotificationsScreen(),
        server,
        zone: 'Europe/London',
      );
      expect(find.text('10 pm and 7 am'), findsOneWidget);
      // Saved where the person was before: the page says whose clock it is.
      expect(find.textContaining('In Accra time'), findsOneWidget);

      await tester.tap(_key('notifications-times'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(server.sent, [
        {
          'quietHours': {
            'start': '22:00',
            'end': '07:00',
            'timeZone': 'Europe/London',
          },
        },
      ]);
      expect(find.textContaining('In Accra time'), findsNothing);
    });

    testWidgets('what an older page let through is not hidden', (tester) async {
      final server = _Server();
      ((server.notifications['quietHours'] as Map)['allow']
              as Map)['messages'] =
          true;
      await _pump(tester, const NotificationsScreen(), server);
      expect(
        find.text(
          'Security, orders on their way and messages still come through',
        ),
        findsOneWidget,
      );
    });

    test('saves go one after another, and never for the next person', () async {
      final server = _Server()..hold = Completer<void>();
      final users = StreamController<User?>();
      addTearDown(users.close);
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) => users.stream),
          apiClientProvider.overrideWithValue(server.api),
        ],
      );
      addTearDown(container.dispose);
      container.listen(notificationChoicesProvider, (_, _) {});
      Future<void> settle() =>
          Future<void>.delayed(const Duration(milliseconds: 40));
      users.add(_user('u1'));
      await settle();
      expect(container.read(notificationChoicesProvider).value, isNotNull);

      final choices = container.read(notificationChoicesProvider.notifier);
      unawaited(choices.setKind(NoticeKind.news, true));
      unawaited(choices.setKind(NoticeKind.work, false));
      await settle();
      expect(server.sent, hasLength(1));

      // Someone else signs in while the first save is out.
      users.add(_user('u2'));
      await settle();
      server.hold!.complete();
      server.hold = null;
      await settle();
      expect(server.sent, hasLength(1), reason: 'the second save is dropped');
      expect(container.read(notificationChoicesProvider).saving, isEmpty);
    });
  });

  group('Privacy', () {
    testWidgets('who sees what is picked on a sheet', (tester) async {
      final server = _Server();
      await _pump(tester, const PrivacyScreen(), server);
      expect(find.text('All friends'), findsOneWidget);
      // One story can be for close friends, so their list is always near.
      expect(find.text('Choose who they are'), findsOneWidget);

      await tester.tap(_key('privacy-stories'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close friends').last);
      await tester.pumpAndSettle();
      expect(server.sent, [
        {'stories': 'CLOSE_FRIENDS'},
      ]);
      expect(
        tester.widget<SettingsChoiceRow>(_key('privacy-stories')).value,
        'Close friends',
      );
      expect(find.text('Choose who they are'), findsOneWidget);

      await tester.tap(_key('privacy-stories'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nobody').last);
      await tester.pumpAndSettle();
      expect(find.text('Choose who they are'), findsNothing);
    });

    testWidgets('a choice that did not go through stays what it was', (
      tester,
    ) async {
      final server = _Server()..saveStatus = 400;
      await _pump(tester, const PrivacyScreen(), server);
      await tester.tap(_key('privacy-lastSeen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nobody'));
      await tester.pumpAndSettle();
      expect(find.text('Not saved. It is still Friends.'), findsOneWidget);
      expect(find.textContaining('Last seen today'), findsOneWidget);
    });

    testWidgets('the card shows what a friend and a stranger see', (
      tester,
    ) async {
      previewNow = () => DateTime(2026, 5, 12, 9, 12);
      addTearDown(() => previewNow = DateTime.now);
      await _pump(tester, const PrivacyScreen(), _Server());
      expect(find.text('Efua Sarpong'), findsOneWidget);
      expect(find.text('Last seen today at 9:12 am'), findsOneWidget);
      await tester.tap(find.text('A stranger sees'));
      await tester.pump();
      expect(find.text('Efua Sarpong'), findsNothing);
      expect(find.text('Last seen is hidden'), findsOneWidget);
      expect(find.textContaining('can ask to be your friend'), findsOneWidget);
    });

    testWidgets('an older server has neither the card nor the rows', (
      tester,
    ) async {
      await _pump(tester, const PrivacyScreen(), _Server()..hasRoutes = false);
      expect(find.text('Find me by phone number'), findsOneWidget);
      expect(find.text('Blocked people'), findsOneWidget);
      for (final gone in ['A friend sees', 'Read marks', 'Friend requests']) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
    });

    test('the sentences follow the choices', () {
      PrivacyChoices choices({
        Who stories = Who.friends,
        Who requests = Who.everyone,
        Who seen = Who.friends,
        bool marks = true,
      }) => PrivacyChoices(
        who: {
          PrivacyChoice.stories: stories,
          PrivacyChoice.friendRequests: requests,
          PrivacyChoice.lastSeen: seen,
          PrivacyChoice.groupAdds: Who.everyone,
        },
        readMarks: marks,
      );
      expect(
        friendLine(choices()),
        'Friends also see your stories, and they see when you read a message.',
      );
      expect(
        friendLine(choices(stories: Who.nobody, marks: false)),
        'Friends do not see your stories, or when you read a message.',
      );
      expect(
        friendLine(choices(marks: false)),
        'Friends also see your stories.',
      );
      expect(
        strangerLine(choices(requests: Who.nobody)),
        'They cannot ask to be your friend, or see your stories.',
      );
      expect(
        seenLine(choices(seen: Who.nobody), friend: true),
        'Last seen is hidden',
      );
      expect(
        seenLine(choices(seen: Who.everyone), friend: false),
        startsWith('Last seen today'),
      );
    });
  });

  group('Chats', () {
    testWidgets('counts what is muted and put away', (tester) async {
      await _pump(tester, const ChatsScreen(), _Server());
      SettingsTile tile(String key) => tester.widget<SettingsTile>(_key(key));
      expect(tile('chats-muted').count, 2);
      expect(tile('chats-archived').count, 1);
      expect(find.text('Read marks and last seen'), findsOneWidget);
      expect(find.text('214 MB'), findsOneWidget);
    });

    testWidgets('a list that was not read is a dash, never none', (
      tester,
    ) async {
      await _pump(tester, const ChatsScreen(), _Server(), friendsRead: false);
      expect(tester.widget<SettingsTile>(_key('chats-muted')).count, isNull);
      expect(find.textContaining('We could not count them'), findsOneWidget);

      await _pump(
        tester,
        const KeptChatsScreen.muted(),
        _Server(),
        friendsRead: false,
      );
      expect(find.text('We could not load your chats.'), findsOneWidget);
      expect(find.textContaining('No muted chats'), findsNothing);
    });

    testWidgets('a chat leaves the list when the server has answered', (
      tester,
    ) async {
      await _pump(tester, const KeptChatsScreen.muted(), _Server());
      expect(find.text('kofi'), findsOneWidget);
      expect(find.text('Osu football'), findsOneWidget);
      expect(find.text('esi'), findsNothing);

      final unmute = find.descendant(
        of: _key('kept-friend:a'),
        matching: find.text('Unmute'),
      );
      await tester.tap(unmute);
      await tester.pump();
      expect(find.text('kofi'), findsOneWidget, reason: 'not confirmed yet');
      expect(find.text('Saving…'), findsOneWidget);
      _friends.pending!.completeError(Exception('refused'));
      await _answered(tester);
      expect(find.text('Not saved. It is still muted.'), findsOneWidget);

      await tester.tap(unmute);
      await tester.pump();
      _friends.pending!.complete();
      await _answered(tester);
      expect(find.text('kofi'), findsNothing);
    });
  });

  test('the first page says what reaches the phone', () {
    expect(notificationsWord(PhoneNotices.allowed, true), 'On');
    expect(notificationsWord(PhoneNotices.allowed, false), 'Off');
    expect(notificationsWord(PhoneNotices.blocked, true), 'Blocked by phone');
    expect(notificationsWord(PhoneNotices.allowed, null), isNull);
    expect(notificationsWord(null, true), isNull);
  });

  for (final (name, page) in [
    ('Notifications', const NotificationsScreen()),
    ('Privacy', const PrivacyScreen()),
    ('Chats', const ChatsScreen()),
    ('Muted chats', const KeptChatsScreen.muted()),
  ]) {
    testWidgets('$name fits a small phone at twice the text', (tester) async {
      await _pump(tester, page, _Server(), text: 2, size: const Size(320, 640));
      expect(tester.takeException(), isNull);
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 12; i++) {
        await tester.drag(list, const Offset(0, -400));
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      }
    });
  }
}
