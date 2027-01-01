// The notification list says where it stands against the server, so a screen
// can show a stand-in while loading and an honest "couldn't load" when the
// server could not be reached, instead of an empty list that looks like
// "nothing happened". It also asks again when the member's token appears,
// because a cold start builds the list before sign-in has finished.
import 'dart:async';
import 'package:azaman/screens/notifications/notification_swipe_plan.dart';
import 'package:azaman/services/chat_notice_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:azaman/business_ride/parcel_data.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/user_model.dart';
import 'package:azaman/models/notification_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

class _Api extends ApiClient {
  _Api() : super();

  int gets = 0;
  final writes = <String>[];

  @override
  Future<http.Response> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    writes.add('PATCH $endpoint');
    return http.Response('{"updated":1}', 200);
  }

  final deletion = Completer<http.Response>();

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    writes.add('DELETE $endpoint');
    return deletion.future;
  }

  Future<http.Response> Function() onGet = () async =>
      http.Response('{"notifications": []}', 200);

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    gets++;
    return onGet();
  }
}

class _Socket implements SocketService {
  late void Function(Map<String, dynamic>) receive;
  late void Function(Map<String, dynamic>) update;
  @override
  void onNotificationsUpdated(void Function(Map<String, dynamic>) cb) =>
      update = cb;

