import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:azaman/screens/story_editor_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/captured_media.dart';

class _Upload extends ApiClient {
  bool accepted = false;
  final uploads = <http.MultipartRequest>[];
  @override
  Future<http.Response> multipart(
    String endpoint,
    http.MultipartRequest request, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    expect(endpoint, '/stories');
    uploads.add(request);
    return accepted
        ? http.Response('{"success":true,"story":{"id":9}}', 201)
        : http.Response('{"success":false}', 400);
  }
}

void main() {
  testWidgets('closing a chat photo preview never confirms send', (
    tester,
  ) async {
    final bytes = File(
      'assets/visual/vehicles/van_hiace_albedo.png',
    ).readAsBytesSync();
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await confirmChatCapture(
                  context,
                  XFile.fromData(
                    bytes,
                    mimeType: 'image/png',
                    name: 'chat.png',
                  ),
                  false,
                );
              },
              child: const Text('Select photo'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Select photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Send photo'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  test('camera content types use the picked file even on blob URLs', () {
    expect(
      captureType(XFile('blob:opaque', mimeType: 'video/webm'))?.type,
      'video',
    );
    expect(captureType(XFile('clip.MOV'))?.subtype, 'quicktime');
    expect(captureType(XFile('photo.jpeg'))?.type, 'image');
    expect(captureType(XFile('notes.txt')), isNull);
  });
  testWidgets('only a confirmed upload closes the edited story', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final api = _Upload();
    var posts = 0;
    final bytes = File(
      'assets/visual/vehicles/van_hiace_albedo.png',
    ).readAsBytesSync();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: StoryEditorScreen(
            mediaFile: XFile.fromData(
              bytes,
              name: 'image.png',
              mimeType: 'image/png',
            ),
            onPublish: () => posts++,
          ),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
      if (find
          .byType(RawImage)
          .evaluate()
          .any((e) => (e.widget as RawImage).image != null)) {
        break;
      }
    }
    await tester.pump();
    expect(api.uploads, isEmpty);
    for (final success in [false, true]) {
      api.accepted = success;
      await tester.tap(find.text('Publish'));
      await tester.pump();
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
        if (api.uploads.length == (success ? 2 : 1)) break;
      }
      await tester.pump();
      expect(api.uploads.length, success ? 2 : 1);
      expect(posts, success ? 1 : 0);
      expect(api.uploads.last.files.single.contentType.toString(), 'image/png');
      expect(api.uploads.last.files.single.field, 'file');
    }
    await tester.pumpAndSettle();
  });
}
