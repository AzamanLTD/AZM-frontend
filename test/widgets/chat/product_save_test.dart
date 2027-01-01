import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/widgets/chat_product_preview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _item = ChatProductRef(
  bizId: 'BIZ-SHOP01',
  productId: 'p1',
  listing: '/business/BIZ-SHOP01?product=p1',
);

class _Listings extends BusinessService {
  _Listings(ApiClient api) : super(apiClient: api);
  String owner = 'shop';
  bool active = true;
  bool suspended = false;
  int reads = 0;
  Completer<void>? hold;

  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async {
    reads++;
    return BusinessProfile.fromJson({
      'id': 'shop',
      'bizId': 'BIZ-SHOP01',
      'businessName': 'Shop',
      'category': 'RETAIL',
      'isSuspended': suspended,
      'kybStatus': 'VERIFIED',
    });
  }

  @override
  Future<BusinessProduct?> getProductById(String productId) async {
    reads++;
    await hold?.future;
    return BusinessProduct.fromJson({
      'id': 'p1',
      'name': 'Mug',
      'slug': 'mug',
      'businessProfileId': owner,
      'isActive': active,
      'priceGhs': '20.00',
    });
  }
}

class _Bookmarks extends ApiClient {
  final writes = <String>[];
  final started = Completer<void>();
  Completer<void>? hold;
  int status = 200;
  bool success = true;
  bool? answer;

  Future<http.Response> _reply(String request, bool saved) async {
    writes.add(request);
    if (!started.isCompleted) started.complete();
    await hold?.future;
    return http.Response(
      jsonEncode({'success': success, 'saved': answer ?? saved}),
      status,
    );
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) => _reply('POST $endpoint ${jsonEncode(body)}', true);

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) => _reply('DELETE $endpoint', false);
}

void main() {
  late _Bookmarks api;
  late _Listings business;
  late bool current;

  setUp(() {
    api = _Bookmarks();
    business = _Listings(api);
    current = true;
  });

  Future<bool> change(bool save, [ChatProductRef item = _item]) =>
      item.setSaved(
        business: business,
        actions: StoryActions(api),
        save: save,
        current: () => current,
      );

  test('save and remove use the same verified product', () async {
    api.status = 201;
    expect(await change(true), isTrue);
    api.status = 200;
    expect(await change(false), isTrue);
    expect(api.writes, [
      'POST /bookmarks/products {"productId":"p1"}',
      'DELETE /bookmarks/products/p1',
    ]);
    expect(business.reads, 4);
  });

  test('inconsistent target or changed session stops before lookup', () async {
    const other = ChatProductRef(
      bizId: 'BIZ-SHOP01',
      productId: 'p2',
      listing: '/business/BIZ-SHOP01?product=p1',
    );
    expect(await change(true, other), isFalse);
    current = false;
    expect(await change(true), isFalse);
    expect(business.reads, 0);
    expect(api.writes, isEmpty);
  });

  test(
    'an inactive, suspended or mismatched listing cannot change bookmarks',
    () async {
      business.active = false;
      expect(await change(true), isFalse);
      business.active = true;
      business.suspended = true;
      expect(await change(false), isFalse);
      business.suspended = false;
      business.owner = 'another shop';
      expect(await change(true), isFalse);
      expect(api.writes, isEmpty);
    },
  );

  test('a session change during lookup prevents the write', () async {
    business.hold = Completer<void>();
    final pending = change(true);
    current = false;
    business.hold!.complete();
    expect(await pending, isFalse);
    expect(api.writes, isEmpty);
  });

  test('a late confirmation cannot update a different session', () async {
    api.hold = Completer<void>();
    final pending = change(true);
    await api.started.future;
    current = false;
    api.hold!.complete();
    expect(await pending, isFalse);
    expect(api.writes, hasLength(1));
  });

  test('both the response status and the requested state must agree', () async {
    final refused = throwsA(isA<StoryActionFailure>());
    api.status = 503;
    await expectLater(change(true), refused);
    api.status = 200;
    api.answer = true;
    await expectLater(change(false), refused);
    api.success = false;
    await expectLater(change(true), refused);
  });
}
