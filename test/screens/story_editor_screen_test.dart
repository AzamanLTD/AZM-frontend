// The story editor: edits are kept, stay in place, and publish as previewed.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:azaman/screens/story_creation_screen.dart';
import 'package:azaman/screens/story_editor_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/captured_media.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _photoPath = 'assets/visual/vehicles/van_hiace_albedo.png';

class _Upload extends ApiClient {
  Object answer = http.Response('{"success":true,"story":{"id":9}}', 201);
  final uploads = <http.MultipartRequest>[];

  /// The server keeps a story for close friends; these are they.
  List<int>? close;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    final ids = close;
    if (ids == null || endpoint != '/stories/close-friends') {
      throw ApiException(message: 'No', statusCode: 404);
    }
    return http.Response(
      '{"success":true,"forStories":true,'
      '"data":[${ids.map((id) => '{"id":$id}').join(',')}]}',
      200,
    );
  }

  @override
  Future<http.Response> multipart(
    String endpoint,
    http.MultipartRequest request, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    uploads.add(request);
    final next = answer;
    if (next is http.Response) return next;
    throw next;
  }
}

final _canvas = find.byKey(const ValueKey('story-canvas'));
final _doodle = find.byKey(const ValueKey('story-doodle'));

Future<void> _open(WidgetTester tester, _Upload api, Widget screen) async {
  SharedPreferences.setMockInitialValues({});
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push<void>(MaterialPageRoute(builder: (_) => screen)),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  // The photo is decoded in real time, so real waits and pumps alternate.
  for (var i = 0; i < 80; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
    if (find
        .byType(RawImage)
        .evaluate()
        .any((e) => (e.widget as RawImage).image != null)) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

Future<_Upload> _openEditor(WidgetTester tester, {List<int>? close}) async {
  final api = _Upload()..close = close;
  await _open(
    tester,
    api,
    StoryEditorScreen(
      mediaFile: XFile.fromData(
        File(_photoPath).readAsBytesSync(),
        name: 'image.png',
        mimeType: 'image/png',
      ),
      onPublish: () {},
    ),
  );
  return api;
}

/// Presses Publish (or a sheet's confirm) and waits for the upload.
Future<void> _waitForUploads(WidgetTester tester, _Upload api, int n) async {
  await tester.pump();
  for (var i = 0; i < 120 && api.uploads.length < n; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(api.uploads, hasLength(n));
  await tester.pumpAndSettle();
}

/// Where [finder] sits on the canvas, as a share of the canvas.
Offset _place(WidgetTester tester, Finder finder) {
  final canvas = tester.getRect(_canvas);
  final at = tester.getCenter(finder) - canvas.topLeft;
  return Offset(at.dx / canvas.width, at.dy / canvas.height);
}

bool _canUndo(WidgetTester tester) =>
    tester
        .widget<IconButton>(
          find.widgetWithIcon(IconButton, HugeIconsStroke.undo02),
        )
        .onPressed !=
    null;

void main() {
  testWidgets('text typed on a phone is kept when the canvas is tapped', (
    tester,
  ) async {
    await _openEditor(tester);
    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField), 'Akwaaba');
    await tester.tapAt(tester.getBottomLeft(_canvas) + const Offset(20, -20));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(
      find.descendant(of: _canvas, matching: find.text('Akwaaba')),
      findsOneWidget,
    );
  });

  testWidgets('text can be edited, removed and brought back', (tester) async {
    await _openEditor(tester);
    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Akwaba');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Akwaba'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit text'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Akwaaba');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Akwaba'), findsNothing);
    expect(find.text('Akwaaba'), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Akwaaba'), findsNothing);
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Akwaaba'), findsOneWidget);
  });

  testWidgets('opening a tool never moves an edit against the photo', (
    tester,
  ) async {
    await _openEditor(tester);
    await tester.tap(find.text('Sticker'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('🔥'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final sticker = find.descendant(of: _canvas, matching: find.text('🔥'));
    final preview = find.byKey(const ValueKey('story-preview'));
    final height = tester.getSize(preview).height;
    final before = _place(tester, sticker);

    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    // The tool really did take room from the preview.
    expect(tester.getSize(preview).height, lessThan(height));
    final during = _place(tester, sticker);
    expect(during.dx, moreOrLessEquals(before.dx, epsilon: 0.002));
    expect(during.dy, moreOrLessEquals(before.dy, epsilon: 0.002));
  });

  testWidgets('a moved sticker is one undo step', (tester) async {
    await _openEditor(tester);
    await tester.tap(find.text('Sticker'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('🔥'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final sticker = find.descendant(of: _canvas, matching: find.text('🔥'));
    final start = _place(tester, sticker);
    await tester.timedDrag(
      sticker,
      const Offset(0, 150),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(_place(tester, sticker).dy, greaterThan(start.dy + 0.1));

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(
      _place(tester, sticker).dy,
      moreOrLessEquals(start.dy, epsilon: 0.002),
    );
    expect(_canUndo(tester), isTrue);
  });

  testWidgets('each line keeps its colour, and undo takes back one line', (
    tester,
  ) async {
    await _openEditor(tester);
    expect(_canUndo(tester), isFalse);
    await tester.tap(find.text('Draw'));
    await tester.pumpAndSettle();
    await tester.dragFrom(
      tester.getCenter(_canvas) - const Offset(60, 60),
      const Offset(80, 0),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('story-ink-Red')));
    await tester.pump();
    await tester.dragFrom(tester.getCenter(_canvas), const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(
      _doodle,
      paints
        ..path(color: const Color(0xFFFFFFFF))
        ..path(color: const Color(0xFFFF0000)),
    );

    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(_doodle, paints..path(color: const Color(0xFFFFFFFF)));
    expect(_doodle, isNot(paints..path(color: const Color(0xFFFF0000))));
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(_doodle, findsNothing);
  });

  testWidgets('leaving with edits asks first, and without edits does not', (
    tester,
  ) async {
    await _openEditor(tester);
    await tester.tap(find.text('Draw'));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(_canvas));
    await tester.pumpAndSettle();
    expect(_doodle, findsOneWidget);

    // Back closes the tool first, then asks.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Publish'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard this story?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(_doodle, findsOneWidget);

    await tester.tap(find.byTooltip('Close editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(StoryEditorScreen), findsNothing);

    await _openEditor(tester);
    await tester.tap(find.byTooltip('Close editor'));
    await tester.pumpAndSettle();
    expect(find.text('Discard this story?'), findsNothing);
    expect(find.byType(StoryEditorScreen), findsNothing);
  });

  testWidgets('a photo is published at 1080 by 1920 whatever the phone', (
    tester,
  ) async {
    final api = await _openEditor(tester);
    await tester.tap(find.text('Publish'));
    await _waitForUploads(tester, api, 1);
    final bytes = (await tester.runAsync(
      () => api.uploads.single.files.single.finalize().toBytes(),
    ))!;
    // Width and height from the PNG header.
    final header = ByteData.sublistView(bytes, 16, 24);
    expect(header.getUint32(0), 1080);
    expect(header.getUint32(4), 1920);
  });

  testWidgets('a refusal keeps the edits and can be retried at once', (
    tester,
  ) async {
    final api = await _openEditor(tester);
    api.answer = ApiException(message: 'no', statusCode: 413);
    await tester.tap(find.text('Publish'));
    await _waitForUploads(tester, api, 1);
    expect(find.textContaining('file is too large'), findsOneWidget);
    await tester.tap(find.text('Publish'));
    await _waitForUploads(tester, api, 2);
    expect(find.text('Post again?'), findsNothing);
  });

  testWidgets('an unconfirmed story is not sent again without asking', (
    tester,
  ) async {
    final api = await _openEditor(tester);
    api.answer = TimeoutException('slow');
    await tester.tap(find.text('Publish'));
    await _waitForUploads(tester, api, 1);
    expect(find.textContaining('could not confirm'), findsOneWidget);

    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    expect(find.text('Post again?'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(api.uploads, hasLength(1));

    api.answer = http.Response('{"success":true,"story":{"id":9}}', 201);
    await tester.tap(find.text('Publish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Post again'));
    await _waitForUploads(tester, api, 2);
    expect(find.text('Posted'), findsOneWidget);
  });

  testWidgets('a story can be kept for close friends', (tester) async {
    final api = await _openEditor(tester, close: [3]);
    await tester.tap(find.text('All friends'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close friends'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Publish'));
    await _waitForUploads(tester, api, 1);
    expect(api.uploads.single.fields, {'audience': 'CLOSE_FRIENDS'});
  });

  testWidgets('the caption editor offers only what is really sent', (
    tester,
  ) async {
    final api = _Upload();
    await _open(
      tester,
      api,
      StoryCreationScreen(mediaFile: File(_photoPath), isVideo: false),
    );
    expect(find.byType(CapturedMedia), findsOneWidget);
    expect(find.text('Boost (AZM)'), findsNothing);
    expect(find.text('Link to my store'), findsNothing);

    await tester.enterText(find.byType(TextField), 'Lunch');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Lunch'), findsOneWidget);

    await tester.tap(find.text('Post Story'));
    await _waitForUploads(tester, api, 1);
    expect(api.uploads.single.fields, {'caption': 'Lunch'});
    expect(api.uploads.single.files.single.contentType.toString(), 'image/png');
    expect(find.byType(StoryCreationScreen), findsNothing);
  });
}
