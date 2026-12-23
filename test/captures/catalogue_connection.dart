import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> checkCatalogueConnection(
  WidgetTester tester,
  String prefix,
  Finder presentation,
  ValueChanged<int> setStatus,
) async {
  Future<void> capture(String state) async {
    if (!const bool.fromEnvironment('STORE_CAPTURE')) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('capture-root')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('.screenshots/menu-audit/$prefix-$state.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  await capture('before');
  setStatus(503);
  void resume() {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  resume();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 500));
  expect(
    find.text('Prices and availability may be out of date.'),
    findsOneWidget,
  );
  expect(presentation, findsOneWidget);
  await capture('offline');
  setStatus(200);
  await tester.tap(find.text('Try again'));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 500));
  expect(
    find.text('Prices and availability may be out of date.'),
    findsNothing,
  );
  await capture('restored');
  setStatus(403);
  resume();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  expect(presentation, findsNothing);
  expect(find.text('Try again'), findsOneWidget);
  await capture('refused');
  setStatus(200);
  await tester.tap(find.text('Try again'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  expect(presentation, findsOneWidget);
}
