part of 'direct_history.dart';

// The authenticated group provider supplies the active membership. A saved
// label can never grant membership or establish delivery.
const _groupTable = '''
CREATE TABLE IF NOT EXISTS group_texts (
  thread TEXT NOT NULL, membership TEXT NOT NULL, mid TEXT NOT NULL,
  stamp INTEGER NOT NULL, payload BLOB NOT NULL,
  PRIMARY KEY (thread, membership, stamp, mid), UNIQUE (thread, mid)
)
''';

const _groupLabelsTable = '''
CREATE TABLE IF NOT EXISTS group_labels (
  thread TEXT PRIMARY KEY, membership TEXT NOT NULL, payload BLOB NOT NULL
)
''';

const _deleteUnusedLabel = '''
DELETE FROM group_labels WHERE thread=? AND NOT EXISTS (
  SELECT 1 FROM group_texts WHERE thread=group_labels.thread
    AND membership=group_labels.membership
)
''';

typedef SavedGroup = ({
  String thread,
  String membership,
  String name,
  bool archived,
  bool muted,
  DateTime updatedAt,
});

class _PendingGroupRead {
  _PendingGroupRead(this.user, this.thread, this.membership);
  _PendingGroupRead.directory(this.user) : thread = null, membership = null;
  final String user;
  final String? thread;
  final String? membership;
  bool revoked = false;
  final removed = <String>{};
}

bool _ordinaryGroupText(ChatMessage m) =>
    !m.isEncrypted &&
    m.kind == MessageKind.text &&
    m.id.trim().isNotEmpty &&
    (int.tryParse(m.senderId) ?? 0) > 0 &&
    !m.isDeleted &&
    m.expiresAt == null &&
    m.disappearAfterSeconds == null &&
    m.forwardedFromUser == null &&
    m.mediaUrl == null &&
    m.localFile == null &&
    m.amount == null &&
    m.metadata?.isNotEmpty != true &&
    m.linkPreview == null &&
    m.text.isNotEmpty &&
    m.text.length <= 65536 &&
    DirectHistory._statuses.containsKey(m.status.name);

extension GroupHistory on DirectHistory {
  List<int> _groupAad(String t, String membership, String id, int stamp) => utf8
      .encode(jsonEncode(['group-v1', _disk._owner, t, membership, id, stamp]));

