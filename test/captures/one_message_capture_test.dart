// Pictures of the short message at the bottom, in each of its kinds.
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/one_message_capture_test.dart --update-goldens
//
// writes PNGs to docs/screenshots/one_message/.

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_kit.dart';

/// The looks there were before, kept here only to show the change.
List<SnackBar> _before(AzamanColors c) => [
  const SnackBar(content: Text('Address copied')),
  SnackBar(
    content: const Text('Receipt downloaded'),
    backgroundColor: c.success,
    behavior: SnackBarBehavior.floating,
  ),
  SnackBar(
    content: const Text('Could not save. Try again.'),
    backgroundColor: c.danger,
    behavior: SnackBarBehavior.fixed,
  ),
  const SnackBar(
    content: Text('That is not an Azaman pickup QR.'),
    backgroundColor: Colors.red,
  ),
];

List<SnackBar> _after() => [
  azMessage('Address copied'),
  azMessage('Receipt downloaded', kind: AzMessageKind.done),
  azMessage('Could not save. Try again.', kind: AzMessageKind.problem),
  azMessage(
    'Waiting for the bank to confirm.',
    kind: AzMessageKind.care,
    action: SnackBarAction(label: 'Check', onPressed: () {}),
  ),
];

class _Shelf extends StatelessWidget {
  const _Shelf(this.bars);
  final List<SnackBar> bars;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        for (final bar in bars)
          Expanded(
            child: ScaffoldMessenger(
              child: Scaffold(
                body: Builder(
                  builder: (context) {
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => ScaffoldMessenger.of(context).showSnackBar(bar),
                    );
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

void main() {
  for (final dark in [false, true]) {
    for (final after in [false, true]) {
      final name = '${after ? 'after' : 'before'}_${dark ? 'dark' : 'light'}';
      testWidgets(name, (tester) async {
        await capturePage(
          tester,
          file: 'one_message/$name.png',
          dark: dark,
          size: const Size(360, 360),
          page: _Shelf(
            after
                ? _after()
                : _before(
                    ThemeProvider.getColors(
                      dark ? AzamanTheme.dark : AzamanTheme.light,
                    ),
                  ),
          ),
        );
      }, skip: !capturing);
    }
  }
}
