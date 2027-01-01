import 'dart:ui' as ui;
import 'package:azaman/screens/chat/media_viewer_screen.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Android extends ImagePickerAndroid {
  MediaOptions? request;
  bool? usedPicker;

  @override
  Future<List<XFile>> getMedia({required MediaOptions options}) async {
    request = options;
    usedPicker = useAndroidPhotoPicker;
    return [];
  }
}

void main() {
  testWidgets('Gallery requests Android photo selection, not a document', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final old = ImagePickerPlatform.instance;
    final android = _Android();
    addTearDown(() => ImagePickerPlatform.instance = old);
    ImagePickerPlatform.instance = android;
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: PremiumChatInput(
                onSendFile: (_) => fail('A cancelled picker must not send'),
                onSendText: (_) {},
                onTypingChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('chat_composer_plus')));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Gallery'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(android.usedPicker, isTrue);
    expect(android.useAndroidPhotoPicker, isFalse);
    expect(android.request?.allowMultiple, isFalse);
    expect(android.request?.imageOptions.maxWidth, 2160);
    expect(android.request?.imageOptions.imageQuality, 88);
    expect(android.request?.imageOptions.requestFullMetadata, isFalse);
  });

  testWidgets(
    'a fitted photo cannot drift and a zoomed photo stops at its edges',
    (t) async {
      const viewport = Size(300, 500);
      await t.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.fromSize(
              size: viewport,
              child: const ChatPhotoViewport(
                viewport: viewport,
                pixels: Size(600, 300),
                child: ColoredBox(color: Colors.white),
              ),
            ),
          ),
        ),
      );
      final finder = find.byType(InteractiveViewer);
      final transform = t
          .widget<InteractiveViewer>(finder)
          .transformationController!;
      await t.drag(finder, const Offset(-210, 180));
      await t.pumpAndSettle();
      expect(transform.value, Matrix4.identity());
      // At 2x this landscape photo is wider but still shorter than the viewport.
      // Allow horizontal travel while keeping the letterbox centred.
      transform.value = Matrix4.diagonal3Values(2, 2, 2)
        ..setTranslationRaw(-999, -999, 0);
      expect(transform.value.storage[12], -300);
      expect(transform.value.storage[13], -250);
      transform.value = Matrix4.diagonal3Values(2, 2, 2)
        ..setTranslationRaw(999, 999, 0);
      expect(transform.value.storage[12], 0);
      expect(transform.value.storage[13], -250);
    },
  );

  testWidgets('older attachments use the decoded image to bound the pan', (
    t,
  ) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(200, 100);
    addTearDown(image.dispose);
    picture.dispose();
    const viewport = Size(300, 500);
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.fromSize(
            size: viewport,
            child: ChatPhotoViewport(
              viewport: viewport,
              pixels: null,
              child: RawImage(image: image, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
    final finder = find.byType(InteractiveViewer);
    await t.drag(finder, const Offset(75, 120));
    await t.pumpAndSettle();
    final transform = t
        .widget<InteractiveViewer>(finder)
        .transformationController!;
    transform.value = Matrix4.diagonal3Values(2, 2, 2)
      ..setTranslationRaw(-999, -999, 0);
    expect(transform.value.storage[12], -300);
    expect(transform.value.storage[13], -250);
  });
}
