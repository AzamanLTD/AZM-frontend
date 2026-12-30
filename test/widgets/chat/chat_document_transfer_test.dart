import 'package:azaman/services/chat_files.dart';
import 'dart:async';
import 'dart:io';
import 'package:azaman/services/chat_document_download.dart';
import 'package:azaman/widgets/chat_media_bubble.dart';
import 'package:file/memory.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Transfer extends ValueNotifier<ChatDownloadState>
    implements ChatDocumentTransfer {
  _Transfer() : super(const ChatDownloadState(ChatDownloadPhase.idle));
  int starts = 0;
  late Completer<String?> done;
  @override
  Future<String?> download() {
    starts++;
    done = Completer<String?>();
    value = const ChatDownloadState(ChatDownloadPhase.downloading);
    return done.future;
  }

  @override
  void cancel() {
    value = const ChatDownloadState(ChatDownloadPhase.idle);
    done.complete(null);
  }
}

class _Session extends Fake implements ChatDocumentDownloads {
  @override
  bool active = true;
  final transfer = _Transfer();
  @override
  ChatDocumentTransfer forDocument({
    required String url,
    required String filename,
    String? messageId,
    int? expectedBytes,
  }) {
    expect(messageId, 'm1');
    if (filename == 'Menu.pdf') expect(expectedBytes, 1024);
    return transfer;
  }
}

class _Files extends Fake implements ChatFiles {
  final progress = ValueNotifier<double?>(null);
  @override
  ValueNotifier<double?> progressOf(String localId) {
    expect(localId, 'outgoing');
    return progress;
  }
}

