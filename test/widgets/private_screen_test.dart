import 'package:azaman/widgets/private_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the cover is on while a private page is open, and stays on from '
      'one private page to the next', (tester) async {
    final told = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      PrivateScreen.channel,
      (call) async {
        expect(call.method, 'privateScreen');
        told.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        PrivateScreen.channel,
        null,
      ),
    );
    await tester.pumpWidget(
      const PrivateScreen(key: ValueKey('first'), child: SizedBox()),
    );
    await tester.pump();
    expect(told, [true]);
    await tester.pumpWidget(
      const PrivateScreen(key: ValueKey('second'), child: SizedBox()),
    );
    await tester.pump();
    expect(told, [true]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(told, [true, false]);
  });
}
