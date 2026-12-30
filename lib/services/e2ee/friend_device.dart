import 'dart:convert';

import 'package:azaman/services/chat_device_storage.dart';
import 'package:azaman/services/e2ee/e2ee_service.dart';
import 'package:azaman/services/e2ee/friend_consent.dart';
import 'package:azaman/services/e2ee/friend_transport.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

part 'friend_history.dart';

abstract interface class DeviceVault {
  Future<String?> read(String key);
  Future<void> save(String key, String value);
}

class NativeDeviceVault implements DeviceVault {
  const NativeDeviceVault();
  static const _vault = ChatDeviceStorage();

  @override
  Future<String?> read(String key) {
    if (kIsWeb) throw E2eeException('NATIVE_DEVICE_REQUIRED');
    return _vault.read(key: key);
  }

  @override
  Future<void> save(String key, String value) {
    if (kIsWeb) throw E2eeException('NATIVE_DEVICE_REQUIRED');
    return _vault.write(key: key, value: value);
  }
}

/// A single writer for device keys, one-time key use, session state and the
/// pending ciphertext. No network send may precede the durable local write.
/// This client is for a gated single-device pilot, never automatic enrollment.
class FriendDevice {
  FriendDevice({
    required this.account,
    required this.isCurrent,
    required this.transport,
    this.vault = const NativeDeviceVault(),
  });
  final int account;
  final bool Function() isCurrent;
  final FriendTransport transport;
  final DeviceVault vault;
  static Future<void> _tail = Future.value();
  String get _key => 'az.friend.device.1.$account';

