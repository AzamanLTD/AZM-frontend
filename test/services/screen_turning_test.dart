// A phone stays upright, a tablet turns, and a full-screen picture or video
// on a phone may turn while it is open.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/services/screen_turning.dart';
import 'package:azaman/widgets/image_lightbox.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class _Picture extends StatefulWidget {
  const _Picture();
  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> with ScreenMayTurn {
  @override
  Widget build(BuildContext context) => const Text('picture');
}

const _upright = ['DeviceOrientation.portraitUp'];

void main() {
  late List<List<Object?>> asked;

  void screen(WidgetTester tester, Size logical) {
    final display = tester.view.display;
    display.devicePixelRatio = 2;
    display.size = logical * 2;
    addTearDown(display.reset);
  }

  setUp(() {
    ScreenTurning.reset();
    asked = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            asked.add(call.arguments as List<Object?>);
          }
          return null;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets('a phone is upright; a picture frees it, then it goes back', (
    tester,
  ) async {
    screen(tester, const Size(390, 844));
    await tester.pumpWidget(
      const ScreenTurningHost(child: MaterialApp(home: Text('home'))),
    );
    expect(asked, [_upright]);

    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav
        .push(MaterialPageRoute<void>(builder: (_) => const _Picture()))
        .ignore();
    await tester.pumpAndSettle();
    expect(asked, [_upright, isEmpty]);

    nav.pop();
    await tester.pumpAndSettle();
    expect(asked, [_upright, isEmpty, _upright]);
  });

  testWidgets('a tablet may turn, and so may a phone that unfolds into one', (
    tester,
  ) async {
    screen(tester, const Size(390, 844));
    await tester.pumpWidget(const ScreenTurningHost(child: SizedBox.shrink()));
    tester.view.display.size = const Size(840, 900) * 2;
    tester.binding.handleMetricsChanged();
    await tester.pump();
    expect(asked, [_upright, isEmpty]);
  });

  testWidgets('the photo lightbox is one of the pictures that may turn', (
    tester,
  ) async {
    screen(tester, const Size(390, 844));
    await tester.pumpWidget(
      const ProviderScope(
        child: ScreenTurningHost(
          child: MaterialApp(home: ImageLightbox(urls: ['x'])),
        ),
      ),
    );
    expect(asked.last, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(asked.last, _upright);
  });

  test('both phones start upright, and Android gets predictive back', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final phone = plist.split('<key>UISupportedInterfaceOrientations</key>')[1];
    final list = phone.substring(0, phone.indexOf('</array>'));
    expect(list, contains('UIInterfaceOrientationPortrait<'));
    expect(list, isNot(contains('Landscape')));

    expect(
      File('ios/Runner/AppDelegate.swift').readAsStringSync(),
      contains('supportedInterfaceOrientationsFor'),
    );
    final main = Directory('android/app/src/main')
        .listSync(recursive: true)
        .whereType<File>()
        .firstWhere((f) => f.path.endsWith('MainActivity.kt'));
    expect(
      main.readAsStringSync(),
      contains('ActivityInfo.SCREEN_ORIENTATION_PORTRAIT'),
    );
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      contains('android:enableOnBackInvokedCallback="true"'),
    );
  });
}
