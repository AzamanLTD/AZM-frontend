import 'dart:async';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/api_client.dart'
    show SessionUnconfirmedException, ApiException;
import '../support/chat_server_fake.dart' show FakeChatSocket;
import 'package:azaman/providers/chat_profile_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/services/chat_profile_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Member extends AuthProvider {
  @override
  User? user;

  void select(String? id) {
    user = id == null
        ? null
        : User.fromJson({
            'id': id,
            'username': id,
            'token': 'test',
            'role': 'USER',
          });
    notifyListeners();
  }
}

class _Service extends Fake implements ChatProfileService {
  final profiles = <Completer<ChatProfileResponse>>[];
  final groupPhotos = <Completer<VaultListResponse<VaultItem>>>[];
  final groupDocs = <Completer<VaultListResponse<VaultItem>>>[];
  final photos = <Completer<VaultListResponse<VaultItem>>>[];
  final documents = <Completer<VaultListResponse<VaultItem>>>[];
  final receipts = <Completer<VaultListResponse<ReceiptItem>>>[];
  final mediaCursors = <String?>[];
  final docsCursors = <String?>[];
  final cursors = <String?>[];
  final nickname = Completer<String?>();

  Future<T> _next<T>(List<Completer<T>> requests) {
    final pending = Completer<T>();
    requests.add(pending);
    return pending.future;
  }

  @override
  Future<VaultListResponse<VaultItem>> getGroupMedia(
    String groupId, {
    String? type,
    String? cursor,
    int limit = 50,
  }) => _next(groupPhotos);

  @override
  Future<VaultListResponse<VaultItem>> getGroupDocsAndLinks(
    String groupId, {
    String? cursor,
    int limit = 50,
  }) => _next(groupDocs);

  @override
  Future<ChatProfileResponse> getProfile(String friendshipId) =>
      _next(profiles);

  @override
  Future<String?> setNickname(String friendshipId, String? value) =>
      nickname.future;

  @override
  Future<VaultListResponse<VaultItem>> getMedia(
    String friendshipId, {
    String? type,
    String? cursor,
    int limit = 50,
  }) {
    mediaCursors.add(cursor);
    return _next(photos);
  }

  @override
  Future<VaultListResponse<VaultItem>> getDocsAndLinks(
    String friendshipId, {
    String? cursor,
    int limit = 50,
  }) {
    docsCursors.add(cursor);
    return _next(documents);
  }

  @override
  Future<VaultListResponse<ReceiptItem>> getReceipts(
    String friendshipId, {
    String? status,
    String? cursor,
    int limit = 50,
  }) {
    cursors.add(cursor);
    return _next(receipts);
  }
}

ChatProfileResponse _profile([String id = 'f1']) =>
    ChatProfileResponse.fromJson({
      'friendshipId': id,
      'friendSince': '2025-01-01',
      'friend': {'id': 3, 'username': 'Ama', 'createdAt': '2025-01-01'},
    });

VaultListResponse<VaultItem> _page(String id) => VaultListResponse(
  items: [
    VaultItem(
      id: id,
      source: 'DIRECT',
      senderId: 3,
      type: 'IMAGE',
      createdAt: DateTime.utc(2025),
    ),
  ],
  count: 1,
);

