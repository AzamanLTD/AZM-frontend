// A story of the member's own, from Publish to the feed: in their ring at
// once, honest about where it stands, and still sending after the editor has
// closed.
import 'dart:async';
import 'dart:io';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/screens/story_creation_screen.dart';
import 'package:azaman/screens/story_editor_screen.dart';
import 'package:azaman/screens/story_viewer_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/stories/story_rail_compact.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/chat_server_fake.dart' show useSecureStorage;

const _photoPath = 'assets/visual/vehicles/van_hiace_albedo.png';

class _Api extends ApiClient {
  final uploads = <http.MultipartRequest>[];
  Completer<http.Response> answer = Completer();

  @override
  Future<http.Response> multipart(
    String endpoint,
    http.MultipartRequest request, {
    Duration timeout = const Duration(seconds: 60),
  }) {
    uploads.add(request);
    return answer.future;
  }
}

class _Feed extends StoryFeedNotifier {
  _Feed(this.next) {
    state = AsyncValue.data(next);
  }
  List<StoryGroup> next;
  int loads = 0;

  @override
  Future<void> load() async {
    loads++;
    state = AsyncValue.data(next);
  }
}

void main() {
  late _Api api;
  late _Feed feed;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    useSecureStorage({});
  });

  Future<void> pumpRail(WidgetTester tester) async {
    api = _Api(); // here, so its answers keep the test's own clock
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          storyFeedProvider.overrideWith((ref) => feed = _Feed(const [])),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  StoryRailCompact(onTap: () {}),
                  StoryRailStrip(
                    onOpenGroup: (groups, i) => StoryViewerScreen.open(
                      context,
                      groups: groups,
                      initialGroupIndex: i,
                    ),
                    onCreate: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => StoryCreationScreen(
                          mediaFile: File(_photoPath),
                          isVideo: false,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Real time for file reads and picture decoding, between frames.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 120 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(done(), isTrue);
  }

  Future<void> publish(WidgetTester tester) async {
    await pumpRail(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^My story story')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final post = find.widgetWithText(ElevatedButton, 'Post Story');
    await until(
      tester,
      () => tester.widget<ElevatedButton>(post).onPressed != null,
    );
    await tester.enterText(find.byType(TextField), 'Lunch');
    await tester.tap(post);
    await until(tester, () => api.uploads.isNotEmpty);
    await tester.pumpAndSettle();
  }

  Future<void> openMine(WidgetTester tester, String status) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^Your story\\. $status')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(StoryViewerScreen), findsOneWidget);
  }

  testWidgets('the ring shows it sending while the page is already closed', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await publish(tester);
    expect(find.byType(StoryCreationScreen), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp(r'^Your story\. Sending')),
      findsOneWidget,
    );
    expect(find.text('Sending'), findsNWidgets(2), reason: 'row and stack');
    expect(feed.loads, 0);

    await openMine(tester, 'Sending');
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('Sending'), findsOneWidget);
    expect(find.text('Posted'), findsNothing);
    expect(find.text('Try again'), findsNothing);

    // Confirmed while it is being watched.
    feed.next = [
      StoryGroup(
        authorId: 0,
        authorUsername: 'me',
        hasUnseen: false,
        isBoosted: false,
        stories: [
          StoryItem.fromJson({'id': 9, 'mediaUrl': '', 'seen': true}),
        ],
      ),
    ];
    api.answer.complete(
      http.Response('{"success":true,"story":{"id":9}}', 201),
    );
    await tester.pump();
    await tester.pump();
    expect(feed.loads, 1);
    expect(find.text('Posted'), findsOneWidget);
    await tester.tap(find.byTooltip('Close stories'));
    await tester.pumpAndSettle();
    expect(find.text('Sending'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^me story')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a refused story stays, waits, and can be tried again', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await publish(tester);
    api.answer.completeError(ApiException(message: 'no', statusCode: 429));
    await tester.pump();
    await tester.pump();
    api.answer = Completer();
    expect(find.text('Not posted'), findsNWidgets(2));

    await openMine(tester, 'Not posted');
    expect(find.textContaining('Your story was not posted'), findsOneWidget);
    // It does not run past the member: a story lasts five seconds.
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('Try again'), findsOneWidget);
    expect(
      tester.getSize(find.widgetWithText(TextButton, 'Try again')).height,
      greaterThanOrEqualTo(44),
    );

    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.text('Post again?'), findsNothing, reason: 'it was refused');
    expect(find.text('Sending'), findsOneWidget);
    expect(api.uploads, hasLength(2));
    expect(api.uploads.last.fields, {'caption': 'Lunch'});
    semantics.dispose();
  });

  testWidgets('an unconfirmed story asks before it is sent twice', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await publish(tester);
    api.answer.completeError(TimeoutException('slow'));
    await tester.pump();
    await tester.pump();
    await openMine(tester, 'Not confirmed');
    expect(find.textContaining('could not confirm'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Post again?'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(api.uploads, hasLength(1));

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('may already be posted'), findsOneWidget);
    await tester.tap(
      find.widgetWithText(ElevatedButton, 'Delete').hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(find.byType(StoryViewerScreen), findsNothing);
    expect(find.text('Not confirmed'), findsNothing);
    semantics.dispose();
  });

  testWidgets('the editor hands an edited story over and never says posted', (
    tester,
  ) async {
    api = _Api();
    var sending = 0;
    var confirmed = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: StoryEditorScreen(
            mediaFile: XFile.fromData(
              File(_photoPath).readAsBytesSync(),
              name: 'image.png',
              mimeType: 'image/png',
            ),
            onPublish: () => confirmed++,
            onSending: () => sending++,
          ),
        ),
      ),
    );
    await until(
      tester,
      () => find
          .byType(RawImage)
          .evaluate()
          .any((e) => (e.widget as RawImage).image != null),
    );
    await tester.pump();
    expect(sending, 0);
    await tester.tap(find.text('Publish'));
    await until(tester, () => api.uploads.isNotEmpty);
    expect(sending, 1);
    final outbox = ProviderScope.containerOf(
      tester.element(find.byType(StoryEditorScreen)),
    ).read(storyOutboxProvider);
    expect(outbox.items.single.status, 'Sending');
    api.answer.complete(
      http.Response('{"success":true,"story":{"id":9}}', 201),
    );
    await tester.pump();
    await tester.pump();
    expect(outbox.items.single.storyId, '9');
    expect((sending, confirmed), (1, 0), reason: 'the host closes once');
    expect(find.text('Posted'), findsNothing);
  });

  test('stories on screen stay there while newer ones are fetched', () async {
    final notifier = StoryFeedNotifier();
    addTearDown(notifier.dispose);
    const mine = <StoryGroup>[];
    notifier.state = const AsyncValue.data(mine);
    final loading = notifier.load();
    expect(notifier.state.isLoading, isTrue);
    expect(notifier.state.valueOrNull, same(mine));
    // The test client answers 400: a failure, not an empty feed.
    await loading;
    expect(notifier.state.hasError, isTrue);
    expect(notifier.state.valueOrNull, same(mine));
  });
}
