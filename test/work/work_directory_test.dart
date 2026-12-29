import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/work/work_directory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons_pro/hugeicons.dart';

void main() {
  for (final theme in AzamanTheme.values) {
    testWidgets(
      'Search keeps only permitted tasks and resets across workplaces in ${theme.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        String? opened;
        Widget page(String id, List<String> names) => MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SingleChildScrollView(
                child: WorkDirectory(
                  key: ValueKey(id),
                  compact: true,
                  colors: ThemeProvider.getColors(theme),
                  vertical: 'Shop',
                  actions: [
                    for (final title in names)
                      WorkAction(
                        title: title,
                        group: 'Storefront',
                        icon: HugeIconsStroke.store01,
                        onTap: () => opened = title,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(
          page('first', [
            'Products',
            'Sales',
            'Shifts',
            'Reviews',
            'Invoices',
            'News to followers',
          ]),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('News to followers'), findsNothing);
        await tester.tap(find.byTooltip('Find a tool'));
        await tester.pumpAndSettle();
        // Opening search exposes the full authorised directory in place.
        expect(find.text('News to followers'), findsOneWidget);
        expect(find.text('All tools'), findsNothing);
        await tester.enterText(
          find.byType(TextField),
          'followers  STORE   news',
        );
        await tester.pumpAndSettle();
        expect(find.text('News to followers'), findsOneWidget);
        expect(find.text('Sales'), findsNothing);
        await tester.enterText(find.byType(TextField), ' NEWS ');
        await tester.pumpAndSettle();
        expect(find.text('Sales'), findsNothing);
        await tester.tap(find.text('News to followers'));
        expect(opened, 'News to followers');
        await tester.pumpWidget(page('first', ['Stock']));
        await tester.pumpAndSettle();
        expect(find.text('News to followers'), findsNothing);
        expect(find.text('No matching tools'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'salary');
        await tester.pump();
        expect(find.text('No matching tools'), findsOneWidget);
        await tester.pumpWidget(page('second', ['Stock']));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Stock'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
