part of 'direct_history.dart';

// A customer looking at their own messages with a business. Staff threads
// use separate authorization and are never read or written through this API.
typedef CustomerText = ({String id, String text, bool mine, DateTime at});

const _customerTable = '''
CREATE TABLE IF NOT EXISTS customer_texts (
  thread TEXT NOT NULL, mid TEXT NOT NULL, stamp INTEGER NOT NULL,
  ordinal INTEGER NOT NULL, revision TEXT NOT NULL, payload BLOB NOT NULL,
  PRIMARY KEY (thread, stamp, ordinal, mid), UNIQUE (thread, mid)
)
''';

class _PendingCustomerRead {
  _PendingCustomerRead(this.owner, this.shop);
  final String owner;
  final String shop;
  bool cancelled = false;
}

extension CustomerHistory on DirectHistory {
  void _cancelCustomerReads(String owner, String shop) {
    for (final pending in _customerReads) {
      if (pending.owner == owner && pending.shop == shop) {
        pending.cancelled = true;
      }
    }
  }

  List<int> _customerAad(
    String owner,
    String thread,
    String mid,
    int stamp,
    int ordinal,
    String revision,
  ) => utf8.encode(
    jsonEncode([
      'business-customer-v1',
      owner,
      thread,
      mid,
      stamp,
      ordinal,
      revision,
    ]),
  );