VaultListResponse<ReceiptItem> _receipts(
  String id, {
  String? cursor,
  String friendship = 'f1',
}) => VaultListResponse(
  items: [
    ReceiptItem.fromJson({
      'id': id,
      'friendshipId': friendship,
      'createdAt': '2025-01-01',
      'updatedAt': '2025-01-01',
    }),
  ],
  count: 1,
  hasMore: cursor != null,
  nextCursor: cursor,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final family = chatProfileProvider('f1');
  late _Service api;
  late _Member member;
  late ProviderContainer container;
  ChatProfileState read() => container.read(family);
  ChatProfileNotifier notifier() => container.read(family.notifier);

  setUp(() {
    member = _Member()..select('one');
    api = _Service();
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((_) => member),
        chatProfileServiceProvider.overrideWithValue(api),
      ],
    );
    container.listen(family, (_, _) {});
  });
  tearDown(() => container.dispose());

  VaultListResponse<VaultItem> page(
    String id, {
    String? next,
    String source = 'DIRECT',
    DateTime? expires,
    String friendship = 'f1',
  }) => VaultListResponse(
    items: [
      VaultItem(
        id: id,
        source: source,
        senderId: 3,
        type: 'IMAGE',
        friendshipId: friendship,
        createdAt: DateTime.utc(2026),
        expiresAt: expires,
      ),
    ],
    count: 1,
    nextCursor: next,
    hasMore: next != null,
  );

  test(
    'media and documents keep independent cursors, including identical ticket and chat IDs',
    () async {
      final first = notifier().refreshMedia();
      final docs = notifier().refreshDocsLinks();
      api.photos.single.complete(page('a', next: 'a'));
      api.documents.single.complete(page('d', next: 'doc'));
      await Future.wait([first, docs]);
      final older = notifier().loadMoreMedia();
      await notifier().loadMoreMedia();
      final pdf = notifier().loadMoreDocsLinks();
      expect(read().mediaLoadingMore, isTrue);
      expect(read().docsLoadingMore, isTrue);
      expect(api.mediaCursors, [null, 'a']);
      expect(api.docsCursors, [null, 'doc']);
      api.photos.last.complete(page('a', source: 'TICKET', next: 'b'));
      api.documents.last.complete(page('d'));
      await Future.wait([older, pdf]);
      expect(read().mediaItems.map((e) => e.source), ['DIRECT', 'TICKET']);
      expect(read().docsLinkItems.single.id, 'd');
      expect(read().docsHasMore, isFalse);
      final cycle = notifier().loadMoreMedia();
      api.photos.last.complete(page('foreign', next: 'a', friendship: 'other'));
      await cycle;
      expect(read().mediaHasMore, isFalse);
      expect(read().mediaItems, hasLength(2));
    },
  );

  test(
    'a pull supersedes continuation, transient failures retry the same cursor, denial drops it',
    () async {
      final first = notifier().refreshDocsLinks();
      api.documents.single.complete(page('a', next: 'x'));
      await first;
      final late = notifier().loadMoreDocsLinks();
      final pull = notifier().refreshDocsLinks();
      api.documents.last.complete(page('current', next: 'y'));
      await pull;
      api.documents[1].complete(page('late'));
      await late;
      final fail = notifier().loadMoreDocsLinks();
      api.documents.last.completeError(TimeoutException('late'));
      await fail;
      expect(read().docsLinkItems.single.id, 'current');
      expect(read().docsHasMore, isTrue);
      expect(read().docsError, isNotNull);
      final retry = notifier().loadMoreDocsLinks();
      api.documents.last.completeError(
        const ChatProfileServiceException(
          statusCode: 403,
          message: 'Forbidden',
        ),
      );
      await retry;
      expect(api.docsCursors, [null, 'x', null, 'y', 'y']);
      expect(read().docsLinkItems, isEmpty);
      expect(read().docsHasMore, isFalse);
      expect(read().docsLoadingMore, isFalse);
    },
  );

  test(
    'a rejected continuation recovers from the first page only once',
    () async {
      final first = notifier().refreshMedia();
      api.photos.single.complete(page('a', next: 'expired'));
      await first;
      final next = notifier().loadMoreMedia();
      api.photos.last.completeError(
        const ChatProfileServiceException(
          statusCode: 400,
          code: 'INVALID_CURSOR',
          message: 'Refresh',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(api.mediaCursors, [null, 'expired', null]);
      api.photos.last.complete(page('new'));
      await next;
      expect(read().mediaItems.single.id, 'new');
      expect(read().mediaError, isNull);
    },
  );

  testWidgets(
    'the nearest expiry removes both kinds on time without dropping receipts or older pages',
    (tester) async {
      final start = tester.binding.clock.now();
      final profile = ChatProfileNotifier(
        'f1',
        api,
        now: tester.binding.clock.now,
      );
      final first = profile.refreshMedia();
      final docs = profile.refreshDocsLinks();
      final paid = profile.refreshReceipts();
      api.photos.single.complete(
        page(
          'short',
          next: 'p2',
          expires: start.add(const Duration(seconds: 1)),
        ),
      );
      api.documents.single.complete(
        page('long', expires: start.add(const Duration(seconds: 2))),
      );
      api.receipts.single.complete(_receipts('kept'));
      await Future.wait([first, docs, paid]);
      await tester.pump(const Duration(milliseconds: 999));
      expect(profile.state.mediaItems.single.id, 'short');
      await tester.pump(const Duration(milliseconds: 1));
      expect(profile.state.mediaItems, isEmpty);
      expect(profile.state.mediaHasMore, isTrue);
      expect(profile.state.docsLinkItems.single.id, 'long');
      await tester.pump(const Duration(seconds: 1));
      expect(profile.state.docsLinkItems, isEmpty);
      expect(profile.state.receiptItems.single.id, 'kept');
      profile.dispose();
    },
  );

  test(
    'a live removal beats a late response without touching the matching ticket row',
    () async {
      final first = FakeChatSocket();
      final current = FakeChatSocket();
      final sockets = SocketService.instance;
      addTearDown(() => sockets.rawSocketForTesting = null);
      sockets.rawSocketForTesting = first;
      final initial = notifier().refreshMedia();
      api.photos.single.complete(page('a', next: 'other'));
      await initial;
      final more = notifier().loadMoreMedia();
      api.photos.last.complete(page('a', source: 'TICKET'));
      await more;
      sockets.rawSocketForTesting = current;
      const removed = {'context': 'friend', 'messageId': 'a'};
      first.receive('message_deleted', removed);
      current.receive('message_deleted', {
        'context': 'group',
        'messageId': 'a',
      });
      expect(read().mediaItems, hasLength(2));
      final late = notifier().refreshDocsLinks();
      current.receive('message_deleted', removed);
      current.receive('message_deleted', {
        'context': 'friend',
        'messageId': 'late',
      });
      api.documents.last.complete(page('late'));
      await late;
      expect(read().mediaItems.single.source, 'TICKET');
      expect(read().docsLinkItems, isEmpty);
    },
  );

  test(
    'a group visit never queries personal details or receipts and drops a pending page on removal',
    () async {
      final files = ChatProfileNotifier('g', api, isGroup: true);
      addTearDown(files.dispose);
      final initial = files.primeAll();
      final row = VaultItem(
        id: '1',
        source: 'GROUP',
        senderId: 2,
        type: 'IMAGE',
        groupId: 'g',
        createdAt: DateTime.utc(2026),
      );
      api.groupPhotos.single.complete(
        VaultListResponse(
          items: [row, ...page('friend').items],
          count: 2,
          hasMore: true,
          nextCursor: 'p',
        ),
      );
      api.groupDocs.single.complete(
        const VaultListResponse(items: [], count: 0),
      );
      await initial;
      expect(files.state.mediaItems.single, row);
      expect(files.state.groupAccess, isTrue);
      expect(api.photos, isEmpty);
      expect(api.documents, isEmpty);
      expect(api.profiles, isEmpty);
      expect(api.receipts, isEmpty);
      final pending = files.loadMoreMedia();
      final revoke = files.refreshDocsLinks();
      api.groupDocs.last.completeError(
        const ChatProfileServiceException(
          statusCode: 403,
          message: 'No membership',
        ),
      );
      await revoke;
      api.groupPhotos.last.complete(VaultListResponse(items: [row], count: 1));
      await pending;
      expect(files.state.groupAccess, isFalse);
      expect(files.state.mediaItems, isEmpty);
      expect(files.state.mediaHasMore, isFalse);
      await files.primeAll();
      expect(api.groupPhotos, hasLength(2));
    },
  );

  test(
    'a membership event withdraws both tabs even during a pending read',
    () async {
      final team = GroupSummary(
        id: 'team',
        name: 'Shop',
        status: 'ACTIVE',
        updatedAt: DateTime.utc(2026),
        members: [
          GroupMember(
            id: 'member',
            userId: 7,
            role: 'MEMBER',
            joinedAt: DateTime.utc(2026),
          ),
        ],
      );
      final socket = FakeChatSocket();
      final sockets = SocketService.instance;
      sockets.rawSocketForTesting = socket;
      addTearDown(() => sockets.rawSocketForTesting = null);
      final c = ProviderContainer(
        overrides: [
          authProvider.overrideWith((_) => _Member()..select('7')),
          chatProfileServiceProvider.overrideWithValue(api),
          groupDetailProvider('team').overrideWith((_) async => team),
        ],
      );
      addTearDown(c.dispose);
      final key = groupFilesProvider('team');
      c.listen(key, (_, _) {});
      await c.read(groupDetailProvider('team').future);
      final files = c.read(key.notifier);
      final load = files.primeAll();
      final photo = VaultItem(
        id: '1',
        groupId: 'team',
        source: 'GROUP',
        senderId: 8,
        type: 'IMAGE',
        createdAt: DateTime.utc(2026),
      );
      api.groupPhotos.single.complete(
        VaultListResponse(items: [photo], count: 1),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.read(key).groupAccess, isTrue);
      socket.receive('group_changed', {
        'groupId': 'different',
        'member': false,
      });
      socket.receive('message_deleted', {
        'context': 'friend',
        'messageId': '1',
      });
      expect(c.read(key).mediaItems.single, photo);
      socket.receive('message_deleted', {'context': 'group', 'messageId': '1'});
      expect(c.read(key).mediaItems, isEmpty);
      socket.receive('group_changed', {'groupId': 'team', 'member': false});
      api.groupDocs.single.complete(
        VaultListResponse(items: [photo], count: 1),
      );
      await load;
      expect(c.read(key).docsLinkItems, isEmpty);
      expect(c.read(key).groupAccess, isFalse);
      expect(c.read(key).error, isNotNull);
    },
  );

  test(
    'a timed out session refresh hides both tabs and allows reconfirmation',
    () async {
      final files = ChatProfileNotifier('g', api, isGroup: true);
      addTearDown(files.dispose);
      final first = files.primeAll();
      const empty = VaultListResponse<VaultItem>(items: [], count: 0);
      api.groupPhotos.single.complete(empty);
      api.groupDocs.single.complete(empty);
      await first;
      expect(files.state.groupAccess, isTrue);
      final stale = files.refreshDocsLinks();
      final loss = files.refreshMedia();
      api.groupPhotos.last.completeError(
        SessionUnconfirmedException(
          ApiException(message: 'unconfirmed', statusCode: 401),
        ),
      );
      await loss;
      api.groupDocs.last.complete(empty);
      await stale;
      expect(files.state.groupAccess, isFalse);
      expect(files.state.error, isNull);
      expect(files.state.docsError, isNotNull);
      final retry = files.primeAll();
      api.groupDocs.last.complete(empty);
      api.groupPhotos.last.complete(empty);
      await retry;
      expect(files.state.groupAccess, isTrue);
      expect(files.state.mediaError, isNull);
    },
  );

  test(
    'a delayed or failed tab does not hold up the header or siblings',
    () async {
      final all = notifier().primeAll();
      api.profiles.single.complete(_profile());
      api.photos.single.complete(_page('photo'));
      api.receipts.single.complete(_receipts('paid'));
      await Future<void>.delayed(Duration.zero);
      expect(read().profile?.friend.username, 'Ama');
      expect(read().profileLoading, isFalse);
      expect(read().docsLoading, isTrue);
      api.documents.single.completeError(TimeoutException('late'));
      await all;
      expect(read().error, isNull);
      expect(read().docsError, isNotNull);
      expect(read().mediaItems.single.id, 'photo');
      expect(read().receiptItems.single.id, 'paid');
      final retry = notifier().refreshDocsLinks();
      api.documents.last.complete(_page('pdf'));
      await retry;
      expect(read().docsLinkItems.single.id, 'pdf');
      expect(read().docsError, isNull);
      expect(api.photos, hasLength(1));
    },
  );

  test(
    'older data and errors lose to the latest pull, temporary failure retains the gallery',
    () async {
      final old = notifier().refreshMedia();
      final late = notifier().refreshMedia();
      final current = notifier().refreshMedia();
      api.photos.last.complete(_page('new'));
      api.photos.first.complete(_page('old'));
      api.photos[1].completeError(TimeoutException('late'));
      await Future.wait([old, late, current]);
      expect(read().mediaItems.single.id, 'new');
      expect(read().mediaError, isNull);
      final failed = notifier().refreshMedia();
      api.photos.last.completeError(TimeoutException('offline'));
      await failed;
      expect(read().mediaItems.single.id, 'new');
      expect(read().mediaError, isNotNull);
      final denied = notifier().refreshMedia();
      api.photos.last.completeError(
        const ChatProfileServiceException(
          statusCode: 403,
          message: 'Unavailable',
        ),
      );
      await denied;
      expect(read().mediaItems, isEmpty);
    },
  );

  test(
    'pull invalidates an older continuation and ignores foreign receipts',
    () async {
      final initial = notifier().refreshReceipts();
      api.receipts.single.complete(_receipts('first', cursor: 'second'));
      await initial;
      final more = notifier().loadMoreReceipts();
      await notifier().loadMoreReceipts();
      final pull = notifier().refreshReceipts();
      await notifier().loadMoreReceipts();
      expect(api.cursors, [null, 'second', null]);
      api.receipts.last.complete(_receipts('current', cursor: 'next'));
      api.receipts[1].complete(_receipts('stale'));
      await Future.wait([more, pull]);
      expect(read().receiptItems.single.id, 'current');
      expect(read().receiptsLoadingMore, isFalse);
      final next = notifier().loadMoreReceipts();
      api.receipts.last.complete(
        _receipts('foreign', friendship: 'f2', cursor: 'next'),
      );
      await next;
      expect(read().receiptItems.single.id, 'current');
      expect(read().receiptsHasMore, isFalse);
      expect(read().receiptsNextCursor, isNull);
    },
  );

  test(
    'the nickname waits for the server and wins over an old profile read',
    () async {
      final initial = notifier().refreshProfile();
      api.profiles.single.complete(_profile());
      await initial;
      final old = notifier().refreshProfile();
      final save = notifier().setNickname('  friend  ');
      expect(read().profile?.myNicknameForFriend, isNull);
      api.nickname.complete('Friend');
      await save;
      api.profiles.last.complete(_profile());
      await old;
      expect(read().profile?.myNicknameForFriend, 'Friend');
      expect(read().nicknameUpdating, isFalse);
      expect(read().profileLoading, isFalse);
    },
  );

  test(
    'a different friendship profile invalidates pending vault data',
    () async {
      final all = notifier().primeAll();
      api.photos.single.complete(_page('early'));
      api.profiles.single.complete(_profile('f2'));
      api.documents.single.complete(_page('late'));
      api.receipts.single.complete(_receipts('paid'));
      await all;
      expect(read().error, isNotNull);
      expect(read().profile, isNull);
      expect(read().mediaItems, isEmpty);
      expect(read().docsLinkItems, isEmpty);
      expect(read().receiptItems, isEmpty);
    },
  );

  test(
    'an account switch and disposal discard late successes and failures',
    () async {
      final first = notifier();
      final all = first.primeAll();
      api.documents.single.complete(_page('private'));
      await Future<void>.delayed(Duration.zero);
      expect(read().docsLinkItems, isNotEmpty);
      member.select('two');
      expect(read().docsLinkItems, isEmpty);
      expect(notifier(), isNot(same(first)));
      api.profiles.single.complete(_profile());
      api.photos.single.completeError(TimeoutException('late'));
      api.receipts.single.complete(_receipts('paid'));
      await all;
      expect(read().mediaError, isNull);
      expect(read().profile, isNull);
      expect(read().receiptItems, isEmpty);
      member.select(null);
      await notifier().primeAll();
      expect(api.profiles, hasLength(1));
    },
  );
}
