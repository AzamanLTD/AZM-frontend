// The way to reach support from Help: the address is always readable, a tap
// opens the mail app, and a phone without one gets the address to paste.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/support_screen.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:azaman/utils/problem_report.dart';

class _Launcher {
  _Launcher(this.answer);
  final Future<bool> Function() answer;
  final opened = <String>[];

  Future<bool> call(Uri uri) {
    opened.add('$uri');
    return answer();
  }
}

Future<List<String>> _open(WidgetTester tester, _Launcher launcher) async {
  final before = openMail;
  openMail = launcher.call;
  addTearDown(() => openMail = before);
  final copied = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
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
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    const ProviderScope(child: MaterialApp(home: SupportScreen())),
  );
  await tester.pump();
  return copied;
}

void main() {
  testWidgets('only Report a problem asks for one exit category in the draft', (
    tester,
  ) async {
    const phone = MethodChannel('azaman/phone');
    var reads = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(phone, (
      call,
    ) async {
      if (call.method != 'previousExitCategory') return null;
      reads++;
      expect(call.arguments, isNull);
      return 'memory';
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        phone,
        null,
      ),
    );
    final launcher = _Launcher(() async => true);
    final copied = await _open(tester, launcher);
    await tester.tap(find.text('Write to us'));
    await tester.pumpAndSettle();
    expect(reads, 0);
    await tester.tap(find.text('Report a problem'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    final body = Uri.parse(launcher.opened.last).queryParameters['body']!;
    expect(body, contains('low memory'));
    expect(body, contains('may be unrelated'));
    expect(body, isNot(contains('crash')));
    expect(copied, isEmpty);
  });

  testWidgets('support skips native exit checks on iOS and web', (
    tester,
  ) async {
    const phone = MethodChannel('azaman/phone');
    var reads = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(phone, (
      call,
    ) async {
      reads++;
      return 'memory';
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        phone,
        null,
      ),
    );
    for (final (platform, web, name) in [
      (TargetPlatform.iOS, false, 'iPhone'),
      (TargetPlatform.android, true, 'Web'),
    ]) {
      final body = await problemReportBody(
        version: '1.2',
        platform: platform,
        web: web,
      );
      expect(body, endsWith('Azaman 1.2 on $name'));
    }
    expect(reads, 0);
  });

  testWidgets(
    'old Android, platform failures and unknown exit reports leave a plain draft',
    (tester) async {
      const phone = MethodChannel('azaman/phone');
      final messenger = tester.binding.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(phone, null));
      for (final answer in [
        null,
        'unknown with user details',
        PlatformException(code: 'private'),
      ]) {
        messenger.setMockMethodCallHandler(phone, (call) async {
          if (answer is PlatformException) throw answer;
          return answer;
        });
        final body = await problemReportBody(
          version: '1.2',
          platform: TargetPlatform.android,
          web: false,
        );
        expect(body, 'What happened:\n\n\nAzaman 1.2 on Android');
      }
    },
  );

  testWidgets('a tap opens a message to support', (tester) async {
    final launcher = _Launcher(() async => true);
    final copied = await _open(tester, launcher);

    expect(find.text('support@azaman.me'), findsOneWidget);
    await tester.tap(find.text('Write to us'));
    await tester.pumpAndSettle();

    expect(launcher.opened, ['mailto:support@azaman.me']);
    expect(copied, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  for (final (name, answer) in [
    ('answers no', () async => false),
    ('throws', () async => throw PlatformException(code: 'NO_APP')),
  ]) {
    testWidgets('no mail app ($name): the address is copied and said', (
      tester,
    ) async {
      final copied = await _open(tester, _Launcher(answer));
      await tester.tap(find.text('Write to us'));
      await tester.pumpAndSettle();

      expect(copied, ['support@azaman.me']);
      expect(
        find.text('No mail app on this phone. Address copied.'),
        findsOneWidget,
      );
    });
  }

  testWidgets('a problem report starts an email with the app in it', (
    tester,
  ) async {
    final launcher = _Launcher(() async => true);
    await _open(tester, launcher);
    await tester.tap(find.text('Report a problem'));
    await tester.pumpAndSettle();

    final uri = Uri.parse(launcher.opened.single);
    expect(uri.path, 'support@azaman.me');
    // Read the way a mail app reads it: a space is %20, never "+".
    expect(uri.query, isNot(contains('+')));
    final body = Uri.decodeComponent(uri.query.split('body=').last);
    // No platform channel under test: the version is said to be unknown.
    expect(body, contains('Azaman (version not known) on '));
  });

  testWidgets('the address can be copied on its own', (tester) async {
    final launcher = _Launcher(() async => true);
    final copied = await _open(tester, launcher);
    await tester.tap(find.byTooltip('Copy the address'));
    await tester.pumpAndSettle();

    expect(copied, ['support@azaman.me']);
    expect(launcher.opened, isEmpty);
  });
}
