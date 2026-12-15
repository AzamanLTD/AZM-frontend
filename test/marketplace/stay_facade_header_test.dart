import 'package:azaman/marketplace/experiences/hotel/stay_room_render.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the facade hero fills any cover box it is given', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              height: 240,
              child: StayFacadeHero(height: double.infinity),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(StayFacadeHero)), const Size(360, 240));
    expect(find.byKey(const ValueKey('stay-facade')), findsOneWidget);
  });
}
