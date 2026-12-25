// The house shape for pictures of people, shops and groups.

import 'package:azaman/widgets/az_squircle.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child, {bool still = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: still),
    child: Scaffold(body: Center(child: child)),
  ),
);

void main() {
  testWidgets('the box is square, cut to the shape, and centres its child', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const AzSquircle(side: 44, color: Colors.teal, child: Text('A'))),
    );
    expect(tester.getSize(find.byType(AzSquircle)), const Size.square(44));
    final box = tester.widget<Container>(
      find.descendant(
        of: find.byType(AzSquircle),
        matching: find.byType(Container),
      ),
    );
    expect(box.clipBehavior, Clip.antiAlias);
    expect((box.decoration! as ShapeDecoration).shape, azSquircle(44));
    expect(
      tester.getCenter(find.text('A')),
      tester.getCenter(find.byType(AzSquircle)),
    );
  });

  testWidgets('a picture that is missing keeps the shape and shows the rest', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const AzamanRoundPicture(
          imageUrl: null,
          radius: 26,
          fallback: Text('K'),
        ),
      ),
    );
    expect(tester.getSize(find.byType(AzSquircle)), const Size.square(52));
    expect(find.text('K'), findsOneWidget);
  });

  testWidgets('the online dot holds still when less motion is asked for', (
    tester,
  ) async {
    const online = ChatAvatar(name: 'Ama', isOnline: true, showOnlineDot: true);
    await tester.pumpWidget(_app(online));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(_app(online, still: true));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });
}
