// Leaving a form or a payment: nothing typed leaves at once, something typed
// is asked about, something being sent waits for its answer.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/widgets/az_leave_guard.dart';

final _name = TextEditingController();
final _sending = ValueNotifier(false);
final _finished = ValueNotifier(false);

Future<void> _open(WidgetTester tester, {String prefilled = ''}) async {
  _name.text = prefilled;
  _sending.value = false;
  _finished.value = false;
  await tester.pumpWidget(
    const ProviderScope(
      child: MaterialApp(home: Scaffold(body: Text('below'))),
    ),
  );
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .push(
        MaterialPageRoute<void>(
          builder: (_) => ListenableBuilder(
            listenable: Listenable.merge([_sending, _finished]),
            builder: (context, _) => AzLeaveGuard(
              fields: [_name],
              sending: _sending.value,
              finished: _finished.value,
              child: Scaffold(
                body: Column(
                  children: [
                    const Text('the form'),
                    TextField(controller: _name),
                  ],
                ),
              ),
            ),
          ),
        ),
      )
      .ignore();
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an untouched form, pre-filled or not, leaves at once', (
    tester,
  ) async {
    await _open(tester, prefilled: 'My vault');
    await _back(tester);
    expect(find.text('the form'), findsNothing);
  });

  testWidgets('typed text is asked about: keep, then discard', (tester) async {
    await _open(tester);
    await tester.enterText(find.byType(TextField), 'Ama');
    await tester.pump();
    await _back(tester);
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('the form'), findsOneWidget);
    expect(_name.text, 'Ama');

    await _back(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('the form'), findsNothing);
    expect(find.text('below'), findsOneWidget);
  });

  testWidgets('back on the question itself keeps the form', (tester) async {
    await _open(tester);
    await tester.enterText(find.byType(TextField), 'Ama');
    await tester.pump();
    await _back(tester);
    await _back(tester);
    expect(find.text('Leave without saving?'), findsNothing);
    expect(find.text('the form'), findsOneWidget);
  });

  testWidgets('something being sent holds the page and says why', (
    tester,
  ) async {
    await _open(tester);
    _sending.value = true;
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('the form'), findsOneWidget);
    expect(
      find.text('Still sending. Wait a moment for the answer.'),
      findsOneWidget,
    );
    _sending.value = false;
    await tester.pump();
    await _back(tester);
    expect(find.text('the form'), findsNothing);
  });

  testWidgets('a form that was sent is not asked about', (tester) async {
    await _open(tester);
    await tester.enterText(find.byType(TextField), 'Ama');
    await tester.pump();
    _finished.value = true;
    await tester.pump();
    await _back(tester);
    expect(find.text('the form'), findsNothing);
  });
}