  Future<T> _run<T>(Future<T> Function() op) {
    final result = _tail.then((_) {
      _guard();
      return op();
    });
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  void _guard() {
    if (account <= 0 || !isCurrent()) throw E2eeException('SESSION_CHANGED');
  }

  Future<void> _save(Packet state) async {
    _guard();
    final value = jsonEncode(state);
    if (value.length > 512 * 1024) throw E2eeException('DEVICE_STORE_FULL');
    await vault.save(_key, value);
    _guard();
  }

  Future<Packet> _read({bool enrolling = false}) async {
    final raw = await vault.read(_key);
    _guard();
    if (raw == null && enrolling) return {};
    if (raw == null) throw E2eeException('DEVICE_NOT_REGISTERED');
    final state = jsonDecode(raw) as Packet;
    if (state['account'] != account ||
        state['version'] != 1 ||
        (!enrolling && state['registered'] != true)) {
      throw E2eeException('DEVICE_NOT_REGISTERED');
    }
    return state;
  }

  /// Registration is an explicit device action. A retry reuses the same keys.
  Future<void> enroll() => _run(() async {
    final state = await _read(enrolling: true);
    if (state['registered'] == true) return;
    if (state.isEmpty) {
      final signer = Ed25519();
      final signing = await signer.newKeyPair();
      final signingPub = b64((await signing.extractPublicKey()).bytes);
      final identity = await newX25519Pair();
      final pre = await newX25519Pair();
      final id = base64Url
          .encode((await newX25519Pair()).publicKey)
          .replaceAll('=', '');
      Future<String> sign(String line) async =>
          b64((await signer.sign(utf8.encode(line), keyPair: signing)).bytes);
      final oneTime = [for (int i = 0; i < 12; i++) await newX25519Pair()];
      state.addAll({
        'account': account,
        'version': 1,
        'registered': false,
        'identity': identity.privateKeyB64,
        'signer': b64(await signing.extractPrivateKeyBytes()),
        'signed': pre.privateKeyB64,
        'keys': {for (final (i, k) in oneTime.indexed) '$i': k.privateKeyB64},
        'sessions': <String, dynamic>{},
        'public': {
          'deviceId': id,
          'identityPublicKey': identity.publicKeyB64,
          'signingPublicKey': signingPub,
          'identityBindingSignature': await sign(
            '$BIND_PREFIX|${identity.publicKeyB64}|$signingPub',
          ),
          'signedPreKey': {
            'keyId': 1,
            'publicKey': pre.publicKeyB64,
            'signature': await sign('$SPK_PREFIX|1|${pre.publicKeyB64}'),
          },
          'oneTimePreKeys': [
            for (final (i, k) in oneTime.indexed)
              {'keyId': i, 'publicKey': k.publicKeyB64},
          ],
        },
      });
      await _save(state);
    }
    final pub = state['public'] as Packet;
    if (await transport.register(pub) != pub['deviceId']) {
      throw E2eeException('DEVICE_UNCONFIRMED');
    }
    state['registered'] = true;
    await _save(state);
  });

  Future<void> _binding(
    String identity,
    String signing,
    String signature,
  ) async {
    if (!await verifyDeviceBinding(
      signingPublicKeyB64: signing,
      identityPublicKeyB64: identity,
      bindingSignatureB64: signature,
    )) {
      throw E2eeException('IDENTITY_UNCONFIRMED');
    }
  }

  void _validate(String friendship, int peer) {
    if (peer <= 0 ||
        peer == account ||
        !RegExp(r'^[a-zA-Z0-9_-]{1,100}$').hasMatch(friendship)) {
      throw E2eeException('INVALID_CONTACT');
    }
  }

  Future<FriendReview> inspect({
    required String friendship,
    required int peer,
  }) => _run(() async {
    _validate(friendship, peer);
    final state = await _read();
    final current = await _review(state, friendship, peer);
    if (_sessionChanged(state, current)) {
      return current.withChange(PhoneChange.afterSession);
    }
    final pin = state['approvals']?[friendship] as Packet?;
    if (pin != null && !mapEquals(pin, {'peer': peer, ...current.submission})) {
      return current.withChange(PhoneChange.afterApproval);
    }
    return current;
  });

  Future<FriendReview> _review(
    Packet state,
    String friendship,
    int peer,
  ) async {
    final response = await transport.review(friendship);
    final checked = await FriendReview.read(
      response,
      account,
      peer,
      friendship,
      state['public'],
    );
    _guard();
    return checked;
  }

  bool _sessionChanged(Packet state, FriendReview current) {
    final session = state['sessions'][current.friendship] as Packet?;
    return session != null &&
        (session['peer'] != current.peer ||
            session['device'] != current.theirs.device ||
            session['identity'] != current.theirs.identity ||
            session['signing'] != current.theirs.signing);
  }

  void _matchSession(Packet state, FriendReview current) {
    if (_sessionChanged(state, current)) {
      throw E2eeException('CONTACT_CHANGED');
    }
  }

  /// Confirmation only applies to the two identities the user compared.
  /// Never replace a live session or a sealed pending delivery on a new key.
  Future<FriendReview> approve(FriendReview checked) => _run(() async {
    _validate(checked.friendship, checked.peer);
    final state = await _read();
    if (checked.account != account || !checked.mine.matches(state['public'])) {
      throw E2eeException('DEVICE_CHANGED');
    }
    _matchSession(state, checked);
    final response = await transport.approve(
      checked.friendship,
      checked.submission,
    );
    final receipt = await FriendReview.read(
      response,
      account,
      checked.peer,
      checked.friendship,
      state['public'],
    );
    if (!mapEquals(checked.submission, receipt.submission)) {
      throw E2eeException('CONTACT_CHANGED');
    }
    if (!receipt.consented) throw E2eeException('CHAT_UNCONFIRMED');
    final approvals = state['approvals'] ??= <String, dynamic>{};
    approvals[checked.friendship] = {
      'peer': checked.peer,
      ...checked.submission,
    };
    await _save(state);
    return receipt;
  });

  Future<FriendReview> _authorized(
    Packet state,
    String friendship,
    int peer,
  ) async {
    final pin = state['approvals']?[friendship] as Packet?;
    if (pin == null || pin['peer'] != peer) {
      throw E2eeException('REVIEW_REQUIRED');
    }
    final current = await _review(state, friendship, peer);
    if (!current.ready ||
        !mapEquals(pin, {'peer': peer, ...current.submission})) {
      throw E2eeException('REVIEW_REQUIRED');
    }
    _matchSession(state, current);
    return current;
  }

  Future<String> send({
    required String friendship,
    required int peer,
    required String localId,
    required String text,
  }) => _run(() async {
    _validate(friendship, peer);
    if (text.trim().isEmpty ||
        utf8.encode(text).length > 16000 ||
        !RegExp(r'^[a-zA-Z0-9_.:-]{1,100}$').hasMatch(localId)) {
      throw E2eeException('INVALID_MESSAGE');
    }
    final state = await _read();
    final pub = state['public'] as Packet;
    final sessions = state['sessions'] as Packet;
    final session = (sessions[friendship] ?? <String, dynamic>{}) as Packet;
    if (session['pending'] != null) throw E2eeException('DELIVERY_PENDING');
    if (session['lastLocalId'] == localId) {
      throw E2eeException('ALREADY_CONFIRMED');
    }
    final approved = await _authorized(state, friendship, peer);
    late final DoubleRatchetSession ratchet;
    Packet? init;
    if (session.isEmpty) {
      final bundle = await transport.claim(friendship, peer);
      _guard();
      if (!approved.theirs.matches(bundle)) {
        throw E2eeException('CONTACT_CHANGED');
      }
      final spk = bundle['signedPreKey'] as Packet;
      final otp = bundle['oneTimePreKey'] as Packet?;
      await _binding(
        bundle['identityPublicKey'],
        bundle['signingPublicKey'],
        bundle['bindingSignature'],
      );
      if (!await verifySignedPreKeySignature(
        signingPublicKeyB64: bundle['signingPublicKey'],
        signedPreKeyId: spk['keyId'],
        signedPreKeyPublicKeyB64: spk['publicKey'],
        signatureB64: spk['signature'],
      )) {
        throw E2eeException('PREKEY_UNCONFIRMED');
      }
      final established = await initiateX3DH(
        ourIdentityPrivateKeyB64: state['identity'],
        theirIdentityPublicKeyB64: bundle['identityPublicKey'],
        theirSignedPreKeyPublicKeyB64: spk['publicKey'],
        theirOneTimePreKeyPublicKeyB64: otp?['publicKey'],
      );
      ratchet = await DoubleRatchetSession.initiator(
        established.sharedKey,
        spk['publicKey'],
      );
      init = {
        'ek': established.ephemeral.publicKeyB64,
        'spkId': spk['keyId'],
        'otpkId': otp?['keyId'],
      };
      session.addAll({
        'peer': peer,
        'device': bundle['deviceId'],
        'identity': bundle['identityPublicKey'],
        'signing': bundle['signingPublicKey'],
      });
    } else {
      if (session['peer'] != peer) throw E2eeException('CONTACT_CHANGED');
      ratchet = DoubleRatchetSession.parse(session['ratchet']);
    }
    final sealed = await ratchet.encrypt(
      text,
      MessageContext(
        conversationId: friendship,
        senderDeviceId: pub['deviceId'],
        senderIdentityKey: pub['identityPublicKey'],
        recipientIdentityKey: session['identity'],
      ),
    );
    final envelope = <String, dynamic>{
      'v': 1,
      'deviceId': pub['deviceId'],
      'ik': pub['identityPublicKey'],
      'recipientDeviceId': session['device'],
      'recipientIdentity': session['identity'],
      if (init != null) 'init': init,
      'h': sealed.header.toJson(),
      'nonce': b64(sealed.nonce),
      'ct': b64(sealed.ciphertext),
    };
    session['ratchet'] = ratchet.serialize();
    session['pending'] = {'localId': localId, 'e2ee': envelope};
    sessions[friendship] = session;
    await _save(state);
    return _deliver(state, friendship, session);
  });

  /// Revalidate the active pair once before revealing any cached page.
  Future<void> verifyAccess({required String friendship, required int peer}) =>
      _run(() async {
        _validate(friendship, peer);
        final state = await _read();
        await _authorized(state, friendship, peer);
      });

  Future<bool> hasPending({required String friendship, required int peer}) =>
      _run(() async {
        _validate(friendship, peer);
        final state = await _read();
        final session = state['sessions'][friendship] as Packet?;
        return session != null &&
            session['peer'] == peer &&
            session['pending'] != null;
      });

  Future<String> retry({required String friendship, required int peer}) =>
      _run(() async {
        _validate(friendship, peer);
        final state = await _read();
        final session = state['sessions'][friendship] as Packet?;
        if (session == null ||
            session['peer'] != peer ||
            session['pending'] == null) {
          throw E2eeException('NO_PENDING_MESSAGE');
        }
        await _authorized(state, friendship, peer);
        return _deliver(state, friendship, session);
      });

  Future<String> _deliver(
    Packet state,
    String friendship,
    Packet session,
  ) async {
    final pending = session['pending'] as Packet;
    _guard();
    final id = await transport.relay(
      friendship,
      pending['localId'],
      pending['e2ee'],
    );
    if (id.trim().isEmpty) throw E2eeException('CHAT_UNCONFIRMED');
    session['lastLocalId'] = pending['localId'];
    session.remove('pending');
    await _save(state);
    _sentProof = (
      id: id,
      scope: _sentScope(
        friendship,
        session['peer'],
        id,
        pending['localId'],
        pending['e2ee'],
      ),
    );
    return id;
  }

  // Ephemeral proof for the sending instance. It contains no message text.
  // A relay acknowledgment alone does not prove retention is permitted.
  ({String id, String scope})? _sentProof;

  // Database JSON can return object members in a different order.
  Object? _ordered(Object? value) {
    if (value is! Packet) return value;
    return {
      for (final key in value.keys.toList()..sort()) key: _ordered(value[key]),
    };
  }

  String _sentScope(
    String friendship,
    int peer,
    String id,
    String localId,
    Packet envelope,
  ) {
    return jsonEncode([
      'sent-v1',
      account,
      friendship,
      peer,
      id,
      localId,
      _ordered(envelope),
    ]);
  }

  // Reopening an already authenticated message must not consume its receive
  // key twice. Bound this pilot cache across all contacts, outside the ratchet.
  // Only retain text when the server explicitly reports no expiry.
  Future<SecretKey> _historyKey({required bool create}) async {
    final storageKey = '$_key.inbox';
    final encoded = await vault.read(storageKey);
    _guard();
    if (encoded != null) return SecretKey(unb64(encoded));
    if (!create) throw E2eeException('LOCAL_HISTORY_UNAVAILABLE');
    final key = await AesGcm.with256bits().newSecretKey();
    final value = b64(await key.extractBytes());
    _guard();
    await vault.save(storageKey, value);
    _guard();
    return key;
  }

  List<int> _scope(
    String friendship,
    int peer,
    String id,
    String? fingerprint,
  ) => utf8.encode(
    jsonEncode([
      fingerprint == null ? 'received-v1' : 'received-v2',
      account,
      friendship,
      peer,
      id,
      if (fingerprint != null) fingerprint,
    ]),
  );

  // Bind new local copies to the exact envelope, including its recipient.
  // Older phone-only entries remain readable but are ineligible for transfer.
  String _fingerprint(Packet envelope) =>
      sha256.convert(utf8.encode(jsonEncode(_ordered(envelope)))).toString();

  Future<void> _remember(
    Packet state,
    String friendship,
    int peer,
    String id,
    String text, {
    String? sentScope,
    String? receivedFingerprint,
    bool importing = false,
  }) async {
    final entries = (state['inbox'] ??= <dynamic>[]) as List;
    final key = await _historyKey(create: entries.isEmpty);
    final box = await AesGcm.with256bits().encrypt(
      utf8.encode(text),
      secretKey: key,
      aad: sentScope == null
          ? _scope(friendship, peer, id, receivedFingerprint)
          : utf8.encode(sentScope),
    );
    entries.removeWhere((e) => e['id'] == id);
    entries.add({
      'id': id,
      'friendship': friendship,
      'peer': peer,
      if (sentScope != null) 'sent': true,
      if (receivedFingerprint != null) 'fingerprint': receivedFingerprint,
      'box': b64(box.concatenation()),
    });
    while (entries.length > 48 || jsonEncode(entries).length > 128 * 1024) {
      if (importing) throw E2eeException('DEVICE_STORE_FULL');
      entries.removeAt(0);
    }
  }

  /// Call only after checking that the message is still visible to this account.
  /// A miss is never an instruction to download or retry ordinary plaintext.
  Future<String?> cachedIncoming({
    required String friendship,
    required int peer,
    required String id,
    Packet? envelope,
  }) => _run(() async {
    _validate(friendship, peer);
    final state = await _read();
    return _cached(state, friendship, peer, id, envelope: envelope);
  });

  // As for received text, the caller verifies current access once per page.
  // Sent and received copies share a size limit and one erasure path.
  Future<String?> sentText({
    required String friendship,
    required int peer,
    required Packet message,
    String? confirmedText,
  }) => _run(() async {
    _validate(friendship, peer);
    final id = message['id'];
    final localId = message['localId'];
    final metadata = message['metadata'];
    if (id is! String ||
        id.isEmpty ||
        id.length > 128 ||
        localId is! String ||
        localId.isEmpty ||
        localId.length > 100 ||
        message['friendshipId'] != friendship ||
        message['senderId'] != account ||
        message['receiverId'] != peer ||
        message['content'] != '' ||
        message['messageType'] != 'TEXT' ||
        message['deletedAt'] != null ||
        !message.containsKey('expiresAt') ||
        message['expiresAt'] != null ||
        metadata is! Packet ||
        metadata['e2ee'] is! Packet) {
      return null;
    }
    final scope = _sentScope(friendship, peer, id, localId, metadata['e2ee']);
    final state = await _read();
    if (confirmedText != null && _sentProof == (id: id, scope: scope)) {
      _sentProof = null;
      await _remember(
        state,
        friendship,
        peer,
        id,
        confirmedText,
        sentScope: scope,
      );
      await _save(state);
      return confirmedText;
    }
    return _cached(state, friendship, peer, id, sentScope: scope);
  });

  Future<String?> _cached(
    Packet state,
    String friendship,
    int peer,
    String id, {
    String? sentScope,
    Packet? envelope,
  }) async {
    final entries = state['inbox'] as List? ?? const [];
    for (final entry in entries) {
      if ((entry['sent'] == true) != (sentScope != null) ||
          entry['id'] != id ||
          entry['peer'] != peer ||
          entry['friendship'] != friendship) {
        continue;
      }
      final fingerprint = entry['fingerprint'] as String?;
      if (envelope != null &&
          fingerprint != null &&
          fingerprint != _fingerprint(envelope)) {
        throw E2eeException('HISTORY_CHANGED');
      }
      final key = await _historyKey(create: false);
      final bytes = await AesGcm.with256bits().decrypt(
        SecretBox.fromConcatenation(
          unb64(entry['box']),
          nonceLength: 12,
          macLength: 16,
        ),
        secretKey: key,
        aad: sentScope == null
            ? _scope(friendship, peer, id, fingerprint)
            : utf8.encode(sentScope),
      );
      _guard();
      return utf8.decode(bytes);
    }
    return null;
  }

  /// Forget a withdrawn item or clear this chat without losing session keys
  /// or a pending encrypted delivery.
  Future<void> forgetIncoming({
    required String friendship,
    required int peer,
    String? id,
  }) => _forget(friendship, peer, id == null ? null : {id});

  /// A server page can reveal several withdrawals missed while offline.
  /// Erase them together. An empty set must never mean the whole conversation.
  Future<void> forgetWithdrawn({
    required String friendship,
    required int peer,
    required Set<String> ids,
  }) => _forget(friendship, peer, Set<String>.of(ids));

  Future<void> _forget(String friendship, int peer, Set<String>? ids) =>
      _run(() async {
        _validate(friendship, peer);
        final state = await _read();
        final inbox = state['inbox'] as List?;
        if (inbox == null) return;
        final count = inbox.length;
        inbox.removeWhere(
          (e) =>
              e['friendship'] == friendship &&
              e['peer'] == peer &&
              (ids == null || ids.contains(e['id'])),
        );
        if (inbox.length != count) await _save(state);
      });

  Future<String> receive({
    required String friendship,
    required int peer,
    required Packet message,
  }) => _run(() async {
    _validate(friendship, peer);
    if (message['friendshipId'] != friendship ||
        message['senderId'] != peer ||
        message['receiverId'] != account ||
        message['deletedAt'] != null ||
        message['content'] != '') {
      throw E2eeException('INVALID_CONTACT');
    }
    final expires = message['expiresAt'];
    if (expires != null && !DateTime.parse(expires).isAfter(DateTime.now())) {
      throw E2eeException('MESSAGE_EXPIRED');
    }
    final meta = message['metadata'] as Packet;
    final envelope = meta['e2ee'] as Packet;
    final state = await _read();
    final pub = state['public'] as Packet;
    final approved = await _authorized(state, friendship, peer);
    if (envelope['deviceId'] != approved.theirs.device ||
        envelope['ik'] != approved.theirs.identity ||
        meta['signingPublicKey'] != approved.theirs.signing ||
        envelope['v'] != 1 ||
        envelope['recipientDeviceId'] != pub['deviceId'] ||
        envelope['recipientIdentity'] != pub['identityPublicKey']) {
      throw E2eeException('DEVICE_CHANGED');
    }
    final sessions = state['sessions'] as Packet;
    final session = (sessions[friendship] ?? <String, dynamic>{}) as Packet;
    late final DoubleRatchetSession ratchet;
    if (session.isEmpty) {
      final init = envelope['init'] as Packet?;
      if (init == null || init['spkId'] != pub['signedPreKey']['keyId']) {
        throw E2eeException('SESSION_REQUIRED');
      }
      await _binding(
        envelope['ik'],
        meta['signingPublicKey'],
        meta['bindingSignature'],
      );
      final key = init['otpkId'];
      final private = key == null ? null : state['keys'].remove('$key');
      if (key != null && private == null) {
        throw E2eeException('KEY_UNAVAILABLE');
      }
      final shared = await acceptX3DH(
        ourIdentityPrivateKeyB64: state['identity'],
        ourSignedPreKeyPrivateKeyB64: state['signed'],
        ourOneTimePreKeyPrivateKeyB64: private,
        theirIdentityPublicKeyB64: envelope['ik'],
        theirEphemeralPublicKeyB64: init['ek'],
      );
      ratchet = DoubleRatchetSession.responder(
        shared,
        X25519KeyMaterial(
          publicKey: unb64(pub['signedPreKey']['publicKey']),
          privateKey: unb64(state['signed']),
        ),
      );
      session.addAll({
        'peer': peer,
        'device': envelope['deviceId'],
        'identity': envelope['ik'],
        'signing': meta['signingPublicKey'],
      });
    } else {
      if (session['peer'] != peer ||
          session['identity'] != envelope['ik'] ||
          session['device'] != envelope['deviceId'] ||
          session['signing'] != meta['signingPublicKey']) {
        throw E2eeException('CONTACT_CHANGED');
      }
      ratchet = DoubleRatchetSession.parse(session['ratchet']);
    }
    final text = await ratchet.decrypt(
      RatchetEnvelope(
        header: RatchetHeader.fromJson(envelope['h']),
        nonce: unb64(envelope['nonce']),
        ciphertext: unb64(envelope['ct']),
      ),
      MessageContext(
        conversationId: friendship,
        senderDeviceId: envelope['deviceId'],
        senderIdentityKey: envelope['ik'],
        recipientIdentityKey: pub['identityPublicKey'],
      ),
    );
    session['ratchet'] = ratchet.serialize();
    sessions[friendship] = session;
    final id = message['id'];
    if (message.containsKey('expiresAt') &&
        expires == null &&
        id is String &&
        id.isNotEmpty &&
        id.length <= 128) {
      await _remember(
        state,
        friendship,
        peer,
        id,
        text,
        receivedFingerprint: _fingerprint(envelope),
      );
    }
    await _save(state);
    return text;
  });
}
