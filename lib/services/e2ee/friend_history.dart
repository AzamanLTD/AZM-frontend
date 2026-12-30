part of 'friend_device.dart';

/// Explicit, bounded text transfer in the private pilot. Keep the independently
/// generated key separate from the archive. Neither belongs in the relay,
/// settings, a chat message or ordinary OS backup. No device keys, approvals,
/// pending sends or session state are portable.
extension RecentFriendHistory on FriendDevice {
  static const _maxArchiveBytes = 256 * 1024;

  static Future<SecretKey> newRecoveryKey() =>
      AesGcm.with256bits().newSecretKey();

  // The receiving phone must already have enrolled and won fresh mutual
  // approval. The peer must still be the same reviewed identity.
  List<int> _archiveContext(FriendReview review) => utf8.encode(
    jsonEncode([
      'azaman-recent-private-text-v1',
      account,
      review.friendship,
      review.peer,
      review.theirs.device,
      review.theirs.identity,
      review.theirs.signing,
    ]),
  );

  Future<Map<String, Packet>> _visible(String friendship, int peer) async {
    final source = transport;
    if (source is! FriendHistorySource) {
      throw E2eeException('HISTORY_UNAVAILABLE');
    }
    _guard();
    final rows = await (source as FriendHistorySource).recentPrivateRows(
      friendship,
      peer,
    );
    _guard();
    final seen = <String>{};
    final visible = <String, Packet>{};
    for (final row in rows) {
      final id = row['id'];
      if (id is! String ||
          id.trim().isEmpty ||
          id.length > 128 ||
          !seen.add(id) ||
          row['friendshipId'] != friendship) {
        throw E2eeException('HISTORY_UNAVAILABLE');
      }
      final sent = row['senderId'] == account && row['receiverId'] == peer;
      final received = row['senderId'] == peer && row['receiverId'] == account;
      final meta = row['metadata'];
      if ((!sent && !received) ||
          row['messageType'] != 'TEXT' ||
          row['content'] != '' ||
          row['deletedAt'] != null ||
          !row.containsKey('expiresAt') ||
          row['expiresAt'] != null ||
          meta is! Packet ||
          meta['e2ee'] is! Packet) {
        continue;
      }
      final local = row['localId'];
      if (sent && (local is! String || local.isEmpty || local.length > 100)) {
        continue;
      }
      visible[id] = row;
    }
    return visible;
  }

  Future<Uint8List> backupRecentText({
    required String friendship,
    required int peer,
    required SecretKey recoveryKey,
    Set<String> withdrawn = const {},
  }) => _run(() async {
    _validate(friendship, peer);
    final state = await _read();
    final review = await _authorized(state, friendship, peer);
    final page = await _visible(friendship, peer);
    final rows = <Packet>[];
    for (final entry in state['inbox'] as List? ?? const []) {
      if (entry['friendship'] != friendship || entry['peer'] != peer) continue;
      final id = entry['id'] as String;
      final row = page[id];
      if (row == null ||
          withdrawn.contains(id) ||
          (entry['sent'] == true) != (row['senderId'] == account)) {
        continue;
      }
      final sent = row['senderId'] == account;
      final envelope = row['metadata']['e2ee'] as Packet;
      if (!sent && entry['fingerprint'] == null) continue;
      final scope = sent
          ? _sentScope(friendship, peer, id, row['localId'], envelope)
          : null;
      final text = await _cached(
        state,
        friendship,
        peer,
        id,
        sentScope: scope,
        envelope: envelope,
      );
      if (text != null) {
        rows.add({
          'id': id,
          'sent': sent,
          'fingerprint': _fingerprint(envelope),
          if (sent) 'localId': row['localId'],
          'text': text,
        });
      }
    }
    if (rows.isEmpty) throw E2eeException('NO_TRANSFERABLE_HISTORY');
    final sealed = await AesGcm.with256bits().encrypt(
      utf8.encode(jsonEncode(rows)),
      secretKey: recoveryKey,
      aad: _archiveContext(review),
    );
    final bytes = sealed.concatenation();
    if (bytes.length > _maxArchiveBytes) {
      throw E2eeException('DEVICE_STORE_FULL');
    }
    _guard();
    await _authorized(state, friendship, peer);
    return bytes;
  });

  /// Verify the archive before reading history. Stage all changes in memory
  /// and persist the whole inbox with one device-state write. On a lost reply
  /// or failed write, retry the same bytes. Never evict a newer local message.
  Future<({int restored, int present, int unavailable})> restoreRecentText({
    required String friendship,
    required int peer,
    required SecretKey recoveryKey,
    required Uint8List archive,
    Set<String> withdrawn = const {},
  }) => _run(() async {
    _validate(friendship, peer);
    final state = await _read();
    final review = await _authorized(state, friendship, peer);
    final invalid = E2eeException('HISTORY_UNREADABLE');
    if (archive.length <= 28 || archive.length > _maxArchiveBytes) {
      throw invalid;
    }
    final List records;
    try {
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox.fromConcatenation(archive, nonceLength: 12, macLength: 16),
        secretKey: recoveryKey,
        aad: _archiveContext(review),
      );
      records = jsonDecode(utf8.decode(clear)) as List;
    } catch (_) {
      throw invalid;
    }
    if (records.isEmpty || records.length > 48) throw invalid;
    final seen = <String>{};
    final page = await _visible(friendship, peer);
    final inbox = state['inbox'] as List? ?? const [];
    var restored = 0, present = 0, unavailable = 0;
    for (final record in records) {
      if (record is! Packet) throw invalid;
      final id = record['id'];
      final text = record['text'];
      final sent = record['sent'];
      if (id is! String ||
          !seen.add(id) ||
          sent is! bool ||
          text is! String ||
          text.trim().isEmpty ||
          utf8.encode(text).length > 16000) {
        throw invalid;
      }
      final row = page[id];
      if (row == null || withdrawn.contains(id)) {
        unavailable++;
        continue;
      }
      final envelope = row['metadata']['e2ee'] as Packet;
      final fingerprint = _fingerprint(envelope);
      if (sent != (row['senderId'] == account) ||
          record['fingerprint'] != fingerprint ||
          (sent && row['localId'] != record['localId'])) {
        throw E2eeException('HISTORY_CHANGED');
      }
      if (inbox.any((entry) => entry['id'] == id)) {
        // An unrelated or unreadable local record is not proof that a
        // previous restore finished. Do not overwrite it or claim success.
        final existing = await _cached(
          state,
          friendship,
          peer,
          id,
          sentScope: sent
              ? _sentScope(friendship, peer, id, row['localId'], envelope)
              : null,
          envelope: envelope,
        );
        if (existing != text) throw E2eeException('HISTORY_CHANGED');
        present++;
        continue;
      }
      await _remember(
        state,
        friendship,
        peer,
        id,
        text,
        sentScope: sent
            ? _sentScope(friendship, peer, id, row['localId'], envelope)
            : null,
        receivedFingerprint: sent ? null : fingerprint,
        importing: true,
      );
      restored++;
    }
    _guard();
    await _authorized(state, friendship, peer);
    if (restored != 0) await _save(state);
    return (restored: restored, present: present, unavailable: unavailable);
  });
}
