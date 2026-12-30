import 'package:azaman/storefront/core/storefront_renderer.dart';
import 'package:flutter/material.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const lab = bool.fromEnvironment('PUBLISHING_LAB');
  final network = lab ? http.Client() : null;
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDownAll(() => network?.close());

  test(
    'published layouts and history accept server and legacy publisher IDs',
    () {
      for (final id in [42, 'staff-id', null]) {
        final row = <String, dynamic>{
          'id': 'page',
          'businessProfileId': 'shop',
          'status': 'PUBLISHED',
          'publishedBy': id,
        };
        expect(StorefrontLayout.fromJson(row).publishedBy, id?.toString());
        expect(
          StorefrontLayoutVersion.fromJson(row).publishedBy,
          id?.toString(),
        );
      }
    },
  );

  test('a real HTTP conflict asks the editor to refresh', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(
      client: MockClient((request) async {
        return http.Response(
          '{"code":"STOREFRONT_DRAFT_STALE","message":"Refresh"}',
          409,
        );
      }),
    );
    final container = ProviderContainer(
      overrides: [
        storefrontServiceProvider.overrideWithValue(
          StorefrontService(apiClient: api),
        ),
      ],
    );
    addTearDown(container.dispose);
    final editor = container.read(draftLayoutProvider.notifier);
    expect(await editor.publish(), isFalse);
    expect(container.read(draftLayoutProvider).hasConflict, isTrue);
    await editor.revertToVersion('old');
    expect(container.read(draftLayoutProvider).hasConflict, isTrue);
    await editor.applyTemplate('template');
    expect(container.read(draftLayoutProvider).hasConflict, isTrue);
    expect(
      await editor.saveDraft(layoutJson: LayoutJson(), themeId: 'theme'),
      isFalse,
    );
    expect(container.read(draftLayoutProvider).hasConflict, isTrue);
  });

  testWidgets(
    'phone reads restored portal revision, detects a competing save and publishes after refresh',
    (tester) async {
      const shop = 'publishing-lab';
      final revisions = await tester.runAsync(() async {
        FlutterSecureStorage.setMockInitialValues({});
        StorefrontService client(int id) => StorefrontService(
          apiClient: ApiClient(
            client: MockClient((request) async {
              final uri = Uri.parse('http://127.0.0.1:53124').replace(
                path: request.url.path,
                query: request.url.hasQuery ? request.url.query : null,
              );
              final outgoing = http.Request(request.method, uri)
                ..headers.addAll(request.headers)
                ..headers['x-lab-user'] = id.toString()
                ..bodyBytes = request.bodyBytes
                ..followRedirects = false;
              return http.Response.fromStream(await network!.send(outgoing));
            }),
          ),
        );
        final owner = client(1);
        final manager = client(2);
        final customer = ProviderContainer(
          overrides: [storefrontServiceProvider.overrideWithValue(client(3))],
        );
        addTearDown(customer.dispose);
        final publicPage = storefrontRenderProvider(shop);
        final before = await customer.read(publicPage.future);
        expect(before?.business.bizId, 'BIZ-PUBLISHING-LAB');
        expect(before?.presentation?.template, 'lookbook');
        expect(before?.presentation?.heading, 'Morning edit');
        expect(before?.presentation?.styling?.price, 'tag');
        expect(before?.presentation?.styling?.heading, 'editorial');
        expect(before?.presentation?.styling?.label, 'numbered');
        expect(before?.presentation?.styling?.photo, 'soft');
        final experience = await customer.read(
          storefrontExperienceProvider(shop).future,
        );
        expect(experience?['presentation']?['palette'], 'forest');
        expect(experience?['styling']?['price'], 'tag');
        final container = ProviderContainer(
          overrides: [storefrontServiceProvider.overrideWithValue(owner)],
        );
        addTearDown(container.dispose);
        final editor = container.read(draftLayoutProvider.notifier);
        Map<String, dynamic> hero(StorefrontLayout layout) => layout
            .layoutJson
            .tiles
            .firstWhere((tile) => tile.widgetType == 'hero_header')
            .props;
        await editor.loadDraft();
        expect(container.read(draftLayoutProvider).error, isNull);
        expect(
          hero(container.read(draftLayoutProvider).layout!)['subtitle'],
          'Morning collection',
        );
        final second = await manager.getDraft();
        hero(second)['subtitle'] = 'Afternoon collection';
        second.layoutJson.tiles
            .firstWhere((tile) => tile.widgetType == 'product_grid')
            .props['productIds'] = [
          'pick-50',
          'pick-51',
          'pick-52',
          'pick-53',
          'pick-1',
        ];
        final products = storefrontProductsProvider(shop);
        final initial = await customer.read(products.future);
        expect(initial['products'], hasLength(50));
        expect(initial['collectionProducts'], isNull);
        await manager.saveDraft(
          layoutJson: second.layoutJson,
          themeId: second.themeId!,
          expectedUpdatedAt: second.updatedAt!.toIso8601String(),
        );
        expect(await editor.publish(), isFalse);
        expect(container.read(draftLayoutProvider).hasConflict, isTrue);
        expect(
          hero((await owner.getPublished())!)['subtitle'],
          'Morning collection',
        );
        await editor.loadDraft();
        expect(container.read(draftLayoutProvider).hasConflict, isFalse);
        expect(
          hero(container.read(draftLayoutProvider).layout!)['subtitle'],
          'Afternoon collection',
        );
        expect(await editor.publish(), isTrue);
        expect((await manager.getHistory()).map((v) => v.publishedBy), [
          '1',
          '1',
          '2',
          '1',
        ]);
        customer.invalidate(publicPage);
        final after = await customer.read(publicPage.future);
        customer.invalidate(products);
        final published = await customer.read(products.future);
        expect(published['products'], hasLength(50));
        final extra = published['collectionProducts'] as List;
        expect(extra, hasLength(1));
        expect(extra.single['id'], 'pick-50');
        expect(extra.single['soldOut'], isTrue);
        expect(extra.single['priceGhs'], isNull);
        // Editing the layout on the phone must preserve the Studio welcome.
        for (final snapshot in [before, after]) {
          expect(snapshot?.welcome?.template, 'curtain');
          expect(snapshot?.welcome?.palette, 'logo');
          expect(snapshot?.welcome?.motion, 'reveal');
          expect(snapshot?.welcome?.logoLeft, isTrue);
        }
        return [before!, after!];
      });
      expect(revisions, isNotNull);
      for (final (index, response) in revisions!.indexed) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: StorefrontRenderer(response: response),
              ),
            ),
          ),
        );
        expect(
          find.text(index == 0 ? 'Morning collection' : 'Afternoon collection'),
          findsOneWidget,
        );
        expect(
          find.text(index == 0 ? 'Afternoon collection' : 'Morning collection'),
          findsNothing,
        );
      }
    },
    skip: !lab,
  );
}
