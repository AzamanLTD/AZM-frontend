part of 'direct_history.dart';

// All access is serialized by DirectHistory, including migration and sign-out.
// Only opaque lookup tokens, chronological order and sealed payloads reach SQL.
class _DeviceTextHistory {
  _DeviceTextHistory(this.injected);
  final Database? injected;
  static const _key = 'azm.chat.history.key.v2';
  static const _phone = MethodChannel('azaman/phone');
  static const _storage = ChatDeviceStorage();
  static final _cipher = AesGcm.with256bits();
  Database? _database;
  late SecretKey _secret;
  late crypto.Hmac _mac;
  String? _owner;
  String _token(String domain, String value) =>
      _mac.convert(utf8.encode(jsonEncode([domain, value]))).toString();

  Future<Database?> _open() async {
    if (_database?.isOpen == true) return _database;
    var db = injected;
    if (db == null) {
      if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return null;
      String? dir;
      try {
        dir = await _phone.invokeMethod<String>('chatHistoryDirectory');
      } on MissingPluginException {
        return null;
      }
      if (dir == null || dir.isEmpty) return null;
      db = await openDatabase(paths.join(dir, 'azaman_history_v2.db'));
    }
    await db.execute(
      'CREATE TABLE IF NOT EXISTS texts (thread TEXT NOT NULL, peer TEXT NOT NULL, mid TEXT PRIMARY KEY, stamp INTEGER NOT NULL, payload BLOB NOT NULL)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS timeline ON texts(thread, peer, stamp DESC, mid DESC)',
    );
    await db.execute('CREATE INDEX IF NOT EXISTS by_peer ON texts(peer)');
    await db.execute(
      'CREATE TABLE IF NOT EXISTS labels (thread TEXT PRIMARY KEY, peer TEXT NOT NULL, payload BLOB NOT NULL)',
    );
    await db.execute(_customerTable);
    await db.execute(_groupTable);
    await db.execute(
      'CREATE INDEX IF NOT EXISTS group_by_message ON group_texts(mid)',
    );
    await db.execute(_groupLabelsTable);
    return _database = db;
  }

  Future<Database?> forUser(String owner) async {
    final db = await _open();
    if (db == null) return null;
    if (owner.isEmpty) throw StateError('Missing account');
    if (_owner == owner) return db;
    final stored = await _storage.read(key: _key);
    final Map record;
    if (stored == null) {
      // An old database without its device-only key is not recoverable.
      await db.delete('labels');
      await db.delete('texts');
      await db.delete('customer_texts');
      await db.delete('group_labels');
      await db.delete('group_texts');
      record = {
        'owner': owner,
        'content': base64Encode(
          await (await _cipher.newSecretKey()).extractBytes(),
        ),
        'index': base64Encode(
          await (await _cipher.newSecretKey()).extractBytes(),
        ),
      };
      await _storage.write(key: _key, value: jsonEncode(record));
    } else {
      record = jsonDecode(stored) as Map;
    }
    if (record['owner'] != owner) throw StateError('Different account');
    _secret = SecretKey(base64Decode(record['content']));
    _mac = crypto.Hmac(crypto.sha256, base64Decode(record['index']));
    _owner = owner;
    return db;
  }

  Future<void> destroy() async {
    _owner = null;
    _secret = SecretKey(const []);
    _mac = crypto.Hmac(crypto.sha256, const []);
    try {
      await _storage.delete(key: _key);
    } finally {
      final db = await _open();
      await db?.delete('labels');
      await db?.delete('texts');
      await db?.delete('customer_texts');
      await db?.delete('group_labels');
      await db?.delete('group_texts');
    }
  }

