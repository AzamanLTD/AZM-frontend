// SESSION BOUNDARY PINS
//
//   * A logout that is still finishing never tears down a newer login, and
//     never deletes the credentials that login stored.
//   * The friend and group lists belong to the signed-in member. A sign-out
//     or an account switch empties them, and an answer that arrives late for
//     the previous member is dropped.

import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/providers/saved_momo_provider.dart';
import 'package:azaman/providers/savings_overview_provider.dart';
import 'package:azaman/providers/vault_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/bills/bills_gateway.dart';
import 'package:azaman/screens/vault/shared_vault_screen.dart';
import 'package:azaman/providers/server_bookmarks_provider.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/providers/home_summary_provider.dart';
import 'package:azaman/screens/call/call_history_screen.dart';
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/screens/story_publish.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_outbox.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/story_outbox.dart';
import 'package:azaman/services/support_service.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_parser/http_parser.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _storageChannel = MethodChannel(
  'plugins.it_nomads.com/flutter_secure_storage',
);

final Map<String, String> _stored = {};

void _mockSecureStorage() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_storageChannel, (call) async {
        final key = call.arguments['key']?.toString() ?? '';
        switch (call.method) {
          case 'read':
            return _stored[key];
          case 'write':
            _stored[key] = call.arguments['value'].toString();
            return null;
          case 'delete':
            _stored.remove(key);
            return null;
          default:
            return null;
        }
      });
}

User _user(String id) => User.fromJson({
  'id': id,
  'username': 'user-$id',
  'email': '$id@example.com',
  'token': 'tok-$id',
  'role': 'USER',
});

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

http.Response _profile(http.Request request) {
  final id = request.url.pathSegments.last;
  return _json({
    'user': {'id': id, 'username': 'user-$id', 'email': '$id@example.com'},
  });
}

http.Response _friends(String name) => _json({
  'friends': [
    {
      'friendshipId': 'f-$name',
      'friend': {'id': 1, 'username': name},
    },
  ],
});

http.Response _groups(String name) => _json({
  'groups': [
    {'id': 'g-$name', 'name': name},
  ],
});

/// An ApiClient whose logout waits for the test.
class _SlowLogoutApi extends ApiClient {
  _SlowLogoutApi(this.gate, http.Client client) : super(client: client);
  final Completer<void> gate;

  @override
  Future<void> logout() => gate.future;
}

/// What the shared [apiClient] answers for the friend and group routes.
late Future<http.Response> Function(http.Request request) _onListRequest;

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

class _Socket extends Fake implements io.Socket {
  @override
  io.Socket disconnect() => this;
  @override
  void dispose() {}
}

class _DelayedClear extends ApiClient {
  _DelayedClear(http.Client superClient) : super(client: superClient);
  final started = Completer<void>();
  final done = Completer<void>();
  @override
  Future<void> clearAuthData() async {
    await super.clearAuthData();
    started.complete();
    await done.future;
  }
}

class _Bills extends UnavailableBillsGateway {
  final gate = Completer<void>();
  bool waiting = false;
  @override
  Future<List<SavedBillAccount>> savedAccounts() async {
    if (waiting) await gate.future;
    return const [
      SavedBillAccount(
        id: 'a',
        billerId: 'power',
        billerName: 'Power',
        categoryId: 'electricity',
        identifierMasked: '***123',
      ),
    ];
  }

