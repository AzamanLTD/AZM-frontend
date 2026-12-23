import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/home/wallet_card_deck.dart';
import 'package:azaman/widgets/home/welcome_card_flight.dart';

const _start = Rect.fromLTWH(84, 90, 232, 145);
const _flying = ValueKey('flying-face');
const _arriving = ValueKey('wallet-arriving-card');

void main() {
  final nav = GlobalKey<NavigatorState>();
  final states = <WalletDeckState>[];

  Future<void> welcome(WidgetTester tester) async {
    states.clear();
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authProvider.overrideWith((ref) => AuthProvider(ref: ref))],
        child: MaterialApp(navigatorKey: nav, home: const Scaffold()),
      ),
    );
    WelcomeCardFlight.launch(
      overlay: nav.currentState!.overlay!,
      from: _start,
      variant: BalanceCardVariant.riso,
      face: const ColoredBox(key: _flying, color: Colors.teal),
    );
    await tester.pump();
  }

  void openHome() => nav.currentState!.pushReplacement(
    PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      pageBuilder: (_, __, ___) => Scaffold(
        body: Center(
          child: SizedBox(
            width: 340,
            child: WalletCardDeck(
              cardHeight: 175,
              balanceCard: const Text('SECRET-FIGURE'),
              onStateChanged: states.add,
            ),
          ),
        ),
      ),
    ),
  );

  double mouth(WidgetTester tester) =>
      tester.getTopLeft(find.byKey(const ValueKey('wallet-pouch-surface'))).dy;

  testWidgets('the card lifts off exactly where Welcome drew it', (
    tester,
  ) async {
    await welcome(tester);
    expect(tester.getRect(find.byKey(_flying)), _start);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('the card lands in the open wallet, which then closes over it', (
    tester,
  ) async {
    await welcome(tester);
    openHome();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final open = mouth(tester);
    expect(find.byKey(_flying), findsOneWidget);
    expect(find.text('SECRET-FIGURE'), findsNothing);

    await tester.pump(const Duration(milliseconds: 330));
    await tester.pump();
    expect(find.byKey(_flying), findsNothing, reason: 'handed over');
    expect(find.byKey(_arriving), findsOneWidget);
    expect(find.text('SECRET-FIGURE'), findsNothing);

    await tester.pump(const Duration(milliseconds: 260));
    expect(mouth(tester), lessThan(open), reason: 'the pouch rises');
    await tester.pumpAndSettle();
    expect(find.byKey(_arriving), findsNothing);
    expect(find.text('SECRET-FIGURE'), findsOneWidget);
    expect(
      tester.state<WalletCardDeckState>(find.byType(WalletCardDeck)).state,
      WalletDeckState.tucked,
    );
    expect(states, isEmpty, reason: 'nothing was revealed');
  });

  testWidgets('the wallet answers touch again once it has closed', (
    tester,
  ) async {
    await welcome(tester);
    openHome();
    await tester.pumpAndSettle();
    tester
        .state<WalletCardDeckState>(find.byType(WalletCardDeck))
        .select(WalletDeckState.balanceOut);
    await tester.pumpAndSettle();
    expect(states, [WalletDeckState.balanceOut]);
  });

  testWidgets('leaving Home mid-flight leaves nothing behind', (tester) async {
    await welcome(tester);
    openHome();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    nav.currentState!.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const Text('Elsewhere')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(_flying), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with no wallet to land in, the card fades away by itself', (
    tester,
  ) async {
    await welcome(tester);
    await tester.pump(WelcomeCardFlight.patience);
    await tester.pumpAndSettle();
    expect(find.byKey(_flying), findsNothing);

    openHome();
    await tester.pump();
    expect(find.byKey(_arriving), findsNothing);
    expect(find.text('SECRET-FIGURE'), findsOneWidget);
  });
}
