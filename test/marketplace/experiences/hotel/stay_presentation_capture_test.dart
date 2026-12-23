// =============================================================================
// STAY DESIGNS — phone-size screenshots of the three storefronts a property can
// publish, and of a stay opened from one of them.
//
// Not a golden comparison: these render the real page with a sample property so
// a pull request can show what it looks like. They only run when AZ_CAPTURE is
// set:
//
//   $env:AZ_CAPTURE=1; flutter test test/marketplace/experiences/hotel/stay_presentation_capture_test.dart
//
// and write PNGs to .screenshots/templates/. The pictures are the app's
// own illustrations, and the page says so.
// =============================================================================

import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/hotel/stay_hotel_page.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/hotel_models.dart';
import 'package:azaman/providers/hotel_marketplace_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/hotel_marketplace_service.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';

import '../../../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

HotelRoom _room(
  String number,
  String type,
  int? floor,
  String? ghs, {
  int sleeps = 2,
  String bed = 'King bed',
  String kind = 'suite',
  int seed = 1,
  String status = 'AVAILABLE',
}) => HotelRoom(
  id: 'room-$number-$seed',
  businessProfileId: 'bp-h',
  roomNumber: number,
  roomType: type,
  floor: floor,
  capacity: sleeps,
  bedConfig: bed,
  status: status,
  basePriceUsdc: 0,
  priceGhs: ghs,
  amenities: const ['Wi-Fi', 'Air conditioning', 'Breakfast'],
  imageUrls: ['art:room:$kind:$seed'],
);

final _tower = [
  _room('101', 'STANDARD', 1, '450.00', kind: 'single', seed: 1),
  _room('102', 'STANDARD', 1, '450.00', kind: 'single', seed: 2),
  _room('103', 'TWIN', 1, null, kind: 'twin', seed: 3, status: 'MAINTENANCE'),
  _room('201', 'DELUXE_KING', 2, '900.00', kind: 'double', seed: 4),
  _room('202', 'DELUXE_KING', 2, '900.00', kind: 'double', seed: 5),
  _room('301', 'FAMILY_SUITE', 3, '1450.50', sleeps: 4, seed: 6),
];

final _stays = [
  _room('Pool villa', 'VILLA', null, '980.00', sleeps: 4, seed: 7),
  _room('Courtyard suite', 'SUITE', null, '650.00', seed: 8),
  _room('Garden flat', 'FLAT', null, '480.00', kind: 'double', seed: 9),
  _room('Hill house', 'HOUSE', null, '850.00', sleeps: 4, seed: 10),
];

class _Hotel extends HotelMarketplaceService {
  _Hotel(this.rooms);
  final List<HotelRoom> rooms;

  @override
  Future<HotelBusinessDetail> fetchHotel(String bizId) async =>
      HotelBusinessDetail(business: _business, rooms: rooms);
}

final _business = BusinessProfile.fromJson({
  'id': 'bp-h',
  'bizId': 'BIZ-H',
  'businessName': 'Palm House',
  'category': 'HOSPITALITY',
});

Future<void> _fonts() async {
  await loadGoldenFonts();
  final serif = File('C:/Windows/Fonts/georgia.ttf');
  final font = await (serif.existsSync() ? serif : File(kGoldenFontPath))
      .readAsBytes();
  await (FontLoader(
    'Georgia',
  )..addFont(Future.value(ByteData.sublistView(font)))).load();
  for (final (family, path) in const [
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsSolid',
      'test/goldens/fonts/hugeicons-solid.ttf',
    ),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
}

/// The styled captures: one set of details for each design.
const _styles = {
  'tower': ('aligned', 'clean', 'numbered', 'original'),
  'villas': ('below', 'editorial', 'category', 'soft'),
  'retreat': ('below', 'editorial', 'plain', 'soft'),
};

Future<void> _shot(
  WidgetTester tester, {
  required String shot,
  required bool dark,
  bool styled = false,
}) async {
  SharedPreferences.setMockInitialValues({
    'azaman_theme': dark ? 1 : 0,
    'azaman_visual_tier_override': 'still',
  });
  tester.view
    ..physicalSize = const Size(390, 844) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.runAsync(_fonts);
  final theme = ThemeProvider();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  final template = shot == 'place' ? 'villas' : shot;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => theme),
        hotelMarketplaceServiceProvider.overrideWithValue(
          _Hotel(template == 'tower' ? _tower : _stays),
        ),
        storefrontExperienceProvider('bp-h').overrideWith(
          (ref) async => {
            if (_styles[template] case final s? when styled)
              'styling': {
                'version': 1,
                'price': s.$1,
                'heading': s.$2,
                'label': s.$3,
                'photo': s.$4,
              },
            'presentation': {
              'version': 1,
              'template': template,
              'palette': switch (template) {
                'tower' => 'forest',
                'villas' => 'clay',
                _ => 'ocean',
              },
              'heading': '',
              'selection': <String>[],
              'media': template == 'retreat' ? 'portrait' : 'square',
              'density': 'airy',
              'showDescription': true,
            },
          },
        ),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            fontFamily: kGoldenFontFamily,
            useMaterial3: true,
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
          home: StayHotelPage(
            business: _business,
            photos: const [],
            locations: const [],
            isBookmarked: false,
            onBack: () {},
            onShare: () {},
            onToggleBookmark: () {},
            onBook: () {},
            onBookRoomType: (_) {},
            onOpenReviews: () {},
            onLaunch: (_) {},
            loadReviews: () async => const [],
          ),
        ),
      ),
    ),
  );
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  await settle();
  if (shot == 'place') {
    await tester.tap(
      find.byKey(ValueKey('stay-design-room-${_stays.first.id}')),
    );
    await settle();
  }
  // Pumping simulated frames cannot finish the engine's asset decoding.
  // Resolve each visible illustration before recording the room tiles.
  for (final element in find.byType(Image).evaluate().toList()) {
    final provider = (element.widget as Image).image;
    if (provider is AssetImage) {
      await tester.runAsync(() => precacheImage(provider, element));
    }
  }
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('capture-root')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File(
      '.screenshots/templates/'
      '$shot${styled ? '_styled' : ''}_${dark ? 'dark' : 'light'}.png',
    );
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final shot in ['tower', 'villas', 'retreat', 'place']) {
    for (final dark in [false, true]) {
      testWidgets(
        'Stay design, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _shot(tester, shot: shot, dark: dark),
        skip: !_capture,
      );
      if (_styles.containsKey(shot)) {
        testWidgets(
          'Stay design, $shot styled, ${dark ? 'dark' : 'light'}',
          (tester) => _shot(tester, shot: shot, dark: dark, styled: true),
          skip: !_capture,
        );
      }
    }
  }
}
