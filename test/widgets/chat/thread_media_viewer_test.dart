import 'dart:async';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/data_use_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/chat/media_viewer_screen.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat_media_bubble.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages, replaces the native player in widget tests
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../support/fixed_tier_support.dart';

class _Member extends AuthProvider {
  @override
  User? user;
  @override
  bool get isAuthenticated => user != null;

  void select(String id) {
    user = User.fromJson({
      'id': id,
      'username': 'owner',
      'token': 'test',
      'role': 'USER',
    });
    notifyListeners();
  }
}

class _Thread extends StateNotifier<PremiumChatState>
    implements PremiumChatNotifier {
  _Thread(ChatMessage first) : super(PremiumChatState(messages: [first]));
  void remove() => state = state.copyWith(messages: []);
  void leave() => state = state.copyWith(noLongerMember: true);
  void replace(ChatMessage next) => state = state.copyWith(messages: [next]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Videos extends VideoPlayerPlatform {
  @override
  Future<void> init() async {}
  @override
  Future<int?> create(DataSource dataSource) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => const Stream.empty();
  @override
  Future<void> dispose(int playerId) async {}
}

class _File extends http.BaseClient {
  final chunks = StreamController<List<int>>(onCancel: () async {});
  bool closed = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    expect(request.url.path, '/chat/clip.mp4');
    return http.StreamedResponse(
      chunks.stream,
      200,
      contentLength: 3,
      headers: {'content-type': 'video/mp4'},
    );
  }

  @override
  void close() => closed = true;
}

void main() {
  late _Member account;
  late _Thread thread;
  late ChatMessage message;
  final viewer = find.byType(MediaViewerScreen);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    account = _Member()..select('7');
    final original = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = _Videos();
    addTearDown(() => VideoPlayerPlatform.instance = original);
  });

  Future<void> showBubble(
    WidgetTester tester, {
    bool group = false,
    bool photo = false,
    String text = '',
    DateTime? expiresAt,
  }) async {
    final params = ChatContextParams(
      context: group ? ChatContext.group : ChatContext.friend,
      contextId: 'thread-7',
    );
    message = ChatMessage(
      id: 'm1',
      localId: 'local',
      senderId: '1',
      isMe: false,
      kind: photo ? MessageKind.image : MessageKind.video,
      text: text,
      timestamp: DateTime.utc(2020),
      status: MessageStatus.sent,
      expiresAt: expiresAt,
      mediaUrl: photo ? 'art:eat:3' : 'https://example.invalid/chat/clip.mp4',
      metadata: const {
        'media': {'width': 280, 'height': 180},
      },
    );
    thread = _Thread(message);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fixedTier(AzTier.still),
          authProvider.overrideWith((_) => account),
          chatPicturesLoadProvider.overrideWith((ref) => false),
          premiumChatProvider.overrideWith((_, key) {
            expect(key, params);
            return thread;
          }),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                final rows = ref.watch(premiumChatProvider(params)).messages;
                return rows.isEmpty
                    ? const SizedBox.shrink()
                    : Center(
                        child: PremiumMessageBubble(
                          mediaThread: params,
                          message: rows.first,
                          myUserId: 7,
                        ),
                      );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<MediaViewerScreen> openVideo(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('chat_video')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    final screen = tester.widget<MediaViewerScreen>(viewer);
    expect(screen.canExport!(screen.items.single), isTrue);
    return screen;
  }

  for (final text in ['', 'A caption']) {
    testWidgets('the photo bubble carries its thread with caption "$text"', (
      tester,
    ) async {
      await showBubble(tester, photo: true, text: text);
      final bubble = tester.widget<ChatMediaBubble>(
        find.byType(ChatMediaBubble),
      );
      final source = bubble.payload.viewerSource!;
      expect(source.thread.context, ChatContext.friend);
      expect(source.owner, '7');
      expect(source.message.id, 'm1');
    });
  }

  for (final group in [false, true]) {
    testWidgets(
      'a revoked ${group ? 'group share' : 'direct save'} cancels the incomplete copy',
      (tester) async {
        await showBubble(tester, group: group, text: 'Watch this');
        final screen = await openVideo(tester);
        final action = tester
            .widgetList<IconButton>(find.byType(IconButton))
            .singleWhere(
              (b) => b.tooltip == (group ? 'Share' : 'Save to this phone'),
            );
        final file = _File();
        addTearDown(() => file.chunks.close());
        http.runWithClient(() => action.onPressed!(), () => file);
        await tester.pump();
        expect(file.chunks.hasListener, isTrue);
        file.chunks.add([1]);
        await tester.pump();
        expect(file.closed, isFalse);
        if (group) {
          thread.leave();
        } else {
          account.select('8');
          account.select('7');
        }
        // A handoff may race the first frame after losing access.
        expect(screen.canExport!(screen.items.single), isFalse);
        file.chunks.add([2]);
        await tester.pump();
        await tester.pump();
        expect(file.closed, isTrue);
        expect(file.chunks.hasListener, isFalse);
        expect(viewer, findsNothing);
        expect(find.text('This media is no longer available.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('deleting the origin revokes an already-open viewer', (
    tester,
  ) async {
    await showBubble(tester);
    final screen = await openVideo(tester);
    thread.remove();
    expect(screen.canExport!(screen.items.single), isFalse);
    await tester.pump();
    expect(viewer, findsNothing);
  });

  testWidgets(
    'a delivery update keeps the grant, a replaced file cannot reuse it',
    (tester) async {
      await showBubble(tester);
      final screen = await openVideo(tester);
      thread.replace(message.copyWith(status: MessageStatus.read));
      await tester.pump();
      expect(screen.canExport!(screen.items.single), isTrue);
      thread.replace(
        message.copyWith(mediaUrl: 'https://example.invalid/chat/other.mp4'),
      );
      expect(screen.canExport!(screen.items.single), isFalse);
      await tester.pump();
      expect(viewer, findsNothing);
    },
  );

  testWidgets('disappearing media closes before the next thread sweep', (
    tester,
  ) async {
    await showBubble(
      tester,
      expiresAt: DateTime.now().add(const Duration(seconds: 2)),
    );
    final screen = await openVideo(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(screen.canExport!(screen.items.single), isFalse);
    expect(viewer, findsNothing);
  });
}
