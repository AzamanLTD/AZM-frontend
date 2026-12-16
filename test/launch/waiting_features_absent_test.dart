// In the launch edition a feature that waits is not built anywhere: no row,
// pill, tab or action. These tests pin that for the surfaces that list
// features, and that the full edition still shows them.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/accounts_screen.dart';
import 'package:azaman/services/bills/bills_gateway.dart';
import 'package:azaman/widgets/inbox/inbox_action_pills.dart';
import 'package:azaman/widgets/inbox/inbox_tone.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required bool launch,
  Set<LaunchFeature>? locked,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        launchEditionServerProvider.overrideWith((ref) => launch),
        lockedFeaturesServerProvider.overrideWith((ref) => locked),
        billsGatewayProvider.overrideWithValue(UnavailableBillsGateway()),
      ],
      child: MaterialApp(
        theme: ThemeProvider.getThemeData(AzamanTheme.light),
        home: home,
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('Accounts', () {
    testWidgets('launch edition: no wallet or bill rows', (tester) async {
      await _pump(tester, const AccountsScreen(), launch: true);
      expect(find.text('Deposit accounts'), findsNothing);
      expect(find.text('Payout destinations'), findsNothing);
      expect(find.text('Saved bill accounts'), findsNothing);
    });

    testWidgets('only Bills waits: the wallet rows remain', (tester) async {
      await _pump(
        tester,
        const AccountsScreen(),
        launch: true,
        locked: {LaunchFeature.bills},
      );
      expect(find.text('Deposit accounts'), findsOneWidget);
      expect(find.text('Saved bill accounts'), findsNothing);
    });

    testWidgets('full edition: all three rows', (tester) async {
      await _pump(tester, const AccountsScreen(), launch: false);
      expect(find.text('Deposit accounts'), findsOneWidget);
      expect(find.text('Payout destinations'), findsOneWidget);
      expect(find.text('Saved bill accounts'), findsOneWidget);
    });
  });

  group('Chat action pills', () {
    testWidgets('only the pills handed over are built', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => InboxActionPills(
                tone: InboxTone.of(ThemeProvider()),
                onAction: (_) {},
                actions: const [InboxAction.group],
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('inbox_action_group')), findsOneWidget);
      for (final a in [
        InboxAction.send,
        InboxAction.request,
        InboxAction.ticket,
        InboxAction.scan,
        InboxAction.susu,
      ]) {
        expect(find.byKey(ValueKey('inbox_action_${a.name}')), findsNothing);
      }
    });
  });
}
