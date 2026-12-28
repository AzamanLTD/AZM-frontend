// From the studio to the product: uploading what the editor made, saving it
// on the product, and the staff screen for the photo job.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/photo_studio/photo_studio.dart';
import 'package:azaman/photo_studio/photo_studio_screen.dart';
import 'package:azaman/photo_studio/product_photos_screen.dart';
import 'package:azaman/photo_studio/studio_export.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

StudioOutput output({bool withCutout = true}) => StudioOutput(
  picture: File('picture.jpg'),
  pictureWidth: 1600,
  pictureHeight: 1600,
  cutout: withCutout ? File('picture-cutout.png') : null,
  edit: const {'frame': 'square', 'engine': 'plain-background'},
  engineId: 'plain-background',
);

Map<String, dynamic> product(
  String id,
  String name, {
  List<String> images = const [],
  Map<String, dynamic>? media,
}) => {
  'id': id,
  'businessProfileId': 'biz-1',
  'name': name,
  'slug': id,
  'priceUsdc': 2.5,
  'totalRevenue': 0,
  'imageUrls': images,
  'isActive': true,
  'totalOrders': 0,
  if (media != null) 'media': media,
};

/// Answers the product calls the photo job makes, and records what it was
/// sent.
class FakeApi extends ApiClient {
  FakeApi(this.products, {this.photosRoute = 200, this.listStatus = 200});

  final List<Map<String, dynamic>> products;

  /// What PATCH …/photos answers: 200, 403, or 404 (a backend without it).
  final int photosRoute;
  final workplaces = <String?>[];
  final int listStatus;
  Map<String, dynamic>? replyOverride;
  final List<(String, Map<String, dynamic>?)> patches = [];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    workplaces.add(headers?['x-azaman-business']);
    if (listStatus != 200) {
      return http.Response(
        jsonEncode({'success': false, 'message': 'no'}),
        listStatus,
      );
    }
    return http.Response(
      jsonEncode({'success': true, 'products': products, 'hasMore': false}),
      200,
    );
  }

  @override
  Future<http.Response> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    workplaces.add(headers?['x-azaman-business']);
    patches.add((endpoint, body));
    if (endpoint.endsWith('/photos') && photosRoute != 200) {
      return http.Response(
        jsonEncode({'success': false, 'message': 'no'}),
        photosRoute,
      );
    }
    final id = endpoint.split('/')[3];
    final existing = products.firstWhere((p) => p['id'] == id);
    return http.Response(
      jsonEncode({
        'success': true,
        'product': {...existing, ...?body, ...?replyOverride},
      }),
      200,
    );
  }
}

/// A server whose photos call can fail once and then recover.
class RecoveringApi extends FakeApi {
  RecoveringApi(super.products);
  int status = 500;
  @override
  int get photosRoute => status;
}

/// A server whose product list can stop answering.
class FlakyListApi extends FakeApi {
  FlakyListApi(super.products);
  int status = 200;
  @override
  int get listStatus => status;
}

/// A server whose product list can be slow: it is read when asked for, and
/// answers when [gate] opens.
class SlowListApi extends FakeApi {
  SlowListApi(super.products);
  Completer<void>? gate;
  int lists = 0;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    lists++;
    final answer = await super.get(
      endpoint,
      headers: headers,
      requireAuth: requireAuth,
    );
    await gate?.future;
    return answer;
  }
}

