// Decode sizing for AzamanNetworkImage. Setting both sides of the decode size
// warps the picture (Flutter treats it as BoxFit.fill), so only fill may.
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/widgets/azaman_network_image.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('decodeSizeFor', () {
    ({int? width, int? height}) size(BoxFit fit) =>
        AzamanNetworkImage.decodeSizeFor(
          fit: fit,
          width: 100,
          height: 60,
          dpr: 3,
        );

    test('fill is the only fit that sets both sides', () {
      expect(size(BoxFit.fill), (width: 300, height: 180));
      for (final fit in BoxFit.values.where((f) => f != BoxFit.fill)) {
        final s = size(fit);
        expect(
          s.width == null || s.height == null,
          isTrue,
          reason: '$fit must keep the photo aspect ratio',
        );
      }
    });

    test('cover decodes 1.5x the longer side, width only', () {
      expect(size(BoxFit.cover), (width: 450, height: null));
      expect(
        AzamanNetworkImage.decodeSizeFor(
          fit: BoxFit.cover,
          width: 60,
          height: 100,
          dpr: 3,
        ),
        (width: 450, height: null),
      );
    });

    test('contain and fitWidth use the box width, fitHeight the height', () {
      expect(size(BoxFit.contain), (width: 300, height: null));
      expect(size(BoxFit.fitWidth), (width: 300, height: null));
      expect(size(BoxFit.fitHeight), (width: null, height: 180));
    });
  });

  testWidgets('a cover tile hands the cache a single decode side', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: AzamanNetworkImage(
                imageUrl: 'https://example.invalid/p.jpg',
                width: 100,
                height: 100,
              ),
            ),
          ),
        ),
      ),
    );
    final img = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(img.memCacheWidth, isNotNull);
    expect(img.memCacheHeight, isNull);
  });
}
