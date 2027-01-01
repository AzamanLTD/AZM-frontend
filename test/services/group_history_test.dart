import 'dart:convert';
import 'dart:io';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _user = '111';
const _thread = 'private-group-identifier';
const _member = 'membership-123:2026-01-12';
const _marker = 'confidential group body';

ChatMessage _message(
  int n, {
  String sender = '222',
  String? edited,
  bool deleted = false,
  int? disappear,
  MessageStatus status = MessageStatus.delivered,
  MessageKind kind = MessageKind.text,
  Map<String, dynamic>? metadata,
}) => ChatMessage(
  id: 'message-$n',
  localId: 'temp-$n',
  senderId: sender,
  senderUsername: 'Speaker $sender',
  isMe: sender == _user,
  text: edited ?? '$_marker $n',
  kind: kind,
  timestamp: DateTime.utc(2026, 6, 1, 0, 0, n),
  status: status,
  isEdited: edited != null,
  isDeleted: deleted,
  disappearAfterSeconds: disappear,
  metadata: metadata,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late Database db;
  late DirectHistory history;

  Future<void> open() async {
    db = await databaseFactoryFfi.openDatabase('${directory.path}/history.db');
    history = DirectHistory(database: db);
  }

  Future<void> restart() async {
    await db.close();
    await open();
  }

  Future<List<ChatMessage>> read({String? before}) =>
      history.restoreGroup(_user, _thread, _member, before: before);

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    directory = await Directory.systemTemp.createTemp('group-history-');
    await open();
  });

  tearDown(() async {
    if (db.isOpen) await db.close();
    await directory.delete(recursive: true);
  });

  test(
    'archiving updates the saved label and a rejoin removes the old copy',
    () async {
      await history.saveGroup(_user, _thread, _member, [
        _message(1),
      ], name: 'Original');
      SavedGroup label(String membership) => (
        thread: _thread,
        membership: membership,
        name: 'Renamed',
        archived: true,
        muted: true,
        updatedAt: DateTime.utc(2026),
      );
      await history.refreshGroupLabels(_user, [label(_member)]);
      await restart();
      final saved = (await history.savedGroups(_user)).single;
      expect(saved.name, 'Renamed');
      expect(saved.archived, isTrue);
      expect(saved.muted, isTrue);
      await history.refreshGroupLabels(_user, [label('new membership')]);
      await restart();
      expect(await read(), isEmpty);
      expect(await history.savedGroups(_user), isEmpty);
    },
  );

  test(
    'the group directory restores only matching sealed labels, newest first',
    () async {
      await history.saveGroup(
        _user,
        _thread,
        _member,
        [_message(10)],
        name: 'Very private circle',
        archived: true,
        muted: true,
      );
      await history.saveGroup(_user, 'older', _member, [
        _message(2),
      ], name: 'Family');
      await history.saveGroup(_user, 'empty', _member, [
        _message(7, disappear: 60),
      ], name: 'Nothing');
      await history.saveGroup(_user, _thread, _member, [
        _message(12),
      ], prepend: true);
      await restart();
      final file = latin1.decode(await File(db.path).readAsBytes());
      expect(file, isNot(contains('Very private circle')));
      expect(file, isNot(contains(_member)));
      expect(await history.savedGroups('999'), isEmpty);
      final saved = await history.savedGroups(_user);
      expect(saved.map((s) => s.thread), [_thread, 'older']);
      expect(saved.first.membership, _member);
      expect(saved.first.name, 'Very private circle');
      expect(saved.first.archived, isTrue);
      expect(saved.first.muted, isTrue);
      expect(saved.first.updatedAt.toUtc(), _message(12).timestamp);
      await history.saveGroup(_user, _thread, 'rejoined', [_message(13)]);
      expect((await history.savedGroups(_user)).single.name, 'Family');
      await history.forgetGroupMessage(_user, 'older', 'message-2');
      expect(await db.query('group_labels'), isEmpty);
    },
  );

  test(
    'a damaged directory label cannot substitute for another group',
    () async {
      await history.saveGroup(_user, _thread, _member, [
        _message(1),
      ], name: 'First');
      await history.saveGroup(_user, 'other', _member, [
        _message(2),
      ], name: 'Other');
      final labels = await db.query('group_labels');
      await db.update(
        'group_labels',
        {'payload': labels.first['payload']},
        where: 'thread=?',
        whereArgs: [labels.last['thread']],
      );
      await restart();
      expect(await history.savedGroups(_user), hasLength(1));
      expect(await read(), hasLength(1));
      expect(await history.restoreGroup(_user, 'other', _member), hasLength(1));
    },
  );

  test(
    'revocation and clearing discard pending directory reads and labels',
    () async {
      await history.saveGroup(_user, _thread, _member, [
        _message(1),
      ], name: 'First');
      await history.saveGroup(_user, 'other', _member, [
        _message(2),
      ], name: 'Other');
      final pending = history.savedGroups(_user);
      await history.forgetGroupsExcept(_user, {'other'});
      expect(await pending, isEmpty);
      expect((await history.savedGroups(_user)).single.name, 'Other');
      await history.forgetGroup(_user, 'other');
      expect(await db.query('group_labels'), isEmpty);
      await history.saveGroup(_user, _thread, _member, [
        _message(3),
      ], name: 'Renamed');
      await restart();
      expect((await history.savedGroups(_user)).single.name, 'Renamed');
      final clearing = history.savedGroups(_user);
      await history.clear();
      expect(await clearing, isEmpty);
      expect(await db.query('group_labels'), isEmpty);
    },
  );

  test(
    'sealed pages survive restart and stay bound to their membership',
    () async {
      await history.saveGroup(_user, _thread, _member, [
        for (var n = 0; n < 51; n++) _message(n),
        _message(51, sender: _user),
      ]);
      await restart();
      final bytes = await File(db.path).readAsBytes();
      for (final clear in [
        _marker,
        'Speaker 222',
        _thread,
        _member,
        'message-51',
      ]) {
        expect(latin1.decode(bytes), isNot(contains(clear)));
      }
      expect(await history.restoreGroup('999', _thread, _member), isEmpty);
      expect(await history.restoreGroup(_user, _thread, 'new-member'), isEmpty);
      expect(await history.restoreGroup(_user, 'another', _member), isEmpty);
      expect(await history.savedConversations(_user), isEmpty);
      final first = await read();
      expect(first, hasLength(DirectHistory.pageSize));
      expect(first.first.isMe, isTrue);
      expect(first.last.senderUsername, 'Speaker 222');
      final second = await read(before: first.last.id);
      expect(second.map((m) => m.id), ['message-1', 'message-0']);
      expect(await read(before: 'invalid'), isEmpty);
      await history.saveGroup(_user, _thread, 'new-member', [_message(88)]);
      expect(await read(), isEmpty);
    },
  );

  test('only ordinary confirmed text and reply references persist', () async {
    await history.saveGroup(_user, _thread, _member, [
      _message(1, disappear: 60),
      _message(2, kind: MessageKind.transaction),
      _message(3, metadata: {'payment': true}),
      _message(4, status: MessageStatus.sending),
      _message(5, deleted: true),
      _message(6, kind: MessageKind.image),
      _message(7, sender: ''),
      _message(8).copyWith(replyToId: 'message-1', replyToText: 'sensitive'),
    ]);
    await restart();
    final row = (await read()).single;
    expect(row.id, 'message-8');
    expect(row.replyToId, 'message-1');
    expect(row.replyToText, isNull);
  });

  test(
    'page replacement, edits and removals keep unrelated messages',
    () async {
      await history.saveGroup(_user, _thread, _member, [
        for (var n = 1; n <= 5; n++) _message(n),
      ]);
      await history.saveGroup(_user, _thread, _member, [
        _message(5, edited: 'changed'),
        _message(3, deleted: true),
      ], hasMore: true);
      final updated = await read();
      expect(updated.map((m) => m.id), ['message-5', 'message-2', 'message-1']);
      expect(updated.first.text, 'changed');
      expect(updated.first.isEdited, isTrue);
      final pending = read();
      await history.forgetGroupMessage(_user, _thread, 'message-5');
      expect((await pending).map((m) => m.id), ['message-2', 'message-1']);
      await restart();
      expect((await read()).map((m) => m.id), ['message-2', 'message-1']);
      await history.saveGroup(_user, _thread, _member, []);
      expect(await read(), isEmpty);
    },
  );

  test(
    'removal cancels an in-flight read and respects other threads',
    () async {
      await history.saveGroup(_user, _thread, _member, [_message(1)]);
      await history.saveGroup(_user, 'other', _member, [_message(1)]);
      await history.save(_user, _thread, '222', [_message(1)]);
      final pending = read();
      await history.forgetGroupsExcept(_user, {'other'});
      expect(await pending, isEmpty);
      await restart();
      expect(await read(), isEmpty);
      expect(await history.restoreGroup(_user, 'other', _member), hasLength(1));
      await history.forgetGroup(_user, 'other');
      expect(await history.restoreGroup(_user, 'other', _member), isEmpty);
      expect(await history.restore(_user, _thread, '222'), hasLength(1));
    },
  );

  test(
    'corrupted payloads are skipped and sign-out destroys group history',
    () async {
      await history.saveGroup(_user, _thread, _member, [
        for (var n = 0; n <= 51; n++) _message(n),
      ]);
      await db.execute(
        'UPDATE group_texts SET payload = zeroblob(length(payload)) WHERE stamp = ?',
        [_message(51).timestamp.microsecondsSinceEpoch],
      );
      final page = await read();
      expect(page, hasLength(50));
      expect(page.first.id, 'message-50');
      final pending = read();
      await history.clear();
      expect(await pending, isEmpty);
      expect(await db.query('group_texts'), isEmpty);
      await restart();
      expect(await read(), isEmpty);
    },
  );
}
