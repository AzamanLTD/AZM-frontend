import 'package:azaman/models/kitchen_state.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/shared_bill/dine_in_kitchen_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only server-reported kitchen states drive the picture', () {
    expect(kitchenSceneFor([]), isNull);
    expect(kitchenSceneFor([KitchenState.notSent]), isNull);
    expect(
      kitchenSceneFor([KitchenState.awaitingConfirmation]),
      KitchenScene.slip,
    );
    expect(kitchenSceneFor([KitchenState.held]), KitchenScene.slip);
    expect(kitchenSceneFor([KitchenState.sent]), KitchenScene.bell);
    expect(
      kitchenSceneFor([KitchenState.preparing, KitchenState.ready]),
      KitchenScene.pan,
    );
    expect(
      kitchenSceneFor([KitchenState.ready, KitchenState.served]),
      KitchenScene.lid,
    );
    expect(kitchenSceneFor([KitchenState.served, null]), isNull);
    expect(
      kitchenSceneFor([KitchenState.served, KitchenState.unavailable]),
      isNull,
    );
    expect(kitchenSceneFor([KitchenState.served]), KitchenScene.served);
  });

  testWidgets('the five kitchen scenes paint and settle in every tier', (
    tester,
  ) async {
    for (final tier in AzTier.values) {
      for (final scene in KitchenScene.values) {
        await tester.pumpWidget(
          Center(
            child: KitchenArtFrame(scene: scene, tier: tier),
          ),
        );
        expect(
          find.byKey(ValueKey('kitchen-art-${scene.name}')),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('a motion change while cooking leaves the pan still', (
    tester,
  ) async {
    for (final disable in [false, true]) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: disable),
          child: const Center(
            child: KitchenArtFrame(scene: KitchenScene.pan, tier: AzTier.full),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      if (disable) {
        expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
        expect(find.byKey(const ValueKey('kitchen-art-pan')), findsOneWidget);
      }
    }
  });
}
