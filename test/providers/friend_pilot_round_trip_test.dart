import 'dart:convert';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/e2ee/friend_device.dart';
import 'package:azaman/services/e2ee/friend_transport.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../support/chat_server_fake.dart';

class _Member extends SignedInMember {
  @override
  bool get isAuthenticated => true;
}

// The second device uses the same secure-storage channel, scoped to
// another account. Only public device material crosses this boundary.
class _Peer implements FriendTransport {
  final devices = <int, Packet>{};
  final approvals = <int>{};
  final messages = <Packet>[];
  @override
  Future<String> register(Packet publicDevice) async {
    devices[friend] = publicDevice;
    return publicDevice['deviceId'];
  }

  Packet status(int owner) {
    final other = owner == me ? friend : me;
    return {
      'friendshipId': 'f1',
      'accountId': owner,
      'peerId': other,
      'enabled': true,
      'device': devices[owner],
      'peerDevice': devices[other],
      'consented': approvals.contains(owner),
      'peerConsented': approvals.contains(other),
      'ready': approvals.length == 2,
      'required': approvals.length == 2,
    };
  }

  @override
  Future<Packet> review(String friendship) async => status(friend);
  @override
  Future<Packet> approve(String friendship, Packet snapshot) async {
    approvals.add(friend);
    return status(friend);
  }

  @override
  Future<Packet> claim(String friendship, int peer) async =>
      throw StateError('Already established');
  String save(int author, String localId, Packet envelope) {
    final n = messages.length + 1;
    final pub = devices[author]!;
    messages.add({
      ...row(n, from: author),
      'localId': localId,
      'expiresAt': null,
      'content': '',
      'receiverId': author == me ? friend : me,
      'metadata': {
        'e2ee': envelope,
        'bindingSignature': pub['identityBindingSignature'],
        'signingPublicKey': pub['signingPublicKey'],
      },
    });
    return 'm$n';
  }

  @override
  Future<String> relay(
    String friendship,
    String localId,
    Packet envelope,
  ) async => save(friend, localId, envelope);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('AZAMAN_FRIEND_TEXT_PILOT');
  test(
    'native friend conversation uses only reviewed phones and confirmed rows',
    () async {
      final socket = prepareChat();
      final stored = <String, String>{};
      useSecureStorage(stored);
      final peer = _Peer();
      final requests = <String>[];
      http.runWithClient(
        () => apiClient,
        () => MockClient((request) async {
          final path = request.url.path;
          requests.add('${request.method} $path ${request.body}');
          final body = request.body.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(request.body) as Packet;
          Packet response = {'success': true};
          if (path.endsWith('/e2ee/devices')) {
            peer.devices[me] = body;
            response['data'] = {'deviceId': body['deviceId']};
          } else if (path.endsWith('/e2ee/friendships/f1')) {
            if (request.method == 'POST') peer.approvals.add(me);
            response['data'] = peer.status(me);
          } else if (path.endsWith('/e2ee/keys/$friend')) {
            final bundle = peer.devices[friend]!;
            response['data'] = {
              ...bundle,
              'bindingSignature': bundle['identityBindingSignature'],
              'oneTimePreKey': bundle['oneTimePreKeys'][0],
            };
          } else if (path.endsWith('/f1/messages')) {
            if (request.method == 'GET') {
              response.addAll({
                'messages': peer.messages,
                'friend': {'id': friend},
                'hasMore': false,
                'encryptionRequired': peer.approvals.length == 2,
                'disappearAfterSeconds': null,
              });
            } else {
              expect(body.keys, unorderedEquals(['localId', 'e2ee']));
              final id = peer.save(me, body['localId'], body['e2ee']);
              response.addAll({
                'encrypted': true,
                'friendshipId': 'f1',
                'localId': body['localId'],
                'id': id,
              });
            }
          } else {
            throw StateError('Unexpected request $path');
          }
          return http.Response(
            jsonEncode(response),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => _Member()),
          friendProvider.overrideWith(
            (ref) => FriendProvider(ref)
              ..friends = [
                {
                  'friendshipId': 'f1',
                  'friend': {'id': friend},
                  'blockedByMe': false,
                },
              ],
          ),
        ],
      );
      addTearDown(() {
        container.dispose();
        SocketService.instance.rawSocketForTesting = null;
      });
      container.read(friendProvider);
      final provider = premiumChatProvider(
        const ChatContextParams(context: ChatContext.friend, contextId: 'f1'),
      );
      container.listen(provider, (_, __) {});
      final chat = container.read(provider.notifier);
      Future<void> until(bool Function() ready) async {
        for (var i = 0; i < 200 && !ready(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(ready(), isTrue);
      }

      await until(() => !container.read(provider).isLoading);
      expect(chat.canReviewEncryption, enabled);
      if (!enabled) {
        await expectLater(chat.inspectEncryption(), throwsStateError);
        expect(requests.where((r) => r.contains('/e2ee/')), isEmpty);
        return;
      }
      final second = FriendDevice(
        account: friend,
        transport: peer,
        isCurrent: () => true,
      );
      await second.enroll();
      final review = await chat.inspectEncryption();
      expect((await chat.approveEncryption(review)).ready, isFalse);
      expect(chat.encryptionRequired, isTrue);
      expect(await chat.sendPrivateText('first private text'), isFalse);
      expect(peer.messages, isEmpty);
      final theirReview = await second.inspect(friendship: 'f1', peer: me);
      expect(theirReview.mine.fingerprint, review.theirs.fingerprint);
      await second.approve(theirReview);
      expect(await chat.sendPrivateText('first private text'), isTrue);
      expect(
        container.read(provider).messages.single.decryptedText,
        'first private text',
      );
      expect(
        await second.receive(
          friendship: 'f1',
          peer: me,
          message: peer.messages.single,
        ),
        'first private text',
      );
      await second.send(
        friendship: 'f1',
        peer: me,
        localId: 'second-message',
        text: 'second private text',
      );
      await chat.loadMessages();
      await until(
        () => container
            .read(provider)
            .messages
            .any((m) => m.decryptedText == 'second private text'),
      );
      for (final visible in [
        jsonEncode(requests),
        jsonEncode(stored),
        jsonEncode(peer.messages),
        socket.sent.toString(),
      ]) {
        expect(visible, isNot(contains('private text')));
      }
    },
  );
}