  @override
  void onNewNotification(void Function(Map<String, dynamic>) cb) =>
      receive = cb;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Auth extends AuthProvider {
  _Auth(this._token);

  String? _token;

  @override
  bool sessionUnconfirmed = false;

  String id = 'u1';
  String memberRole = 'USER';
  void signIn(String? token, {String account = 'u1'}) {
    id = account;
    _token = token;
    notifyListeners();
  }

  @override
  User? get user => _token == null
      ? null
      : User.fromJson({
          'id': id,
          'username': 'u',
          'email': 'u@example.com',
          'token': _token,
          'role': memberRole,
        });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer make(_Api api, _Auth auth) {
    final c = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        socketServiceProvider.overrideWithValue(_Socket()),
        authProvider.overrideWith((ref) => auth),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test(
    'a new parcel notice refreshes only the matching watched waybill once',
    () async {
      final api = _Api();
      final c = make(api, _Auth('token'));
      final n = c.read(notificationProvider.notifier);
      await c.pump();
      final watched = myParcelProvider('mine');
      c.listen(watched, (_, __) {});
      await c.read(watched.future);
      final before = api.gets;
      void tell(String id, String parcel) => n.addNotification(
        AppNotification(
          id: id,
          title: '',
          body: '',
          createdAt: DateTime.now(),
          category: NotificationCategory.general,
          actionPayload: {
            'type': 'PARCEL_UPDATE',
            'parcelId': parcel,
            'handoverCode': '123456',
          },
        ),
      );
      tell('first', 'other');
      await c.pump();
      expect(api.gets, before);
      tell('second', 'mine');
      expect(await c.read(watched.future), isNull);
      tell('second', 'mine');
      await c.pump();
      expect(api.gets, before + 1);
    },
  );

  for (final bulk in [false, true]) {
    test('stale inbox cannot undo an in-flight read (bulk=$bulk)', () async {
      final api = _Api()
        ..onGet = () async => http.Response(
          '{"notifications":[{"id":"first"},{"id":"second"}]}',
          200,
        );
      final c = make(api, _Auth('token'));
      final notifier = c.read(notificationProvider.notifier);
      await c.pump();
      expect(c.read(unreadCountProvider), 2);
      final pending = Completer<http.Response>();
      api.onGet = () => pending.future;
      final refresh = notifier.fetchNotifications();
      if (bulk) {
        final socket = c.read(socketServiceProvider) as _Socket;
        socket.update({'type': 'MARKED_ALL_READ', 'userId': 'u1'});
      } else {
        notifier.markAsRead('first');
      }
      expect(c.read(unreadCountProvider), bulk ? 0 : 1);
      pending.complete(
        http.Response(
          '{"notifications":[{"id":"third"},{"id":"first"},{"id":"second"}]}',
          200,
        ),
      );
      await refresh;
      final rows = c.read(notificationProvider);
      expect(rows.singleWhere((n) => n.id == 'first').isRead, isTrue);
      expect(rows.singleWhere((n) => n.id == 'second').isRead, bulk);
      expect(rows.singleWhere((n) => n.id == 'third').isRead, isFalse);
      expect(c.read(unreadCountProvider), bulk ? 1 : 2);
    });
  }

  test(
    'switching users clears alerts and rejects stale fetch and dismissal rollback',
    () async {
      final pending = Completer<http.Response>();
      final api = _Api()..onGet = () => pending.future;
      final auth = _Auth('token');
      final c = make(api, auth);
      final notifier = c.read(notificationProvider.notifier);
      notifier.addNotification(AppNotification.fromJson({'id': 'old'}));
      final deletion = notifier.deleteNotification('old');
      notifier.addNotification(AppNotification.fromJson({'id': 'owner'}));
      api.onGet = () async =>
          http.Response('{"notifications":[{"id":"new"}]}', 200);
      auth.signIn('new-token', account: 'u2');
      expect(c.read(notificationProvider), isEmpty);
      await Future<void>.delayed(Duration.zero);
      pending.complete(
        http.Response('{"notifications":[{"id":"owner"}]}', 200),
      );
      api.deletion.complete(http.Response('', 503));
      expect(await deletion, isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(notificationProvider).single.id, 'new');
      auth.signIn(null);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(notificationProvider), isEmpty);
      expect(c.read(notificationLoadProvider), NotificationLoadState.idle);
    },
  );

  test('refresh and socket replay cannot undo a dismissal or badge', () async {
    final api = _Api()
      ..onGet = () async =>
          http.Response('{"notifications":[{"id":"alert"}]}', 200);
    final auth = _Auth('token');
    final c = make(api, auth);
    final notifier = c.read(notificationProvider.notifier);
    await c.pump();
    final socket = c.read(socketServiceProvider) as _Socket;
    expect(c.read(unreadCountProvider), 1);
    final deletion = notifier.deleteNotification('alert');
    await notifier.refresh();
    socket.receive({'id': 'alert', 'userId': 'u1'});
    expect(c.read(notificationProvider), isEmpty);
    expect(c.read(unreadCountProvider), 0);
    api.deletion.complete(http.Response('{}', 200));
    expect(await deletion, isTrue);
    socket.receive({'id': 'alert', 'userId': 'u1'});
    await notifier.refresh();
    expect(c.read(notificationProvider), isEmpty);
    auth.signIn('next', account: 'u2');
    await c.pump();
    expect(c.read(notificationProvider).single.id, 'alert');
    expect(c.read(unreadCountProvider), 1);
  });

  for (final type in ['MARKED_READ', 'MARKED_ALL_READ']) {
    test('a rejected dismissal preserves a concurrent $type', () async {
      final api = _Api();
      final c = make(api, _Auth('token'));
      final notifier = c.read(notificationProvider.notifier);
      await c.pump();
      final socket = c.read(socketServiceProvider) as _Socket;
      socket.receive({'id': 'alert', 'userId': 'u1'});
      final deletion = notifier.deleteNotification('alert');
      socket.update({'type': type, 'notificationId': 'alert'});
      socket.receive({'id': 'alert', 'userId': 'u1'});
      expect(c.read(notificationProvider), isEmpty);
      api.deletion.complete(http.Response('{}', 503));
      expect(await deletion, isFalse);
      expect(c.read(notificationProvider).single.isRead, isTrue);
      expect(c.read(unreadCountProvider), 0);
    });
  }

  test(
    'only confirmed sessions receive alerts and recipient updates',
    () async {
      final api = _Api();
      final auth = _Auth('token');
      final c = make(api, auth);
      final notifier = c.read(notificationProvider.notifier);
      await c.pump();
      final socket = c.read(socketServiceProvider) as _Socket;
      socket.receive({'id': 'live', 'userId': 'u1'});
      socket.update({'type': 'MARKED_ALL_READ', 'userId': 'u2'});
      expect(c.read(unreadCountProvider), 1);
      auth.sessionUnconfirmed = true;
      auth.signIn('token');
      await notifier.refresh();
      socket.receive({'id': 'private', 'userId': 'u1'});
      await c.pump();
      expect(c.read(notificationProvider), isEmpty);
      expect(c.read(notificationLoadProvider), NotificationLoadState.idle);
      expect(api.gets, 1);
      auth.sessionUnconfirmed = false;
      auth.signIn('token');
      await c.pump();
      expect(api.gets, 2);
      socket.receive({'id': 'new', 'userId': 'u1'});
      expect(c.read(notificationProvider).single.id, 'new');
      auth.signIn(null);
      socket.receive({'id': 'late'});
      expect(c.read(notificationProvider), isEmpty);
    },
  );

  test(
    'a newer load wins and keeps an alert arriving during refresh',
    () async {
      final pending = Completer<http.Response>();
      final api = _Api()..onGet = () => pending.future;
      final c = make(api, _Auth('token'));
      final notifier = c.read(notificationProvider.notifier);
      api.onGet = () async =>
          http.Response('{"notifications":[{"id":"row"}]}', 200);
      final fetch = notifier.refresh();
      notifier.addNotification(AppNotification.fromJson({'id': 'live'}));
      await fetch;
      pending.complete(http.Response('', 503));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(notificationProvider).map((n) => n.id), ['live', 'row']);
      expect(c.read(notificationLoadProvider), NotificationLoadState.loaded);
    },
  );

