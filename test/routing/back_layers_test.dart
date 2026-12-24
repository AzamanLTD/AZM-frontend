// One back closes one thing: the drawer before a menu, a menu before a
// search, a search before a form is asked about, and all of them before the
// page goes to the first tab.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/router/back_layers.dart';

class _Page extends StatefulWidget {
  const _Page({required this.shown});
  final bool shown;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  final open = {...AzBackPriority.values};
  final closed = <AzBackPriority>[];

  Widget _layer(AzBackPriority p, Widget child) => AzBackLayer(
    active: open.contains(p),
    priority: p,
    onBack: () => setState(() {
      open.remove(p);
      closed.add(p);
    }),
    child: child,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AzBackLayerTab(
      shown: widget.shown,
      // Nested in an order that is not the order they answer in.
      child: _layer(
        AzBackPriority.page,
        _layer(
          AzBackPriority.drawer,
          _layer(
            AzBackPriority.content,
            _layer(
              AzBackPriority.form,
              _layer(AzBackPriority.menu, const Text('page')),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _open(WidgetTester tester, {bool shown = true}) async {
  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: Text('below'))),
  );
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .push(MaterialPageRoute<void>(builder: (_) => _Page(shown: shown)))
      .ignore();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('each back closes exactly one layer, most pressing first', (
    tester,
  ) async {
    await _open(tester);
    final state = tester.state<_PageState>(find.byType(_Page));
    for (var i = 1; i <= AzBackPriority.values.length; i++) {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.closed, hasLength(i));
      expect(find.text('page'), findsOneWidget);
    }
    expect(state.closed, [
      AzBackPriority.drawer,
      AzBackPriority.menu,
      AzBackPriority.content,
      AzBackPriority.form,
      AzBackPriority.page,
    ]);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('page'), findsNothing, reason: 'nothing left to close');
  });

  testWidgets('a hidden tab never answers', (tester) async {
    await _open(tester, shown: false);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('below'), findsOneWidget);
    expect(find.text('page'), findsNothing);
  });
}
