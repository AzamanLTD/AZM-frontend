import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/server_social_proof_provider.dart';
import 'package:azaman/screens/marketplace/storefront_frame.dart';
import 'package:azaman/services/server_social_proof_service.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/profile_joystick.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fixed_tier_support.dart';

final _mark = find.byKey(const ValueKey('business-header-mark'));
final _pill = find.byKey(const Key('store-return-to-top'));
final _seam = find.byKey(const Key('storefront-water'));

Future<ScrollController> _open(
  WidgetTester tester, {
  AzTier tier = AzTier.full,
  bool left = false,
  String? logoUrl,
  bool template = false,
  bool reduced = false,
  bool slivers = false,
  Size size = const Size(390, 844),
  double scale = 1,
  GlobalKey? landing,
  ValueNotifier<bool>? hide,
  List<String>? actions,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final business = BusinessProfile.fromJson({
    'id': 'palm',
    'bizId': 'BIZ-PALM',
    'businessName': 'Palm',
    'logoUrl': logoUrl,
    'category': 'FOOD_BEVERAGE',
    'address': 'Osu',
    'isVerified': true,
  });
  const body = SizedBox(
    height: 1700,
    child: Align(alignment: Alignment.topLeft, child: Text('Menu')),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fixedTier(tier),
        serverSocialProofProvider.overrideWith(
          (ref, id) async => ServerSocialProof(
            businessProfileId: id,
            friendsFollowingCount: 0,
            friendsOfFriendsFollowingCount: 0,
          ),
        ),
      ],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            padding: const EdgeInsets.only(top: 24),
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduced,
          ),
          child: StorefrontFrame(
            business: business,
            landingKey: landing,
            hideMark: hide,
            logoLeft: left,
            showTray: false,
            bannerUrl: null,
            namesStore: template,
            compactCover: template,
            headerBackground: template ? const Color(0xff143529) : null,
            onBack: () => actions?.add('back'),
            onShare: () => actions?.add('share'),
            onToggleFollow: () => actions?.add('follow'),
            bodyBuilder: (_, _) => body,
            sliverBodyBuilder: slivers
                ? (_, _) => const [SliverToBoxAdapter(child: body)]
                : null,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tester
      .widget<CustomScrollView>(find.byKey(const Key('storefront-scroll')))
      .controller!;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pull(WidgetTester tester, double pixels) async {
    final finger = await tester.startGesture(const Offset(160, 615));
    await finger.moveBy(Offset(0, -pixels.sign * 22));
    await tester.pump(const Duration(milliseconds: 80));
    await finger.moveBy(Offset(0, -pixels));
    await tester.pump(const Duration(milliseconds: 200));
    await finger.up();
    await tester.pumpAndSettle();
  }

  for (final slivers in [false, true]) {
    testWidgets('the action stop is reversible, slivers: $slivers', (
      tester,
    ) async {
      final scroll = await _open(tester, slivers: slivers);
      final actions = find.byKey(const Key('storefront-actions'));
      final compact = find.byKey(const Key('storefront-compact-bar'));
      final water = find.byKey(const Key('storefront-sheet-water'));
      StoreWaterline edge() =>
          tester.widget<CustomPaint>(water).painter! as StoreWaterline;
      expect(edge().travel, 0);
      await pull(tester, 80);
      final middle = scroll.offset;
      expect(middle, greaterThan(100));
      expect(
        tester.getTopLeft(actions).dy,
        closeTo(tester.getBottomLeft(compact).dy, .01),
      );
      expect(edge().travel, inExclusiveRange(0, 1));
      expect(edge().swell, greaterThan(0));
      await pull(tester, 52);
      expect(scroll.offset, closeTo(middle + 82, .01));
      expect(edge().travel, closeTo(1, .01));
      await pull(tester, -52);
      expect(scroll.offset, closeTo(middle, .01));
      await pull(tester, -80);
      expect(scroll.offset, closeTo(0, .01));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a vertical jumping to a section keeps its exact offset', (
    tester,
  ) async {
    final scroll = await _open(tester, slivers: true);
    scroll.jumpTo(72);
    await tester.pumpAndSettle();
    expect(scroll.offset, 72);
    await pull(tester, 420);
    expect(scroll.offset, greaterThan(400));
  });

  testWidgets('reduced motion leaves the list where the drag ends', (
    tester,
  ) async {
    final scroll = await _open(tester, slivers: true, reduced: true);
    await pull(tester, 80);
    expect(scroll.offset, inExclusiveRange(50, 110));
    final water = find.byKey(const Key('storefront-sheet-water'));
    final edge = tester.widget<CustomPaint>(water).painter! as StoreWaterline;
    expect(edge.travel, 0);
    expect(edge.swell, 0);
  });

  testWidgets('scrolling both ways keeps one merchant image decode size', (
    tester,
  ) async {
    final scroll = await _open(tester, logoUrl: 'art:eat:3');
    final image = find.descendant(
      of: _mark,
      matching: find.byType(AzamanNetworkImage),
    );
    final before = tester.element(image);
    final widths = <double>{};
    for (final offset in [0.0, 40.0, 108.0, 158.0, 190.0, 600.0, 120.0, 0.0]) {
      scroll.jumpTo(offset);
      await tester.pump();
      final logo = tester.widget<AzamanNetworkImage>(image);
      expect(logo.requestWidth, 117);
      expect(tester.element(image), same(before));
      widths.add(logo.width!);
    }
    expect(widths, containsAll([78.0, 36.0]));
    expect(widths.length, greaterThan(2));
  });

  testWidgets(
    'one business mark remains measurable while the entrance owns its paint',
    (tester) async {
      final landing = GlobalKey();
      final hide = ValueNotifier(true);
      addTearDown(hide.dispose);
      final scroll = await _open(tester, landing: landing, hide: hide);
      final before = tester.getRect(find.byKey(landing));
      expect(_mark, findsOneWidget);
      expect(before, tester.getRect(_mark));
      expect(before.size, const Size.square(78));
      expect(before.center.dx, 195);
      expect(
        tester.getBottomLeft(_mark).dy,
        lessThan(tester.getTopLeft(_seam).dy),
      );
      final face = find.descendant(of: _mark, matching: find.byType(Opacity));
      expect(tester.widget<Opacity>(face.first).opacity, 0);
      hide.value = false;
      await tester.pump();
      expect(tester.widget<Opacity>(face.first).opacity, 1);
      expect(tester.getRect(_mark), before);
      expect(find.text('Palm'), findsOneWidget);
      expect(find.byType(ProfileJoystick), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is ClipPath && w.clipper is StoreCoverClipper,
        ),
        findsNothing,
      );
      scroll.jumpTo(108);
      await tester.pump();
      final halfway = tester.getRect(_mark);
      expect(halfway.width, inExclusiveRange(36, 78));
      expect(halfway.center.dy, lessThan(before.center.dy));
      final seam = tester.widget<CustomPaint>(_seam).painter! as StoreWaterline;
      expect(seam.swell, greaterThan(0));
      final viewport = find.byKey(const Key('storefront-cover-viewport'));
      expect(tester.widget<ClipRect>(viewport).clipBehavior, isNot(Clip.none));
      expect(
        tester.getBottomLeft(viewport).dy,
        closeTo(tester.getBottomLeft(_seam).dy, .01),
      );
      scroll.jumpTo(600);
      await tester.pumpAndSettle();
      expect(_mark, findsOneWidget);
      expect(tester.getRect(find.byKey(landing)), tester.getRect(_mark));
      expect(tester.getSize(_mark), const Size.square(36));
      expect(
        tester.getCenter(_mark).dx,
        closeTo(tester.getTopLeft(_pill).dx + 25, .1),
      );
      expect(
        tester.getCenter(_mark).dy,
        closeTo(tester.getCenter(_pill).dy, .1),
      );
      expect(
        tester.getSize(find.byType(ProfileJoystick)).height,
        greaterThanOrEqualTo(48),
      );
      expect(find.text('Palm'), findsOneWidget);
      expect(find.byType(StorePortrait), findsNothing);
      await tester.tap(_pill);
      await tester.pumpAndSettle();
      expect(scroll.offset, 0);
      expect(tester.getRect(_mark), before);
    },
  );

  testWidgets('left-aligned sliver header keeps its real actions and pill', (
    tester,
  ) async {
    final actions = <String>[];
    final scroll = await _open(
      tester,
      left: true,
      slivers: true,
      actions: actions,
    );
    expect(tester.getTopLeft(_mark).dx, 25);
    final edge = find.byKey(const Key('storefront-sheet-water'));
    final sheet = tester.widget<DecoratedSliver>(
      find.byKey(const Key('storefront-lower-area')),
    );
    final painter = tester.widget<CustomPaint>(edge).painter! as StoreWaterline;
    expect(painter.front, (sheet.decoration as BoxDecoration).color);
    expect(
      tester.getBottomLeft(edge).dy,
      closeTo(
        tester.getBottomLeft(find.byKey(const Key('storefront-header'))).dy,
        .1,
      ),
    );
    for (final action in ['back', 'follow', 'share']) {
      final target = find.byKey(Key('storefront-$action'));
      expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
      await tester.tap(target);
    }
    expect(actions, ['back', 'follow', 'share']);
    scroll.jumpTo(500);
    await tester.pumpAndSettle();
    final bar = tester.widget<Container>(
      find.byKey(const Key('storefront-compact-bar')),
    );
    final menu = tester.widget<DecoratedSliver>(
      find.byKey(const Key('storefront-lower-area')),
    );
    expect(bar.color, (menu.decoration as BoxDecoration).color);
    expect((menu.decoration as BoxDecoration).borderRadius, BorderRadius.zero);
    expect(tester.getRect(_pill).contains(tester.getCenter(_mark)), isTrue);
    await tester.tap(_pill);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(_mark).dx, 25);
  });

  for (final (tier, reduced) in [
    (AzTier.lite, false),
    (AzTier.still, false),
    (AzTier.full, true),
  ]) {
    testWidgets('the header respects $tier and reduced motion $reduced', (
      tester,
    ) async {
      final scroll = await _open(
        tester,
        tier: tier,
        reduced: reduced,
        scale: 2,
        size: const Size(320, 640),
      );
      final start = tester.getRect(_mark);
      scroll.jumpTo(90);
      await tester.pump();
      final seam = tester.widget<CustomPaint>(_seam).painter! as StoreWaterline;
      expect(seam.swell, 0);
      if (tier == AzTier.still || reduced) expect(tester.getRect(_mark), start);
      scroll.jumpTo(600);
      await tester.pumpAndSettle();
      expect(tester.getRect(_pill).contains(tester.getCenter(_mark)), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the published masthead keeps its own name and cover', (
    tester,
  ) async {
    final scroll = await _open(tester, template: true);
    expect(find.text('Palm'), findsNothing);
    expect(_mark, findsOneWidget);
    expect(tester.getTopLeft(find.text('Menu')).dy, lessThan(160));
    scroll.jumpTo(600);
    await tester.pumpAndSettle();
    expect(find.text('Palm'), findsOneWidget);
    expect(tester.getRect(_pill).contains(tester.getCenter(_mark)), isTrue);
  });
}
