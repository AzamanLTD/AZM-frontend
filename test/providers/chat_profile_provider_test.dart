import 'dart:async';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/chat_profile_provider.dart';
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
  final photos = <Completer<VaultListResponse<VaultItem>>>[];
  final documents = <Completer<VaultListResponse<VaultItem>>>[];
  final receipts = <Completer<VaultListResponse<ReceiptItem>>>[];
  final cursors = <String?>[];
  final nickname = Completer<String?>();

  Future<T> _next<T>(List<Completer<T>> requests) {
    final pending = Completer<T>();
    requests.add(pending);
    return pending.future;
  }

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
    int limit = 50,
  }) => _next(photos);

  @override
  Future<VaultListResponse<VaultItem>> getDocsAndLinks(
    String friendshipId, {
    int limit = 50,
  }) => _next(documents);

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
