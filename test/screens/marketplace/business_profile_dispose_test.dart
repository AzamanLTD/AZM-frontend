// =============================================================================
// STORE PAGE — leaving it hands the search scope back without touching a
// provider while the widget tree is being torn down.
//
// BusinessProfileScreen.dispose used to call MarketplaceSearchNotifier.setScope
// directly. dispose runs while the navigator finalises the tree, and Riverpod
// refuses a provider change then ("Tried to modify a provider while the widget
// tree was building"), so closing a store threw. The hand-back now happens
// right after the tree is finalised.
// =============================================================================

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/marketplace_search_provider.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';

class _Client extends ApiClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => http.Response(
    jsonEncode({'success': false}),
    404,
    headers: {'content-type': 'application/json'},
  );
}

class _Service extends BusinessService {
  _Service(ApiClient client) : super(apiClient: client);

  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async =>
      BusinessProfile.fromJson({
        'id': 'biz-1',
        'bizId': 'BIZ-TEST01',
        'businessName': 'Asanka Kitchen',
        'category': 'FOOD_BEVERAGE',
        'isVerified': true,
        'isSuspended': false,
        'kybStatus': 'VERIFIED',
      });

  @override
  Future<List<BusinessLocation>> getPublicLocations(String bizId) async =>
      const [];

  @override
  Future<InvoicePage> getMyInvoices({
    String? status,
    int limit = 20,
    String? cursor,
  }) async => (invoices: <BusinessInvoice>[], hasMore: false, nextCursor: null);
}

void main() {
  testWidgets('closing a store returns search to its world with no error', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final client = _Client();
    final navKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(client),
          storefrontServiceProvider.overrideWithValue(
            StorefrontService(apiClient: client),
          ),
        ],
        child: MaterialApp(
          navigatorKey: navKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold)),
    );

    navKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => BusinessProfileScreen(
          bizId: 'BIZ-TEST01',
          service: _Service(client),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(
      container.read(marketplaceSearchProvider).scope,
      MarketplaceSearchScope.store,
      reason: 'an open store scopes search to itself',
    );

    navKey.currentState!.pop();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(tester.takeException(), isNull);
    final search = container.read(marketplaceSearchProvider);
    expect(search.scope, MarketplaceSearchScope.world);
    expect(search.worldWire, 'FOOD_BEVERAGE');
  });
}
