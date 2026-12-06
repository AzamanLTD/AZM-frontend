// The brief: long-pressing the wallet area opens the card and wallet
// selector too, not only the card. While money is locked the press is
// refused, exactly as a locked card refuses.
import 'package:azaman/widgets/home/wallet_card_deck.dart';
import 'package:azaman/widgets/home/wallet_pocket_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(
  WidgetTester tester, {
  required bool locked,
  required VoidCallback onLongPress,
  required VoidCallback onRefused,
}) async {
  const size = Size(400, 900);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: WalletCardDeck(
              cardHeight: 165,
              balanceCard: Container(color: Colors.black),
              visaCard: Container(color: Colors.grey),
              interactionLocked: locked,
              onLockedInteraction: onRefused,
              onPouchLongPress: onLongPress,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 600));
}

Finder get _pouch => find
    .ancestor(
      of: find.byType(WalletPocketSurface),
      matching: find.byType(GestureDetector),
    )
    .first;

void main() {
  testWidgets('long-pressing the pouch opens the selector', (tester) async {
    var opened = 0, refused = 0;
    await _pump(
      tester,
      locked: false,
      onLongPress: () => opened++,
      onRefused: () => refused++,
    );
    await tester.longPress(_pouch);
    expect(opened, 1);
    expect(refused, 0);
  });

  testWidgets('locked: the pouch long-press is refused, not opened', (
    tester,
  ) async {
    var opened = 0, refused = 0;
    await _pump(
      tester,
      locked: true,
      onLongPress: () => opened++,
      onRefused: () => refused++,
    );
    await tester.longPress(_pouch);
    expect(opened, 0);
    expect(refused, 1);
  });

  testWidgets('a tap on the pouch still does nothing', (tester) async {
    var opened = 0, refused = 0;
    await _pump(
      tester,
      locked: false,
      onLongPress: () => opened++,
      onRefused: () => refused++,
    );
    await tester.tap(_pouch);
    await tester.pump(const Duration(milliseconds: 600));
    expect(opened, 0);
    expect(refused, 0);
  });
}