  test(
    'an owner alert only renders from the matching session or its server inbox',
    () async {
      final api = _Api();
      final auth = _Auth('token')..memberRole = 'ADMIN';
      final c = make(api, auth);
      c.listen(notificationProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      final socket = c.read(socketServiceProvider) as _Socket;
      const alert = {
        'id': 'signup',
        'actionPayload': {'type': 'OWNER_SIGNUP'},
      };
      socket.receive({...alert, 'userId': 'u2'});
      expect(c.read(notificationProvider), isEmpty);
      socket.receive(alert);
      await Future<void>.delayed(Duration.zero);
      expect(api.gets, 2);
      expect(c.read(notificationProvider), isEmpty);
      socket.receive({...alert, 'userId': 'u1'});
      expect(c.read(notificationProvider).single.id, 'signup');
      auth.signIn(null);
      socket.receive(alert);
      expect(c.read(notificationProvider), isEmpty);
    },
  );

  test('a fetch that is in flight is loading, then loaded', () async {
    final api = _Api();
    final reply = Completer<http.Response>();
    api.onGet = () => reply.future;
    final c = make(api, _Auth('tok'));
    c.listen(notificationProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(notificationLoadProvider), NotificationLoadState.loading);
    reply.complete(http.Response('{"notifications": []}', 200));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(notificationLoadProvider), NotificationLoadState.loaded);
  });

  test('a refused fetch is failed, never an empty "all caught up"', () async {
    final api = _Api()..onGet = () async => http.Response('nope', 500);
    final c = make(api, _Auth('tok'));
    c.listen(notificationProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(notificationLoadProvider), NotificationLoadState.failed);
  });

  test('a fetch that throws is failed', () async {
    final api = _Api()..onGet = () async => throw Exception('offline');
    final c = make(api, _Auth('tok'));
    c.listen(notificationProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(notificationLoadProvider), NotificationLoadState.failed);
  });

