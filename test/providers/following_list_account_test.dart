import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Account extends AuthProvider {
  @override
  User? user;

  @override
  AuthStatus get status =>
      user == null ? AuthStatus.unauthenticated : AuthStatus.authenticated;

  void change(String? id) {
    user = id == null
        ? null
        : User.fromJson({
            'id': id,
            'username': id,
            'token': 'test',
            'role': 'USER',
          });
    notifyListeners();
  }
}

class _FollowingApi extends Fake implements ApiClient {
  final pending = <Completer<http.Response>>[];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    expect(endpoint, '/follows/following?limit=50');
    final reply = Completer<http.Response>();
    pending.add(reply);
    return reply.future;
  }

  void answer(int index, String id) {
    pending[index].complete(
      http.Response(
        jsonEncode({
          'success': true,
          'following': [
            {'id': id},
          ],
        }),
        200,
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer scope;
  late _Account auth;
  late _FollowingApi api;

  setUp(() {
    auth = _Account()..change('first');
    api = _FollowingApi();
    scope = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => auth),
        apiClientProvider.overrideWithValue(api),
      ],
    );
    scope.listen(followingListProvider, (_, __) {});
  });
  tearDown(() => scope.dispose());

  String? current() =>
      scope.read(followingListProvider).valueOrNull?.single['businessProfileId']
          as String?;

  test('a new member never sees old follows or a late reply', () async {
    final original = scope.read(followingListProvider.notifier);
    api.answer(0, 'old-hotel');
    await scope.pump();
    expect(current(), 'old-hotel');
    auth.change('first');
    expect(scope.read(followingListProvider.notifier), same(original));
    expect(api.pending, hasLength(1));

    final pending = original.load();
    auth.change('second');
    expect(scope.read(followingListProvider).isLoading, isTrue);
    expect(scope.read(followingListProvider).valueOrNull, isNull);
    api.answer(2, 'new-hotel');
    await scope.pump();
    expect(current(), 'new-hotel');
    api.answer(1, 'stale-hotel');
    await pending;
    await original.load();
    expect(api.pending, hasLength(3));
    expect(current(), 'new-hotel');
  });

  test(
    'logout clears the rail and discards a late error without reloading',
    () async {
      auth.change(null);
      expect(scope.read(followingListProvider).valueOrNull, isEmpty);
      api.pending.single.completeError(StateError('old account offline'));
      await scope.pump();
      await scope.read(followingListProvider.notifier).load();
      expect(api.pending, hasLength(1));
      expect(scope.read(followingListProvider).valueOrNull, isEmpty);
      auth.change('first');
      expect(scope.read(followingListProvider).isLoading, isTrue);
      api.answer(1, 'fresh');
      await scope.pump();
      expect(current(), 'fresh');
    },
  );

  test('newer refresh wins on the same account', () async {
    final refresh = scope.read(followingListProvider.notifier).load();
    api.answer(1, 'new');
    await refresh;
    api.answer(0, 'old');
    await scope.pump();
    expect(current(), 'new');
  });
}
