import 'dart:async';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/settings/storage_screen.dart';
import 'package:azaman/services/chat_picture_index.dart';
import 'package:azaman/services/phone_storage.dart';
import 'package:azaman/services/picture_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/chat_server_fake.dart' show SignedInMember, me;

class _Member extends SignedInMember {
  String? account = '$me';
  bool pending = false;

  @override
  User? get user => account == null ? null : super.user!.copyWith(id: account);
  @override
  bool get isAuthenticated => account != null;
  @override
  bool get sessionUnconfirmed => pending;

  void change(String? id, {bool unconfirmed = false}) {
    account = id;
    pending = unconfirmed;
    notifyListeners();
  }
}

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
    'replacement measurements never expose previous totals or clear actions',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final member = _Member();
      final replacement = Completer<PhoneStorage>();
      final clearing = Completer<int>();
      var clears = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => ThemeProvider()),
            authProvider.overrideWith((ref) => member),
            friendProvider.overrideWith(_Friends.new),
            groupListProvider.overrideWith(_Groups.new),
            clearSavedPicturesProvider.overrideWithValue(() {
              clears++;
              return clearing.future;
            }),
            phoneStorageProvider.overrideWith((ref) async {
              final owner = ref.watch(phoneStorageOwnerProvider);
              if (owner == 'second') return replacement.future;
              if (owner == null) {
                return const PhoneStorage(
                  pictures: 0,
                  chat: 0,
                  stories: 0,
                  total: 4096,
                );
              }
              return PhoneStorage(
                pictures: 10240,
                chat: 10240,
                stories: 0,
                chatDocuments: 2048,
                total: 12288,
                chats: [
                  ChatPictureUsage(
                    ChatPictureIndex.chatKey(owner, 'friend', 'a'),
                    const {'photo': 10240},
                    10240,
                  ),
                ],
              );
            }),
          ],
          child: const MaterialApp(home: Scaffold(body: StorageScreen())),
        ),
      );
      Future<void> refresh() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
      }

      await refresh();
      expect(find.text('Chat documents 2 KB'), findsOneWidget);
      await tester.tap(find.text('Nana'));
      await tester.pump();
      expect(find.text('Saved picture'), findsOneWidget);
      expect(find.text('Remove downloaded documents'), findsNothing);
      member.change('second');
      await refresh();
      expect(find.text('Measuring…'), findsOneWidget);
      expect(find.text('Chat documents 2 KB'), findsNothing);
      expect(find.text('Clear 10 KB'), findsNothing);
      expect(find.text('Nana'), findsNothing);
      expect(find.text('Saved picture'), findsNothing);
      await tester.tap(find.text('Clear'));
      expect(clears, 0);
      member.change('$me', unconfirmed: true);
      await refresh();
      expect(find.text('4 KB on this phone'), findsOneWidget);
      replacement.complete(
        const PhoneStorage(pictures: 0, chat: 0, stories: 0, total: 40960),
      );
      await refresh();
      expect(find.text('40 KB on this phone'), findsNothing);
      expect(find.text('Nana'), findsNothing);
      member.change('$me');
      await refresh();
      expect(find.text('Nana'), findsOneWidget);
      await tester.tap(find.text('Clear 10 KB'));
      await tester.pump();
      expect(clears, 1);
      member.change(null);
      await refresh();
      clearing.complete(10240);
      await refresh();
      await refresh();
      expect(find.text('4 KB on this phone'), findsOneWidget);
      expect(find.textContaining('Freed'), findsNothing);
      expect(find.text('Chat documents 2 KB'), findsNothing);
      expect(find.text('Nana'), findsNothing);
    },
  );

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
            authProvider.overrideWith((ref) => _Member()),
            friendProvider.overrideWith((ref) => friends = _Friends(ref)),
            groupListProvider.overrideWith(_Groups.new),
            phoneStorageProvider.overrideWith(
              (ref) async => PhoneStorage(
                pictures: 10240,
                chat: 10240,
                stories: 0,
                total: 10240,
                chats: [
                  ChatPictureUsage(
                    ChatPictureIndex.chatKey('$me', 'friend', 'a'),
                    const {'photo': 2048, 'first': 4096, 'second': 8192},
                    14336,
                    documents: const {'first', 'second'},
                  ),
                  usage('$me', 'friend', 'b'),
                  usage('different', 'friend', 'c'),
                  ChatPictureUsage(
                    ChatPictureIndex.chatKey('$me', 'group', 'day'),
                    const {'frame': 1024, 'doc': 2048},
                    3072,
                    documents: const {'doc'},
                    copies: const {
                      'frame': {'frame.jpg': 1024},
                    },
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
      Future<void> press(String text) async {
        final target = find.text(text);
        await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await press('Select downloaded documents');
      expect(find.text('Saved picture'), findsNothing);
      expect(find.text('Downloaded document'), findsNWidgets(2));
      await press('Select · 4 KB');
      await press('Remove selected copies (1)');
      expect(find.textContaining('4 KB of selected documents'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Selected · 4 KB'), findsOneWidget);
      await press('Cancel selection');
      await tester.ensureVisible(find.text('Day team'));
      await tester.tap(find.text('Day team'));
      await tester.pump();
      expect(find.text('Downloaded document'), findsOneWidget);
      expect(find.text('Remove downloaded documents'), findsOneWidget);
      expect(find.text('Video preview'), findsOneWidget);
      final select = find.text('Select saved pictures and previews');
      await Scrollable.ensureVisible(tester.element(select), alignment: 0.5);
      await tester.pump();
      await tester.tap(select);
      await tester.pump();
      expect(find.text('Remove downloaded documents'), findsNothing);
      final item = find.text('Select · 1 KB');
      await Scrollable.ensureVisible(tester.element(item), alignment: 0.5);
      await tester.pump();
      await tester.tap(item);
      await tester.pump();
      expect(find.text('Remove selected copies (1)'), findsOneWidget);
      await Scrollable.ensureVisible(
        tester.element(find.text('Cancel selection')),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(find.text('Cancel selection'));
      await tester.pump();
      expect(find.text('Remove selected copies (1)'), findsNothing);
      expect(find.text('Remove downloaded documents'), findsOneWidget);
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