  test('without a token nothing is asked and the state stays idle', () async {
    final api = _Api();
    final c = make(api, _Auth(null));
    c.listen(notificationProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    expect(api.gets, 0);
    expect(c.read(notificationLoadProvider), NotificationLoadState.idle);
  });

  test(
    'the list is asked for when the token appears after the build',
    () async {
      final api = _Api();
      final auth = _Auth(null);
      final c = make(api, auth);
      c.listen(notificationProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(api.gets, 0);
      auth.signIn('tok');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(api.gets, 1);
      expect(c.read(notificationLoadProvider), NotificationLoadState.loaded);
    },
  );

  group('device chat notices', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));
    Future<void> send(
      NotificationNotifier notifier,
      String message, {
      String thread = 'friend:7',
      String owner = 'u1',
    }) => notifier.noteChatPreview(
      ownerId: owner,
      threadKey: thread,
      messageId: message,
      title: 'Private sender',
      body: 'Private words $message',
    );

    test(
      'one row per thread survives refresh and older taps cannot change a newer notice',
      () async {
        final api = _Api();
        final c = make(api, _Auth('yes'));
        final notifier = c.read(notificationProvider.notifier);
        await send(notifier, 'm1');
        final first = c.read(notificationProvider).single;
        await send(notifier, 'm2');
        await send(notifier, 'm2');
        await send(notifier, 'm3', thread: 'group:7');
        await notifier.refresh();
        notifier.markAsRead(first.id);
        expect(await notifier.deleteNotification(first.id), isTrue);
        await notifier.clearChatPreview(
          ownerId: 'u1',
          threadKey: 'friend:7',
          messageId: 'm1',
        );
        final rows = c.read(chatNotificationsProvider);
        expect(rows, hasLength(2));
        expect(c.read(unreadCountProvider), 2);
        expect(rows.last.body, 'Private words m2');
        expect(
          NotificationSwipePlanner.resolveOpen(rows.last).actionName,
          'OPEN_FRIEND_CHAT',
        );
        expect(
          NotificationSwipePlanner.resolveOpen(rows.first).actionName,
          'OPEN_GROUP',
        );
        notifier.markAsRead(rows.first.id);
        expect(c.read(unreadCountProvider), 1);
        expect(await notifier.markAllAsRead(), 1);
        expect(c.read(unreadCountProvider), 0);
        expect(await notifier.deleteNotification(rows.first.id), isTrue);
        expect(api.writes, isEmpty);
        await notifier.clearChatPreview(
          ownerId: 'u1',
          threadKey: 'friend:7',
          messageId: 'm2',
        );
        expect(c.read(notificationProvider), isEmpty);
        expect(await ChatNoticeStore.load('u1'), isEmpty);
      },
    );

    test(
      'cold offline inbox restores only generic routing, never sender or text',
      () async {
        final c = make(_Api(), _Auth('yes'));
        final notifier = c.read(notificationProvider.notifier);
        await send(notifier, 'm1');
        const storage = FlutterSecureStorage();
        final stored = await storage.readAll();
        expect(stored.values.join(), isNot(contains('Private')));
        final offline = _Api()..onGet = () async => http.Response('', 503);
        final cold = make(offline, _Auth('new-token'));
        cold.read(notificationProvider);
        await Future<void>.delayed(Duration.zero);
        final item = cold.read(notificationProvider).single;
        expect(
          cold.read(notificationLoadProvider),
          NotificationLoadState.failed,
        );
        expect(item.title, 'New message');
        expect(item.body, 'Open the chat to read it.');
        expect(item.actionPayload?['friendshipId'], '7');
        await cold
            .read(notificationProvider.notifier)
            .clearChatPreview(ownerId: 'u1', threadKey: 'friend:7');
        expect(await ChatNoticeStore.load('u1'), isEmpty);
        expect(offline.writes, isEmpty);
      },
    );

    test('account changes reject stale writes, restores and clears', () async {
      final auth = _Auth('yes');
      final c = make(_Api(), auth);
      final notifier = c.read(notificationProvider.notifier);
      await send(notifier, 'm1');
      auth.signIn('other', account: 'u2');
      await send(notifier, 'old');
      expect(c.read(notificationProvider), isEmpty);
      await send(notifier, 'm2', owner: 'u2');
      await notifier.clearChatPreview(ownerId: 'u1', threadKey: 'friend:7');
      expect(c.read(notificationProvider).single.body, 'Private words m2');
      auth.signIn(null);
      expect(c.read(notificationProvider), isEmpty);
      expect(
        (await ChatNoticeStore.load('u1')).single.actionPayload?['messageId'],
        'm1',
      );
      expect(
        (await ChatNoticeStore.load('u2')).single.actionPayload?['messageId'],
        'm2',
      );
    });

    test(
      'mark all counts local and server notices without sending any local ID',
      () async {
        final api = _Api()
          ..onGet = () async =>
              http.Response('{"notifications":[{"id":"remote"}]}', 200);
        final c = make(api, _Auth('yes'));
        final notifier = c.read(notificationProvider.notifier);
        await send(notifier, 'm1');
        await notifier.refresh();
        expect(await notifier.markAllAsRead(), 2);
        expect(api.writes, ['PATCH /notifications/read-all']);
        expect((await ChatNoticeStore.load('u1')).single.isRead, isTrue);
      },
    );

    test(
      'opening a chat before the center clears only a visible message',
      () async {
        final c = make(_Api(), _Auth('yes'));
        final notifier = c.read(notificationProvider.notifier);
        await send(notifier, 'new');
        await send(notifier, 'group', thread: 'group:7');
        await ChatNoticeStore.clearStored('u1', 'friend:7', {'old'});
        expect(await ChatNoticeStore.load('u1'), hasLength(2));
        await ChatNoticeStore.clearStored('u1', 'friend:7', {'old', 'new'});
        expect(
          ChatNoticeStore.threadOf((await ChatNoticeStore.load('u1')).single),
          'group:7',
        );
      },
    );
  });
}