  // Names are available for the inbox only. This projection deliberately
  // supplies no membership, read count, payment, presence or block authority.
  Future<void> updateLabels(
    Database db,
    List<Map<String, dynamic>> friends,
  ) async {
    if (friends.isEmpty) return;
    // A single opened conversation should only touch its own index range.
    final one = friends.length == 1
        ? (friends.first['friendshipId'] ?? friends.first['id'])?.toString()
        : null;
    final known = one == null
        ? await db.rawQuery('SELECT DISTINCT thread, peer FROM texts')
        : await db.query(
            'texts',
            columns: ['thread', 'peer'],
            where: 'thread=?',
            whereArgs: [_token('thread', one)],
            limit: 1,
          );
    if (known.isEmpty) return;
    final saved = {for (final row in known) row['thread']: row['peer']};
    final batch = db.batch();
    for (final row in friends) {
      final f = row['friend'];
      final thread = (row['friendshipId'] ?? row['id'])?.toString();
      if (thread == null ||
          thread.isEmpty ||
          f is! Map ||
          row['blockedByMe'] != false) {
        continue;
      }
      final peer = f['id']?.toString();
      if (peer == null || peer.isEmpty) continue;
      final t = _token('thread', thread);
      final p = _token('peer', peer);
      if (saved[t] != p) continue;
      final data = {
        'friendshipId': thread,
        'friend': {
          'id': peer,
          for (final k in ['displayName', 'username', 'profilePictureUrl'])
            if (f[k] is String) k: f[k],
        },
        if (row['nickname'] is String) 'nickname': row['nickname'],
        'archived': row['archived'] == true,
        'muted': row['muted'] == true,
      };
      final box = await _cipher.encrypt(
        utf8.encode(jsonEncode(data)),
        secretKey: _secret,
        aad: _aad(t, p, 'inbox', 0),
      );
      batch.insert('labels', {
        'thread': t,
        'peer': p,
        'payload': box.concatenation(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<List<Map<String, dynamic>>> directory(Database db) async {
    final rows = await db.rawQuery(
      'SELECT l.*, (SELECT stamp FROM texts WHERE thread=l.thread AND peer=l.peer ORDER BY stamp DESC LIMIT 1) AS latest FROM labels l ORDER BY latest DESC',
    );
    final result = <Map<String, dynamic>>[];
    for (final row in rows) {
      if (row['latest'] == null) continue;
      try {
        final clear = await _cipher.decrypt(
          SecretBox.fromConcatenation(
            row['payload'] as Uint8List,
            nonceLength: _cipher.nonceLength,
            macLength: _cipher.macAlgorithm.macLength,
          ),
          secretKey: _secret,
          aad: _aad(row['thread'] as String, row['peer'] as String, 'inbox', 0),
        );
        final label = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
        result.add({
          ...label,
          'lastMessage': 'Saved on this phone',
          'lastMessageTime': DateTime.fromMicrosecondsSinceEpoch(
            row['latest'] as int,
          ),
        });
      } on SecretBoxAuthenticationError {
        continue;
      } on FormatException {
        continue;
      } on ArgumentError {
        continue;
      }
    }
    return result;
  }

  Future<void> reconcileFriends(
    Database db,
    Map<String, String> members,
  ) async {
    final keep = {
      for (final entry in members.entries)
        _token('thread', entry.key): _token('peer', entry.value),
    };
    await db.transaction((tx) async {
      final pairs = await tx.rawQuery(
        'SELECT thread, peer FROM texts UNION SELECT thread, peer FROM labels',
      );
      final batch = tx.batch();
      for (final row in pairs) {
        if (keep[row['thread']] == row['peer']) continue;
        for (final table in ['texts', 'labels']) {
          batch.delete(
            table,
            where: 'thread=? AND peer=?',
            whereArgs: [row['thread'], row['peer']],
          );
        }
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> remove(
    Database db, {
    String? thread,
    String? peer,
    String? id,
  }) async {
    final column = id != null
        ? 'mid'
        : peer != null
        ? 'peer'
        : 'thread';
    await db.delete(
      'texts',
      where: '$column = ?',
      whereArgs: [_token(column, id ?? peer ?? thread!)],
    );
    if (id == null) {
      await db.delete(
        'labels',
        where: '$column = ?',
        whereArgs: [_token(column, peer ?? thread!)],
      );
    } else {
      await db.rawDelete(
        'DELETE FROM labels WHERE NOT EXISTS (SELECT 1 FROM texts WHERE texts.thread=labels.thread)',
      );
    }
  }

  List<int> _aad(String t, String p, String id, int stamp) =>
      utf8.encode(jsonEncode(['direct-v2', _owner, t, p, id, stamp]));

  Future<List<String>> save(
    Database db,
    String thread,
    String peer,
    List<Map<String, Object>> rows, {
    required bool prepend,
    required bool existingOnly,
    required bool older,
    required bool hasMore,
    required List<ChatMessage> page,
  }) async {
    final t = _token('thread', thread);
    final p = _token('peer', peer);
    final sealed = <Map<String, Object>>[];
    for (final row in rows) {
      final id = _token('mid', row['id'] as String);
      final stamp = DateTime.parse(
        row['createdAt'] as String,
      ).microsecondsSinceEpoch;
      final box = await _cipher.encrypt(
        utf8.encode(jsonEncode(row)),
        secretKey: _secret,
        aad: _aad(t, p, id, stamp),
      );
      sealed.add({
        'thread': t,
        'peer': p,
        'mid': id,
        'stamp': stamp,
        'payload': box.concatenation(),
      });
    }
    return db.transaction((tx) async {
      if (existingOnly &&
          (await tx.query(
            'texts',
            columns: ['mid'],
            where: 'thread=? AND peer=?',
            whereArgs: [t, p],
            limit: 1,
          )).isEmpty) {
        return <String>[];
      }
      if (!prepend) {
        await tx.delete(
          'texts',
          where: 'thread=? AND peer<>?',
          whereArgs: [t, p],
        );
        // Only reconcile the time span actually covered by this server page.
        // Explicit tombstones also remove a row on a timestamp boundary.
        final times =
            page.map((m) => m.timestamp.microsecondsSinceEpoch).toList()
              ..sort();
        if (times.isNotEmpty || (!older && !hasMore)) {
          final filters = ['thread=?'];
          final args = <Object>[t];
          if (older) {
            filters.add('stamp < ?');
            args.add(times.last);
          }
          if (hasMore) {
            filters.add('stamp > ?');
            args.add(times.first);
          }
          await tx.delete(
            'texts',
            where: filters.join(' AND '),
            whereArgs: args,
          );
        }
      }
      final batch = tx.batch();
      if (!existingOnly) {
        for (final message in page) {
          if (message.id.isNotEmpty) {
            batch.delete(
              'texts',
              where: 'thread=? AND mid=?',
              whereArgs: [t, _token('mid', message.id)],
            );
          }
        }
      }
      for (final row in sealed) {
        batch.insert(
          'texts',
          row,
          conflictAlgorithm: existingOnly
              ? ConflictAlgorithm.ignore
              : ConflictAlgorithm.replace,
        );
      }
      batch.rawDelete(
        'DELETE FROM labels WHERE thread=? AND NOT EXISTS (SELECT 1 FROM texts WHERE texts.thread=labels.thread AND texts.peer=labels.peer)',
        [t],
      );
      await batch.commit(noResult: true);
      return [
        for (final row in rows)
          // The server accepts delivery receipts for plain non-replies only.
          if (row['senderId'] == peer && row['replyToId'] == null)
            row['id'] as String,
      ];
    });
  }

  Future<List<ChatMessage>> read(
    Database db,
    String user,
    String thread,
    String peer,
    String? before,
  ) async {
    final t = _token('thread', thread);
    final p = _token('peer', peer);
    const scope = 'thread=? AND peer=?';
    String? cursorId;
    int? cursorStamp;
    if (before != null) {
      cursorId = _token('mid', before);
      final cursor = await db.query(
        'texts',
        columns: ['stamp'],
        where: '$scope AND mid=?',
        whereArgs: [t, p, cursorId],
      );
      if (cursor.isEmpty) return [];
      cursorStamp = cursor.single['stamp'] as int;
    }
    final result = <ChatMessage>[];
    // A short page signals end of history to the caller. Advance past
    // unreadable records so a single damaged body cannot hide older texts.
    while (result.length < DirectHistory.pageSize) {
      final remaining = DirectHistory.pageSize - result.length;
      final found = await db.query(
        'texts',
        where: cursorStamp == null
            ? scope
            : '$scope AND (stamp < ? OR (stamp = ? AND mid < ?))',
        whereArgs: [
          t,
          p,
          if (cursorStamp != null) ...[cursorStamp, cursorStamp, cursorId],
        ],
        orderBy: 'stamp DESC, mid DESC',
        limit: remaining,
      );
      for (final record in found) {
        final id = record['mid'] as String;
        final stamp = record['stamp'] as int;
        try {
          final clear = await _cipher.decrypt(
            SecretBox.fromConcatenation(
              record['payload'] as Uint8List,
              nonceLength: _cipher.nonceLength,
              macLength: _cipher.macAlgorithm.macLength,
            ),
            secretKey: _secret,
            aad: _aad(t, p, id, stamp),
          );
          final row = jsonDecode(utf8.decode(clear)) as Map;
          if (_token('mid', row['id']) != id ||
              (row['senderId'] != user && row['senderId'] != peer)) {
            continue;
          }
          result.add(
            ChatMessage(
              id: row['id'],
              localId: row['id'],
              senderId: row['senderId'],
              isMe: row['senderId'] == user,
              text: row['content'],
              replyToId: row['replyToId'] as String?,
              kind: MessageKind.text,
              timestamp: DateTime.fromMicrosecondsSinceEpoch(stamp),
              isEdited: row['edited'] == true,
              status: DirectHistory._statuses[row['status']]!,
            ),
          );
        } on SecretBoxAuthenticationError {
          // Never display a record whose body or routing fields changed.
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
    return result;
  }
}