  @override
  Future<BillsHubSnapshot> hub() async =>
      BillsHubSnapshot(savedAccounts: await savedAccounts());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    // The lists use the shared apiClient. It is created on first use, so
    // creating it here gives it the mock transport for this whole file.
    http.runWithClient(
      () => apiClient,
      () => MockClient((request) async {
        if (request.url.path.contains('/auth/me/')) return _profile(request);
        if (request.url.path.contains('/saved-momo') ||
            request.url.path.contains('/wallet/saved') ||
            request.url.path.contains('/savings/overview') ||
            request.url.path.contains('/vaults') ||
            request.url.path.contains('/shared-vaults') ||
            request.url.path.endsWith('/bookmarks') ||
            request.url.path.endsWith('/finance/transactions') ||
            request.url.path.endsWith('/calls') ||
            request.url.path.endsWith('/my-payroll') ||
            request.url.path.endsWith('/friends/search') ||
            request.url.path.endsWith('/friends') ||
            request.url.path.contains('/group-chats')) {
          return _onListRequest(request);
        }
        return _json({'success': true});
      }),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    _stored.clear();
    _mockSecureStorage();
    AuthGuard.isAuthenticated = false;
    _onListRequest = (_) async => _json({});
  });

  tearDown(() => AuthGuard.isAuthenticated = false);

  for (final code in [401, 404]) {
    test(
      'profile $code closes the old socket and cannot sign out a later login',
      () async {
        final api = _DelayedClear(
          MockClient(
            (r) async => _json({}, r.url.path.endsWith('/u1') ? code : 500),
          ),
        );
        final auth = AuthProvider(client: api);
        addTearDown(auth.dispose);
        final first = auth.setSessionFromLogin(_user('u1'));
        SocketService.instance.rawSocketForTesting = _Socket();
        addTearDown(() => SocketService.instance.rawSocketForTesting = null);
        await api.started.future;
        expect(SocketService.instance.rawSocket, isNull);
        _stored.addAll({'auth_token': 'tok-u2', 'refresh_token': 'refresh-u2'});
        await auth.setSessionFromLogin(_user('u2'));
        api.done.complete();
        await first;
        expect(auth.user?.id, 'u2');
        expect(auth.status, AuthStatus.authenticated);
        expect(_stored['auth_token'], 'tok-u2');
      },
    );
  }

  for (final logout in [false, true]) {
    test(
      'history, payroll, calls and Home reset before a new response (logout $logout)',
      () async {
        final c = ProviderContainer(
          overrides: [apiClientProvider.overrideWithValue(apiClient)],
        );
        addTearDown(c.dispose);
        final auth = c.read(authProvider);
        await auth.setSessionFromLogin(_user('u1'));
        _onListRequest = (_) async => _json({
          'transactions': [
            {'id': 'first'},
          ],
          'success': true,
          'records': [
            {'id': 'first'},
          ],
          'data': ['first'],
        });
        final history = c.read(transactionHistoryProvider.notifier);
        await history.loadMore();
        expect(c.read(transactionHistoryProvider).items, hasLength(1));
        expect((await c.read(myPayrollProvider.future)).single.id, 'first');
        expect(await c.read(callHistoryProvider.future), ['first']);
        final home = c.read(homeSummaryProvider.notifier);
        final gate = Completer<http.Response>();
        _onListRequest = (_) => gate.future;
        if (logout) await auth.logout();
        await auth.setSessionFromLogin(_user('u2'));
        expect(c.read(transactionHistoryProvider).items, isEmpty);
        expect(c.read(homeSummaryProvider.notifier), isNot(same(home)));
        expect(c.read(myPayrollProvider).valueOrNull ?? [], isEmpty);
        expect(c.read(callHistoryProvider).valueOrNull ?? [], isEmpty);
        gate.complete(_json({}, 500));
        await expectLater(c.read(myPayrollProvider.future), throwsA(anything));
        await expectLater(
          c.read(callHistoryProvider.future),
          throwsA(anything),
        );
        expect(c.read(myPayrollProvider).valueOrNull ?? [], isEmpty);
        expect(c.read(callHistoryProvider).valueOrNull ?? [], isEmpty);
      },
    );
  }

  test(
    'transaction paging retains the exact cursor through a failed retry',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(authProvider).setSessionFromLogin(_user('u1'));
      final seen = <String?>[];
      _onListRequest = (request) async {
        seen.add(request.url.queryParameters['cursor']);
        if (seen.length == 2) return _json({}, 500);
        return _json({
          'transactions': [
            {'id': seen.length.toString()},
          ],
          'hasMore': seen.length == 1,
          'nextCursor': seen.length == 1 ? 'page+two&more' : null,
        });
      };
      final history = c.read(transactionHistoryProvider.notifier);
      await history.loadMore();
      await history.loadMore();
      await history.loadMore();
      expect(seen, [null, 'page+two&more', 'page+two&more']);
      expect(c.read(transactionHistoryProvider).nextCursor, isNull);
    },
  );

  test(
    'a slow transaction page cannot overwrite a new filter or a different member',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final auth = c.read(authProvider);
      await auth.setSessionFromLogin(_user('u1'));
      final gate = Completer<http.Response>();
      _onListRequest = (request) =>
          request.url.queryParameters.containsKey('filter')
          ? Future.value(_json({'transactions': []}))
          : gate.future;
      final history = c.read(transactionHistoryProvider.notifier);
      final old = history.loadMore();
      history.setFilter('TRANSFER');
      gate.complete(
        _json({
          'transactions': [
            {'id': 'old'},
          ],
        }),
      );
      await old;
      expect(c.read(transactionHistoryProvider).items, isEmpty);
      final next = Completer<http.Response>();
      _onListRequest = (_) => next.future;
      final pending = history.refresh();
      await auth.setSessionFromLogin(_user('u2'));
      expect(c.read(transactionHistoryProvider).items, isEmpty);
      next.complete(
        _json({
          'transactions': [
            {'id': 'old'},
          ],
        }),
      );
      await pending;
      expect(c.read(transactionHistoryProvider).items, isEmpty);
    },
  );

  test(
    'server bookmarks reset and late responses cannot repopulate a different account',
    () async {
      final c = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(apiClient)],
      );
      addTearDown(c.dispose);
      final auth = c.read(authProvider);
      await auth.setSessionFromLogin(_user('u1'));
      _onListRequest = (_) async => _json({
        'success': true,
        'total': 1,
        'bookmarks': [
          {'businessProfileId': 'shop-a'},
        ],
      });
      final first = c.read(serverBookmarksProvider.notifier);
      await first.hydrate();
      expect(c.read(serverBookmarkIdsProvider), {'shop-a'});
      final old = Completer<http.Response>();
      _onListRequest = (_) => old.future;
      final pending = first.hydrate();
      await Future<void>.delayed(Duration.zero);
      await auth.setSessionFromLogin(_user('u2'));
      _onListRequest = (_) async => _json({}, 500);
      expect(c.read(serverBookmarkIdsProvider), isEmpty);
      old.complete(
        _json({
          'success': true,
          'total': 1,
          'bookmarks': [
            {'businessProfileId': 'shop-a'},
          ],
        }),
      );
      await pending;
      await c.read(serverBookmarksProvider.notifier).hydrate();
      expect(c.read(serverBookmarkIdsProvider), isEmpty);
    },
  );

  test(
    'saved numbers, goals and vaults clear before the next member loads and reject late refreshes',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final auth = c.read(authProvider);
      await auth.setSessionFromLogin(_user('u1'));
      final first = _json({
        'accounts': [
          {
            'id': 'first',
            'phoneNumber': '123',
            'nickname': 'First',
            'provider': 'MTN',
            'createdAt': '2026-01-01',
          },
        ],
        'data': {
          'goals': [
            {'id': 'first'},
          ],
        },
        'vaults': [
          {
            'id': 'first',
            'name': 'First',
            'status': 'ACTIVE',
            'startDate': '2026-01-01',
            'maturityDate': '2027-01-01',
          },
        ],
      });
      _onListRequest = (_) async => first;
      expect((await c.read(savedMomoProvider.future)).single.id, 'first');
      expect(
        (await c.read(savingsOverviewProvider.future)).goals.single['id'],
        'first',
      );
      expect((await c.read(vaultsProvider.future)).single.id, 'first');
      final old = Completer<http.Response>();
      final started = Completer<void>();
      var requests = 0;
      _onListRequest = (_) {
        if (++requests == 4) started.complete();
        return old.future;
      };
      final reload = Future.wait([
        c.read(savedMomoProvider.notifier).refresh(),
        c.read(savingsOverviewProvider.notifier).reload(),
        c.read(vaultsProvider.notifier).refresh(),
      ]);
      await started.future;
      final next = Completer<http.Response>();
      _onListRequest = (_) => next.future;
      await auth.setSessionFromLogin(_user('u2'));
      void empty() {
        expect(c.read(savedMomoProvider).valueOrNull ?? [], isEmpty);
        expect(
          c.read(savingsOverviewProvider).valueOrNull?.goals ?? [],
          isEmpty,
        );
        expect(c.read(vaultsProvider).valueOrNull ?? [], isEmpty);
      }

      empty();
      old.complete(first);
      await reload;
      empty();
      next.complete(_json({}, 500));
      await Future.wait([
        expectLater(c.read(savedMomoProvider.future), throwsA(anything)),
        expectLater(c.read(savingsOverviewProvider.future), throwsA(anything)),
        expectLater(c.read(vaultsProvider.future), throwsA(anything)),
      ]);
      empty();
    },
  );

  test(
    'private and shared vault details do not survive a direct switch',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final auth = c.read(authProvider);
      await auth.setSessionFromLogin(_user('u1'));
      Map<String, dynamic> row(String name) => {
        'id': 'v',
        'name': name,
        'status': 'ACTIVE',
        'startDate': '2026-01-01',
        'maturityDate': '2027-01-01',
        'createdAt': '2026-01-01',
        'type': 'DEPOSIT',
      };
      http.Response answer(http.Request r, String name) => _json({
        'vault': row(name),
        'deposits': [row(name)],
        'data': r.url.path.endsWith('/shared-vaults') ? [row(name)] : row(name),
      });
      _onListRequest = (r) async => answer(r, 'First');
      final detail = vaultDetailProvider('v');
      final deposits = vaultDepositsProvider('v');
      final shared = sharedVaultDetailProvider('v');
      expect((await c.read(detail.future))!.name, 'First');
      expect((await c.read(deposits.future)).single.id, 'v');
      expect((await c.read(shared.future))!.name, 'First');
      expect((await c.read(sharedVaultsProvider.future)).single.name, 'First');
      final gate = Completer<void>();
      _onListRequest = (r) async {
        await gate.future;
        return answer(r, 'Second');
      };
      await auth.setSessionFromLogin(_user('u2'));
      expect(c.read(detail).valueOrNull, isNull);
      expect(c.read(deposits).valueOrNull ?? [], isEmpty);
      expect(c.read(shared).valueOrNull, isNull);
      expect(c.read(sharedVaultsProvider).valueOrNull ?? [], isEmpty);
      gate.complete();
      expect((await c.read(detail.future))!.name, 'Second');
      expect((await c.read(shared.future))!.name, 'Second');
      expect((await c.read(sharedVaultsProvider.future)).single.name, 'Second');
    },
  );

  test(
    'a delayed mobile money name lookup cannot return a previous member details',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final auth = c.read(authProvider);
      await auth.setSessionFromLogin(_user('u1'));
      final started = Completer<void>();
      final gate = Completer<http.Response>();
      _onListRequest = (r) async {
        if (r.url.path.endsWith('/lookup')) {
          started.complete();
          return gate.future;
        }
        return _json({});
      };
      await c.read(savedMomoProvider.future);
      final pending = c
          .read(savedMomoProvider.notifier)
          .lookupName(provider: 'MTN', phoneNumber: '123');
      await started.future;
      await auth.setSessionFromLogin(_user('u2'));
      gate.complete(_json({'name': 'First', 'msisdn': '123'}));
      await expectLater(pending, throwsStateError);
    },
  );

  for (final relock in [true, false]) {
    test(
      'bill accounts clear immediately on ${relock ? "relock" : "member change"}',
      () async {
        final gateway = _Bills();
        final c = ProviderContainer(
          overrides: [billsGatewayProvider.overrideWithValue(gateway)],
        );
        addTearDown(c.dispose);
        final auth = c.read(authProvider);
        await auth.setSessionFromLogin(_user('u1'));
        final access = c.read(moneyAccessProvider);
        access.finishUnlock(access.beginUnlock());
        expect(
          (await c.read(billsHubProvider.future)).savedAccounts.single.id,
          'a',
        );
        expect((await c.read(savedBillAccountsProvider.future)).single.id, 'a');
        gateway.waiting = true;
        if (relock) {
          access.lock();
        } else {
          await auth.setSessionFromLogin(_user('u2'));
        }
        void empty() {
          expect(
            c.read(billsHubProvider).valueOrNull?.savedAccounts ?? [],
            isEmpty,
          );
          expect(c.read(savedBillAccountsProvider).valueOrNull ?? [], isEmpty);
        }

        empty();
        if (!relock) {
          final errors = Future.wait([
            expectLater(c.read(billsHubProvider.future), throwsStateError),
            expectLater(
              c.read(savedBillAccountsProvider.future),
              throwsStateError,
            ),
          ]);
          gateway.gate.completeError(StateError('offline'));
          await errors;
          empty();
        }
      },
    );
  }

  group('logout', () {
    for (final status in [200, 401]) {
      test(
        'a late refresh returning $status cannot overwrite a new login',
        () async {
          _stored.addAll({
            'auth_token': 'tok-u1',
            'refresh_token': 'refresh-u1',
          });
          final started = Completer<void>();
          final answer = Completer<http.Response>();
          var calls = 0;
          final api = ApiClient(
            client: MockClient((request) async {
              if (request.url.path.endsWith('/auth/refresh')) {
                started.complete();
                return answer.future;
              }
              if (request.url.path.endsWith('/auth/logout')) return _json({});
              calls++;
              return _json({'code': 'TOKEN_EXPIRED'}, 401);
            }),
          );
          final request = expectLater(
            api.get('/friends'),
            throwsA(isA<ApiException>()),
          );
          await started.future;
          await api.logout();
          _stored.addAll({
            'auth_token': 'tok-u2',
            'refresh_token': 'refresh-u2',
          });
          answer.complete(
            _json({
              'accessToken': 'rotated',
              'refreshToken': 'rotated-refresh',
            }, status),
          );
          await request;
          expect(calls, 1);
          expect(_stored, {
            'auth_token': 'tok-u2',
            'refresh_token': 'refresh-u2',
          });
        },
      );
    }

    test('a logout that finishes late leaves a newer login alone', () async {
      final gate = Completer<void>();
      final auth = AuthProvider(
        client: _SlowLogoutApi(gate, MockClient((r) async => _profile(r))),
      );
      await auth.setSessionFromLogin(_user('u1'));

      final staleLogout = auth.logout();
      await auth.setSessionFromLogin(_user('u2'));
      gate.complete();
      await staleLogout;

      expect(auth.user?.id, 'u2');
      expect(auth.status, AuthStatus.authenticated);
      expect(AuthGuard.isAuthenticated, isTrue);
    });

    test('a profile refresh started during logout cannot restore the '
        'ended session', () async {
      final gate = Completer<void>();
      final lateProfile = Completer<http.Response>();
      var calls = 0;
      final auth = AuthProvider(
        client: _SlowLogoutApi(
          gate,
          MockClient(
            (r) =>
                ++calls == 1 ? Future.value(_profile(r)) : lateProfile.future,
          ),
        ),
      );
      await auth.setSessionFromLogin(_user('u1'));

      final logout = auth.logout();
      final refresh = auth.fetchUserDetails();
      await _settle();
      gate.complete();
      await logout;
      lateProfile.complete(
        _json({
          'user': {'id': 'u1', 'username': 'user-u1'},
        }),
      );
      await refresh;

      expect(auth.user, isNull);
      expect(auth.status, AuthStatus.unauthenticated);
      expect(AuthGuard.isAuthenticated, isFalse);
    });

    test('signing out deletes the messages that were never sent', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      _onListRequest = (request) async => _json({'success': true});
      final auth = container.read(authProvider);
      await auth.setSessionFromLogin(_user('u1'));
      final outbox = container.read(chatOutboxProvider);
      await outbox.open('u1');
      await outbox.save(
        'u1',
        UnsentMessage(
          chat: 'friend:f1',
          since: DateTime.utc(2026),
          message: ChatMessage.optimistic(
            localId: 'l1',
            senderId: 'u1',
            text: 'private',
          ),
        ),
      );
      expect(_stored[ChatOutbox.storageKey], contains('private'));
      await auth.logout();
      expect(outbox.items, isEmpty);
      expect(_stored, isNot(contains(ChatOutbox.storageKey)));
    });

    test('signing out drops the stories that were never posted', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      _onListRequest = (request) async => _json({'success': true});
      final auth = container.read(authProvider);
      await auth.setSessionFromLogin(_user('u1'));
      _stored[StoryOutbox.storageKey] = '{"user":"u1","stories":[]}';
      final outbox = container.read(storyOutboxProvider);
      final post = outbox.post(
        StoryUpload(
          bytes: Uint8List(0),
          name: 'story.png',
          type: MediaType('image', 'png'),
        ),
        video: false,
      );
      expect(outbox.items, hasLength(1));
      await auth.logout();
      expect(outbox.items, isEmpty);
      expect(_stored, isNot(contains(StoryOutbox.storageKey)));
      await post.outcome;
      expect(outbox.items, isEmpty);
    });

    test('signing out forgets what was typed to Azaman support', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      _onListRequest = (request) async => _json({'success': true});
      final auth = container.read(authProvider);
      await auth.setSessionFromLogin(_user('u1'));
      final drafts = container.read(supportDraftsProvider);
      drafts.of('c1').text = 'private';
      await auth.logout();
      expect(drafts.of('c1').text, isEmpty);
    });

    test('a slow server revoke neither holds up the logout nor deletes the '
        'next login\'s credentials', () async {
      _stored.addAll({
        'auth_token': 'tok-u1',
        'refresh_token': 'refresh-u1',
        'user_id': 'u1',
        'user_role': 'user',
      });
      final server = Completer<http.Response>();
      String? revoked;
      final api = ApiClient(
        client: MockClient((request) {
          revoked = (jsonDecode(request.body) as Map)['refreshToken'] as String;
          return server.future;
        }),
      );

      await api.logout();
      expect(_stored, isEmpty);

      _stored.addAll({'auth_token': 'tok-u2', 'refresh_token': 'refresh-u2'});
      await _settle();
      server.complete(_json({'success': true}));
      await _settle();

      expect(revoked, 'refresh-u1');
      expect(_stored, {'auth_token': 'tok-u2', 'refresh_token': 'refresh-u2'});
    });
  });

  group('friend list', () {
    test(
      'older replies cannot overwrite a new search or reopen a closed one',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        await container.read(authProvider).setSessionFromLogin(_user('u1'));
        final provider = container.read(friendProvider);
        for (final close in [false, true]) {
          final dispatched = Completer<void>();
          final late = Completer<http.Response>();
          _onListRequest = (request) async {
            if (request.url.queryParameters['q'] == 'la') {
              dispatched.complete();
              return late.future;
            }
            return _json({
              'users': [
                {'username': 'Lamar'},
              ],
            });
          };
          final first = provider.searchUsers('la');
          await dispatched.future.timeout(const Duration(seconds: 3));
          if (close) {
            provider.clearSearch();
          } else {
            await provider.searchUsers('lamar');
          }
          late.complete(
            _json({
              'users': [
                {'username': 'Older'},
              ],
            }),
          );
          await first;
          expect(provider.isSearchingUsers, isFalse);
          expect(
            provider.searchResults.map((e) => e['username']),
            close ? isEmpty : equals(['Lamar']),
          );
        }
      },
    );

    test('sign-out empties it, and the next member starts empty', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final auth = container.read(authProvider);
      _onListRequest = (_) async => _friends('ama');

      await auth.setSessionFromLogin(_user('u1'));
      final first = container.read(friendProvider);
      await first.fetchFriends();
      first
        ..pendingRequests = [
          {'id': 'r1'},
        ]
        ..unreadMessageCount = 3;
      expect(container.read(friendProvider).friends, hasLength(1));

      await auth.logout();
      expect(container.read(friendProvider).friends, isEmpty);

      await auth.setSessionFromLogin(_user('u2'));
      final second = container.read(friendProvider);
      expect(second.friends, isEmpty);
      expect(second.pendingRequests, isEmpty);
      expect(second.unreadMessageCount, 0);
    });

    test('a late answer for the previous member is dropped', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final auth = container.read(authProvider);
      final late = Completer<http.Response>();
      _onListRequest = (_) => late.future;

      await auth.setSessionFromLogin(_user('u1'));
      final pending = container.read(friendProvider).fetchFriends();
      await _settle();

      // A direct switch, with no logout in between.
      await auth.setSessionFromLogin(_user('u2'));
      expect(container.read(friendProvider).friends, isEmpty);

      late.complete(_friends('ama'));
      await pending;
      expect(container.read(friendProvider).friends, isEmpty);
    });

    test('a profile refresh for the same member keeps the list', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final auth = container.read(authProvider);
      _onListRequest = (_) async => _friends('ama');

      await auth.setSessionFromLogin(_user('u1'));
      await container.read(friendProvider).fetchFriends();
      await auth.fetchUserDetails();

      expect(container.read(friendProvider).friends, hasLength(1));
    });
  });

  test(
    'group detail and savings status clear while a different member loads or fails',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final auth = container.read(authProvider);
      final group = groupDetailProvider('shared');
      final status = susuInitiationStatusProvider('shared');
      _onListRequest = (request) async => request.url.path.endsWith('/status')
          ? _json({'susuGroupId': 'private', 'status': 'ACTIVE'})
          : _json({
              'group': {'id': 'shared', 'name': 'Private crew'},
            });
      await auth.setSessionFromLogin(_user('u1'));
      expect((await container.read(group.future))?.name, 'Private crew');
      expect((await container.read(status.future))?.susuGroupId, 'private');
      final answer = Completer<http.Response>();
      _onListRequest = (_) => answer.future;
      await auth.setSessionFromLogin(_user('u2'));
      expect(container.read(group).valueOrNull, isNull);
      expect(container.read(status).valueOrNull, isNull);
      answer.complete(_json({'message': 'unavailable'}, 403));
      await _settle();
      expect(container.read(group).hasError, isTrue);
      expect(container.read(status).hasError, isTrue);
      expect(container.read(group).valueOrNull, isNull);
      expect(container.read(status).valueOrNull, isNull);
      await auth.logout();
      expect(await container.read(group.future), isNull);
      expect(await container.read(status.future), isNull);
    },
  );

  group('group list', () {
    List<String> names(ProviderContainer c) => [
      for (final g
          in c.read(groupListProvider).valueOrNull ?? const <GroupSummary>[])
        g.name,
    ];

    test('sign-out empties it', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final auth = container.read(authProvider);
      _onListRequest = (_) async => _groups('Market crew');

      await auth.setSessionFromLogin(_user('u1'));
      await container.read(groupListProvider.future);
      expect(names(container), ['Market crew']);

      await auth.logout();
      expect(names(container), isEmpty);
    });

    test('after a switch the old groups show neither while the new list '
        'loads nor when it fails', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final auth = container.read(authProvider);
      _onListRequest = (_) async => _groups('Market crew');

      await auth.setSessionFromLogin(_user('u1'));
      await container.read(groupListProvider.future);

      final next = Completer<http.Response>();
      _onListRequest = (_) => next.future;
      await auth.setSessionFromLogin(_user('u2'));

      expect(container.read(groupListProvider).isLoading, isTrue);
      expect(names(container), isEmpty);

      next.complete(_json({'message': 'boom'}, 500));
      await _settle();
      expect(container.read(groupListProvider).hasError, isTrue);
      expect(names(container), isEmpty);
    });

    test('a switch during a refresh clears the screen, and the late answer '
        'is dropped', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final auth = container.read(authProvider);
      _onListRequest = (_) async => _groups('Market crew');

      await auth.setSessionFromLogin(_user('u1'));
      await container.read(groupListProvider.future);
      final shown = <List<GroupSummary>?>[];
      container.listen(
        groupListProvider,
        (_, next) => shown.add(next.valueOrNull),
      );

      final late = Completer<http.Response>();
      _onListRequest = (_) => late.future;
      final refresh = container.read(groupListProvider.notifier).refresh();
      await _settle();

      final next = Completer<http.Response>();
      _onListRequest = (_) => next.future;
      await auth.setSessionFromLogin(_user('u2'));
      await _settle();
      expect(names(container), isEmpty);
      expect(shown.last, isEmpty, reason: 'listeners must see the clear');

      late.complete(_groups('Market crew'));
      await refresh;
      expect(names(container), isEmpty);

      next.complete(_groups('Trotro crew'));
      await _settle();
      expect(names(container), ['Trotro crew']);
    });
  });
}
