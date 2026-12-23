import 'package:azaman/assistant/assistant_actions.dart';
import 'package:azaman/assistant/assistant_sheet.dart';
import 'package:azaman/assistant/menu_lookup.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late int suggested, failed;
  setUp(() => suggested = failed = 0);

  Future<void> ask(
    WidgetTester tester,
    String query, {
    Future<Iterable<String>> Function()? places,
    Future<List<MenuHit>> Function()? menu,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AssistantPanel(
            page: assistantPageFor('/home'),
            tier: AzTier.still,
            loadPlaces: places,
            loadMenu: menu,
            onSuggested: () => suggested++,
            onFailed: () => failed++,
          ),
        ),
      ),
    );
    expect((suggested, failed), (0, 0), reason: 'opening is not a suggestion');
    await tester.enterText(find.byType(TextField), query);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  testWidgets('a match is a suggestion', (tester) async {
    await ask(tester, 'open settings');
    expect((suggested, failed), (1, 0));
  });

  testWidgets('no match is a failure and a blank request is neither', (
    tester,
  ) async {
    await ask(tester, 'zzqx vvkw');
    expect((suggested, failed), (0, 1));
    await tester.enterText(find.byType(TextField), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect((suggested, failed), (0, 1));
  });

  testWidgets('matched towns are one suggestion', (tester) async {
    await ask(
      tester,
      'next bus from Tamale to Accra',
      places: () async => ['Tamale', 'Accra'],
    );
    expect((suggested, failed), (1, 0));
  });

  testWidgets('a failed town lookup counts, and so does the Ride fallback', (
    tester,
  ) async {
    await ask(
      tester,
      'next bus from Tamale to Accra',
      places: () async => throw StateError('offline'),
    );
    expect((suggested, failed), (1, 1));
  });

  testWidgets('a failed menu check is a failure', (tester) async {
    await ask(
      tester,
      'Do they have fried rice?',
      menu: () async => throw StateError('offline'),
    );
    expect((suggested, failed), (0, 1));
  });

  testWidgets('declining an allergy question is neither', (tester) async {
    await ask(
      tester,
      'does the rice contain peanuts',
      menu: () async => const [],
    );
    expect(find.textContaining('cannot confirm ingredients'), findsOneWidget);
    expect((suggested, failed), (0, 0));
  });
}
