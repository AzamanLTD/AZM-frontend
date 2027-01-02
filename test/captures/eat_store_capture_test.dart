// =============================================================================
// EAT STORE — phone-size screenshots of a restaurant's store page.
//
// Not a golden comparison: these render the REAL store page with a realistic
// restaurant (sections with serving times, a sold-out dish, dietary tags,
// prep times, cedi prices, an open table bill) so a pull request can show
// what the page looks like. They only run when AZ_CAPTURE is set:
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/eat_store_capture_test.dart --update-goldens
//
// and write PNGs to docs/screenshots/eat/.
// =============================================================================

import '../support/enter_store.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'dart:convert';
import 'dart:io';
import 'catalogue_connection.dart';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:azaman/storefront/widgets/eat_presentation.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_serving_state.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/screens/marketplace/business_profile_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';

import '../goldens/golden_harness.dart';

final bool _capture = Platform.environment.containsKey('AZ_CAPTURE');

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> _dish(
  String id,
  String name,
  String ghs, {
  String? description,
  List<String> tags = const [],
  int? prep,
  bool soldOut = false,
  int orders = 4,
}) => {
  'id': id,
  'businessProfileId': 'biz-1',
  'name': name,
  'slug': id,
  'description': description,
  'priceUsdc': null,
  'priceGhs': ghs,
  'totalRevenue': 0,
  'imageUrls': const [],
  'isActive': true,
  'soldOut': soldOut,
  'totalOrders': orders,
  'tags': tags,
  'preparationMins': prep,
};

Map<String, dynamic> _section(
  String id,
  String name,
  int order,
  List<Map<String, dynamic>> products, {
  String? from,
  String? to,
  String? description,
}) => {
  'id': id,
  'businessProfileId': 'biz-1',
  'name': name,
  'description': description,
  'displayOrder': order,
  'availableFrom': from,
  'availableTo': to,
  'isActive': true,
  'products': products,
};

final _sections = [
  _section('s-breakfast', 'Breakfast', 1, from: '07:00', to: '11:00', [
    _dish('d1', 'Hausa koko & koose', '25.00', tags: ['Vegetarian'], prep: 10),
    _dish('d2', 'Tom brown with bread', '22.00', prep: 8),
  ]),
  _section(
    's-lunch',
    'Lunch',
    2,
    from: '11:00',
    to: '16:00',
    description: 'Cooked fresh from 11',
    [
      _dish(
        'd3',
        'Waakye special',
        '65.00',
        description: 'Gari, shito, wele, boiled egg, spaghetti',
        tags: ['Spicy'],
        prep: 15,
        orders: 280,
      ),
      _dish(
        'd4',
        'Jollof with grilled chicken',
        '85.00',
        tags: ['Spicy', 'Chef\'s pick'],
        prep: 20,
        orders: 340,
      ),
      _dish(
        'd5',
        'Fufu & light soup with goat',
        '95.00',
        prep: 25,
        soldOut: true,
      ),
      _dish('d6', 'Banku & tilapia', '110.00', prep: 30, orders: 190),
    ],
  ),
  _section('s-grills', 'Grills', 3, from: '17:00', to: '22:30', [
    _dish('d7', 'Chichinga (beef suya)', '40.00', tags: ['Spicy'], prep: 15),
    _dish('d8', 'Grilled tilapia & banku', '120.00', prep: 30),
  ]),
  _section('s-drinks', 'Drinks', 4, [
    _dish('d9', 'Sobolo', '15.00', tags: ['Chilled']),
    _dish('d10', 'Asaana', '15.00', tags: ['Chilled']),
  ]),
];

class _Client extends ApiClient {
  _Client({this.withTab = false, this.legacyRail = false});

  final bool withTab;
  final bool legacyRail;
  int menuStatus = 200;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (legacyRail && endpoint == '/business/BIZ-EAT01/experience') {
      return _json(200, {
        'success': true,
        'bizId': 'BIZ-EAT01',
        'options': {'pausedByOwner': true},
      });
    }
    if (endpoint == '/business/BIZ-EAT01/menu') {
      if (menuStatus != 200) return _json(menuStatus, {'success': false});
      return _json(200, {
        'success': true,
        'sections': _sections,
        'uncategorised': const [],
      });
    }
    if (endpoint == '/storefront/biz-1/products') {
      return _json(200, {
        'success': true,
        'data': {
          'products': [for (final s in _sections) ...(s['products'] as List)],
        },
      });
    }
    if (endpoint.startsWith('/dine-in/my-tabs')) {
      return _json(200, {
        'success': true,
        'tabs': [
          if (withTab)
            {
              'id': 'tab-1',
              'status': 'OPEN',
              'openedAt': '2026-12-08T12:05:00Z',
              'currency': 'GHS',
              'subtotalGhs': '150.00',
              'taxTotalGhs': '0.00',
              'tipGhs': '0.00',
              'grandTotalGhs': '150.00',
              'businessProfile': {
                'id': 'biz-1',
                'bizId': 'BIZ-EAT01',
                'businessName': 'Auntie Muni\'s Kitchen',
              },
              'table': {'id': 't-4', 'label': '4'},
              'items': const [],
            },
        ],
      });
    }
    if (endpoint.startsWith('/follows/check/')) {
      return _json(200, {'success': true, 'isFollowing': false});
    }
    if (endpoint.startsWith('/showcases/')) {
      return _json(200, {'success': true, 'items': const []});
    }
    return _json(404, {'success': false});
  }
}