void main() {
  testWidgets(
    'upload uses actual progress and never advertises open before sending',
    (tester) async {
      final files = _Files();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [chatFilesProvider.overrideWithValue(files)],
          child: MaterialApp(
            home: Scaffold(
              body: ChatMediaBubble(
                isMe: true,
                sending: ({required ink, required fill, size = 48}) =>
                    SizedBox.square(dimension: size),
                payload: const ChatMediaPayload(
                  type: 'DOCUMENT',
                  uploadId: 'outgoing',
                  caption: 'Estimate.docx',
                  file: 'local',
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Sending'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      files.progress.value = .42;
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .42,
      );
      expect(find.byTooltip('Open'), findsNothing);
    },
  );
  testWidgets(
    'extensionless URL uses the document MIME and preserves ordinary captions',
    (tester) async {
      expect(documentName('Try example.com'), isNull);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatDocumentDownloadsProvider.overrideWithValue(_Session()),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: ChatMediaBubble(
                isMe: false,
                payload: ChatMediaPayload(
                  type: 'DOCUMENT',
                  messageId: 'm1',
                  caption: 'Try example.com',
                  url: 'https://res.cloudinary.com/test/raw/upload/a',
                  mimeType: 'application/pdf',
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Document.pdf'), findsOneWidget);
    },
  );

  late _Session session;
  setUp(() => session = _Session());
  Widget card({
    bool sent = false,
    double scale = 1,
    bool Function()? canOpen,
  }) => ProviderScope(
    overrides: [chatDocumentDownloadsProvider.overrideWithValue(session)],
    child: MaterialApp(
      home: Scaffold(
        body: Center(
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: SizedBox(
              width: 224,
              child: ChatMediaBubble(
                canOpenDocument: canOpen,
                isMe: sent,
                payload: ChatMediaPayload(
                  messageId: 'm1',
                  type: 'DOCUMENT',
                  url: 'https://res.cloudinary.com/test/raw/upload/example',
                  caption: sent
                      ? 'A long guest list for the event.csv'
                      : 'Menu.pdf',
                  size: 1024,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final button = find.byKey(const ValueKey('document_action'));
  for (final rendered in [false, true]) {
    testWidgets(
      rendered
          ? 'a local PDF first page disappears as soon as the session ends'
          : 'a downloaded PDF keeps its action and badge when rendering fails',
      (tester) async {
        const url = 'https://res.cloudinary.com/test/raw/upload/menu';
        const channel = MethodChannel('azaman/phone');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var renders = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'chatPdfPreview') {
            renders++;
            if (rendered) {
              return Uint8List(
                ChatDocumentPreview.width * ChatDocumentPreview.height * 4,
              )..fillRange(
                0,
                ChatDocumentPreview.width * ChatDocumentPreview.height * 4,
                255,
              );
            }
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final fs = MemoryFileSystem();
        var requests = 0;
        final downloads = ChatDocumentDownloads(
          userId: 'member',
          temporaryDirectory: () async => fs.systemTempDirectory,
          client: () => MockClient((_) async {
            requests++;
            return http.Response('%PDF-1.4\n%%EOF', 200);
          }),
        );
        await IOOverrides.runZoned(
          () async {
            final transfer = downloads.forDocument(
              url: url,
              filename: 'Menu.pdf',
              messageId: 'm1',
            );
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  chatDocumentDownloadsProvider.overrideWithValue(downloads),
                ],
                child: const MaterialApp(
                  home: Scaffold(
                    body: ChatMediaBubble(
                      isMe: false,
                      payload: ChatMediaPayload(
                        messageId: 'm1',
                        type: 'DOCUMENT',
                        url: url,
                        caption: 'Menu.pdf',
                      ),
                    ),
                  ),
                ),
              ),
            );
            expect(requests, 0);
            expect(renders, 0);
            expect(find.byTooltip('Download'), findsOneWidget);
            final path = await tester.runAsync(transfer.download);
            expect(path, isNotNull);
            await tester.pump();
            for (var frame = 0; frame < 16 && renders == 0; frame++) {
              await tester.runAsync(() => Future<void>.delayed(Duration.zero));
              await tester.pump(const Duration(milliseconds: 16));
            }
            expect(find.byTooltip('Open'), findsOneWidget);
            expect(renders, 1);
            expect(requests, 1);
            expect(find.text('PDF'), findsOneWidget);
            expect(find.byTooltip('Open'), findsOneWidget);
            final preview = find.byKey(const ValueKey('chat-pdf-preview'));
            if (rendered) {
              for (var i = 0; i < 50 && preview.evaluate().isEmpty; i++) {
                await tester.runAsync(
                  () => Future<void>.delayed(const Duration(milliseconds: 10)),
                );
                await tester.pump();
              }
              expect(preview, findsOneWidget);
            } else {
              expect(preview, findsNothing);
            }
            await tester.runAsync(downloads.close);
            await tester.pump();
            expect(preview, findsNothing);
            expect(find.byTooltip('Open'), findsNothing);
            expect(tester.takeException(), isNull);
          },
          createFile: fs.file,
          fseGetType: (path, followLinks) =>
              fs.type(path, followLinks: followLinks),
        );
      },
    );
  }
  testWidgets(
    'a still-mounted shared document rechecks access at the tap and after download',
    (tester) async {
      var allowed = false;
      var checks = 0;
      await tester.pumpWidget(
        card(
          canOpen: () {
            checks++;
            return allowed;
          },
        ),
      );
      await tester.tap(button);
      expect(session.transfer.starts, 0);
      allowed = true;
      await tester.tap(button);
      await tester.pump();
      expect(session.transfer.starts, 1);
      final before = checks;
      allowed = false;
      session.transfer.done.complete('withdrawn.pdf');
      await tester.pump();
      expect(checks, greaterThan(before));
      expect(find.byType(SnackBar), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a local document stops opening when its session closes', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [chatDocumentDownloadsProvider.overrideWithValue(session)],
        child: const MaterialApp(
          home: Scaffold(
            body: ChatMediaBubble(
              isMe: true,
              payload: ChatMediaPayload(
                messageId: 'm1',
                type: 'DOCUMENT',
                file: 'local.pdf',
                caption: 'Menu.pdf',
              ),
            ),
          ),
        ),
      ),
    );
    final checked = Completer<FileSystemEntityType>();
    int reads = 0;
    void open() => IOOverrides.runZoned(
      tester.widget<IconButton>(button).onPressed!,
      fseGetType: (path, followLinks) {
        reads++;
        expect(path, 'local.pdf');
        return checked.future;
      },
    );
    open();
    expect(reads, 1);
    session.active = false;
    checked.complete(FileSystemEntityType.notFound);
    await tester.pump();
    expect(find.byType(SnackBar), findsNothing);
    open();
    expect(reads, 1);
    expect(session.transfer.starts, 0);
  });

  testWidgets('known and unknown totals, with cancellation and retry', (
    tester,
  ) async {
    await tester.pumpWidget(card());
    expect(find.text('PDF'), findsOneWidget);
    expect(find.byTooltip('Download'), findsOneWidget);
    final center = tester.getCenter(button);
    await tester.tap(button);
    await tester.pump();
    final transfer = session.transfer;
    expect(transfer.starts, 1);
    transfer.value = const ChatDownloadState(
      ChatDownloadPhase.downloading,
      received: 256,
    );
    await tester.pump();
    expect(find.text('256 B'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    transfer.value = const ChatDownloadState(
      ChatDownloadPhase.downloading,
      received: 256,
      total: 1024,
    );
    await tester.pump();
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .25,
    );
    expect(tester.getCenter(button), center);
    await tester.tap(find.byTooltip('Cancel download'));
    await tester.pump();
    expect(find.byTooltip('Download'), findsOneWidget);
    transfer.value = const ChatDownloadState(
      ChatDownloadPhase.failed,
      error: 'Incomplete download.',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Retry'));
    await tester.pump();
    expect(transfer.starts, 2);
  });
  testWidgets(
    'a reused row can start a new session before the old read finishes',
    (tester) async {
      await tester.pumpWidget(card());
      await tester.tap(button);
      await tester.pump();
      final old = session.transfer;
      session = _Session();
      await tester.pumpWidget(card());
      await tester.tap(button);
      await tester.pump();
      expect(session.transfer.starts, 1);
      old.done.complete(null);
      await tester.pump();
      expect(find.byTooltip('Cancel download'), findsOneWidget);
      await tester.tap(button);
      await tester.pump();
    },
  );

  testWidgets('outgoing CSV remains readable and tappable at double scale', (
    tester,
  ) async {
    session.transfer.value = const ChatDownloadState(
      ChatDownloadPhase.ready,
      total: 1024,
      received: 1024,
      path: 'file.csv',
    );
    await tester.pumpWidget(card(sent: true, scale: 2));
    expect(find.text('CSV'), findsOneWidget);
    expect(find.byTooltip('Open'), findsOneWidget);
    expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  });
}
