import 'package:azaman/storefront/widgets/business_welcome.dart';
import 'package:azaman/storefront/widgets/store_entry.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fixed_tier_support.dart';

Future<List<String>> _show(
  WidgetTester tester, {
  AzTier tier = AzTier.full,
  bool reduced = false,
  bool preparing = false,
  bool routed = false,
  Size size = const Size(390, 844),
  double scale = 1,
  String template = 'signature',
  String motion = 'settle',
  String name = 'Palm',
  String? location = 'Osu',
  String? logoUrl,
  Color brand = const Color(0xff883221),
}) async {
  final actions = <String>[];
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [fixedTier(tier)],
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            disableAnimations: reduced,
            textScaler: TextScaler.linear(scale),
          ),
          child: Builder(
            builder: (context) {
              final welcome = BusinessWelcome(
                preparing: preparing,
                name: name,
                location: location,
                logoUrl: logoUrl,
                brand: brand,
                template: template,
                motion: motion,
                question: 'Your visit?',
                choices: [
                  WelcomeChoice(
                    label: 'Pick up',
                    detail: 'Order ahead',
                    icon: const Icon(HugeIconsStroke.arrowLeft01),
                    onTap: () => actions.add('collect'),
                  ),
                  const WelcomeChoice(
                    label: 'Dine in',
                    detail: 'Closed today',
                    icon: Icon(HugeIconsStroke.arrowLeft01),
                  ),
                ],
                browseLabel: 'View menu',
                onBrowse: () => actions.add('browse'),
                onBack: () => actions.add('back'),
              );
              return routed ? StoreEntrySurface(child: welcome) : welcome;
            },
          ),
        ),
      ),
    ),
  );
  return actions;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('slow services show progress without an idle animation', (
    tester,
  ) async {
    await _show(tester, preparing: true, reduced: true, routed: true);
    final status = find.text('Checking available services…');
    expect(status, findsNothing);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(milliseconds: 750));
    expect(status, findsOneWidget);
    expect(find.text('Pick up'), findsNothing);
    await _show(tester, reduced: true, routed: true);
    expect(status, findsNothing);
    expect(find.text('Pick up'), findsOneWidget);
  });

  for (final template in ['signature', 'curtain']) {
    testWidgets('routed $template shows the merchant without a second rise', (
      tester,
    ) async {
      await _show(tester, routed: true, template: template);
      await tester.pump(const Duration(milliseconds: 100));
      final identity = find.byKey(const ValueKey('welcome-identity'));
      expect(tester.widget<Opacity>(identity).opacity, inExclusiveRange(0, 1));
      expect(find.byKey(const Key('welcome-fill')), findsNothing);
      final edge = find.byKey(const ValueKey('welcome-mark-edge'));
      if (template == 'curtain') {
        final path = tester
            .widget<ClipPath>(edge)
            .clipper!
            .getClip(const Size.square(106));
        expect(path.contains(const Offset(53, 105)), isTrue);
        expect(path.contains(const Offset(53, 1)), isFalse);
      } else {
        expect(edge, findsNothing);
      }
      await tester.pump(ToneTideHost.duration);
      expect(tester.widget<Opacity>(identity).opacity, 1);
      expect(edge, findsNothing);
      expect(tester.binding.transientCallbackCount, 0);
    });
  }

  testWidgets('routed curtain respects reduced motion on arrival', (
    tester,
  ) async {
    await _show(tester, routed: true, template: 'curtain', reduced: true);
    expect(find.byKey(const ValueKey('welcome-mark-edge')), findsNothing);
    expect(
      tester
          .widget<Opacity>(find.byKey(const ValueKey('welcome-identity')))
          .opacity,
      1,
    );
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('store resolution and welcome share a chevron and back target', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: OpeningStore()));
    final back = find.byTooltip('Back');
    final chevron = find.descendant(
      of: back,
      matching: find.byIcon(HugeIconsStroke.arrowLeft01),
    );
    expect(chevron, findsOneWidget);
    final target = tester.getRect(back);
    expect(target.size, const Size.square(48));
    await _show(tester);
    expect(chevron, findsOneWidget);
    expect(tester.getRect(back), target);
    await tester.pumpAndSettle();
  });

  testWidgets(
    'late choices fade in without replacing the identity or retaining unavailable actions',
    (tester) async {
      await _show(tester, preparing: true);
      await tester.pumpAndSettle();
      final logo = tester.element(find.text('Palm'));
      expect(find.text('Pick up'), findsNothing);
      await _show(tester);
      final fade = find
          .descendant(
            of: find.byKey(const ValueKey('welcome-services')),
            matching: find.byType(FadeTransition),
          )
          .first;
      await tester.pump(const Duration(milliseconds: 70));
      expect(
        tester.widget<FadeTransition>(fade).opacity.value,
        inExclusiveRange(0, 1),
      );
      expect(tester.element(find.text('Palm')), same(logo));
      await tester.pumpAndSettle();
      expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
      await _show(tester, preparing: true);
      expect(find.text('Pick up'), findsNothing);
      await tester.pumpAndSettle();
    },
  );

  testWidgets('services, browse and back respond during the entrance', (
    tester,
  ) async {
    final actions = await _show(tester, template: 'curtain', motion: 'reveal');
    expect(find.text('OSU'), findsOneWidget);
    expect(find.byIcon(HugeIconsStroke.arrowRight01), findsOneWidget);
    expect(find.bySemanticsLabel('Pick up. Order ahead'), findsOneWidget);
    expect(find.bySemanticsLabel('Dine in. Closed today'), findsOneWidget);
    await tester.tap(find.text('Pick up'));
    await tester.tap(find.text('Dine in'));
    await tester.tap(find.text('View menu'));
    await tester.tap(find.byTooltip('Back'));
    expect(actions, ['collect', 'browse', 'back']);
    await tester.pumpAndSettle();
    expect(actions, ['collect', 'browse', 'back']);
  });

  testWidgets(
    'a missing logo shows initials and an absent location is omitted',
    (tester) async {
      await _show(
        tester,
        name: 'Palm & Pepper',
        location: ' ',
        logoUrl: ' ',
        tier: AzTier.still,
      );
      expect(find.text('PP'), findsOneWidget);
      expect(find.text('Palm & Pepper'), findsOneWidget);
      expect(find.byType(AzamanNetworkImage), findsNothing);
      expect(find.text(' '), findsNothing);
    },
  );

  testWidgets(
    'the image loader uses the supplied mark with initials on failure',
    (tester) async {
      await _show(
        tester,
        name: 'Palm House',
        logoUrl: 'art:eat:3',
        tier: AzTier.still,
      );
      final mark = find.byType(AzamanNetworkImage);
      final image = tester.widget<AzamanNetworkImage>(mark);
      expect(image.imageUrl, 'art:eat:3');
      expect(image.fit, BoxFit.contain);
      final fallback = image.errorWidget!(
        tester.element(mark),
        'art:eat:3',
        Exception(),
      );
      await tester.pumpWidget(MaterialApp(home: Material(child: fallback)));
      expect(find.text('PH'), findsOneWidget);
    },
  );

  testWidgets('disabled choices keep readable contrast on pale brands', (
    tester,
  ) async {
    await _show(tester, brand: const Color(0xffffff99), tier: AzTier.still);
    final background = tester
        .widget<Material>(
          find
              .descendant(
                of: find.byType(BusinessWelcome),
                matching: find.byType(Material),
              )
              .first,
        )
        .color!;
    for (final label in ['Dine in', 'Closed today', 'Pick up']) {
      final foreground = tester.widget<Text>(find.text(label)).style!.color!;
      final contrast =
          (background.computeLuminance() + .05) /
          (foreground.computeLuminance() + .05);
      expect(contrast, greaterThanOrEqualTo(4.5));
    }
  });

  testWidgets('large text on a small phone keeps each action reachable', (
    tester,
  ) async {
    final actions = await _show(
      tester,
      name: 'Palm & Pepper Kitchen',
      location: 'Community One, Tema',
      size: const Size(320, 568),
      scale: 2,
      tier: AzTier.still,
    );
    await tester.ensureVisible(find.text('Pick up'));
    await tester.tap(find.text('Pick up'));
    await tester.ensureVisible(find.text('View menu'));
    await tester.tap(find.text('View menu'));
    expect(actions, ['collect', 'browse']);
    expect(tester.takeException(), isNull);
  });

  for (final tier in AzTier.values) {
    testWidgets('only Full moves the choices on entry in ${tier.name}', (
      tester,
    ) async {
      await _show(tester, tier: tier);
      final question = find.text('Your visit?');
      final start = tester.getTopLeft(question);
      await tester.pump(const Duration(seconds: 1));
      final end = tester.getTopLeft(question);
      expect(start.dy - end.dy, closeTo(tier == AzTier.full ? 10 : 0, .01));
    });
  }

  testWidgets('system reduced motion makes Full still on the first frame', (
    tester,
  ) async {
    await _show(tester, reduced: true, template: 'curtain', motion: 'reveal');
    final question = find.text('Your visit?');
    final start = tester.getTopLeft(question);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getTopLeft(question), start);
  });
}
