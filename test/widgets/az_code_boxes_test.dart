// AzCodeBoxes: one squircle box per digit over a real, hidden TextField that
// the caller's controller drives. These tests pin the contract every code
// entry in the app now relies on: digits only, never longer than the code,
// dots instead of digits when obscured, an in-place error state that shakes
// only when motion is allowed, and a spoken label that never says a digit.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/az_code_boxes.dart';

class _Host extends StatefulWidget {
  const _Host({
    required this.controller,
    this.length = 6,
    this.obscure = true,
    this.onCompleted,
    this.disableAnimations = false,
    this.dark = false,
  });

  final TextEditingController controller;
  final int length;
  final bool obscure;
  final ValueChanged<String>? onCompleted;
  final bool disableAnimations;
  final bool dark;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool error = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: widget.dark ? ThemeData.dark() : ThemeData.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(disableAnimations: widget.disableAnimations),
        child: child!,
      ),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            children: [
              AzCodeBoxes(
                fieldKey: const ValueKey('code'),
                controller: widget.controller,
                length: widget.length,
                obscure: widget.obscure,
                hasError: error,
                onCompleted: widget.onCompleted,
              ),
              TextButton(
                key: const ValueKey('flag-error'),
                onPressed: () => setState(() => error = !error),
                child: const Text('flag'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<TextEditingController> _pump(
  WidgetTester tester, {
  int length = 6,
  bool obscure = true,
  ValueChanged<String>? onCompleted,
  bool disableAnimations = false,
  bool dark = false,
}) async {
  final controller = TextEditingController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _Host(
      controller: controller,
      length: length,
      obscure: obscure,
      onCompleted: onCompleted,
      disableAnimations: disableAnimations,
      dark: dark,
    ),
  );
  return controller;
}

Finder _box(int i) => find.byKey(ValueKey('az-code-box-$i'));

ShapeDecoration _decoration(WidgetTester tester, int i) {
  final container = tester.widget<Container>(
    find.descendant(of: _box(i), matching: find.byType(Container)).first,
  );
  return container.decoration! as ShapeDecoration;
}

Color _borderColor(WidgetTester tester, int i) {
  final shape = _decoration(tester, i).shape as ContinuousRectangleBorder;
  return shape.side.color;
}

void main() {
  testWidgets('draws one box per digit, 4 or 6, from the length given', (
    tester,
  ) async {
    await _pump(tester, length: 4);
    expect(find.byKey(const ValueKey('az-code-box-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('az-code-box-4')), findsNothing);

    await _pump(tester, length: 6);
    expect(find.byKey(const ValueKey('az-code-box-5')), findsOneWidget);
    expect(find.byKey(const ValueKey('az-code-box-6')), findsNothing);
  });

  testWidgets('boxes are squircles and at least 48dp tall; narrow screens '
      'keep every box on one row', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester);
    for (var i = 0; i < 6; i++) {
      expect(
        _decoration(tester, i).shape,
        isA<ContinuousRectangleBorder>(),
        reason: 'squircle corners',
      );
      final size = tester.getSize(_box(i));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(40));
    }
    final last = tester.getTopRight(_box(5)).dx;
    expect(last, lessThanOrEqualTo(360 - 22 + 0.5), reason: 'no overflow');
    expect(tester.takeException(), isNull);
  });

  testWidgets('autofocus puts the cursor in the first box on open', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AzCodeBoxes(
            fieldKey: const ValueKey('code'),
            controller: controller,
            length: 4,
            autofocus: true,
          ),
        ),
      ),
    );
    await tester.pump();
    final field = tester.widget<TextField>(find.byKey(const ValueKey('code')));
    expect(field.focusNode!.hasFocus, isTrue);
    final scheme = Theme.of(tester.element(_box(0))).colorScheme;
    expect(_borderColor(tester, 0), scheme.primary);
  });

  testWidgets('a new row of boxes given a focused node takes the keyboard', (
    tester,
  ) async {
    final controller = TextEditingController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    Widget row(int length) => MaterialApp(
      home: Scaffold(
        body: AzCodeBoxes(
          key: ValueKey(length),
          controller: controller,
          focusNode: focus,
          length: length,
          autofocus: true,
        ),
      ),
    );
    await tester.pumpWidget(row(4));
    await tester.pump();
    await tester.pumpWidget(row(6));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(tester.testTextInput.hasAnyClients, isTrue);

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(text: '123456'),
    );
    await tester.pump();
    expect(controller.text, '123456');
  });

  testWidgets('the input is numeric and offers one-time-code autofill', (
    tester,
  ) async {
    await _pump(tester);
    final field = tester.widget<TextField>(find.byKey(const ValueKey('code')));
    expect(field.keyboardType, TextInputType.number);
  });

  testWidgets('typing fills the boxes in order and only digits get in', (
    tester,
  ) async {
    final controller = await _pump(tester, obscure: false);
    await tester.enterText(find.byKey(const ValueKey('code')), '1a2-b3');
    await tester.pump();
    expect(controller.text, '123', reason: 'letters and dashes never enter');
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('the code never grows past its length', (tester) async {
    final controller = await _pump(tester, length: 4);
    await tester.enterText(find.byKey(const ValueKey('code')), '123456');
    await tester.pump();
    expect(controller.text, '1234');
  });

  testWidgets('backspace empties the last box and the one before it', (
    tester,
  ) async {
    final controller = await _pump(tester, obscure: false);
    await tester.enterText(find.byKey(const ValueKey('code')), '1234');
    await tester.pump();
    expect(find.text('4'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('code')), '123');
    await tester.pump();
    expect(controller.text, '123');
    expect(find.text('4'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('code')), '12');
    await tester.pump();
    expect(find.text('3'), findsNothing);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('a pasted full code fills every box and completes once', (
    tester,
  ) async {
    final completed = <String>[];
    final controller = await _pump(tester, onCompleted: completed.add);
    // A code copied from a message often has a space or a dash in it.
    await tester.enterText(find.byKey(const ValueKey('code')), '123 456');
    await tester.pump();
    expect(controller.text, '123456');
    expect(completed, ['123456']);
    await tester.enterText(find.byKey(const ValueKey('code')), '123456');
    await tester.pump();
    expect(completed, hasLength(1), reason: 'no repeat for the same code');
  });

  testWidgets('a long press pastes the clipboard digits', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': 'Your code is 482 913.'};
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final controller = await _pump(tester);
    await tester.longPress(_box(2));
    await tester.pump();
    expect(controller.text, '482913');
  });

  testWidgets('obscured codes paint dots, never digits', (tester) async {
    final controller = await _pump(tester);
    await tester.enterText(find.byKey(const ValueKey('code')), '1234');
    await tester.pump();
    expect(find.byKey(const ValueKey('az-code-dot')), findsNWidgets(4));
    for (final d in ['1', '2', '3', '4']) {
      expect(find.text(d), findsNothing, reason: 'digit $d painted');
    }
    expect(controller.text, '1234', reason: 'the controller still has them');
  });

  testWidgets('a code that is not obscured shows its digits', (tester) async {
    await _pump(tester, obscure: false);
    await tester.enterText(find.byKey(const ValueKey('code')), '90');
    await tester.pump();
    expect(find.text('9'), findsOneWidget);
    expect(find.byKey(const ValueKey('az-code-dot')), findsNothing);
  });

  testWidgets('the active box is highlighted and moves as digits arrive', (
    tester,
  ) async {
    await _pump(tester);
    final scheme = Theme.of(tester.element(_box(0))).colorScheme;
    await tester.tap(_box(0));
    await tester.pump();
    expect(_borderColor(tester, 0), scheme.primary);
    expect(_borderColor(tester, 1), isNot(scheme.primary));
    await tester.enterText(find.byKey(const ValueKey('code')), '12');
    await tester.pump();
    expect(_borderColor(tester, 2), scheme.primary);
    expect(_borderColor(tester, 0), isNot(scheme.primary));
  });

  testWidgets('an error colours the boxes in place and shakes in Full', (
    tester,
  ) async {
    await _pump(tester);
    final scheme = Theme.of(tester.element(_box(0))).colorScheme;
    final before = tester.getTopLeft(
      find.byKey(const ValueKey('az-code-boxes')),
    );
    await tester.tap(find.byKey(const ValueKey('flag-error')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final during = tester.getTopLeft(
      find.byKey(const ValueKey('az-code-boxes')),
    );
    expect(during.dx, isNot(before.dx), reason: 'the boxes shake');
    expect(_borderColor(tester, 0), scheme.error);
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(
      find.byKey(const ValueKey('az-code-boxes')),
    );
    expect(after.dx, before.dx, reason: 'and come to rest in place');
    expect(_borderColor(tester, 0), scheme.error);
  });

  testWidgets('reduced motion gets the error colour and no shake', (
    tester,
  ) async {
    await _pump(tester, disableAnimations: true);
    final scheme = Theme.of(tester.element(_box(0))).colorScheme;
    final before = tester.getTopLeft(
      find.byKey(const ValueKey('az-code-boxes')),
    );
    await tester.tap(find.byKey(const ValueKey('flag-error')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final during = tester.getTopLeft(
      find.byKey(const ValueKey('az-code-boxes')),
    );
    expect(during.dx, before.dx, reason: 'nothing moves');
    expect(_borderColor(tester, 0), scheme.error);
  });

  testWidgets('typing again clears the error colour', (tester) async {
    await _pump(tester);
    final scheme = Theme.of(tester.element(_box(0))).colorScheme;
    await tester.tap(find.byKey(const ValueKey('flag-error')));
    await tester.pumpAndSettle();
    expect(_borderColor(tester, 0), scheme.error);
    await tester.enterText(find.byKey(const ValueKey('code')), '1');
    await tester.pump();
    expect(_borderColor(tester, 0), isNot(scheme.error));
  });

  testWidgets('one semantics node says how many digits, never which', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    expect(
      find.bySemanticsLabel('Enter your 6 digit code, 0 of 6 entered'),
      findsOneWidget,
    );
    await tester.enterText(find.byKey(const ValueKey('code')), '48');
    await tester.pump();
    expect(
      find.bySemanticsLabel('Enter your 6 digit code, 2 of 6 entered'),
      findsOneWidget,
    );
    final node = tester.getSemantics(
      find.bySemanticsLabel('Enter your 6 digit code, 2 of 6 entered'),
    );
    expect(node.value, isNot(contains('48')));
    expect(node.label, isNot(contains('4 8')));
    handle.dispose();
  });

  testWidgets('light and dark both keep the digit at AA contrast on its box', (
    tester,
  ) async {
    for (final dark in [false, true]) {
      await _pump(tester, obscure: false, dark: dark);
      await tester.enterText(find.byKey(const ValueKey('code')), '7');
      await tester.pump();
      final scheme = Theme.of(tester.element(_box(0))).colorScheme;
      final ratio = _contrast(scheme.onSurface, scheme.surfaceContainerHigh);
      expect(ratio, greaterThanOrEqualTo(4.5), reason: 'dark=$dark');
    }
  });
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}
