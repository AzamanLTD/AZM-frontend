// The store experience endpoint (AZM-backend #448):
// GET /business/:bizId/experience → { success, bizId, vertical, source,
// options: { escrowProtectionAvailable, pausedByOwner } }. The store page
// prefers its vertical and falls back to the category on 404, a network
// error, a malformed answer or a null vertical.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/business_models.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';

class _Client extends ApiClient {
  _Client(this.answer);
  final Object Function() answer;
  final urls = <String>[];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    urls.add(endpoint);
    final a = answer();
    if (a is http.Response) return a;
    throw a;
  }
}

http.Response _ok(Map<String, dynamic> body) =>
    http.Response(jsonEncode({'success': true, ...body}), 200);

BusinessProfile _biz(String category) => BusinessProfile.fromJson({
  'id': 'biz-1',
  'bizId': 'BIZ-1',
  'businessName': 'Store',
  'category': category,
});

void main() {
  group('StoreExperience.fromJson', () {
    test('reads every field', () {
      final e = StoreExperience.fromJson({
        'vertical': 'RETAIL',
        'source': 'merchant',
        'options': {'escrowProtectionAvailable': false, 'pausedByOwner': true},
      });
      expect(e.vertical, 'RETAIL');
      expect(e.source, 'merchant');
      expect(e.escrowProtectionAvailable, isFalse);
      expect(e.pausedByOwner, isTrue);
    });

    test('null and missing stay null; never guessed', () {
      for (final json in <Map<String, dynamic>>[
        {},
        {'vertical': null, 'source': null, 'options': null},
        {
          'vertical': '',
          'source': 'someone',
          'options': {'pausedByOwner': 'no'},
        },
        {'vertical': 7, 'options': []},
      ]) {
        final e = StoreExperience.fromJson(json);
        expect(e.vertical, isNull, reason: '$json');
        expect(e.source, isNull);
        expect(e.escrowProtectionAvailable, isNull);
        expect(e.pausedByOwner, isNull);
      }
      expect(
        StoreExperience.fromJson({'source': 'category'}).source,
        'category',
      );
    });
  });

  group('BusinessService.getStoreExperience', () {
    test('asks the public endpoint and parses the answer', () async {
      final client = _Client(
        () => _ok({
          'bizId': 'BIZ-1',
          'vertical': 'HOSPITALITY',
          'source': 'category',
        }),
      );
      final e = await BusinessService(
        apiClient: client,
      ).getStoreExperience('BIZ-1');
      expect(client.urls, ['/business/BIZ-1/experience']);
      expect(e!.vertical, 'HOSPITALITY');
      expect(e.source, 'category');
    });

    test('404, a network error or a malformed answer → null', () async {
      for (final answer in <Object Function()>[
        () => ApiException(message: 'Business not found.', statusCode: 404),
        () => Exception('offline'),
        () => http.Response('not json', 200),
        () => http.Response(jsonEncode({'success': false}), 200),
        () => http.Response(jsonEncode([1, 2]), 200),
      ]) {
        final e = await BusinessService(
          apiClient: _Client(answer),
        ).getStoreExperience('BIZ-1');
        expect(e, isNull);
      }
    });
  });

  group('storefrontExperienceFor with the server vertical', () {
    test('the vertical wins over the category', () {
      expect(
        storefrontExperienceFor(
          _biz('FOOD_BEVERAGE'),
          hasMenu: true,
          vertical: 'RETAIL',
        ),
        StorefrontExperience.retail,
      );
      expect(
        storefrontExperienceFor(
          _biz('RETAIL'),
          hasMenu: false,
          vertical: 'HOSPITALITY',
        ),
        StorefrontExperience.hotel,
      );
    });

    test('a null or blank vertical falls back to the category', () {
      for (final v in [null, '', '  ']) {
        expect(
          storefrontExperienceFor(
            _biz('FOOD_BEVERAGE'),
            hasMenu: true,
            vertical: v,
          ),
          StorefrontExperience.restaurant,
        );
      }
    });

    test('the experience business carries the vertical as its category', () {
      final b = _biz('FOOD_BEVERAGE').withExperienceCategory('RETAIL');
      expect(b.category, 'RETAIL');
      expect(b.bizId, 'BIZ-1');
    });
  });
}