void main() {
  test(
    'a second workplace stays selected for catalogue, photo and legacy save',
    () async {
      final api = FakeApi([product('p1', 'Kelewele')], photosRoute: 404);
      final service = BusinessService(
        apiClient: api,
        catalogueWorkplace: 'second',
      );
      await service.getMyProducts();
      await service.updateProductPhotos(
        'p1',
        imageUrls: const ['https://cdn.example/a.jpg'],
      );
      expect(api.workplaces, ['second', 'second', 'second']);
    },
  );
  group('uploading what the editor made', () {
    test(
      'the picture and the cut-out are both uploaded and returned',
      () async {
        final sent = <String>[];
        final photo = await uploadStudioOutput(output(), (file) async {
          sent.add(file.path);
          return 'https://cdn.example/${file.path}';
        });
        expect(sent, ['picture.jpg', 'picture-cutout.png']);
        expect(photo.imageUrl, 'https://cdn.example/picture.jpg');
        expect(photo.cutoutUrl, 'https://cdn.example/picture-cutout.png');
        expect(photo.media, {
          'cutoutUrl': 'https://cdn.example/picture-cutout.png',
          'studio': {'frame': 'square', 'engine': 'plain-background'},
        });
      },
    );

    test('a photo kept whole has no cut-out to upload', () async {
      final photo = await uploadStudioOutput(
        output(withCutout: false),
        (file) async => 'https://cdn.example/a.jpg',
      );
      expect(photo.cutoutUrl, isNull);
      expect(photo.media.containsKey('cutoutUrl'), isFalse);
    });

    test(
      'a picture that uploaded is kept even when its cut-out did not',
      () async {
        final photo = await uploadStudioOutput(output(), (file) async {
          if (file.path.contains('cutout')) throw const SocketException('gone');
          return 'https://cdn.example/a.jpg';
        });
        expect(photo.imageUrl, 'https://cdn.example/a.jpg');
        expect(photo.cutoutUrl, isNull);
      },
    );

    test(
      'a failed upload becomes a sentence that says the edit is safe',
      () async {
        await expectLater(
          uploadStudioOutput(
            output(),
            (file) async => throw const SocketException('offline'),
          ),
          throwsA(
            isA<StudioSaveFailure>().having(
              (e) => e.message,
              'message',
              contains('Your edit is still here'),
            ),
          ),
        );
      },
    );

    test(
      'a refusal from the business service says who can fix it too',
      () async {
        await expectLater(
          uploadStudioOutput(
            output(),
            (file) async => throw const BusinessServiceException(
              statusCode: 403,
              message: 'no',
            ),
          ),
          throwsA(
            isA<StudioSaveFailure>().having(
              (e) => e.message,
              'message',
              contains('Ask the owner'),
            ),
          ),
        );
      },
    );

    test('a refusal says who can fix it', () async {
      await expectLater(
        uploadStudioOutput(
          output(),
          (file) async =>
              throw ApiException(message: 'Forbidden', statusCode: 403),
        ),
        throwsA(
          isA<StudioSaveFailure>().having(
            (e) => e.message,
            'message',
            contains('Ask the owner'),
          ),
        ),
      );
    });

    test(
      'the new picture goes first, others are kept, never more than ten',
      () {
        const photo = ProductPhoto(imageUrl: 'new');
        expect(photo.firstAmong(const ['a', 'b']), ['new', 'a', 'b']);
        expect(photo.firstAmong(const ['a', 'new']), ['new', 'a']);
        expect(
          photo.firstAmong(List.generate(12, (i) => 'p$i')),
          hasLength(10),
        );
      },
    );
  });

  group('the product', () {
    test('reads its cut-out from media, and only an https one', () {
      expect(
        BusinessProduct.fromJson(
          product(
            'p1',
            'Kelewele',
            media: {'cutoutUrl': 'https://cdn.example/c.png'},
          ),
        ).cutoutUrl,
        'https://cdn.example/c.png',
      );
      expect(
        BusinessProduct.fromJson(product('p1', 'Kelewele')).cutoutUrl,
        isNull,
      );
      expect(
        BusinessProduct.fromJson(
          product(
            'p1',
            'Kelewele',
            media: {'cutoutUrl': 'http://cdn.example/c.png'},
          ),
        ).cutoutUrl,
        isNull,
      );
      expect(
        BusinessProduct.fromJson({
          ...product('p1', 'Kelewele'),
          'media': 'nonsense',
        }).cutoutUrl,
        isNull,
      );
    });

    test('saving photos uses the photos-only call', () async {
      final api = FakeApi([product('p1', 'Kelewele')]);
      final updated = await BusinessService(apiClient: api).updateProductPhotos(
        'p1',
        imageUrls: const ['https://cdn.example/a.jpg'],
        media: const {'cutoutUrl': 'https://cdn.example/c.png'},
      );
      expect(api.patches.single.$1, '/business/products/p1/photos');
      expect(api.patches.single.$2, {
        'imageUrls': ['https://cdn.example/a.jpg'],
        'media': {'cutoutUrl': 'https://cdn.example/c.png'},
      });
      expect(updated.primaryImage, 'https://cdn.example/a.jpg');
      expect(updated.cutoutUrl, 'https://cdn.example/c.png');
    });

    test(
      'a backend from before that call falls back to the full update',
      () async {
        final api = FakeApi([product('p1', 'Kelewele')], photosRoute: 404);
        final updated = await BusinessService(apiClient: api)
            .updateProductPhotos(
              'p1',
              imageUrls: const ['https://cdn.example/a.jpg'],
            );
        expect(api.patches.map((p) => p.$1), [
          '/business/products/p1/photos',
          '/business/products/p1',
        ]);
        expect(updated.primaryImage, 'https://cdn.example/a.jpg');
      },
    );

    test('a refusal is a refusal, not a fallback', () async {
      final api = FakeApi([product('p1', 'Kelewele')], photosRoute: 403);
      await expectLater(
        BusinessService(
          apiClient: api,
        ).updateProductPhotos('p1', imageUrls: const []),
        throwsA(
          isA<BusinessServiceException>().having(
            (e) => e.statusCode,
            'status',
            403,
          ),
        ),
      );
      expect(api.patches, hasLength(1));
    });
  });

  group('who has the photo job', () {
    StaffAccess access(List<String> permissions) => StaffAccess(
      business: BusinessProfile.fromJson(const {
        'id': 'biz-1',
        'bizId': 'BIZ-1',
        'userId': 20,
        'businessName': 'Chef Abby',
        'category': 'FOOD_BEVERAGE',
      }),
      permissions: permissions.toSet(),
    );

    test('the photo right, a menu or stock manager, or the owner', () {
      expect(access(['products.photos.manage']).canShootProducts, isTrue);
      expect(access(['restaurant.menu.manage']).canShootProducts, isTrue);
      expect(access(['retail.manage']).canShootProducts, isTrue);
      expect(access(['*']).canShootProducts, isTrue);
      expect(
        access(['shifts.view', 'reservations.manage']).canShootProducts,
        isFalse,
      );
    });

    test('photo-only staff have work in the app, without check-in', () {
      final photographer = access(['products.photos.manage']);
      expect(photographer.hasWorkInApp, isTrue);
      expect(photographer.canCheckIn, isFalse);
      expect(access(['shifts.view']).hasWorkInApp, isFalse);
    });
  });

  group('the product photos screen', () {
    Future<void> pump(
      WidgetTester tester,
      FakeApi api, {
      ProductPhotoMaker? makePhoto,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: ProductPhotosScreen(
              service: BusinessService(apiClient: api),
              makePhoto: makePhoto,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'lists every product, the ones without a photo first, and counts them',
      (tester) async {
        final api = FakeApi([
          product('p1', 'Waakye', images: ['https://cdn.example/w.jpg']),
          product('p2', 'Kelewele'),
          product('p3', 'Banku'),
        ]);
        await pump(tester, api);
        expect(
          find.text('2 products still need a photo. Tap one to take it.'),
          findsOneWidget,
        );
        final names = [
          'Banku',
          'Kelewele',
          'Waakye',
        ].map((n) => tester.getTopLeft(find.text(n))).toList();
        // Banku and Kelewele (no photo) come before Waakye.
        expect(names[0].dy <= names[2].dy, isTrue);
        expect(names[1].dy <= names[2].dy, isTrue);
        expect(find.text('No photo yet'), findsNWidgets(2));
      },
    );

    testWidgets(
      'a new photo is saved on the product through the photos-only call',
      (tester) async {
        final api = FakeApi([
          product('p2', 'Kelewele', images: ['https://cdn.example/old.jpg']),
        ]);
        await pump(
          tester,
          api,
          makePhoto: (context, product) async => const ProductPhoto(
            imageUrl: 'https://cdn.example/new.jpg',
            cutoutUrl: 'https://cdn.example/new-cutout.png',
            edit: {'frame': 'square'},
          ),
        );
        await tester.tap(find.byKey(const ValueKey('product-photo-p2')));
        await tester.pumpAndSettle();
        expect(api.patches.single.$1, '/business/products/p2/photos');
        expect(api.patches.single.$2!['imageUrls'], [
          'https://cdn.example/new.jpg',
          'https://cdn.example/old.jpg',
        ]);
        expect(api.patches.single.$2!['media'], {
          'cutoutUrl': 'https://cdn.example/new-cutout.png',
          'studio': {'frame': 'square'},
        });
        expect(find.text('Kelewele has its new photo.'), findsOneWidget);
      },
    );

    testWidgets('backing out of the studio changes nothing', (tester) async {
      final api = FakeApi([product('p2', 'Kelewele')]);
      await pump(tester, api, makePhoto: (context, product) async => null);
      await tester.tap(find.byKey(const ValueKey('product-photo-p2')));
      await tester.pumpAndSettle();
      expect(api.patches, isEmpty);
    });

    testWidgets('a refused save says so and leaves the product as it was', (
      tester,
    ) async {
      final api = FakeApi([product('p2', 'Kelewele')], photosRoute: 403);
      await pump(
        tester,
        api,
        makePhoto: (context, product) async =>
            const ProductPhoto(imageUrl: 'https://cdn.example/new.jpg'),
      );
      await tester.tap(find.byKey(const ValueKey('product-photo-p2')));
      await tester.pumpAndSettle();
      expect(
        find.text('You are not allowed to change this product\'s photo.'),
        findsOneWidget,
      );
      expect(find.text('No photo yet'), findsOneWidget);
    });

    for (final mismatch in <String, dynamic>{
      'id': 'other',
      'businessProfileId': 'other-shop',
      'imageUrls': ['https://cdn.example/old.jpg'],
    }.entries) {
      testWidgets(
        'unconfirmed ${mismatch.key} keeps the edited photo for retry',
        (tester) async {
          final api = FakeApi([product('p2', 'Kelewele')])
            ..replyOverride = {mismatch.key: mismatch.value};
          await pump(
            tester,
            api,
            makePhoto: (_, _) async =>
                const ProductPhoto(imageUrl: 'https://cdn.example/new.jpg'),
          );
          await tester.tap(find.byKey(const ValueKey('product-photo-p2')));
          await tester.pumpAndSettle();
          expect(find.text('Kelewele has its new photo.'), findsNothing);
          expect(find.text('No photo yet'), findsOneWidget);
          api.replyOverride = null;
          await tester.tap(find.text('Try again'));
          await tester.pumpAndSettle();
          expect(api.patches, hasLength(2));
          expect(find.text('Kelewele has its new photo.'), findsOneWidget);
        },
      );
    }

    testWidgets('a save that failed can be tried again without a new photo', (
      tester,
    ) async {
      final api = RecoveringApi([product('p2', 'Kelewele')]);
      var shoots = 0;
      await pump(
        tester,
        api,
        makePhoto: (context, product) async {
          shoots++;
          return const ProductPhoto(imageUrl: 'https://cdn.example/new.jpg');
        },
      );
      await tester.tap(find.byKey(const ValueKey('product-photo-p2')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('could not be saved on the product'),
        findsOneWidget,
      );

      api.status = 200;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(shoots, 1);
      expect(api.patches.last.$2!['imageUrls'], [
        'https://cdn.example/new.jpg',
      ]);
      expect(find.text('Kelewele has its new photo.'), findsOneWidget);
    });

    testWidgets(
      'a slow refresh does not put back the picture a save has just replaced',
      (tester) async {
        final api = SlowListApi([product('p2', 'Kelewele')]);
        var shoots = 0;
        await pump(
          tester,
          api,
          makePhoto: (context, product) async =>
              ProductPhoto(imageUrl: 'https://cdn.example/${++shoots}.jpg'),
        );
        final card = find.byKey(const ValueKey('product-photo-p2'));
        api.gate = Completer<void>();
        await tester.fling(card, const Offset(0, 400), 1200);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(api.lists, 2, reason: 'refreshing');

        await tester.tap(card);
        await tester.pump();
        await tester.pump();
        expect(api.patches, hasLength(1));
        api.gate!.complete();
        await tester.pumpAndSettle();
        expect(find.text('No photo yet'), findsNothing);

        // The next save still knows about the photo before it.
        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(api.patches.last.$2!['imageUrls'], [
          'https://cdn.example/2.jpg',
          'https://cdn.example/1.jpg',
        ]);
      },
    );

    testWidgets('someone without the right is told who to ask', (tester) async {
      await pump(tester, FakeApi([], listStatus: 403));
      expect(
        find.textContaining('Ask the owner for the product photos right'),
        findsOneWidget,
      );
    });

    testWidgets('an empty catalogue says so', (tester) async {
      await pump(tester, FakeApi([]));
      expect(find.textContaining('There are no products yet'), findsOneWidget);
    });
  });

  group('choosing where the photo comes from', () {
    testWidgets('camera or gallery, with advice for a clean cut-out', (
      tester,
    ) async {
      ImageSource? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => chosen = await showStudioSourceSheet(
                context,
                accent: const Color(0xFF34D399),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Take a photo'), findsOneWidget);
      expect(find.text('Choose a photo'), findsOneWidget);
      expect(find.textContaining('a different colour from it'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('studio-source-camera')));
      await tester.pumpAndSettle();
      expect(chosen, ImageSource.camera);
    });

    testWidgets('backing out of the camera opens no editor', (tester) async {
      ProductPhoto? result;
      var asked = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await openProductPhotoStudio(
                context,
                accent: const Color(0xFF34D399),
                pickPhoto: (source) async {
                  asked = true;
                  return null;
                },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('studio-source-gallery')));
      await tester.pumpAndSettle();
      expect(asked, isTrue);
      expect(result, isNull);
      expect(find.byType(PhotoStudioScreen), findsNothing);
    });
  });

  group('after the upload', () {
    late Directory dir;
    setUp(
      () async =>
          dir = await Directory.systemTemp.createTemp('studio-upload-test'),
    );
    tearDown(() => dir.delete(recursive: true));

    StudioOutput onDisk() => StudioOutput(
      picture: File('${dir.path}/a.jpg')..writeAsStringSync('a'),
      pictureWidth: 1600,
      pictureHeight: 1600,
      cutout: File('${dir.path}/a-cutout.png')..writeAsStringSync('b'),
      edit: const {},
      engineId: 'manual',
    );

    test('the files are removed from the phone, uploaded or not', () async {
      await uploadStudioOutput(onDisk(), (file) async {
        expect(file.existsSync(), isTrue);
        return 'https://cdn.example/a.jpg';
      });
      expect(dir.listSync(), isEmpty);

      await expectLater(
        uploadStudioOutput(
          onDisk(),
          (file) async => throw const SocketException('offline'),
        ),
        throwsA(isA<StudioSaveFailure>()),
      );
      expect(dir.listSync(), isEmpty);
    });

    test(
      'an answer without an address is a failed upload, not a photo',
      () async {
        for (final answer in ['null', '', 'uploads/a.jpg']) {
          await expectLater(
            uploadStudioOutput(output(), (file) async => answer),
            throwsA(isA<StudioSaveFailure>()),
            reason: '"$answer"',
          );
        }
        final photo = await uploadStudioOutput(
          output(),
          (file) async => file.path.contains('cutout')
              ? 'null'
              : 'https://cdn.example/a.jpg',
        );
        expect(photo.cutoutUrl, isNull);
      },
    );
  });

  group('photos that are not saved yet', () {
    Future<void> pump(WidgetTester tester, FakeApi api) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ProductPhotosScreen(
                      service: BusinessService(apiClient: api),
                      makePhoto: (context, product) async => ProductPhoto(
                        imageUrl: 'https://cdn.example/${product.id}.jpg',
                      ),
                    ),
                  ),
                ),
                child: const Text('open photos'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open photos'));
      await tester.pumpAndSettle();
    }

    Finder card(String id) => find.byKey(ValueKey('product-photo-$id'));

    testWidgets(
      'a second failure does not lose the first photo: both wait on their products',
      (tester) async {
        final api = RecoveringApi([
          product('p1', 'Banku'),
          product('p2', 'Kelewele'),
        ]);
        await pump(tester, api);
        await tester.tap(card('p1'));
        await tester.pumpAndSettle();
        await tester.tap(card('p2'));
        await tester.pumpAndSettle();
        expect(find.text('New photo not saved'), findsNWidgets(2));

        api.status = 200;
        // The first photo's message has been replaced by the second's.
        await tester.tap(card('p1'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('product-photo-save-waiting')),
        );
        await tester.pumpAndSettle();
        expect(api.patches.last.$1, '/business/products/p1/photos');
        expect(api.patches.last.$2!['imageUrls'], [
          'https://cdn.example/p1.jpg',
        ]);
        expect(find.text('New photo not saved'), findsOneWidget);
      },
    );

    testWidgets('leaving with a photo waiting asks first', (tester) async {
      await pump(tester, RecoveringApi([product('p1', 'Banku')]));
      await tester.tap(card('p1'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Leave before the photos are saved?'), findsOneWidget);
      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();
      expect(find.byType(ProductPhotosScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      expect(find.byType(ProductPhotosScreen), findsNothing);
    });

    testWidgets('a refresh that fails keeps the list already here', (
      tester,
    ) async {
      final api = FlakyListApi([product('p1', 'Banku')]);
      await pump(tester, api);
      api.status = 500;
      await tester.fling(card('p1'), const Offset(0, 400), 1200);
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be refreshed'), findsOneWidget);
      expect(card('p1'), findsOneWidget);
    });

    testWidgets('a card is read out once, with what a tap does', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester, FakeApi([product('p1', 'Banku')]));
      expect(find.semantics.byLabel('Banku. No photo yet.'), findsOneWidget);
      expect(find.semantics.byLabel('No photo yet'), findsNothing);
      semantics.dispose();
    });
  });
}
