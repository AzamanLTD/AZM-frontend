import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/chat/message_search_screen.dart'
    show findLoadedFriendMessages;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/services/e2ee/e2ee_service.dart' show E2eeException;
import 'package:azaman/services/e2ee/friend_device.dart';
import 'package:azaman/services/e2ee/friend_transport.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:flutter/widgets.dart' show Route;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../support/chat_server_fake.dart';

// Observe every write, including temporary data removed before a reopen.
class _ObservedStorage extends MapBase<String, String> {
  final _values = <String, String>{};
  bool leaked = false;

  @override
  String? operator [](Object? key) => _values[key];

  @override
  void operator []=(String key, String value) {
    leaked |= key.contains('private text') || value.contains('private text');
    _values[key] = value;
  }

  @override
  Iterable<String> get keys => _values.keys;

  @override
  String? remove(Object? key) => _values.remove(key);

  @override
  void clear() => _values.clear();
}

class _Member extends SignedInMember {
  int activeId = me;
  bool unconfirmed = false;

  void setUnconfirmed(bool value) {
    unconfirmed = value;
    notifyListeners();
  }

  @override
  User? get user => super.user?.copyWith(id: '$activeId');

  @override
  bool get sessionUnconfirmed => unconfirmed;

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

class _VisibleChat extends Fake implements Route<dynamic> {
  @override
  bool get isCurrent => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const enabled = bool.fromEnvironment('AZAMAN_FRIEND_TEXT_PILOT');
  test(
    'native friend conversation uses only reviewed phones and confirmed rows',
    () async {
      final socket = prepareChat();
      final stored = _ObservedStorage();
      useSecureStorage(stored);
      final peer = _Peer();
      final requests = <String>[];
      var loseReceipt = false;
      var relayWrites = 0;
      final accepted = Completer<void>();
      final deliverReceipt = Completer<void>();
      var holdReceipt = false;
      var historyStarted = Completer<void>();
      var releaseHistory = Completer<void>();
      var holdHistory = false;
      http.runWithClient(
        () => apiClient,
        () => MockClient((request) async {
          final path = request.url.path;
          requests.add(
            '${request.method} ${request.url} ${request.headers} ${request.body}',
          );
          final body = request.body.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(request.body) as Packet;
          Packet response = {'success': true};
          if (path.endsWith('/e2ee/devices')) {
            peer.devices[me] = body;
            response['data'] = {'deviceId': body['deviceId']};
          } else if (path.endsWith('/e2ee/friendships/f1')) {
            if (request.method == 'POST' && peer.approvals.add(me)) {
              // The first approval reached the server but this phone did not
              // receive a valid receipt. Repeating it returns the normal one.
              response['success'] = false;
            }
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
                'messages': [...peer.messages],
                'friend': {'id': friend},
                'hasMore': false,
                'encryptionRequired': peer.approvals.length == 2,
                'encryptionPending':
                    peer.approvals.contains(me) && peer.approvals.length < 2,
                'disappearAfterSeconds': null,
              });
              if (holdHistory) {
                holdHistory = false;
                historyStarted.complete();
                await releaseHistory.future;
              }
            } else {
              relayWrites++;
              expect(body.keys, unorderedEquals(['localId', 'e2ee']));
              final prior = peer.messages.where(
                (m) => m['senderId'] == me && m['localId'] == body['localId'],
              );
              if (prior.isNotEmpty) {
                expect(prior.single['metadata']['e2ee'], body['e2ee']);
              }
              final id = prior.isEmpty
                  ? peer.save(me, body['localId'], body['e2ee'])
                  : prior.single['id'];
              if (holdReceipt) {
                accepted.complete();
                await deliverReceipt.future;
              }
              if (loseReceipt) response['success'] = false;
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
      ProviderContainer start() => ProviderContainer(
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
      var container = start();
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
      expect(chat.friendSearch, FriendSearch.server);
      final ordinarySearch = chat.guardFriendSearch();
      expect(ordinarySearch(), isTrue);
      if (!enabled) {
        await expectLater(chat.inspectEncryption(), throwsStateError);
        // Approval on another installation protects this phone too, even
        // with no messages and no local access to the pilot.
        peer.approvals.add(me);
        await chat.loadMessages();
        expect(chat.friendSearch, FriendSearch.onDevice);
        expect(ordinarySearch(), isFalse);
        expect(requests.where((r) => r.contains('/e2ee/')), isEmpty);
        return;
      }
      final route = _VisibleChat();
      final heard = <ChatCue>[];
      ChatSounds.debugPlayer = (cue) async => heard.add(cue);
      OpenConversations.entered('friend:f1', route);
      addTearDown(() {
        OpenConversations.left('friend:f1', route);
        ChatSounds.resetForTesting();
      });
      final second = FriendDevice(
        account: friend,
        transport: peer,
        isCurrent: () => true,
      );
      await second.enroll();
      final review = await chat.inspectEncryption();
      expect(chat.encryptionRequired, isFalse);
      expect(ordinarySearch(), isTrue);
      final approving = chat.approveEncryption(review);
      expect(chat.encryptionRequired, isTrue);
      expect(chat.friendSearch, FriendSearch.onDevice);
      expect(ordinarySearch(), isFalse);
      await chat.sendTextMessage('private text during approval');
      await expectLater(approving, throwsA(isA<E2eeException>()));
      expect(peer.approvals, contains(me));
      expect(chat.encryptionRequired, isTrue);
      expect(chat.friendSearch, FriendSearch.onDevice);
      expect(ordinarySearch(), isFalse);
      await chat.sendTextMessage('private text after a missing receipt');
      expect(container.read(provider).messages, isEmpty);
      expect((await chat.approveEncryption(review)).ready, isFalse);
      expect(chat.encryptionRequired, isTrue);
      expect(await chat.sendPrivateText('first private text'), isFalse);
      expect(peer.messages, isEmpty);
      expect(heard, isEmpty);
      final theirReview = await second.inspect(friendship: 'f1', peer: me);
      expect(theirReview.mine.fingerprint, review.theirs.fingerprint);
      await second.approve(theirReview);
      expect(await chat.sendPrivateText('first private text'), isTrue);
      expect(heard, [ChatCue.sent]);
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
      expect(heard.where((cue) => cue == ChatCue.sent), hasLength(1));
      final recovery = await RecentFriendHistory.newRecoveryKey();
      final archive = await chat.backupRecentPrivateText(recovery);
      expect(
        utf8.decode(archive, allowMalformed: true),
        isNot(contains('private text')),
      );
      expect(await chat.restoreRecentPrivateText(recovery, archive), (
        restored: 0,
        present: 2,
        unavailable: 0,
      ));
      await until(
        () => container
            .read(provider)
            .messages
            .every((m) => m.decryptedText != null),
      );
      final original = peer.messages.first;
      final received = peer.messages.last;
      // The real rows were opened by this conversation. Search only returns
      // a generic label and the ID needed to reach the original bubble.
      void expectLocalMatch(String query, Packet? row) {
        final current = container.read(provider.notifier);
        expect(current.friendSearch, FriendSearch.onDevice);
        final hits = findLoadedFriendMessages(
          'f1',
          container.read(provider).messages,
          query,
        );
        if (row == null) {
          expect(hits, isEmpty);
          return;
        }
        expect(hits.single.id, row['id']);
        expect(hits.single.text, ChatMessage.encryptedLabel);
        expect(current.canOpenFriendResult(hits.single.id), isTrue);
      }

      expectLocalMatch('FIRST private text', original);
      expectLocalMatch('second private text', received);
      // A session check can lapse while the same account and route remain
      // mounted. A read already on the wire cannot restore the old view.
      final session = container.read(authProvider) as _Member;
      final revision = chat.privateComposerRevision;
      holdHistory = true;
      final stale = chat.loadMessages();
      await historyStarted.future;
      session.setUnconfirmed(true);
      expect(chat.privateComposerRevision, greaterThan(revision));
      expect(chat.canReviewEncryption, isFalse);
      expect(chat.friendSearch, FriendSearch.unavailable);
      expect(await chat.sendPrivateText('unconfirmed private text'), isFalse);
      void expectSealed() {
        final rows = container.read(provider).messages;
        expect(rows, hasLength(2));
        for (final message in rows) {
          expect(message.isEncrypted, isTrue);
          expect(message.decryptedText, isNull);
          expect(message.text, ChatMessage.encryptedLabel);
        }
      }

      expectSealed();
      final oldResponse = releaseHistory;
      historyStarted = Completer<void>();
      releaseHistory = Completer<void>();
      holdHistory = true;
      session.setUnconfirmed(false);
      oldResponse.complete();
      await stale;
      await historyStarted.future.timeout(const Duration(seconds: 3));
      expectSealed();
      expect(chat.canReviewEncryption, isFalse);
      expect(chat.canOpenFriendResult(received['id']), isFalse);
      releaseHistory.complete();
      await until(
        () => container
            .read(provider)
            .messages
            .every((m) => m.decryptedText != null),
      );
      expectLocalMatch('FIRST private text', original);
      expectLocalMatch('second private text', received);
      expect(heard.where((cue) => cue == ChatCue.sent), hasLength(1));
      expect(peer.messages, hasLength(2));
      historyStarted = Completer<void>();
      releaseHistory = Completer<void>();
      expect(
        DateTime.parse(
          received['createdAt'],
        ).isAfter(DateTime.parse(original['createdAt'])),
        isTrue,
      );

      Future<void> reopen(Packet serverRow, String? expected) async {
        // Nothing held by the old notifier or its recent-chat provider can
        // help the new container. Keep only the device vault and server.
        container.dispose();
        peer.messages[0] = serverRow;
        container = start();
        container.read(friendProvider);
        container.listen(provider, (_, __) {});
        expect(container.read(provider.notifier), isNot(same(chat)));
        // The page opens oldest first. A later readable reply proves that
        // the sender row has been considered, even on the rejection paths.
        await until(
          () => container
              .read(provider)
              .messages
              .any(
                (m) =>
                    m.id == received['id'] &&
                    m.decryptedText == 'second private text',
              ),
        );
        final sent = container
            .read(provider)
            .messages
            .singleWhere((m) => m.id == original['id']);
        expect(sent.isEncrypted, isTrue);
        expect(sent.text, 'Encrypted message');
        expect(sent.decryptedText, expected);
        expectLocalMatch(
          'first private text',
          expected == null ? null : original,
        );
        expect(
          container.read(provider.notifier).canOpenFriendResult(sent.id),
          expected != null,
        );
        expectLocalMatch('second private text', received);
      }

      await reopen(original, 'first private text');
      final changed = jsonDecode(jsonEncode(original)) as Packet;
      // A different nonce with the original ciphertext must still fail.
      // The server ID, local ID and the rest of the message are unchanged.
      final envelope = changed['metadata']['e2ee'] as Packet;
      final nonce = envelope['nonce'] as String;
      envelope['nonce'] =
          (nonce.startsWith('A') ? 'B' : 'A') + nonce.substring(1);
      await reopen(changed, null);
      await reopen({...original, 'localId': 'another-send'}, null);
      await reopen({...original}..remove('expiresAt'), null);
      await reopen({
        ...original,
        'expiresAt': DateTime.now()
            .toUtc()
            .add(const Duration(hours: 1))
            .toIso8601String(),
      }, null);
      await reopen(original, 'first private text');

      // An older history page lands after a live withdrawal.
      holdHistory = true;
      final delayed = container.read(provider.notifier).loadMessages();
      await historyStarted.future;
      socket.receive('message_deleted', {
        'context': 'friend',
        'contextId': 'f1',
        'friendshipId': 'f1',
        'messageId': original['id'],
      });
      final deleted = container
          .read(provider)
          .messages
          .singleWhere((m) => m.id == original['id']);
      expect(deleted.isDeleted, isTrue);
      expect(deleted.decryptedText, isNull);
      expectLocalMatch('first private text', null);
      expect(
        container.read(provider.notifier).canOpenFriendResult(deleted.id),
        isFalse,
      );
      releaseHistory.complete();
      await delayed;
      expect(
        container
            .read(provider)
            .messages
            .singleWhere((m) => m.id == original['id'])
            .isDeleted,
        isTrue,
      );
      // Join the device's serialized write queue before disposing the
      // provider. Replaying the original row must not restore erased text.
      final local = FriendDevice(
        account: me,
        isCurrent: () => true,
        transport: peer,
      );
      expect(await local.hasPending(friendship: 'f1', peer: friend), isFalse);
      await reopen(original, null);
      expect(peer.messages, hasLength(2));

      final active = container.read(provider.notifier);
      loseReceipt = true;
      expect(await active.sendPrivateText('retry private text'), isFalse);
      expect(active.privateTextPending, isTrue);
      expect(peer.messages, hasLength(3));
      final retried = peer.messages.last;
      loseReceipt = false;
      // An earlier history refresh must not swallow the receipt-bound read.
      historyStarted = Completer<void>();
      releaseHistory = Completer<void>();
      holdHistory = true;
      final earlier = active.loadMessages();
      await historyStarted.future;
      final retry = active.retryPrivateText();
      await until(() => !active.privateTextPending);
      releaseHistory.complete();
      await earlier;
      expect(await retry, isTrue);
      expect(active.privateTextPending, isFalse);
      expect(peer.messages, hasLength(3));
      expectLocalMatch('retry private text', retried);
      expect(
        container
            .read(provider)
            .messages
            .singleWhere((m) => m.id == retried['id'])
            .decryptedText,
        'retry private text',
      );

      // The server returns only tombstones for withdrawals missed offline.
      // The other participant and this sender both lose their cached copies.
      Packet deletedRow(Packet message) =>
          {...message, 'deletedAt': '2026-12-29T00:00:00Z'}..remove('metadata');
      peer.messages[1] = deletedRow(received);
      peer.messages[2] = deletedRow(retried);
      await active.catchUp();
      expectLocalMatch('second private text', null);
      expectLocalMatch('retry private text', null);
      expect(
        await local.cachedIncoming(
          friendship: 'f1',
          peer: friend,
          id: received['id'],
        ),
        isNull,
      );
      expect(
        await local.sentText(friendship: 'f1', peer: friend, message: retried),
        isNull,
      );
      expect(
        container.read(provider).messages.where((m) => m.isDeleted),
        hasLength(2),
      );
      final member = container.read(authProvider) as _Member;
      // A lost receipt must survive a session check as a sealed packet only.
      // Reopening the chat cannot submit it until the member chooses retry.
      loseReceipt = true;
      expect(await active.sendPrivateText('held private text'), isFalse);
      final writesBeforeCheck = relayWrites;
      final countBeforeCheck = peer.messages.length;
      expect(active.privateTextPending, isTrue);
      member.setUnconfirmed(true);
      expect(await active.retryPrivateText(), isFalse);
      expect(await local.hasPending(friendship: 'f1', peer: friend), isTrue);
      loseReceipt = false;
      member.setUnconfirmed(false);
      await until(() => active.canReviewEncryption);
      expect(active.privateTextPending, isTrue);
      expect(relayWrites, writesBeforeCheck);
      expect(await active.retryPrivateText(), isTrue);
      expect(relayWrites, writesBeforeCheck + 1);
      expect(peer.messages, hasLength(countBeforeCheck));
      expect(await local.hasPending(friendship: 'f1', peer: friend), isFalse);

      // The relay stored this send, but an account change beat the receipt.
      // Neither the new member nor an unconfirmed return can open or resend it.
      final sentCount = peer.messages.length;
      final feedback = heard.length;
      holdReceipt = true;
      final sending = active.sendPrivateText('account switch private text');
      await accepted.future.timeout(const Duration(seconds: 3));
      member.activeId = 77;
      deliverReceipt.complete();
      expect(await sending, isFalse);
      expect(active.canReviewEncryption, isFalse);
      expect(active.friendSearch, FriendSearch.unavailable);
      expect(await active.retryPrivateText(), isFalse);
      member.activeId = me;
      member.unconfirmed = true;
      expect(active.canReviewEncryption, isFalse);
      expect(active.friendSearch, FriendSearch.unavailable);
      expect(await active.retryPrivateText(), isFalse);
      expect(heard, hasLength(feedback));
      expect(peer.messages, hasLength(sentCount + 1));
      expect(
        container
            .read(provider)
            .messages
            .any((m) => m.id == peer.messages.last['id']),
        isFalse,
      );

      expect(stored.leaked, isFalse);
      expect(requests.where((r) => r.contains('/messages/search')), isEmpty);
      final preferences = await SharedPreferences.getInstance();
      for (final visible in [
        jsonEncode({
          for (final k in preferences.getKeys()) k: preferences.get(k),
        }),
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
