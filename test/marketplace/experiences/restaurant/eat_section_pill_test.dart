import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_menu_controller.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/az_category_pill.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'a late category follows the dishes without moving the page again',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final colors = ThemeProvider.getColors(AzamanTheme.light);
      final sections = [
        for (var i = 0; i < 9; i++)
          EatSection(
            id: 's$i',
            title: 'Section $i',
            icon: HugeIconsStroke.riceBowl01,
            items: const [],
          ),
      ];
      final menu = EatMenuController()
        ..setSections(sections.map((s) => s.id).toList());
      addTearDown(menu.dispose);
      menu.pinnedExtent = 64;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: Column(
                  children: [
                    EatSectionRail(
                      sections: sections,
                      controller: menu,
                      colors: colors,
                      fill: colors.background,
                      backdrop: Colors.transparent,
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: menu.scrollController,
                        child: Column(
                          children: [
                            for (final section in sections)
                              SizedBox(
                                key: menu.keyFor(section.id),
                                height: 200,
                              ),
                            const SizedBox(height: 800),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final last = find.byKey(const Key('eat-rail-s8'));
      expect(last.hitTestable(), findsNothing);
      menu.scrollController.jumpTo(1600);
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      expect(menu.scrollController.offset, 1600);
      menu.scrollController.jumpTo(0);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('eat-rail-s0')).hitTestable(),
        findsOneWidget,
      );
      expect(menu.scrollController.offset, 0);
    },
  );

  testWidgets(
    'all service choices use the whole row and a visible selected fill',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final colors = ThemeProvider.getColors(AzamanTheme.light);
      RestaurantOrderMode? choice;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(1.6),
                ),
                child: SizedBox(
                  width: 320,
                  child: EatModeSwitch(
                    mode: RestaurantOrderMode.takeaway,
                    colors: colors,
                    onChanged: (m) => choice = m,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final id in ['delivery', 'takeaway', 'dineIn']) {
        final target = find.byKey(Key('eat-mode-$id'));
        expect(tester.getSize(target).height, 48);
        final fill = find.descendant(
          of: target,
          matching: find.byType(AnimatedContainer),
        );
        final surface = tester.widget<AnimatedContainer>(fill);
        expect(surface.duration, Duration.zero);
        expect(
          (surface.decoration as BoxDecoration).color,
          id == 'takeaway' ? colors.textPrimary : Colors.transparent,
        );
      }
      await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('eat-mode-delivery'))) +
            const Offset(36, 3),
      );
      expect(choice, RestaurantOrderMode.delivery);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the menu rail preserves merchant ink and active hours in the shared filter pill',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      const brand = Color(0xff235309);
      final colors = ThemeProvider.getColors(
        AzamanTheme.light,
      ).copyWith(textPrimary: brand);
      final controller = EatMenuController()..setSections(['rice']);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(2),
                ),
                child: SizedBox(
                  width: 320,
                  child: EatSectionRail(
                    sections: const [
                      EatSection(
                        id: 'rice',
                        title: 'Rice',
                        icon: HugeIconsStroke.riceBowl01,
                        items: [],
                        hasWindow: true,
                        live: true,
                        servingFrom: '07:00',
                        servingUntil: '16:00',
                      ),
                    ],
                    controller: controller,
                    colors: colors,
                    fill: colors.background,
                    backdrop: Colors.transparent,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chip = find.byKey(const Key('eat-rail-rice'));
      expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
      expect(
        tester.getSize(find.byKey(const Key('eat-category-disc-rice'))),
        const Size.square(InboxActionPills.iconDisc),
      );
      final pill = tester.widget<AzCategoryPill>(find.byType(AzCategoryPill));
      expect(pill.selected, isTrue);
      expect(pill.solid, brand);
      expect(pill.trailing, isNotNull);
      expect(find.bySemanticsLabel(RegExp('Rice, Now.*16:00')), findsOneWidget);
      final scale = find.descendant(
        of: chip,
        matching: find.byType(AnimatedScale),
      );
      expect(tester.widget<AnimatedScale>(scale).duration, Duration.zero);
      expect(tester.takeException(), isNull);
    },
  );
}
