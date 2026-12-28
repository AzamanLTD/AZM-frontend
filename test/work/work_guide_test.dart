import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/work/work_directory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final opened = <String>[];
  Widget host(
    String vertical,
    List<String> names, {
    bool owner = false,
    String business = 'one',
    String member = 'user',
    String role = 'Assistant',
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: WorkDirectory(
            colors: ThemeProvider.getColors(AzamanTheme.values.first),
            vertical: vertical,
            guide: WorkGuideScope(
              member: member,
              business: business,
              name: 'Local',
              role: owner ? 'Owner' : role,
              owner: owner,
            ),
            actions: [
              for (final name in names)
                WorkAction(
                  title: name,
                  group: 'Tools',
                  icon: HugeIconsStroke.store01,
                  onTap: () => opened.add(name),
                ),
            ],
          ),
        ),
      ),
    );
  }

  for (final entry in const {
    'RETAIL': 'Products',
    'FOOD_BEVERAGE': 'Menu',
    'HOTEL': 'Rooms',
    'LOGISTICS': 'Routes',
    'FUEL': 'Fuel and prices',
  }.entries) {
    testWidgets(
      'owner setup opens the real ${entry.key} tool only on request',
      (tester) async {
        opened.clear();
        await tester.pumpWidget(
          host(entry.key, ['Your place', entry.value, 'People'], owner: true),
        );
        await tester.pumpAndSettle();
        expect(find.text('Build your place'), findsOneWidget);
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(opened, isEmpty);
        await tester.tap(find.text('Open ${entry.value}'));
        expect(opened, [entry.value]);
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('Open People'), findsOneWidget);
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(find.text('Business setup guide'), findsOneWidget);
      },
    );
  }

  testWidgets('staff guide follows permissions, role, workplace and account', (
    tester,
  ) async {
    opened.clear();
    await tester.pumpWidget(host('Shop', ['Till', 'Stock']));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Open Till'), findsOneWidget);
    await tester.pumpWidget(host('Shop', ['Stock']));
    await tester.pumpAndSettle();
    expect(find.text('Open Till'), findsNothing);
    await tester.tap(find.text('Open Stock'));
    expect(opened, ['Stock']);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('My work guide'), findsOneWidget);
    for (final next in [
      host('Shop', ['Stock'], role: 'Supervisor'),
      host('Shop', ['Stock'], business: 'two'),
      host('Shop', ['Stock'], member: 'second'),
    ]) {
      await tester.pumpWidget(next);
      await tester.pumpAndSettle();
      expect(find.text('Your first shift'), findsOneWidget);
    }
    await tester.pumpWidget(host('Shop', ['Stock']));
    await tester.pumpAndSettle();
    expect(find.text('Your first shift'), findsNothing);
    await tester.tap(find.text('My work guide'));
    await tester.pumpAndSettle();
    expect(find.text('Your first shift'), findsOneWidget);
  });
}