  Future<void> saveGroup(
    String user,
    String thread,
    String membership,
    Iterable<ChatMessage> page, {
    bool prepend = false,
    bool older = false,
    bool hasMore = false,
    String? name,
    bool archived = false,
    bool muted = false,
  }) {
    if (thread.trim().isEmpty || membership.trim().isEmpty) {
      return Future.value();
    }
    final generation = _generation;
    final messages = page.where((m) => m.id.isNotEmpty).toList();
    final ids = messages.map((m) => m.id).toSet();
    for (final pending in _groupReads) {
      if (pending.user == user && pending.thread == null) {
        pending.revoked = true;
      }
      if (pending.user != user || pending.thread != thread) continue;
      if (pending.membership != membership || !prepend && !older) {
        pending.revoked = true;
      } else {
        pending.removed.addAll(ids);
      }
    }
    return _run(() async {
      if (generation != _generation) return;
      final db = await _open(user);
      if (db == null) return;
      final t = _disk._token('group', thread);
      final member = _disk._token('membership', membership);
      final rows = <Map<String, Object>>[];
      for (final m in messages.where(_ordinaryGroupText)) {
        final id = _disk._token('group-mid', m.id);
        final stamp = m.timestamp.microsecondsSinceEpoch;
        // Never duplicate quoted text or authority-bearing badges.
        final box = await _DeviceTextHistory._cipher.encrypt(
          utf8.encode(
            jsonEncode({
              'id': m.id,
              'sender': m.senderId,
              if (m.senderUsername != null) 'name': m.senderUsername,
              'text': m.text,
              'status': m.status.name,
              'edited': m.isEdited,
              if (m.replyToId?.isNotEmpty == true) 'reply': m.replyToId,
            }),
          ),
          secretKey: _disk._secret,
          aad: _groupAad(t, member, id, stamp),
        );
        rows.add({
          'thread': t,
          'membership': member,
          'mid': id,
          'stamp': stamp,
          'payload': box.concatenation(),
        });
      }
      if (generation != _generation) return;
      final batch = db.batch();
      batch.delete(
        'group_texts',
        where: 'thread=? AND membership<>?',
        whereArgs: [t, member],
      );
      if (!prepend) {
        final times =
            messages.map((m) => m.timestamp.microsecondsSinceEpoch).toList()
              ..sort();
        // Adjacent cursor pages may share a timestamp. Reconcile only their
        // interior and use explicit IDs at either boundary.
        if (times.isNotEmpty || (!older && !hasMore)) {
          batch.delete(
            'group_texts',
            where: [
              'thread=?',
              if (older) 'stamp<?',
              if (hasMore) 'stamp>?',
            ].join(' AND '),
            whereArgs: [t, if (older) times.last, if (hasMore) times.first],
          );
        }
      }
      for (final id in ids) {
        batch.delete(
          'group_texts',
          where: 'thread=? AND mid=?',
          whereArgs: [t, _disk._token('group-mid', id)],
        );
      }
      for (final row in rows) {
        batch.insert(
          'group_texts',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      if (name != null && name.trim().isNotEmpty) {
        await _writeGroupLabel(
          batch,
          t,
          member,
          thread,
          membership,
          name,
          archived,
          muted,
        );
      }
      batch.rawDelete(_deleteUnusedLabel, [t]);
      await batch.commit(noResult: true);
    });
  }

  Future<void> _writeGroupLabel(
    Batch batch,
    String t,
    String member,
    String thread,
    String membership,
    String name,
    bool archived,
    bool muted,
  ) async {
    final label = await _DeviceTextHistory._cipher.encrypt(
      utf8.encode(
        jsonEncode({
          'thread': thread,
          'membership': membership,
          'name': name.trim(),
          'archived': archived,
          'muted': muted,
        }),
      ),
      secretKey: _disk._secret,
      aad: _groupAad(t, member, 'label', 0),
    );
    batch.insert('group_labels', {
      'thread': t,
      'membership': member,
      'payload': label.concatenation(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // Synchronize only existing copies. A fresh list must never create an
  // offline inbox row for a conversation that has no saved text.
  Future<void> refreshGroupLabels(String user, List<SavedGroup> groups) {
    final generation = _generation;
    final byId = {for (final g in groups) g.thread: g};
    for (final read in _groupReads) {
      if (read.user != user) continue;
      final group = byId[read.thread];
      if (read.thread == null ||
          (group != null && group.membership != read.membership)) {
        read.revoked = true;
      }
    }
    return _run(() async {
      if (generation != _generation) return;
      final db = await _open(user);
      if (db == null) return;
      final saved = await db.query(
        'group_labels',
        columns: ['thread', 'membership'],
      );
      if (saved.isEmpty) return;
      final existing = {
        for (final row in saved) row['thread']: row['membership'],
      };
      final batch = db.batch();
      for (final g in groups) {
        final t = _disk._token('group', g.thread);
        if (!existing.containsKey(t)) continue;
        final member = _disk._token('membership', g.membership);
        if (existing[t] != member) {
          batch.delete('group_labels', where: 'thread=?', whereArgs: [t]);
          batch.delete('group_texts', where: 'thread=?', whereArgs: [t]);
        } else if (g.name.trim().isNotEmpty) {
          await _writeGroupLabel(
            batch,
            t,
            member,
            g.thread,
            g.membership,
            g.name,
            g.archived,
            g.muted,
          );
        }
      }
      if (generation == _generation) await batch.commit(noResult: true);
    });
  }

  /// Show labels only for memberships with ordinary texts left on the device.
  /// These labels do not contain names of members, permissions or message text.
  Future<List<SavedGroup>> savedGroups(String user) async {
    final generation = _generation;
    final pending = _PendingGroupRead.directory(user);
    _groupReads.add(pending);
    final result = <SavedGroup>[];
    bool cancelled() => generation != _generation || pending.revoked;
    try {
      await _run(() async {
        if (cancelled()) return;
        final db = await _open(user);
        if (db == null) return;
        final cipher = _DeviceTextHistory._cipher;
        final rows = await db.rawQuery('''
          SELECT l.*, (SELECT stamp FROM group_texts
            WHERE thread=l.thread AND membership=l.membership
            ORDER BY stamp DESC LIMIT 1) AS latest
          FROM group_labels l ORDER BY latest DESC, l.thread
        ''');
        for (final row in rows) {
          if (cancelled()) return;
          if (row['latest'] == null) continue;
          final token = row['thread'] as String;
          final member = row['membership'] as String;
          try {
            final clear = await cipher.decrypt(
              SecretBox.fromConcatenation(
                row['payload'] as Uint8List,
                nonceLength: cipher.nonceLength,
                macLength: cipher.macAlgorithm.macLength,
              ),
              secretKey: _disk._secret,
              aad: _groupAad(token, member, 'label', 0),
            );
            final label = jsonDecode(utf8.decode(clear)) as Map;
            final thread = label['thread'] as String;
            final membership = label['membership'] as String;
            if (_disk._token('group', thread) != token ||
                _disk._token('membership', membership) != member) {
              continue;
            }
            result.add((
              thread: thread,
              membership: membership,
              name: label['name'] as String,
              archived: label['archived'] == true,
              muted: label['muted'] == true,
              updatedAt: DateTime.fromMicrosecondsSinceEpoch(
                row['latest'] as int,
              ),
            ));
          } on SecretBoxAuthenticationError {
            continue;
          } on FormatException {
            continue;
          } on ArgumentError {
            continue;
          }
        }
      });
      return cancelled() ? [] : result;
    } finally {
      _groupReads.remove(pending);
    }
  }

  Future<List<ChatMessage>> restoreGroup(
    String user,
    String thread,
    String membership, {
    String? before,
  }) async {
    if (thread.trim().isEmpty || membership.trim().isEmpty) return [];
    final generation = _generation;
    final pending = _PendingGroupRead(user, thread, membership);
    _groupReads.add(pending);
    final result = <ChatMessage>[];
    bool cancelled() => generation != _generation || pending.revoked;
    try {
      await _run(() async {
        if (cancelled()) return;
        final db = await _open(user);
        if (db == null) return;
        final t = _disk._token('group', thread);
        final member = _disk._token('membership', membership);
        const scope = 'thread=? AND membership=?';
        String? cursorId;
        int? cursorStamp;
        if (before != null) {
          cursorId = _disk._token('group-mid', before);
          final cursor = await db.query(
            'group_texts',
            columns: ['stamp'],
            where: '$scope AND mid=?',
            whereArgs: [t, member, cursorId],
          );
          if (cursor.isEmpty) return;
          cursorStamp = cursor.single['stamp'] as int;
        }
        final cipher = _DeviceTextHistory._cipher;
        while (!cancelled() && result.length < DirectHistory.pageSize) {
          final remaining = DirectHistory.pageSize - result.length;
          final found = await db.query(
            'group_texts',
            where: cursorStamp == null
                ? scope
                : '$scope AND (stamp < ? OR (stamp = ? AND mid < ?))',
            whereArgs: [
              t,
              member,
              if (cursorStamp != null) ...[cursorStamp, cursorStamp, cursorId],
            ],
            orderBy: 'stamp DESC, mid DESC',
            limit: remaining,
          );
          for (final record in found) {
            if (cancelled()) return;
            final id = record['mid'] as String;
            final stamp = record['stamp'] as int;
            try {
              final clear = await cipher.decrypt(
                SecretBox.fromConcatenation(
                  record['payload'] as Uint8List,
                  nonceLength: cipher.nonceLength,
                  macLength: cipher.macAlgorithm.macLength,
                ),
                secretKey: _disk._secret,
                aad: _groupAad(t, member, id, stamp),
              );
              final row = jsonDecode(utf8.decode(clear)) as Map;
              if (_disk._token('group-mid', row['id']) != id ||
                  pending.removed.contains(row['id'])) {
                continue;
              }
              result.add(
                ChatMessage(
                  id: row['id'],
                  localId: row['id'],
                  senderId: row['sender'],
                  senderUsername: row['name'],
                  isMe: row['sender'] == user,
                  text: row['text'],
                  replyToId: row['reply'],
                  kind: MessageKind.text,
                  timestamp: DateTime.fromMicrosecondsSinceEpoch(stamp),
                  isEdited: row['edited'] == true,
                  status: DirectHistory._statuses[row['status']]!,
                ),
              );
            } on SecretBoxAuthenticationError {
              continue;
            } on FormatException {
              continue;
            } on ArgumentError {
              continue;
            }
          }
          if (found.length < remaining) break;
          cursorStamp = found.last['stamp'] as int;
          cursorId = found.last['mid'] as String;
        }
      });
      if (cancelled()) return [];
      result.removeWhere((m) => pending.removed.contains(m.id));
      return result;
    } finally {
      _groupReads.remove(pending);
    }
  }

  // Edit and delete broadcasts identify the message, but not its group.
  // Drop only that row, even when its room is closed on this phone.
  Future<void> forgetGroupEvent(String user, String messageId) {
    if (user.isEmpty || messageId.trim().isEmpty) return Future.value();
    final generation = _generation;
    for (final pending in _groupReads) {
      if (pending.user != user) continue;
      if (pending.thread == null) {
        pending.revoked = true;
      } else {
        pending.removed.add(messageId);
      }
    }
    return _run(() async {
      if (generation != _generation) return;
      final db = await _open(user);
      if (db == null) return;
      final id = _disk._token('group-mid', messageId);
      final rows = await db.query(
        'group_texts',
        columns: ['thread'],
        where: 'mid=?',
        whereArgs: [id],
      );
      if (rows.isEmpty) return;
      final batch = db.batch();
      batch.delete('group_texts', where: 'mid=?', whereArgs: [id]);
      for (final row in rows) {
        batch.rawDelete(_deleteUnusedLabel, [row['thread']]);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> forgetGroup(String user, String thread) =>
      _removeGroupRows(user, thread, null);

  Future<void> forgetGroupMessage(
    String user,
    String thread,
    String messageId,
  ) => _removeGroupRows(user, thread, messageId);

  Future<void> _removeGroupRows(String user, String thread, String? id) {
    for (final pending in _groupReads) {
      if (pending.user == user && pending.thread == null) {
        pending.revoked = true;
      }
      if (user != pending.user || thread != pending.thread) continue;
      if (id == null) {
        pending.revoked = true;
      } else {
        pending.removed.add(id);
      }
    }
    return _run(() async {
      final db = await _open(user);
      if (db == null) return;
      final batch = db.batch();
      batch.delete(
        'group_texts',
        where: id == null ? 'thread=?' : 'thread=? AND mid=?',
        whereArgs: [
          _disk._token('group', thread),
          if (id != null) _disk._token('group-mid', id),
        ],
      );
      batch.rawDelete(_deleteUnusedLabel, [_disk._token('group', thread)]);
      await batch.commit(noResult: true);
    });
  }

  /// Only call this after a complete, authoritative membership list.
  Future<void> forgetGroupsExcept(String user, Set<String> threads) {
    final keep = threads.toSet();
    for (final pending in _groupReads) {
      if (pending.user == user && !keep.contains(pending.thread)) {
        pending.revoked = true;
      }
    }
    return _run(() async {
      final db = await _open(user);
      if (db == null) return;
      final allowed = {
        for (final thread in keep) _disk._token('group', thread),
      };
      final existing = await db.rawQuery(
        'SELECT thread FROM group_texts UNION SELECT thread FROM group_labels',
      );
      final batch = db.batch();
      for (final row in existing) {
        if (allowed.contains(row['thread'])) continue;
        batch.delete(
          'group_labels',
          where: 'thread=?',
          whereArgs: [row['thread']],
        );
        batch.delete(
          'group_texts',
          where: 'thread=?',
          whereArgs: [row['thread']],
        );
      }
      await batch.commit(noResult: true);
    });
  }
}
