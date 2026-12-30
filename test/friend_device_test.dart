import 'dart:convert';
import 'dart:typed_data';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/e2ee/e2ee_service.dart';
import 'package:azaman/services/e2ee/friend_consent.dart';
import 'package:azaman/services/e2ee/friend_device.dart';
import 'package:azaman/services/e2ee/friend_transport.dart';
import 'package:cryptography/cryptography.dart' show SecretKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Vault implements DeviceVault {
  final data = <String, String>{};
  bool full = false;
  bool failDeviceWrite = false;
  bool loseReceipt = false;
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> save(String key, String value) async {
    if (full) throw StateError('full');
    if (failDeviceWrite && !key.endsWith('.inbox')) throw StateError('full');
    data[key] = value;
    if (loseReceipt && !key.endsWith('.inbox')) throw StateError('write lost');
  }
}

Packet _copy(Packet input) => jsonDecode(jsonEncode(input)) as Packet;

class _Network implements FriendTransport, FriendHistorySource {
  _Network(this.me, this.users, this.messages, this.approved);
  final Set<int> approved;
  final int me;
  final Map<int, Packet> users;
  final List<Packet> messages;
  bool loseAck = false;
  bool connected = true;
  void Function()? afterRead;

  @override
  Future<List<Packet>> recentPrivateRows(String friendship, int peer) async {
    final rows = [
      for (final message in messages)
        {..._copy(message), 'messageType': 'TEXT'},
    ];
    afterRead?.call();
    return rows;
  }

  @override
  Future<Packet> review(String friendship) async {
    final other = 3 - me;
    final yes = approved.contains(me);
    final theirs = approved.contains(other);
    return _copy({
      'accountId': me,
      'friendshipId': friendship,
      'peerId': other,
      'device': users[me],
      'peerDevice': users[other],
      'enabled': true,
      'required': yes && theirs,
      'ready': yes && theirs,
      'consented': yes,
      'peerConsented': theirs,
    });
  }

  @override
  Future<Packet> approve(String friendship, Packet snapshot) async {
    expect(
      snapshot.keys,
      unorderedEquals([
        'deviceId',
        'identityPublicKey',
        'signingPublicKey',
        'peerDeviceId',
        'peerIdentityPublicKey',
        'peerSigningPublicKey',
      ]),
    );
    approved.add(me);
    return review(friendship);
  }

  final attempts = <String>[];
  @override
  Future<String> register(Packet publicDevice) async {
    users[me] = _copy(publicDevice);
    return publicDevice['deviceId'];
  }

  @override
  Future<Packet> claim(String friendship, int peer) async {
    final pub = users[peer]!;
    return _copy({
      'deviceId': pub['deviceId'],
      'identityPublicKey': pub['identityPublicKey'],
      'signingPublicKey': pub['signingPublicKey'],
      'bindingSignature': pub['identityBindingSignature'],
      'signedPreKey': pub['signedPreKey'],
      'oneTimePreKey': pub['oneTimePreKeys'].removeAt(0),
    });
  }

  @override
  Future<String> relay(
    String friendship,
    String localId,
    Packet envelope,
  ) async {
    attempts.add(jsonEncode(envelope));
    final sender = users[me]!;
    if (!messages.any((m) => m['localId'] == localId && m['senderId'] == me)) {
      messages.add(
        _copy({
          'friendshipId': friendship,
          'id': 'msg-$localId',
          'expiresAt': null,
          'senderId': me,
          'receiverId': 3 - me,
          'localId': localId,
          'content': '',
          'metadata': {
            'e2ee': envelope,
            'signingPublicKey': sender['signingPublicKey'],
            'bindingSignature': sender['identityBindingSignature'],
          },
        }),
      );
    }
    if (loseAck) throw StateError('offline');
    return 'msg-$localId';
  }
}

