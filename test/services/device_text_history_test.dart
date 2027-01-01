import 'dart:convert';
import 'dart:io';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _owner = '101';
const _peer = '202';
const _thread = 'friendship-1';
const _marker = 'private-text-must-never-be-on-disk-in-clear-';

ChatMessage _message(
  int i, {
  String sender = _peer,
  String? edit,
  bool deleted = false,
  MessageStatus status = MessageStatus.delivered,
  MessageKind kind = MessageKind.text,
  int? disappear,
  DateTime? expires,
  Map<String, dynamic>? metadata,
}) => ChatMessage(
  id: 'm$i',
  localId: 'local-$i',
  senderId: sender,
  isMe: sender == _owner,
  text: edit ?? '$_marker$i',
  kind: kind,
  timestamp: DateTime.utc(2020).add(Duration(seconds: i)),
  isEdited: edit != null,
  isDeleted: deleted,
  status: status,
  disappearAfterSeconds: disappear,
  expiresAt: expires,
  metadata: metadata,
);

List<ChatMessage> _page(int newest, int oldest) => [
  for (var i = newest; i >= oldest; i--) _message(i),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late Database db;
  late DirectHistory history;

  Future<void> open() async {
    db = await databaseFactoryFfi.openDatabase(
      '${directory.path}/azaman_history_v2.db',
    );
    history = DirectHistory(database: db);
  }

  Future<void> restart() async {
    await db.close();
    await open();
  }

  Future<List<ChatMessage>> recent() => history.restore(_owner, _thread, _peer);

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('azaman-history-');
    await open();
  });

  tearDown(() async {
    if (db.isOpen) await db.close();
    await directory.delete(recursive: true);
  });

  test(
    'a complete contact list retires stale texts and labels across restarts',
    () async {
      await history.save(_owner, _thread, _peer, _page(54, 1));
      await history.save(_owner, 'f2', '303', [_message(55, sender: '303')]);
      await history.save(_owner, 'f3', '404', [_message(56, sender: '404')]);
      await history.refreshLabels(_owner, [
        for (final pair in [(_thread, _peer), ('f2', '303'), ('f3', '404')])
          {
            'friendshipId': pair.$1,
            'blockedByMe': false,
            'friend': {'id': pair.$2},
          },
      ]);
      await restart();
      await history.reconcileFriends(_owner, {_thread: _peer, 'f3': '505'});
      await restart();
      expect(
        (await history.savedConversations(_owner)).single['friendshipId'],
        _thread,
      );
      expect(await history.restore(_owner, 'f2', '303'), isEmpty);
      expect(await history.restore(_owner, 'f3', '404'), isEmpty);
      expect((await recent()).length, 50);
      expect((await history.older(_owner, _thread, _peer, 'm5')).length, 4);
      final pending = recent();
      await history.reconcileFriends(_owner, {});
      expect(await pending, isEmpty);
      await restart();
      expect(await history.savedConversations(_owner), isEmpty);
      expect(await recent(), isEmpty);
      expect(await db.query('labels'), isEmpty);
    },
  );

  test('a damaged first page does not strand earlier messages', () async {
    await history.save(_owner, _thread, _peer, _page(103, 1));
    await db.execute(
      'UPDATE texts SET payload = zeroblob(length(payload)) WHERE stamp >= ?',
      [_message(54).timestamp.microsecondsSinceEpoch],
    );
    await restart();
    final first = await recent();
    expect(first.map((m) => m.id), _page(53, 4).map((m) => m.id));
    final last = await history.older(_owner, _thread, _peer, first.last.id);
    expect(last.map((m) => m.id), ['m3', 'm2', 'm1']);
  });

  test(
    'a reply survives deletion of its source without retaining the quote',
    () async {
      final stored = <String>[];
      await history.save(_owner, _thread, _peer, [
        _message(2).copyWith(
          replyToId: 'm1',
          replyToText: 'original private body',
          replyToSenderName: 'Original author',
        ),
        _message(1),
      ], onStored: stored.addAll);
      expect(stored, ['m1']);
      await history.forgetMessage(_owner, 'm1');
      await restart();
      final reply = (await recent()).single;
      expect(reply.id, 'm2');
      expect(reply.text, _message(2).text);
      expect(reply.replyToId, 'm1');
      expect(reply.replyToText, isNull);
      expect(reply.replyToSenderName, isNull);
    },
  );

  test('storage receipts respect the twenty-message server limit', () async {
    final batches = <List<String>>[];
    await history.save(
      _owner,
      _thread,
      _peer,
      _page(50, 1),
      onStored: batches.add,
    );
    expect(batches.map((b) => b.length), [20, 20, 10]);
    expect(
      batches.expand((b) => b).toSet(),
      _page(50, 1).map((m) => m.id).toSet(),
    );
  });

  test(
    'an eligible legacy phone page migrates once without a new receipt',
    () async {
      final old = jsonEncode({
        'user': _owner,
        'chats': {
          _thread: {
            'peer': _peer,
            'at': DateTime.now().millisecondsSinceEpoch,
            'rows': [
              {
                'id': 'legacy',
                'senderId': _peer,
                'content': 'already delivered',
                'status': 'sent',
                'edited': false,
                'createdAt': DateTime.utc(2025).toIso8601String(),
              },
            ],
          },
        },
      });
      FlutterSecureStorage.setMockInitialValues({DirectHistory.key: old});
      expect((await recent()).single.id, 'legacy');
      expect(
        await const FlutterSecureStorage().read(key: DirectHistory.key),
        isNull,
      );
      await restart();
      expect((await recent()).single.text, 'already delivered');
    },
  );

  test(
    'saved inbox labels stay private and disappear with the last text',
    () async {
      await history.save(_owner, _thread, _peer, [_message(1)]);
      await history.refreshLabels(_owner, [
        {
          'friendshipId': _thread,
          'blockedByMe': false,
          'archived': true,
          'nickname': 'private-nickname',
          'friend': {
            'id': 202,
            'username': 'privatehandle',
            'email': 'never@example.com',
            'isOnline': true,
          },
          'latestMessage': {'content': 'sensitive metadata'},
          'unreadCount': 12,
        },
        {
          'friendshipId': 'empty',
          'blockedByMe': false,
          'friend': {'id': 303},
        },
      ]);
      await restart();
      expect(await history.savedConversations('999'), isEmpty);
      final label = (await history.savedConversations(_owner)).single;
      expect(label['friendshipId'], _thread);
      expect(label['archived'], isTrue);
      expect(label['nickname'], 'private-nickname');
      expect(label['friend'], {'id': _peer, 'username': 'privatehandle'});
      expect(label.containsKey('unreadCount'), isFalse);
      expect(label.containsKey('latestMessage'), isFalse);
      for (final file in directory.listSync().whereType<File>()) {
        final raw = latin1.decode(file.readAsBytesSync());
        expect(raw, isNot(contains('privatehandle')));
        expect(raw, isNot(contains('private-nickname')));
      }
      await history.forgetMessage(_owner, 'm1');
      expect(await history.savedConversations(_owner), isEmpty);
    },
  );

  test(
    'a reopened database pages through old texts beyond six chats',
    () async {
      await history.save(_owner, _thread, _peer, _page(121, 72), hasMore: true);
      await history.save(
        _owner,
        _thread,
        _peer,
        _page(71, 22),
        older: true,
        hasMore: true,
      );
      await history.save(_owner, _thread, _peer, _page(21, 1), older: true);
      for (var i = 2; i <= 9; i++) {
        final peer = '$_peer$i';
        await history.save(_owner, 'friendship-$i', peer, [
          _message(200 + i, sender: peer),
        ]);
      }

      await restart();
      final usage = await history.deviceUsage(_owner);
      expect(usage?.chats, 9);
      expect(usage?.messages, 129);
      expect(usage?.bytes, greaterThan(0));
      final first = await recent();
      expect(first, hasLength(50));
      final second = await history.older(_owner, _thread, _peer, first.last.id);
      expect(second, hasLength(50));
      final last = await history.older(_owner, _thread, _peer, second.last.id);
      expect(last, hasLength(21));
      expect(
        [...first, ...second, ...last].map((m) => m.text),
        _page(121, 1).map((m) => m.text),
      );
      expect(
        await history.older(_owner, _thread, _peer, last.last.id),
        isEmpty,
      );
      expect(await history.older(_owner, _thread, _peer, 'unknown'), isEmpty);
      expect(await history.restore(_owner, _thread, '999'), isEmpty);
      expect(
        await history.older(_owner, _thread, '999', first.last.id),
        isEmpty,
      );
      expect(await history.restore('999', _thread, _peer), isEmpty);
      expect(
        await history.older('999', _thread, _peer, first.last.id),
        isEmpty,
      );
      expect((await recent()).first.text, '${_marker}121');
    },
  );

  test('stored content is absent from the database and its journals', () async {
    await history.save(_owner, _thread, _peer, _page(5, 1));
    expect((await recent()).first.text, '${_marker}5');
    Future<void> verifyFiles() async {
      final files = directory.listSync().whereType<File>().toList();
      expect(files, isNotEmpty);
      for (final file in files) {
        expect(
          latin1.decode(await file.readAsBytes()),
          isNot(contains(_marker)),
        );
      }
    }

    await verifyFiles();
    await db.close();
    await verifyFiles();
    await open();
    expect((await recent()).last.text, '${_marker}1');
  });

  test('a copied payload cannot appear under another message ID', () async {
    await history.save(_owner, _thread, _peer, _page(2, 1));
    final rows = await db.query('texts', orderBy: 'stamp DESC');
    expect(rows, hasLength(2));
    expect(
      await db.update(
        'texts',
        {'payload': rows.first['payload']},
        where: 'mid = ?',
        whereArgs: [rows.last['mid']],
      ),
      1,
    );
    await restart();
    final messages = await recent();
    expect(messages.map((m) => m.id), isNot(contains('m1')));
    expect(
      messages.where((m) => m.text == '${_marker}2').length,
      lessThanOrEqualTo(1),
    );
  });

  test(
    'edits, deletions and a shortened server page reconcile on disk',
    () async {
      await history.save(_owner, _thread, _peer, _page(5, 1));
      await history.save(_owner, _thread, _peer, [
        _message(5, edit: 'corrected'),
        _message(3),
      ], hasMore: true);
      await restart();
      final refreshed = await recent();
      expect(refreshed.map((m) => m.id), ['m5', 'm3', 'm2', 'm1']);
      expect(refreshed.first.isEdited, isTrue);
      expect(refreshed.first.text, 'corrected');
      await history.forgetMessage(_owner, 'm3');
      await restart();
      expect((await recent()).map((m) => m.id), ['m5', 'm2', 'm1']);
      await history.save(_owner, _thread, _peer, [_message(6)]);
      await restart();
      expect((await recent()).single.id, 'm6');
      await history.save(_owner, _thread, _peer, []);
      await restart();
      expect(await recent(), isEmpty);
    },
  );

  test('only confirmed ordinary text survives an offline reopen', () async {
    await history.save(_owner, _thread, _peer, [
      _message(10, sender: _owner, status: MessageStatus.sent),
      _message(9, deleted: true),
      _message(8, sender: '999'),
      _message(7, status: MessageStatus.sending),
      _message(6, status: MessageStatus.failed),
      _message(5, kind: MessageKind.transaction),
      _message(
        4,
        metadata: {
          'e2ee': {'version': 1},
        },
      ),
      _message(3, expires: DateTime.now().add(const Duration(days: 1))),
      _message(2, disappear: 60),
      _message(1),
    ]);
    await restart();
    final messages = await recent();
    expect(messages.map((m) => m.id), ['m10', 'm1']);
    expect(messages.first.isMe, isTrue);
    expect(messages.last.isMe, isFalse);
    expect((await history.deviceUsage(_owner))?.messages, 2);
  });

  test(
    'a live update does not duplicate or resurrect a removed thread',
    () async {
      Future<void> incoming() => history.save(
        _owner,
        _thread,
        _peer,
        [_message(3)],
        prepend: true,
        existingOnly: true,
      );
      await history.save(_owner, _thread, _peer, _page(2, 1));
      await incoming();
      await incoming();
      await restart();
      expect((await recent()).map((m) => m.id), ['m3', 'm2', 'm1']);
      await history.forget(_owner, _thread);
      await incoming();
      await restart();
      expect(await recent(), isEmpty);
    },
  );

  test(
    'removing a peer, clearing storage and signing out survive restart',
    () async {
      await history.save(_owner, _thread, _peer, _page(4, 1));
      await history.save(_owner, 'other', '303', [_message(5, sender: '303')]);
      await history.forgetPeer(_owner, _peer);
      await restart();
      expect(await recent(), isEmpty);
      expect((await history.restore(_owner, 'other', '303')).single.id, 'm5');
      expect(await history.clearDeviceHistory(_owner), isTrue);
      await restart();
      expect(await history.restore(_owner, 'other', '303'), isEmpty);
      await history.save(_owner, _thread, _peer, _page(5, 1));
      expect(await recent(), hasLength(5));
      await history.clear();
      await restart();
      expect(await recent(), isEmpty);
    },
  );
}