class _Service extends BusinessService {
  _Service(ApiClient client) : super(apiClient: client);

  @override
  Future<BusinessProfile?> getBusinessByBizId(String bizId) async =>
      BusinessProfile.fromJson({
        'id': 'biz-1',
        'bizId': 'BIZ-EAT01',
        'businessName': 'Auntie Muni\'s Kitchen',
        'category': 'FOOD_BEVERAGE',
        'isVerified': true,
        'isSuspended': false,
        'kybStatus': 'VERIFIED',
        'averageRating': 4.7,
        'reviewCount': 212,
      });

  @override
  Future<List<BusinessLocation>> getPublicLocations(String bizId) async => [
    BusinessLocation.fromJson({
      'id': 'loc-1',
      'businessProfileId': 'biz-1',
      'label': 'Osu',
      'address': 'Oxford Street, Osu',
      'city': 'Accra',
      'latitude': 5.556,
      'longitude': -0.182,
      'isPrimary': true,
      'operatingHours': {
        for (final d in ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'])
          d: '07:00-22:30',
      },
    }),
  ];

  @override
  Future<InvoicePage> getMyInvoices({
    String? status,
    int limit = 20,
    String? cursor,
  }) async => (invoices: <BusinessInvoice>[], hasMore: false, nextCursor: null);
}

Future<void> _capturePage(
  WidgetTester tester, {
  required bool dark,
  required String shot,
  bool interrupt = false,
}) async {
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  // A Monday at 12:40 in Accra: lunch is being served.
  eatStoreClock = () => DateTime(2026, 12, 7, 12, 40);
  addTearDown(() => eatStoreClock = DateTime.now);
  tester.view
    ..physicalSize = const Size(390, 844) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.runAsync(() async {
    await loadGoldenFonts();
    for (final (family, path) in const [
      ('DMSerifDisplay', 'assets/fonts/DMSerifDisplay-Regular.ttf'),
      ('serif', kGoldenFontPath),
      ('Georgia', kGoldenFontPath),
      ('Inter', kGoldenFontPath),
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
  });
  // Preserve the original section rail coverage on the fallback storefront.
  final client = _Client(
    withTab: shot == 'table',
    legacyRail: const {
      'category-jump',
      'section',
      'scrolled',
      'table',
    }.contains(shot),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (templates.contains(shot))
          storefrontExperienceProvider('biz-1').overrideWith(
            (_) async => {
              'presentation': {
                'version': 1,
                'template': shot,
                'heading': 'The weekly edit',
                'palette': 'forest',
                'density': 'airy',
                'media': 'square',
                'selection': [],
                'showDescription': true,
              },
            },
          ),
        apiClientProvider.overrideWithValue(client),
        storefrontServiceProvider.overrideWithValue(
          StorefrontService(apiClient: client),
        ),
      ],
      child: RepaintBoundary(
        key: const Key('capture-root'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: templates.contains(shot) && dark
                ? Brightness.dark
                : Brightness.light,
            fontFamily: kGoldenFontFamily,
            useMaterial3: true,
          ),
          home: BusinessProfileScreen(
            bizId: 'BIZ-EAT01',
            service: _Service(client),
          ),
        ),
      ),
    ),
  );
  Future<void> settle() async {
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  await settle();
  await enterStoreIfOffered(tester);
  if (interrupt) {
    await checkCatalogueConnection(
      tester,
      'connection',
      find.byType(EatPresentation),
      (status) => client.menuStatus = status,
    );
  }
  if (shot == 'browse-sections') {
    expect(find.text('The full menu'), findsOneWidget);
    for (final pair in [
      ('s-drinks', 'Asaana'),
      ('s-breakfast', 'Tom brown with bread'),
    ]) {
      final chip = find.byKey(ValueKey('browse-section-${pair.$1}'));
      await tester.ensureVisible(chip);
      await settle();
      await tester.tap(chip);
      await settle();
      expect(find.text(pair.$2).hitTestable(), findsOneWidget);
    }
    return;
  }
  if (shot == 'category-jump') {
    final rail = find.byKey(const Key('eat-section-rail'));
    final controller = tester
        .widget<EatSectionRail>(find.byType(EatSectionRail))
        .controller;
    Future<void> choose(String id) async {
      final chip = find.byKey(Key('eat-rail-$id'));
      final horizontal = Scrollable.of(
        tester.element(chip),
        axis: Axis.horizontal,
      );
      await horizontal.position.ensureVisible(
        tester.renderObject(chip),
        alignment: .5,
      );
      await settle();
      await tester.tap(chip);
      await settle();
    }

    await choose('s-lunch');
    final heading = find.byKey(controller.keyFor('s-lunch'));
    expect(
      tester.getTopLeft(heading).dy,
      closeTo(tester.getBottomLeft(rail).dy, 1),
    );
    expect(controller.activeSectionId, 's-lunch');
    await choose('s-drinks');
    expect(controller.activeSectionId, 's-drinks');
    expect(
      find.byKey(const Key('eat-section-s-drinks')).hitTestable(),
      findsOneWidget,
    );
    await choose('s-breakfast');
    expect(controller.activeSectionId, 's-breakfast');
    return;
  }
  if (shot == 'scrolled') {
    await tester.drag(
      find.byKey(const Key('storefront-scroll')),
      const Offset(0, -420),
    );
    await settle();
  }
  if (shot == 'section') {
    final header = find.byKey(const Key('eat-section-s-lunch'));
    // Offstage sections are reached through the same rail as the customer.
    await tester.drag(
      find.byKey(const Key('eat-rail-s-breakfast')),
      const Offset(-185, 0),
    );
    await settle();
    await tester.tap(find.byKey(const Key('eat-rail-s-lunch')));
    await settle();
    expect(header.hitTestable(), findsOneWidget);
    await tester.tap(header);
    await settle();
  }
  if (templates.contains(shot)) {
    expect(find.byType(EatPresentation), findsOneWidget);
    final initials = find.text('AM').first;
    final badge = tester.widget<ColoredBox>(
      find.ancestor(of: initials, matching: find.byType(ColoredBox)).first,
    );
    final ink = tester.widget<Text>(initials).style!.color!;
    final a = badge.color.computeLuminance() + 0.05;
    final b = ink.computeLuminance() + 0.05;
    expect(badge.color.a, 1.0);
    expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
    expect(
      Theme.of(tester.element(find.byType(EatPresentation))).brightness,
      dark ? Brightness.dark : Brightness.light,
    );
    expect(
      find
              .textContaining('weekly edit', findRichText: true)
              .evaluate()
              .isNotEmpty ||
          find
              .textContaining('WEEKLY EDIT', findRichText: true)
              .evaluate()
              .isNotEmpty,
      isTrue,
    );
    if (const bool.fromEnvironment('STORE_CAPTURE')) {
      final b = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('capture-root')),
      );
      await tester.runAsync(() async {
        final img = await b.toImage();
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        final file = File(
          '.screenshots/templates/page-$shot${dark ? '-dark' : ''}.png',
        );
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
        img.dispose();
      });
    }
    return;
  }
  await expectLater(
    find.byKey(const Key('capture-root')),
    matchesGoldenFile(
      '../../docs/screenshots/eat/${shot}_${dark ? 'dark' : 'light'}.png',
    ),
  );
}

const templates = [
  'dishbook',
  'counter',
  'tasting',
  'market',
  'combos',
  'cafe',
];
void main() {
  testWidgets(
    'the new full menu also reaches the last and first categories',
    (tester) => _capturePage(tester, dark: false, shot: 'browse-sections'),
  );
  testWidgets(
    'category jumps clear both pinned bars and keep the final short section selected',
    (tester) => _capturePage(tester, dark: false, shot: 'category-jump'),
  );

  testWidgets(
    'customer menu warns on failed resume and recovers on retry',
    (tester) =>
        _capturePage(tester, dark: false, shot: 'counter', interrupt: true),
  );
  for (final design in templates) {
    testWidgets(
      'customer profile loads $design',
      (tester) => _capturePage(tester, dark: false, shot: design),
    );
    testWidgets(
      'customer profile loads $design in dark mode',
      (tester) => _capturePage(tester, dark: true, shot: design),
    );
  }
  for (final shot in ['top', 'scrolled', 'section', 'table']) {
    for (final dark in [false, true]) {
      testWidgets(
        'Eat store page, $shot, ${dark ? 'dark' : 'light'}',
        (tester) => _capturePage(tester, dark: dark, shot: shot),
        skip: !_capture,
      );
    }
  }
}