class _Client implements ApiClient {
  String? endpoint;
  Packet? body;
  Packet result = {'success': true};
  @override
  Future<http.Response> post(
    String endpoint,
    Packet body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    this.endpoint = endpoint;
    this.body = body;
    return http.Response(jsonEncode(result), 201);
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    this.endpoint = endpoint;
    return http.Response(jsonEncode(result), 200);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final invalid = throwsA(isA<E2eeException>());
  test('REST only accepts a matching encrypted acknowledgement', () async {
    final client = _Client();
    final api = FriendApi(client);
    client.result['data'] = {'deviceId': 'one'};
    expect(await api.register({'deviceId': 'one'}), 'one');
    expect(client.endpoint, '/e2ee/devices');
    await api.claim('f1', 2);
    expect(client.endpoint, '/e2ee/keys/2?friendshipId=f1');
    client.result = {
      'success': true,
      'id': '123',
      'localId': 'local',
      'friendshipId': 'f1',
    };
    await expectLater(api.relay('f1', 'local', {'v': 1}), invalid);
    expect(client.endpoint, '/friends/chat/f1/messages');
    expect(client.body, {
      'localId': 'local',
      'e2ee': {'v': 1},
    });
    client.result['encrypted'] = true;
    await expectLater(api.relay('f1', 'different', {'v': 1}), invalid);
    expect(await api.relay('f1', 'local', {'v': 1}), '123');
  });
  test(
    'history requires a complete non-disappearing private page from the selected friend',
    () async {
      final client = _Client();
      final api = FriendApi(client);
      final page = <String, dynamic>{
        'success': true,
        'friend': {'id': 2},
        'encryptionRequired': true,
        'encryptionPending': false,
        'disappearAfterSeconds': null,
        'messages': <Packet>[],
      };
      client.result = page;
      expect(await api.recentPrivateRows('f1', 2), isEmpty);
      expect(client.endpoint, '/friends/chat/f1/messages?limit=50');
      for (final change in [
        {'success': false},
        {
          'friend': {'id': 4},
        },
        {'encryptionPending': true},
        {'encryptionRequired': false},
        {'disappearAfterSeconds': 15},
        {
          'messages': [null],
        },
        {'messages': List.filled(51, <String, dynamic>{})},
      ]) {
        client.result = {...page, ...change};
        await expectLater(api.recentPrivateRows('f1', 2), invalid);
      }
      client.result = {...page}..remove('disappearAfterSeconds');
      await expectLater(api.recentPrivateRows('f1', 2), invalid);
    },
  );

  group('Two devices', () {
    late _Network alice, bob;
    late _Vault av, bv;
    late List<Packet> messages;
    FriendDevice device(_Network n) => FriendDevice(
      account: n.me,
      isCurrent: () => n.connected,
      transport: n,
      vault: n == alice ? av : bv,
    );
    Future<String> send(_Network n, String id, String text) => device(
      n,
    ).send(friendship: 'f1', peer: 3 - n.me, localId: id, text: text);
    Future<String> receive(_Network n, Packet m) =>
        device(n).receive(friendship: 'f1', peer: 3 - n.me, message: m);
    Future<String?> cached(String id, {String chat = 'f1'}) =>
        device(bob).cachedIncoming(friendship: chat, peer: 1, id: id);

    group('Recent private history transfer', () {
      late FriendDevice replacement;
      late _Vault vault;
      late Uint8List archive;
      late Packet sent;
      late String incomingId;
      late SecretKey key;
      setUp(() async {
        incomingId = await send(alice, 'initial', 'Opening text');
        final reader = device(bob);
        await reader.receive(
          friendship: 'f1',
          peer: 1,
          message: messages.single,
        );
        await reader.send(
          friendship: 'f1',
          peer: 1,
          localId: 'reply',
          text: 'Reply text',
        );
        sent = {...messages.last, 'messageType': 'TEXT'};
        await reader.sentText(
          friendship: 'f1',
          peer: 1,
          message: sent,
          confirmedText: 'Reply text',
        );
        key = await RecentFriendHistory.newRecoveryKey();
        archive = await reader.backupRecentText(
          friendship: 'f1',
          peer: 1,
          recoveryKey: key,
        );
        expect(
          utf8.decode(archive, allowMalformed: true),
          isNot(contains('Opening text')),
        );
        // Simulate an independently registered replacement approved by both
        // participants. The transfer must never create that approval itself.
        bob.approved.remove(2);
        vault = _Vault();
        replacement = FriendDevice(
          account: 2,
          isCurrent: () => bob.connected,
          transport: bob,
          vault: vault,
        );
        await replacement.enroll();
        final review = await replacement.inspect(friendship: 'f1', peer: 1);
        await replacement.approve(review);
      });
      Future<({int restored, int present, int unavailable})> restore({
        SecretKey? secret,
        Uint8List? bytes,
      }) => replacement.restoreRecentText(
        friendship: 'f1',
        peer: 1,
        recoveryKey: secret ?? key,
        archive: bytes ?? archive,
      );
      Future<String?> openReceived() => replacement.cachedIncoming(
        friendship: 'f1',
        peer: 1,
        id: incomingId,
        envelope: messages.first['metadata']['e2ee'],
      );

      test(
        'restores both directions without importing sessions, contacts or the old device identity',
        () async {
          const deviceKey = 'az.friend.device.1.2';
          final before = jsonDecode(vault.data[deviceKey]!);
          expect(await openReceived(), isNull);
          expect(await restore(), (restored: 2, present: 0, unavailable: 0));
          expect(await openReceived(), 'Opening text');
          expect(
            await replacement.sentText(
              friendship: 'f1',
              peer: 1,
              message: sent,
            ),
            'Reply text',
          );
          final after = jsonDecode(vault.data[deviceKey]!) as Packet;
          expect(after..remove('inbox'), before);
          expect(
            vault.data['$deviceKey.inbox'],
            isNot(bv.data['$deviceKey.inbox']),
          );
          expect(jsonEncode(vault.data), isNot(contains('Opening text')));
          expect(jsonEncode(vault.data), isNot(contains('Reply text')));
          final envelope = messages.first['metadata']['e2ee'] as Packet;
          envelope['nonce'] = 'different';
          await expectLater(openReceived(), invalid);
          await replacement.forgetIncoming(friendship: 'f1', peer: 1);
          expect(await openReceived(), isNull);
        },
      );
      test(
        'a failed save or missing acknowledgement can be retried without partial records or duplicates',
        () async {
          vault.failDeviceWrite = true;
          await expectLater(restore(), throwsStateError);
          expect(await openReceived(), isNull);
          vault.failDeviceWrite = false;
          vault.loseReceipt = true;
          await expectLater(restore(), throwsStateError);
          vault.loseReceipt = false;
          expect(await restore(), (restored: 0, present: 2, unavailable: 0));
          expect(await openReceived(), 'Opening text');
        },
      );
      test(
        'wrong secret, damage and a different account cannot restore anything',
        () async {
          final original = {...vault.data};
          await expectLater(
            restore(secret: await RecentFriendHistory.newRecoveryKey()),
            invalid,
          );
          await expectLater(
            restore(bytes: Uint8List.fromList(archive.sublist(1))),
            invalid,
          );
          await expectLater(
            restore(bytes: Uint8List.fromList(archive)..[30] ^= 1),
            invalid,
          );
          await expectLater(
            device(alice).restoreRecentText(
              friendship: 'f1',
              peer: 2,
              recoveryKey: key,
              archive: archive,
            ),
            invalid,
          );
          expect(vault.data, original);
        },
      );
      test(
        'a switched session or revoked approval during the visibility check prevents the write',
        () async {
          bob.afterRead = () => bob.connected = false;
          await expectLater(restore(), invalid);
          bob.connected = true;
          expect(await openReceived(), isNull);
          bob.afterRead = () => bob.approved.remove(1);
          await expectLater(restore(), invalid);
          expect(await openReceived(), isNull);
        },
      );
      test('deleted rows and unknown retention never come back', () async {
        messages.first['deletedAt'] = '2026-12-29T00:00:00Z';
        messages.last.remove('expiresAt');
        expect(await restore(), (restored: 0, present: 0, unavailable: 2));
        expect(await openReceived(), isNull);
        expect(
          await replacement.sentText(friendship: 'f1', peer: 1, message: sent),
          isNull,
        );
      });
      test(
        'envelope substitution on the second record aborts the complete import',
        () async {
          messages.last['metadata']['e2ee']['nonce'] = 'different';
          await expectLater(restore(), invalid);
          expect(await openReceived(), isNull);
        },
      );
    });

    test(
      'sent history needs its own confirmed row and shares local erasure',
      () async {
        final writer = device(alice);
        const text = 'Keep this on my phone';
        final id = await writer.send(
          friendship: 'f1',
          peer: 2,
          localId: 'sent',
          text: text,
        );
        final original = {...messages.single, 'messageType': 'TEXT'};
        Future<String?> record(Packet row) => writer.sentText(
          friendship: 'f1',
          peer: 2,
          message: row,
          confirmedText: text,
        );
        for (final row in [
          {...original}..remove('expiresAt'),
          {
            ...original,
            'expiresAt': DateTime.now()
                .add(const Duration(hours: 2))
                .toIso8601String(),
          },
          {...original, 'deletedAt': '2026-12-29T00:00:00Z'},
          {...original, 'friendshipId': 'f2'},
          {...original, 'receiverId': 3},
          {...original, 'senderId': 2},
          {...original, 'localId': 'other'},
          {...original, 'id': 'other'},
        ]) {
          expect(await record(row), isNull);
        }
        Future<String?> reopen() => device(
          alice,
        ).sentText(friendship: 'f1', peer: 2, message: original);
        expect(await reopen(), isNull);
        expect(await record(original), text);
        expect(await reopen(), text);
        expect(
          await device(alice).cachedIncoming(friendship: 'f1', peer: 2, id: id),
          isNull,
        );
        expect(jsonEncode(av.data), isNot(contains(text)));
        await device(alice).forgetIncoming(friendship: 'f1', peer: 2);
        expect(await reopen(), isNull);
        expect(await record(original), isNull);
        await send(alice, 'later', 'Still works');
        expect(await receive(bob, messages.first), text);
        expect(await receive(bob, messages.last), 'Still works');
      },
    );

    test(
      'received text reopens after restart and clearing preserves the session',
      () async {
        await send(alice, 'first', 'Local copy only');
        await receive(bob, messages.last);
        expect(await cached('msg-first'), 'Local copy only');
        expect(await cached('msg-first', chat: 'other'), isNull);
        expect(jsonEncode(bv.data), isNot(contains('Local copy only')));
        await send(alice, 'second', 'Still here');
        await receive(bob, messages.last);
        await device(
          bob,
        ).forgetIncoming(friendship: 'f1', peer: 1, id: 'msg-first');
        expect(await cached('msg-first'), isNull);
        expect(await cached('msg-second'), 'Still here');
        await device(bob).forgetIncoming(friendship: 'f1', peer: 1);
        expect(await cached('msg-second'), isNull);
        await send(bob, 'reply', 'After clearing');
        expect(await receive(alice, messages.last), 'After clearing');
      },
    );

    test('batch withdrawals preserve other rows and a pending send', () async {
      for (final id in ['a', 'b', 'c']) {
        await send(alice, id, 'Message $id');
        await receive(bob, messages.last);
      }
      bob.loseAck = true;
      await expectLater(send(bob, 'reply', 'Waiting'), throwsStateError);
      final phone = device(bob);
      Future<void> erase(String chat, Set<String> ids) =>
          phone.forgetWithdrawn(friendship: chat, peer: 1, ids: ids);
      await erase('f1', {});
      await erase('another', {'msg-a'});
      expect(await cached('msg-a'), 'Message a');
      await erase('f1', {'msg-a', 'msg-c'});
      expect(await cached('msg-a'), isNull);
      expect(await cached('msg-b'), 'Message b');
      expect(await cached('msg-c'), isNull);
      expect(await phone.hasPending(friendship: 'f1', peer: 1), isTrue);
      bob.loseAck = false;
      expect(await phone.retry(friendship: 'f1', peer: 1), 'msg-reply');
      expect(await receive(alice, messages.last), 'Waiting');
    });

    test(
      'disappearing or unknown retention never adds to local history',
      () async {
        await send(alice, 'temp', 'Temporary');
        messages.last['expiresAt'] = DateTime.now()
            .add(const Duration(hours: 1))
            .toIso8601String();
        expect(await receive(bob, messages.last), 'Temporary');
        expect(await cached('msg-temp'), isNull);
        await send(alice, 'old', 'Unknown');
        messages.last.remove('expiresAt');
        expect(await receive(bob, messages.last), 'Unknown');
        expect(await cached('msg-old'), isNull);
      },
    );

    test(
      'a failed local save leaves the delivered packet readable on retry',
      () async {
        await send(alice, 'l1', 'Retry locally');
        bv.full = true;
        await expectLater(receive(bob, messages.last), throwsStateError);
        bv.full = false;
        expect(await receive(bob, messages.last), 'Retry locally');
        bob.connected = false;
        await expectLater(cached('msg-l1'), invalid);
      },
    );
    setUp(() async {
      final users = <int, Packet>{};
      messages = [];
      final approvals = <int>{};
      alice = _Network(1, users, messages, approvals);
      bob = _Network(2, users, messages, approvals);
      av = _Vault();
      bv = _Vault();
      await device(alice).enroll();
      await device(bob).enroll();
      for (final n in [alice, bob]) {
        final review = await device(
          n,
        ).inspect(friendship: 'f1', peer: 3 - n.me);
        final receipt = await device(n).approve(review);
        expect(receipt.ready, n == bob);
      }
    });
    test(
      'restores sessions across restarts and receives a reply without exposing message bodies',
      () async {
        const text = 'Meet at the south entrance 👋';
        expect(await send(alice, 'l1', text), 'msg-l1');
        expect(await receive(bob, messages.single), text);
        await send(bob, 'l2', 'Received safely');
        expect(await receive(alice, messages.last), 'Received safely');
        await send(alice, 'l3', 'Last one');
        expect(await receive(bob, messages.last), 'Last one');
        expect(jsonEncode([messages, av.data, bv.data]), isNot(contains(text)));
        expect(
          alice.users[1]!.keys,
          unorderedEquals([
            'deviceId',
            'identityPublicKey',
            'signingPublicKey',
            'identityBindingSignature',
            'signedPreKey',
            'oneTimePreKeys',
          ]),
        );
      },
    );
    test(
      'loss of acknowledgement retries the durable packet byte for byte',
      () async {
        alice.loseAck = true;
        await expectLater(
          send(alice, 'l1', 'Do not duplicate'),
          throwsStateError,
        );
        await expectLater(send(alice, 'l2', 'Wait'), invalid);
        alice.loseAck = false;
        expect(await device(alice).retry(friendship: 'f1', peer: 2), 'msg-l1');
        expect(alice.attempts.length, 2);
        expect(alice.attempts.first, alice.attempts.last);
        expect(await receive(bob, messages.single), 'Do not duplicate');
        await expectLater(send(alice, 'l1', 'Do not duplicate'), invalid);
        await expectLater(
          device(alice).retry(friendship: 'f1', peer: 2),
          invalid,
        );
      },
    );
    test(
      'invalid delivery context does not consume the received key',
      () async {
        await send(alice, 'l1', 'Hi');
        final m = messages.single;
        for (final change in [
          {'deletedAt': 'removed'},
          {'expiresAt': '2000-01-01T00:00:00Z'},
          {'receiverId': 3},
          {'content': 'plain'},
          {'friendshipId': 'f2'},
        ]) {
          await expectLater(receive(bob, {...m, ...change}), invalid);
        }
        expect(await receive(bob, m), 'Hi');
        await expectLater(receive(bob, m), invalid);
      },
    );
    test(
      'unconfirmed device binding or signed prekey stops before delivery',
      () async {
        final pub = bob.users[2]!;
        final signature = pub['identityBindingSignature'];
        pub['identityBindingSignature'] =
            alice.users[1]!['identityBindingSignature'];
        await expectLater(send(alice, 'l1', 'Hi'), invalid);
        pub['identityBindingSignature'] = signature;
        pub['signedPreKey'] = alice.users[1]!['signedPreKey'];
        await expectLater(send(alice, 'l1', 'Hi'), invalid);
        expect(messages, isEmpty);
      },
    );
    test(
      'one-sided consent and a new device block delivery before claiming a key',
      () async {
        final peer = alice.users[2]!;
        bob.approved.remove(2);
        await expectLater(send(alice, 'a', 'Secret'), invalid);
        bob.approved.add(2);
        final snapshot = await device(alice).inspect(friendship: 'f1', peer: 2);
        peer['deviceId'] = 'different-device';
        await expectLater(device(alice).approve(snapshot), invalid);
        await expectLater(send(alice, 'b', 'Private'), invalid);
        expect(peer['oneTimePreKeys'], hasLength(12));
        expect(messages, isEmpty);
      },
    );
    test(
      'a changed phone blocks an established chat even if both consented',
      () async {
        final writer = device(alice);
        Future<FriendReview> review() =>
            writer.inspect(friendship: 'f1', peer: 2);
        final peer = alice.users[2]!;
        final original = peer['deviceId'];
        expect((await review()).change, PhoneChange.none);
        peer['deviceId'] = 'other-device';
        expect((await review()).change, PhoneChange.afterApproval);
        peer['deviceId'] = original;
        await send(alice, 'l1', 'Hello');
        final saved = Map.of(av.data);
        peer['deviceId'] = 'other-device';
        final changed = await review();
        expect(changed.ready, isTrue);
        expect(changed.change, PhoneChange.afterSession);
        await expectLater(
          writer.approve(changed),
          throwsA(
            isA<E2eeException>().having(
              (e) => e.code,
              'code',
              'CONTACT_CHANGED',
            ),
          ),
        );
        expect(av.data, saved);
        expect(alice.attempts, hasLength(1));
      },
    );
    test('revoked approval prevents retry or decryption', () async {
      alice.loseAck = true;
      await expectLater(send(alice, 'xx', 'Hello'), throwsA(anything));
      alice.approved.remove(1);
      await expectLater(
        device(alice).retry(friendship: 'f1', peer: 2),
        invalid,
      );
      await expectLater(receive(bob, messages.single), invalid);
      expect(alice.attempts, hasLength(1));
    });
    test('lost account and failed durable storage both stop sending', () async {
      alice.connected = false;
      await expectLater(send(alice, 'l1', 'Hi'), invalid);
      alice.connected = true;
      av.full = true;
      await expectLater(send(alice, 'l1', 'Hi'), throwsStateError);
      expect(alice.attempts, isEmpty);
      expect(messages, isEmpty);
    });
  });
}
