import 'dart:io';

import 'package:azaman/widgets/captured_media.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

void main() {
  testWidgets('crop and draw export only the reviewed area after Send', (
    t,
  ) async {
    final bytes = img.encodePng(img.Image(width: 400, height: 400));
    final file = XFile.fromData(bytes, mimeType: 'image/png', name: 'test.png');
    final directory = Directory.systemTemp.createTempSync('az-chat-edit-');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      directory.deleteSync(recursive: true);
    });
    XFile? result;
    bool? sent;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                sent = await confirmChatCapture(
                  context,
                  file,
                  false,
                  onEdited: (edit) => result = edit,
                );
              },
              child: const Text('Preview'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Preview'));
    final surface = find.byKey(const ValueKey('chat-photo-surface'));
    Future<void> waitFor(bool Function() ready) async {
      for (int i = 0; i < 80 && !ready(); i++) {
        await t.pump(const Duration(milliseconds: 100));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(ready(), isTrue);
      await t.pumpAndSettle();
    }

    await waitFor(() => t.any(surface));
    await t.tap(find.byTooltip('Crop photo'));
    await t.pump();
    final bounds = t.getRect(surface);
    final drag = await t.startGesture(bounds.topLeft);
    await drag.moveTo(bounds.center);
    await drag.up();
    await t.pump();
    await t.tap(find.byTooltip('Draw on photo'));
    await t.pump();
    await t.tap(find.byTooltip('Red ink'));
    await t.pump();
    await t.drag(surface, const Offset(75, 0));
    await t.pump();
    await t.tap(find.byTooltip('Undo edit'));
    await t.pump();
    await t.drag(surface, const Offset(75, 0));
    await t.pump();
    expect(result, isNull);
    expect(directory.listSync(), isEmpty);
    await t.tap(find.text('Send photo'));
    await waitFor(() => sent == true);
    final edited = img.decodePng(File(result!.path).readAsBytesSync())!;
    expect(edited.width, closeTo(200, 1));
    expect(edited.height, closeTo(200, 1));
    expect(edited.getPixel(110, 100).r, greaterThan(200));
    expect(edited.getPixel(20, 20).r, 0);
    expect(await file.readAsBytes(), bytes);
  });
}
