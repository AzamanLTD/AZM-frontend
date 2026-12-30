import 'dart:async';
import 'dart:io';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/chat_profile_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/services/chat_document_download.dart';
import 'package:azaman/services/chat_picture_index.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/chat_server_fake.dart' show FakeChatSocket;

const _owner = '123456789';
const _chat = 'private-room';
const _doc =
    'https://res.cloudinary.com/test/raw/upload/v12/chat/documents/private.pdf';
const _image =
    'https://res.cloudinary.com/test/image/upload/v12/chat/images/private.jpg';

class _Auth extends AuthProvider {
  @override
  User? user;
  @override
  bool get isAuthenticated => user != null;
  @override
  bool sessionUnconfirmed = false;

  void select(String id) {
    user = User.fromJson({
      'id': id,
      'username': 'me',
      'role': 'USER',
      'token': 'test',
    });
    notifyListeners();
  }
}

VaultItem _file({
  String id = 'message-one',
  String url = _doc,
  bool group = false,
}) => VaultItem(
  id: id,
  senderId: 4,
  createdAt: DateTime.utc(2026),
  source: group ? 'GROUP' : 'DIRECT',
  groupId: group ? _chat : null,
  friendshipId: group ? null : _chat,
  mediaUrl: url,
  type: group ? 'IMAGE' : 'DOCUMENT',
  content: 'private text',
);

class _Service extends Fake implements ChatProfileService {
  final docs = Completer<VaultListResponse<VaultItem>>();

  @override
  Future<ChatProfileResponse> getProfile(String friendshipId) async =>
      ChatProfileResponse.fromJson({
        'friendshipId': friendshipId,
        'friendSince': '2025-01-01',
        'friend': {'id': 4, 'username': 'ama', 'createdAt': '2025-01-01'},
      });

  @override
  Future<VaultListResponse<VaultItem>> getDocsAndLinks(
    String friendshipId, {
    String? cursor,
    int limit = 50,
  }) async {
    if (cursor == null) return docs.future;
    return VaultListResponse(
      items: [
        _file(),
        _file(id: 'older-message'),
      ],
      count: 2,
    );
  }

  @override
  Future<VaultListResponse<VaultItem>> getGroupMedia(
    String groupId, {
    String? type,
    String? cursor,
    int limit = 50,
  }) async =>
      VaultListResponse(items: [_file(url: _image, group: true)], count: 1);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer scope;
  late _Auth auth;
  late _Service api;
  late FakeChatSocket socket;
  final firstDoc = ChatPictureIndex.documentKey(_owner, 'message-one', _doc);
  final olderDoc = ChatPictureIndex.documentKey(_owner, 'older-message', _doc);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    auth = _Auth()..select(_owner);
    api = _Service();
    socket = FakeChatSocket();
    SocketService.instance.rawSocketForTesting = socket;
    scope = ProviderContainer(
      overrides: [
        authProvider.overrideWith((_) => auth),
        chatProfileServiceProvider.overrideWithValue(api),
        groupDetailProvider(_chat).overrideWith(
          (_) async => GroupSummary.fromJson({
            'id': _chat,
            'members': [
              {'id': 'member', 'userId': int.parse(_owner), 'role': 'MEMBER'},
            ],
          }),
        ),
      ],
    );
  });
  tearDown(() async {
    scope.dispose();
    SocketService.instance.rawSocketForTesting = null;
    await ChatPictureIndex.rank(_owner, [], (_) => 0);
  });

  ChatProfileNotifier friend() {
    final key = chatProfileProvider(_chat);
    scope.listen(key, (_, _) {});
    return scope.read(key.notifier);
  }

  Future<List<ChatPictureUsage>> ranked({Map<String, int>? documents}) =>
      ChatPictureIndex.rank(
        _owner,
        [(url: _image, file: 'preview.jpg')],
        (_) => 8,
        documents: documents ?? {firstDoc: 3, olderDoc: 7},
      );

  test(
    'a profile-only download counts the actual bytes once after confirmation',
    () async {
      final files = friend();
      final dir = await Directory.systemTemp.createTemp('chat-profile-file-');
      final downloads = ChatDocumentDownloads(
        userId: _owner,
        temporaryDirectory: () async => dir,
        client: () =>
            MockClient((_) async => http.Response.bytes([1, 2, 3], 200)),
      );
      addTearDown(() async {
        await downloads.close();
        await dir.delete(recursive: true);
      });
      api.docs.complete(
        VaultListResponse(
          items: [_file()],
          count: 1,
          hasMore: true,
          nextCursor: 'older',
        ),
      );
      await files.refreshDocsLinks();
      expect(await ranked(), isEmpty);
      await files.refreshProfile();
      await files.loadMoreDocsLinks();
      expect(
        await ranked(documents: await downloads.measuredBytes(_owner)),
        isEmpty,
      );
      final path = await downloads
          .forDocument(
            url: _doc,
            filename: 'private.pdf',
            messageId: 'message-one',
          )
          .download();
      expect(path, isNotNull);
      final usage = await ranked(
        documents: await downloads.measuredBytes(_owner),
      );
      expect(usage.single.documentBytes, 3);
      expect(
        usage.single.chat,
        ChatPictureIndex.chatKey(_owner, 'friend', _chat),
      );
      expect((await ranked()).single.documentBytes, 10);
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getKeys().map((k) => '$k=${prefs.get(k)}').join();
      for (final raw in [
        _owner,
        _chat,
        _doc,
        'private',
        'message-one',
        path!,
      ]) {
        expect(saved, isNot(contains(raw)));
      }
      socket.receive('message_deleted', {
        'context': 'friend',
        'messageId': 'message-one',
      });
      expect((await ranked()).single.documents, {olderDoc});
      expect(
        await ranked(documents: await downloads.measuredBytes(_owner)),
        isEmpty,
      );
      expect(await File(path).exists(), isTrue);
    },
  );

  test(
    'group revocation removes group attribution without affecting a friend of the same ID',
    () async {
      final files = friend();
      await files.refreshProfile();
      api.docs.complete(VaultListResponse(items: [_file()], count: 1));
      await files.refreshDocsLinks();
      final key = groupFilesProvider(_chat);
      scope.listen(key, (_, _) {});
      await scope.read(groupDetailProvider(_chat).future);
      await scope.read(key.notifier).refreshMedia();
      expect((await ranked()).map((row) => row.bytes), [8, 3]);
      socket.receive('group_changed', {'groupId': _chat, 'member': false});
      expect((await ranked()).single.documents, {firstDoc});
    },
  );

  for (final reason in ['account change', 'unconfirmed', 'deletion']) {
    test('late documents add no references after $reason', () async {
      final files = friend();
      await files.refreshProfile();
      final pending = files.refreshDocsLinks();
      if (reason == 'account change') {
        auth.select('99');
      } else if (reason == 'unconfirmed') {
        auth.sessionUnconfirmed = true;
      } else {
        socket.receive('message_deleted', {
          'context': 'friend',
          'messageId': 'message-one',
        });
      }
      api.docs.complete(VaultListResponse(items: [_file()], count: 1));
      await pending;
      expect(await ranked(), isEmpty);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    });
  }
}
