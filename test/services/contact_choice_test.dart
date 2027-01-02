// Finding one chosen person: what is sent, when nothing is sent, and what the
// answer lets the user do.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/contact_service.dart';
import 'package:azaman/widgets/inbox/search_friendship.dart';

import '../support/secure_storage_stub.dart';

const _ama = MatchedContact(
  azamanId: 'AZM-000000042',
  displayName: 'Ama',
  friendshipId: 'f-1',
);

({ContactService service, List<http.Request> calls}) _harness({
  ContactPick pick = const ContactPick.cancelled(),
  Future<List<String>?> Function()? readNumbers,
  Map<String, dynamic> body = const {
    'success': true,
    'data': {'matches': <dynamic>[]},
  },
  int status = 200,
}) {
  final calls = <http.Request>[];
  final client = MockClient((request) async {
    calls.add(request);
    return http.Response(jsonEncode(body), status);
  });
  return (
    service: ContactService.withClient(
      ApiClient(client: client),
      pickContact: () async => pick,
      readNumbers: readNumbers,
    ),
    calls: calls,
  );
}

void main() {
  setUpAll(stubSecureStorage);

  group('one-time address book matching', () {
    setUp(() => stubSecureStorage(token: 'member'));
    tearDown(() => stubSecureStorage());
    test(
      'a partial check keeps confirmed matches and explains the limit',
      () async {
        var requests = 0;
        final service = ContactService.withClient(
          ApiClient(
            client: MockClient((request) async {
              requests++;
              if (requests == 1) {
                return http.Response(
                  jsonEncode({
                    'success': true,
                    'data': {
                      'matches': [
                        {'azamanId': 'AZM-000000042', 'displayName': 'Ama'},
                      ],
                    },
                  }),
                  200,
                );
              }
              return http.Response('{"errorCode":"DISCOVERY_DAY_LIMIT"}', 429);
            }),
          ),
          readNumbers: () async =>
              List.generate(1001, (i) => '+233${244100000 + i}'),
        );
        final result = await service.discoverAddressBook(
          stillWanted: () => true,
        );
        expect(requests, 2);
        expect(result.isOk, isFalse);
        expect(result.matches.single.displayName, 'Ama');
        expect(result.message, contains('Checked 1000 of 1001'));
        expect(result.message, contains('tomorrow'));
      },
    );
    test(
      'sends only distinct normalized phone numbers after consent',
      () async {
        final (:service, :calls) = _harness(
          readNumbers: () async => [
            '0244123456',
            '+233244123456',
            '*170#',
            '0201234567',
          ],
        );
        final matches = await service.discoverAddressBook(
          stillWanted: () => true,
        );
        expect(matches.isOk, isTrue);
        expect(matches.savedName, isNull);
        expect(jsonDecode(calls.single.body), {
          'phones': ['+233244123456', '+233201234567'],
        });
      },
    );
    test(
      'denial, no numbers and leaving during permission never upload',
      () async {
        var active = true;
        final (:service, :calls) = _harness(
          readNumbers: () async {
            active = false;
            return ['0244123456'];
          },
        );
        final result = await service.discoverAddressBook(
          stillWanted: () => active,
        );
        expect(result.cancelled, isTrue);
        expect(calls, isEmpty);
        for (final denied in [true, false]) {
          final h = _harness(
            readNumbers: () async => denied ? null : ['*170#'],
          );
          final result = await h.service.discoverAddressBook(
            stillWanted: () => true,
          );
          expect(
            result.status,
            denied
                ? ContactDiscoveryStatus.permissionDenied
                : ContactDiscoveryStatus.noNumbers,
          );
          expect(h.calls, isEmpty);
        }
      },
    );
  });

  group('Ghana numbers as people save them', () {
    for (final raw in [
      '0244123456',
      '024-412-3456',
      '244123456',
      '233244123456',
      '00233244123456',
      '+233 (0)24 412 3456',
      '\u202a+233 24 412 3456\u202c',
      '0244123456 ext 12',
      '0244123456, 0201234567',
    ]) {
      test('"$raw" is +233244123456', () {
        expect(normalizeToE164(raw), '+233244123456');
      });
    }

    test('a Ghana 027 number without its 0 is not South African', () {
      expect(normalizeToE164('271234567'), '+233271234567');
      expect(normalizeToE164('27821234567'), '+27821234567');
    });

    test('a wrong length and a dialler code are refused', () {
      expect(normalizeToE164('02441234567'), isNull);
      expect(normalizeToE164('+23324412345'), isNull);
      expect(normalizeToE164('*170*0244123456#'), isNull);
    });
  });

  group('only what the user chose is sent', () {
    test('a chosen contact sends that contact, each number once', () async {
      final (:service, :calls) = _harness(
        pick: const ContactPick.chosen([
          '0244123456',
          '+233 24 412 3456',
          '0201234567',
          '*170#',
        ]),
      );
      final result = await service.discoverExistingMembers();
      expect(result.status, ContactDiscoveryStatus.ok);
      expect(calls, hasLength(1));
      expect(calls.single.url.path, endsWith('/users/discover'));
      expect(jsonDecode(calls.single.body), {
        'phones': ['+233244123456', '+233201234567'],
      });
    });

    test("this phone's name for the person stays on the phone", () async {
      final (:service, :calls) = _harness(
        pick: const ContactPick.chosen(['0244123456'], savedName: ' Ama Work '),
        body: const {
          'success': true,
          'data': {
            'matches': [
              {'azamanId': 'AZM-000000042', 'displayName': 'Ama Boateng'},
            ],
          },
        },
      );
      final result = await service.discoverExistingMembers();
      expect(result.savedName, 'Ama Work');
      expect(result.matches.single.displayName, 'Ama Boateng');
      expect(calls, hasLength(1));
      final sent =
          '${calls.single.url} ${calls.single.headers} '
          '${calls.single.body}';
      expect(sent, isNot(contains('Ama')));
      expect(jsonDecode(calls.single.body), {
        'phones': ['+233244123456'],
      });
    });

    test('a typed number has no saved name', () async {
      final (:service, calls: _) = _harness();
      expect((await service.discoverTypedNumber('0244123456')).savedName, null);
    });

    test('closing the picker sends nothing and is not a refusal', () async {
      final (:service, :calls) = _harness();
      final result = await service.discoverExistingMembers();
      expect(result.cancelled, isTrue);
      expect(calls, isEmpty);
    });

    test('a declined permission sends nothing', () async {
      final (:service, :calls) = _harness(pick: const ContactPick.denied());
      final result = await service.discoverExistingMembers();
      expect(result.status, ContactDiscoveryStatus.permissionDenied);
      expect(result.cancelled, isFalse);
      expect(calls, isEmpty);
    });

    test('a contact with no usable number sends nothing', () async {
      final (:service, :calls) = _harness(
        pick: const ContactPick.chosen(['*170#']),
      );
      final result = await service.discoverExistingMembers();
      expect(result.status, ContactDiscoveryStatus.noNumbers);
      expect(calls, isEmpty);
    });

    test('a typed number is sent alone, and only when complete', () async {
      final (:service, :calls) = _harness();
      expect(
        (await service.discoverTypedNumber('0244')).status,
        ContactDiscoveryStatus.noNumbers,
      );
      expect(calls, isEmpty);
      await service.discoverTypedNumber('024 412 3456');
      expect(jsonDecode(calls.single.body), {
        'phones': ['+233244123456'],
      });
    });
  });

  group('own number', () {
    Future<bool?> read(Object? value, {int status = 200}) => _harness(
      body: {
        'success': true,
        'data': {'phoneVerified': value},
      },
      status: status,
    ).service.ownNumberVerified();

    test("is the server's answer, or unknown", () async {
      expect(await read(true), isTrue);
      expect(await read(false), isFalse);
      expect(await read(null), isNull);
      expect(await read(false, status: 500), isNull);
    });
  });

  group('standing', () {
    MatchedContact parse(Map<String, dynamic> extra) =>
        MatchedContact.fromDiscoverJson({
          'azamanId': 'AZM-000000042',
          'displayName': 'Ama',
          ...extra,
        });

    test('an accepted friend can be opened in chat', () {
      final m = parse({
        'friendshipStatus': 'ACCEPTED',
        'friendshipId': 'f-1',
        'friend': {'id': 42, 'username': 'ama'},
      });
      expect(m.canChat, isTrue);
      expect((m.friendId, m.username, m.friendshipId), (42, 'ama', 'f-1'));
    });

    test('nobody else can', () {
      expect(parse({}).canChat, isFalse);
      expect(
        parse({
          'friendshipStatus': 'PENDING',
          'isFriendRequestSender': true,
          'friendshipId': 'f-1',
        }).canChat,
        isFalse,
      );
      // Accepted, but without what the chat needs: no chat with a guessed id.
      expect(parse({'friendshipStatus': 'ACCEPTED'}).canChat, isFalse);
    });
  });

  group('requests', () {
    test('a request names the public Azaman ID', () async {
      final (:service, :calls) = _harness(
        body: const {'success': true},
        status: 201,
      );
      final result = await service.requestFriend(_ama);
      expect(calls.single.url.path, endsWith('/friends/request'));
      expect(jsonDecode(calls.single.body), {
        'addresseeAzamanId': 'AZM-000000042',
      });
      expect(result.person!.standing, SearchFriendship.requestSent);
    });

    test("a refusal keeps the server's reason and is not sent", () async {
      final (:service, :calls) = _harness(
        body: const {'success': false, 'message': 'Already friends.'},
        status: 409,
      );
      final result = await service.requestFriend(_ama);
      expect(result.person, isNull);
      expect(result.message, 'Already friends.');
      expect(calls, hasLength(1));
    });

    test('accepting makes the chat available', () async {
      final (:service, :calls) = _harness(
        body: const {
          'success': true,
          'friendship': {
            'id': 'f-1',
            'requester': {'id': 42, 'username': 'ama'},
          },
        },
      );
      final result = await service.acceptRequest(_ama);
      expect(calls.single.method, 'PUT');
      expect(calls.single.url.path, endsWith('/friends/request/f-1/accept'));
      expect(result.person!.canChat, isTrue);
    });
  });
}
