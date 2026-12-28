import 'dart:convert';

import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _DemoClient extends Fake implements ApiClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => (await DemoServer.get(endpoint))!;
}

Future<Map<String, dynamic>> _read(String path) async =>
    jsonDecode((await DemoServer.get(path))!.body) as Map<String, dynamic>;

void main() {
  setUp(() => DemoState.instance.reset());
  tearDown(() => DemoState.instance.reset());

  const id = 'hotel-001';
  const check = '/follows/check/$id';
  const follow = {'businessProfileId': id};
  const news = '/follows/$id/news';

  test(
    'the Stay profile, news switch and following rail agree after each change',
    () async {
      final scope = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(_DemoClient())],
      );
      addTearDown(scope.dispose);
      final rail = scope.listen(followingListProvider, (_, __) {});
      Future<List<String>> ids() async {
        await scope.read(followingListProvider.notifier).load();
        return rail
            .read()
            .requireValue
            .map((card) => card['businessProfileId'] as String)
            .toList();
      }

      expect(await ids(), contains(id));
      expect((await _read(check))['isFollowing'], true);
      final muted = await DemoServer.put(news, {'wanted': false});
      expect(jsonDecode(muted!.body), {'success': true, 'news': false});
      await DemoServer.post('/follows', follow);
      expect((await _read(check))['news'], false);
      final removed = await DemoServer.delete('/follows/$id');
      expect(jsonDecode(removed!.body)['success'], true);
      expect(await ids(), isNot(contains(id)));
      expect((await _read(check))['isFollowing'], false);
      await expectLater(
        DemoServer.put(news, {'wanted': true}),
        throwsA(isA<ApiException>()),
      );
      final created = await DemoServer.post('/follows', follow);
      expect(created!.statusCode, 201);
      expect(jsonDecode(created.body)['success'], true);
      expect((await ids()).where((entry) => entry == id), hasLength(1));
      expect((await _read(check))['news'], true);
      final page = await _read('/follows/following?limit=1');
      final card = (page['following'] as List).single as Map;
      expect(card['id'], id);
      expect(card['bizId'], DemoMarketplaceSeed.hotelBizId);
      expect(card['businessName'], 'The Gallery');
    },
  );

  test(
    'failed or invalid changes cannot create follows and reset restores the seed',
    () async {
      await DemoServer.delete('/follows/$id');
      DemoState.instance.failNext = true;
      await expectLater(
        DemoServer.post('/follows', follow),
        throwsA(isA<ApiException>()),
      );
      await expectLater(
        DemoServer.post('/follows', {
          'businessProfileId': DemoMarketplaceSeed.hotelBizId,
        }),
        throwsA(isA<ApiException>()),
      );
      expect((await _read(check))['isFollowing'], false);
      DemoState.instance.reset();
      expect((await _read(check))['isFollowing'], true);
    },
  );
}
