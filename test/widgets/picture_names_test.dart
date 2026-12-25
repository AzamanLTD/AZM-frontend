// A picture beside its own words is passed over; a picture that is the
// content says what it is, and says so when it could not be fetched.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/azaman_network_image.dart';

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  ProviderScope(
    child: MaterialApp(
      home: Scaffold(
        body: Center(child: SizedBox.square(dimension: 80, child: child)),
      ),
    ),
  ),
);

void main() {
  testWidgets('a picture with no name is silent', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      const AzamanNetworkImage(imageUrl: 'art:eat:3', width: 80, height: 80),
    );
    expect(
      find.descendant(
        of: find.byType(AzamanNetworkImage),
        matching: find.byType(ExcludeSemantics),
      ),
      findsWidgets,
    );
    handle.dispose();
  });

  testWidgets('a picture that is the content is named', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      const AzamanNetworkImage(
        imageUrl: 'art:eat:3',
        width: 80,
        height: 80,
        semanticLabel: 'Photo 1 of 3',
      ),
    );
    expect(find.bySemanticsLabel('Photo 1 of 3'), findsOneWidget);
    handle.dispose();
  });
}
