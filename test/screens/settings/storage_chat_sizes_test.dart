import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/storage_screen.dart';
import 'package:azaman/services/chat_picture_index.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/chat_server_fake.dart' show SignedInMember, me;

class _Friends extends FriendProvider {
  _Friends(super.ref) {
    friends = [
      {'friendshipId': 'a', 'friendId': 4, 'friendUsername': 'Nana'},
      {
        'friendshipId': 'b',
        'friendId': 5,
        'friendUsername': 'Blocked person',
        'blockedByMe': true,
      },
      {'friendshipId': 'c', 'friendId': 6, 'friendUsername': 'Another account'},
    ];
  }

  @override
  bool get friendsRead => true;

  void loseAccess() {
    friends = [];
    notifyListeners();
  }
}

class _Groups extends GroupListNotifier {
  @override
  Future<List<GroupSummary>> build() async => [
    for (final active in [true, false])
      GroupSummary(
        id: active ? 'day' : 'night',
        name: active ? 'Day team' : 'Former team',
        status: 'ACTIVE',
        updatedAt: DateTime.now(),
        members: [
          GroupMember(
            id: 'member',
            userId: me,
            role: 'MEMBER',
            joinedAt: DateTime.now(),
            removedAt: active ? null : DateTime.now(),
          ),
        ],
      ),
  ];
}

void main() {
  testWidgets(
    'storage uses current membership and offers a private size preview',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late _Friends friends;
      ChatPictureUsage usage(String owner, String kind, String id) =>
          ChatPictureUsage(ChatPictureIndex.chatKey(owner, kind, id), const {
            'photo': 2048,
          }, 2048);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => ThemeProvider()),
            authProvider.overrideWith((ref) => SignedInMember()),
            friendProvider.overrideWith((ref) => friends = _Friends(ref)),
            groupListProvider.overrideWith(_Groups.new),
            phoneStorageProvider.overrideWith(
              (ref) async => PhoneStorage(
                pictures: 10240,
                chat: 10240,
                stories: 0,
                total: 10240,
                chats: [
                  usage('$me', 'friend', 'a'),
                  usage('$me', 'friend', 'b'),
                  usage('different', 'friend', 'c'),
                  ChatPictureUsage(
                    ChatPictureIndex.chatKey('$me', 'group', 'day'),
                    const {'frame': 1024, 'doc': 2048},
                    3072,
                    documents: const {'doc'},
                    videoPreviews: const {'frame'},
                  ),
                  usage('$me', 'group', 'night'),
                ],
              ),
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: StorageScreen())),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Nana'), findsOneWidget);
      expect(find.text('Day team'), findsOneWidget);
      expect(find.text('1 video preview · 1 document'), findsOneWidget);
      expect(find.text('Blocked person'), findsNothing);
      expect(find.text('Former team'), findsNothing);
      expect(find.text('Another account'), findsNothing);
      expect(find.textContaining('transaction records'), findsOneWidget);
      await tester.tap(find.text('Nana'));
      await tester.pump();
      expect(find.text('Saved picture'), findsOneWidget);
      expect(find.text('View in chat'), findsNothing);
      await tester.ensureVisible(find.text('Day team'));
      await tester.tap(find.text('Day team'));
      await tester.pump();
      expect(find.text('Downloaded document'), findsOneWidget);
      expect(find.text('Video preview'), findsOneWidget);
      await tester.ensureVisible(find.text('Nana'));
      await tester.tap(find.text('Nana'));
      await tester.pump();
      friends.loseAccess();
      await tester.pump();
      expect(find.text('Nana'), findsNothing);
      expect(find.text('Saved picture'), findsNothing);
    },
  );
}
