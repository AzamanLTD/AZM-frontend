// Making a group and running it: who is listed, what an admin and an ordinary
// member may do, and that nothing is said to be done before the server says so.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_create_screen.dart';
import 'package:azaman/screens/group_chat/group_people_picker.dart';
import 'package:azaman/screens/group_chat/group_profile_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/chat_avatar.dart';

import '../support/chat_server_fake.dart';

const _creator = 5;

late Map<String, dynamic> _group;
late Map<String, (int, Object)> _answers;

/// Everything asked of the server that changes something.
late List<(String, Object?)> _changes;

Map<String, dynamic> _member(
  int id,
  String? username, {
  String role = 'MEMBER',
  bool removed = false,
}) => {
  'id': 'gm$id',
  'userId': id,
  'role': role,
  'removedAt': removed ? '2026-01-01T00:00:00Z' : null,
  'user': {'id': id, 'username': username, 'profilePictureUrl': null},
};

Map<String, dynamic> _friend(int id, String name) => {
  'friendshipId': 'f$id',
  'friend': {'id': id, 'username': name},
};

void main() {
  http.runWithClient(
    () => apiClient,
    () => MockClient((request) async {
      http.Response json(int status, Object body) => http.Response(
        jsonEncode(body),
        status,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
      final path = request.url.path.replaceFirst(RegExp(r'^.*/api'), '');
      final key = '${request.method} $path';
      if (request.method != 'GET') {
        _changes.add((
          key,
          request.body.isEmpty ? null : jsonDecode(request.body),
        ));
      }
      if (_answers[key] case (final status, final body)) {
        return json(status, body);
      }
      return switch (key) {
        'GET /group-chats' => json(200, {
          'groups': [_group],
        }),
        'GET /group-chats/g1' => json(200, {'group': _group}),
        'GET /friends' => json(200, {
          'friends': [
            _friend(2, 'ama'),
            _friend(8, 'yaw'),
            _friend(9, 'esi'),
            {..._friend(10, 'blocked'), 'blockedByMe': true},
          ],
        }),
        _ => json(200, {'success': true, 'messages': []}),
      };
    }),
  );

  setUp(() {
    useSecureStorage({});
    SocketService.instance.rawSocketForTesting = FakeChatSocket();
    _answers = {};
    _changes = [];
    _group = {
      'id': 'g1',
      'name': 'Hikers',
      'createdById': _creator,
      'members': [
        _member(me, 'me', role: 'ADMIN'),
        _member(2, 'ama'),
        _member(3, null),
        _member(4, 'gone', removed: true),
        _member(_creator, 'kofi', role: 'ADMIN'),
      ],
    };
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.tap(what);
    await settle(tester);
  }

  void page(
    String name,
    Widget Function() screen,
    Future<void> Function(WidgetTester) body,
  ) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => SignedInMember()),
            currentUserProvider.overrideWith(
              (ref) => Stream.value(SignedInMember().user),
            ),
            launchEditionServerProvider.overrideWith((ref) => true),
            groupPicturePickerProvider.overrideWithValue(
              () async => 'https://cdn.example.com/p.jpg',
            ),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: (_) => screen())),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tap(tester, find.text('open'));
      await body(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  }

  void info(String name, Future<void> Function(WidgetTester) body) =>
      page(name, () => const GroupProfileScreen(groupId: 'g1'), body);
  void create(String name, Future<void> Function(WidgetTester) body) =>
      page(name, () => const GroupCreateScreen(), body);

  group('group info', () {
    info('opens with a member who has no username, and lists only who is in', (
      tester,
    ) async {
      expect(tester.takeException(), isNull);
      expect(find.text('MEMBERS · 4'), findsOneWidget);
      expect(find.text('Member'), findsOneWidget);
      expect(find.text('@gone'), findsNothing);
    });

    info('an admin makes someone admin, once the server agrees', (
      tester,
    ) async {
      _answers['PUT /group-chats/g1/members/2/role'] = (
        409,
        {'code': 'TOO_MANY_ADMINS', 'message': 'A group can have 2 admins.'},
      );
      await tap(tester, key('member-more-2'));
      await tap(tester, key('menu_admin'));
      expect(find.text('A group can have 2 admins.'), findsOneWidget);
      expect(find.text('ama is now a group admin'), findsNothing);
      expect(_changes.single.$2, {'role': 'ADMIN'});
    });

    info('an admin removes someone after a question', (tester) async {
      await tap(tester, key('member-more-2'));
      await tap(tester, key('menu_remove'));
      expect(_changes, isEmpty);
      await tap(tester, find.text('Remove'));
      expect(_changes.single.$1, 'DELETE /group-chats/g1/members/2');
      expect(find.text('ama was removed'), findsOneWidget);
    });

    info('the person who made the group is not offered for removal', (
      tester,
    ) async {
      await tap(tester, key('member-more-$_creator'));
      expect(key('menu_remove'), findsNothing);
      expect(key('safety_report'), findsOneWidget);
    });

    info('rename and picture', (tester) async {
      await tap(tester, key('group-edit'));
      await tap(tester, key('group-edit-name'));
      await tester.enterText(key('group-name-field'), 'Walkers');
      await tap(tester, find.text('Save'));
      await tap(tester, key('group-edit'));
      await tap(tester, key('group-edit-picture'));
      expect(_changes, hasLength(2));
      expect(_changes.first.$2, {'name': 'Walkers'});
      expect(_changes.last.$2, {'avatarUrl': 'https://cdn.example.com/p.jpg'});
    });

    info('adding: friends who are not in it, each told as the server said', (
      tester,
    ) async {
      await tap(tester, find.text('Add'));
      expect(key('group-person-2'), findsNothing);
      expect(key('group-person-10'), findsNothing);
      await tap(tester, key('group-person-8'));
      await tap(tester, key('group-people-done'));
      expect(_changes.single.$1, 'POST /group-chats/g1/members');
      expect(_changes.single.$2, {'userId': 8});
      // The stub answers 200, not the 201 of a stored member.
      expect(find.textContaining('Not added: yaw'), findsOneWidget);
    });

    info('adding a number an older server found nobody for is not "added"', (
      tester,
    ) async {
      _answers['POST /group-chats/g1/members'] = (
        201,
        {'success': true, 'member': null},
      );
      await tap(tester, find.text('Add'));
      await tester.enterText(key('group-people-search'), '020 000 0000');
      await settle(tester);
      await tap(tester, key('group-people-phone'));
      expect(find.text('Member added'), findsNothing);
      expect(
        find.text('Nobody on Azaman can be found with that number.'),
        findsOneWidget,
      );
    });

    info('leaving asks, waits for the server, then closes the page', (
      tester,
    ) async {
      await tap(tester, key('group-leave'));
      await tap(tester, find.text('Leave'));
      expect(_changes.single.$1, 'POST /group-chats/g1/leave');
      expect(find.byType(GroupProfileScreen), findsNothing);
    });

    info('an older server cannot do that yet, and the page says so', (
      tester,
    ) async {
      _answers['POST /group-chats/g1/leave'] = (404, {'message': 'Not found'});
      await tap(tester, key('group-leave'));
      await tap(tester, find.text('Leave'));
      expect(find.byType(GroupProfileScreen), findsOneWidget);
      expect(
        find.text("You can't leave a group yet. Try again later."),
        findsOneWidget,
      );
    });
  });

  group('an ordinary member', () {
    setUp(() {
      (_group['members'] as List)[0] = _member(me, 'me');
    });

    info('reports, blocks and leaves, and is offered nothing else', (
      tester,
    ) async {
      expect(key('group-edit'), findsNothing);
      expect(find.text('Add'), findsNothing);
      expect(key('group-leave'), findsOneWidget);
      await tap(tester, key('member-more-2'));
      expect(key('safety_block'), findsOneWidget);
      expect(key('menu_admin'), findsNothing);
      expect(key('menu_remove'), findsNothing);
    });
  });

  group('a new group', () {
    create('takes a picture and friends, and opens its chat', (tester) async {
      _answers['POST /group-chats'] = (201, {'success': true, 'group': _group});
      await tester.enterText(find.byType(TextField).first, 'Hikers');
      await tap(tester, key('group-create-picture'));
      expect(find.byType(ChatAvatar), findsOneWidget);
      await tap(tester, key('group-create-people'));
      await tap(tester, key('group-person-8'));
      await tap(tester, key('group-person-9'));
      await tap(tester, key('group-people-done'));
      expect(find.text('yaw, esi'), findsOneWidget);
      await tap(tester, find.text('Create Group'));
      expect(_changes.first.$2, {
        'name': 'Hikers',
        'avatarUrl': 'https://cdn.example.com/p.jpg',
        'initialMemberIds': [8, 9],
        'adminIds': <int>[],
      });
      expect(find.byType(GroupCreateScreen), findsNothing);
      expect(find.byType(GroupChatScreen), findsOneWidget);
    });

    create(
      'keeps picks visible while searching and preserves them on refusal',
      (tester) async {
        _answers['POST /group-chats'] = (
          403,
          {
            'code': 'CANNOT_CONTACT',
            'message': 'You cannot send this to them.',
          },
        );
        await tester.enterText(find.byType(TextField).first, 'Hikers');
        await tap(tester, key('group-create-people'));
        await tap(tester, key('group-person-8'));
        await tester.enterText(key('group-people-search'), 'esi');
        await tester.pumpAndSettle();
        expect(key('group-person-8'), findsNothing);
        await tap(tester, key('group-unpick-8'));
        await tap(tester, key('group-person-9'));
        await tap(tester, key('group-people-done'));
        await tap(tester, find.text('Create Group'));
        expect((_changes.first.$2 as Map)['initialMemberIds'], [9]);
        expect(find.text('Hikers'), findsOneWidget);
        expect(find.text('esi'), findsOneWidget);
        expect(find.byType(GroupCreateScreen), findsOneWidget);
      },
    );

    create('refused: the page stays, with the reason and what was typed', (
      tester,
    ) async {
      _answers['POST /group-chats'] = (
        403,
        {'code': 'CANNOT_CONTACT', 'message': 'You cannot send this to them.'},
      );
      await tester.enterText(find.byType(TextField).first, 'Hikers');
      await tap(tester, find.text('Create Group'));
      expect(find.text('You cannot send this to them.'), findsOneWidget);
      expect(find.text('Hikers'), findsOneWidget);
    });

    create('friends that could not be read are not "no friends"', (
      tester,
    ) async {
      _answers['GET /friends'] = (500, {'message': 'x'});
      await tap(tester, key('group-create-people'));
      expect(find.text("Couldn't load your friends."), findsOneWidget);
      expect(find.text('No friends to add.'), findsNothing);
    });
  });
}
