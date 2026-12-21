// From the studio to the product: uploading what the editor made, saving it
// on the product, and the staff screen for the photo job.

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
  final int listStatus;
  final List<(String, Map<String, dynamic>?)> patches = [];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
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
        'product': {...existing, ...?body},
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

void main() {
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
}