  /// A full snapshot replaces only this shopper's conversation with this
  /// business. A confirmed send can extend it without replacing earlier rows.
  Future<void> saveCustomerTexts(
    String owner,
    String shop,
    List<CustomerText> rows, {
    bool append = false,
  }) {
    if (owner.trim().isEmpty ||
        shop.trim().isEmpty ||
        (append && rows.isEmpty)) {
      return Future.value();
    }
    final snapshot = rows.toList(growable: false);
    final ids = <String>{};
    for (final row in snapshot) {
      if (row.id.trim().isEmpty ||
          !ids.add(row.id) ||
          row.text.trim().isEmpty ||
          row.text.length > 65536) {
        // An invalid response cannot authorize replacement of a good page.
        return Future.value();
      }
    }
    _cancelCustomerReads(owner, shop);
    final generation = _generation;
    return _run(() async {
      if (generation != _generation) return;
      final db = await _open(owner);
      if (db == null) return;
      final thread = _disk._token('customer-thread', shop);
      final existing = <String, Map<String, Object?>>{};
      if (!append) {
        final stored = await db.query(
          'customer_texts',
          columns: ['mid', 'stamp', 'ordinal', 'revision'],
          where: 'thread=?',
          whereArgs: [thread],
        );
        for (final row in stored) {
          existing[row['mid'] as String] = row;
        }
      }
      final batch = db.batch();
      final positions = <int, int>{};
      var changed = false;
      for (final row in snapshot) {
        if (generation != _generation) return;
        final id = _disk._token('customer-mid', row.id);
        final stamp = row.at.microsecondsSinceEpoch;
        // The server supplies oldest first. Preserve ordering even when
        // multiple rows arrive with an identical clock value.
        int ordinal;
        if (append) {
          final same = await db.rawQuery(
            'SELECT ordinal FROM customer_texts WHERE thread=? AND mid=? AND stamp=?',
            [thread, id, stamp],
          );
          if (same.isNotEmpty) {
            ordinal = same.single['ordinal'] as int;
          } else {
            final next =
                positions[stamp] ??
                (await db.rawQuery(
                      'SELECT COALESCE(MAX(ordinal), -1)+1 AS next FROM customer_texts WHERE thread=? AND stamp=?',
                      [thread, stamp],
                    )).single['next']
                    as int;
            ordinal = next;
            positions[stamp] = next + 1;
          }
        } else {
          ordinal = positions[stamp] ?? 0;
          positions[stamp] = ordinal + 1;
        }
        final body = jsonEncode([row.id, row.text, row.mine]);
        final revision = _disk._token(
          'customer-content',
          jsonEncode([thread, body]),
        );
        final old = existing.remove(id);
        if (old != null &&
            old['stamp'] == stamp &&
            old['ordinal'] == ordinal &&
            old['revision'] == revision) {
          continue;
        }
        final box = await _DeviceTextHistory._cipher.encrypt(
          utf8.encode(body),
          secretKey: _disk._secret,
          aad: _customerAad(owner, thread, id, stamp, ordinal, revision),
        );
        batch.insert('customer_texts', {
          'thread': thread,
          'mid': id,
          'stamp': stamp,
          'ordinal': ordinal,
          'revision': revision,
          'payload': box.concatenation(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        changed = true;
      }
      for (final id in existing.keys) {
        batch.delete(
          'customer_texts',
          where: 'thread=? AND mid=?',
          whereArgs: [thread, id],
        );
        changed = true;
      }
      if (changed && generation == _generation) {
        await batch.commit(noResult: true);
      }
    });
  }

  Future<List<CustomerText>> restoreCustomerTexts(
    String owner,
    String shop, {
    String? before,
  }) async {
    if (owner.trim().isEmpty || shop.trim().isEmpty) return [];
    final generation = _generation;
    final pending = _PendingCustomerRead(owner, shop);
    _customerReads.add(pending);
    final result = <CustomerText>[];
    bool cancelled() => generation != _generation || pending.cancelled;
    try {
      await _run(() async {
        if (cancelled()) return;
        final db = await _open(owner);
        if (db == null) return;
        final thread = _disk._token('customer-thread', shop);
        final cipher = _DeviceTextHistory._cipher;
        final damaged = <String>[];
        final args = <Object>[thread];
        var where = 'thread=?';
        if (before != null) {
          final mid = _disk._token('customer-mid', before);
          final cursor = await db.query(
            'customer_texts',
            columns: ['stamp', 'ordinal'],
            where: 'thread=? AND mid=?',
            whereArgs: [thread, mid],
          );
          if (cursor.isEmpty || cancelled()) return;
          where += ' AND (stamp, ordinal, mid) < (?, ?, ?)';
          args.addAll([
            cursor.single['stamp'] as int,
            cursor.single['ordinal'] as int,
            mid,
          ]);
        }
        var offset = 0;
        while (!cancelled() && result.length < DirectHistory.pageSize) {
          final remaining = DirectHistory.pageSize - result.length;
          final page = await db.query(
            'customer_texts',
            where: where,
            whereArgs: args,
            orderBy: 'stamp DESC, ordinal DESC, mid DESC',
            limit: remaining,
            offset: offset,
          );
          for (final row in page) {
            if (cancelled()) return;
            final id = row['mid'] as String;
            final stamp = row['stamp'] as int;
            final ordinal = row['ordinal'] as int;
            final revision = row['revision'] as String;
            try {
              final clear = await cipher.decrypt(
                SecretBox.fromConcatenation(
                  row['payload'] as Uint8List,
                  nonceLength: cipher.nonceLength,
                  macLength: cipher.macAlgorithm.macLength,
                ),
                secretKey: _disk._secret,
                aad: _customerAad(owner, thread, id, stamp, ordinal, revision),
              );
              final body = jsonDecode(utf8.decode(clear)) as List;
              if (_disk._token('customer-mid', body.first) != id) continue;
              result.add((
                id: body[0] as String,
                text: body[1] as String,
                mine: body[2] as bool,
                at: DateTime.fromMicrosecondsSinceEpoch(stamp, isUtc: true),
              ));
            } on SecretBoxAuthenticationError {
              damaged.add(id);
            } on ArgumentError {
              damaged.add(id);
            } on FormatException {
              damaged.add(id);
            }
          }
          if (page.length < remaining) break;
          offset += page.length;
        }
        // A broken row must be replaceable on the next authoritative refresh,
        // even if the server content hash itself has not changed.
        if (damaged.isNotEmpty && !cancelled()) {
          final repair = db.batch();
          for (final id in damaged) {
            repair.delete(
              'customer_texts',
              where: 'thread=? AND mid=?',
              whereArgs: [thread, id],
            );
          }
          await repair.commit(noResult: true);
        }
      });
      return cancelled() ? [] : result.reversed.toList();
    } finally {
      _customerReads.remove(pending);
    }
  }

  Future<void> forgetCustomerTexts(String owner, String shop) {
    _cancelCustomerReads(owner, shop);
    return _run(() async {
      final db = await _open(owner);
      if (db == null) return;
      await db.delete(
        'customer_texts',
        where: 'thread=?',
        whereArgs: [_disk._token('customer-thread', shop)],
      );
    });
  }
}
