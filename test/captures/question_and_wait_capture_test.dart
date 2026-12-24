// Pictures of the one question box and the one way to wait, next to what they
// replaced.
//
//   $env:AZ_CAPTURE=1; flutter test test/captures/question_and_wait_capture_test.dart --update-goldens
//
// writes PNGs to docs/screenshots/question_and_wait/.

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/az_loading.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_kit.dart';

const _title = 'Remove this bill?';
const _words =
    'ECG prepaid stops appearing here. Nothing is paid or cancelled, and you '
    'can save it again later.';

/// The look there was before, kept here only to show the change.
Future<void> _oldBox(BuildContext context) => showDialog<bool>(
  context: context,
  builder: (_) => Theme(
    data: Theme.of(context).copyWith(dialogTheme: const DialogThemeData()),
    child: AlertDialog(
      title: const Text(_title),
      content: const Text(_words),
      actions: [
        TextButton(onPressed: () {}, child: const Text('Keep it')),
        TextButton(onPressed: () {}, child: const Text('Remove')),
      ],
    ),
  ),
);

Future<void> _newBox(BuildContext context) => AzamanConfirmSheet.show(
  context,
  title: _title,
  message: _words,
  confirmLabel: 'Remove',
  cancelLabel: 'Keep it',
  destructive: true,
);

void main() {
  for (final dark in [false, true]) {
    final colors = ThemeProvider.getColors(
      dark ? AzamanTheme.dark : AzamanTheme.light,
    );
    final mode = dark ? 'dark' : 'light';
    for (final after in [false, true]) {
      final when = after ? 'after' : 'before';
      testWidgets('question $when $mode', (tester) async {
        await capturePage(
          tester,
          file: 'question_and_wait/question_${when}_$mode.png',
          dark: dark,
          size: const Size(360, 640),
          page: Scaffold(
            backgroundColor: colors.background,
            body: Builder(
              builder: (context) => TextButton(
                key: const Key('open'),
                onPressed: () => after ? _newBox(context) : _oldBox(context),
                child: const SizedBox(width: 60, height: 60),
              ),
            ),
          ),
          before: () async {
            await tester.tap(find.byKey(const Key('open')));
            await tester.pump(const Duration(seconds: 1));
            await tester.pump(const Duration(seconds: 1));
          },
        );
      }, skip: !capturing);

      testWidgets('wait $when $mode', (tester) async {
        await capturePage(
          tester,
          file: 'question_and_wait/wait_${when}_$mode.png',
          dark: dark,
          size: const Size(360, 640),
          page: Scaffold(
            backgroundColor: colors.background,
            appBar: AppBar(title: const Text('Saved bills')),
            body: after
                ? const AzLoadingRows(rows: 7)
                : Center(
                    child: CircularProgressIndicator(color: colors.accent),
                  ),
          ),
        );
      }, skip: !capturing);
    }
  }
}
