import 'dart:async';
import 'package:azaman/providers/notification_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/theme/media_shadow.dart';
import 'package:azaman/widgets/chat/chat_preview.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:azaman/widgets/chat/preview_identity.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/widgets/azaman_send_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/chat_server_fake.dart';

class _PreviewMember extends SignedInMember {
  bool _pending = false;
  @override
  bool get sessionUnconfirmed => _pending;
  void setPending(bool pending) {
    _pending = pending;
    notifyListeners();
  }
}

class _Api extends ApiClient {
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => http.Response('{"notifications":[]}', 200);
}

void main() {
  test('only a trusted sender portrait can be used, without loading an inbox', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    const photo =
        'https://res.cloudinary.com/example/image/upload/v1/azaman/users/avatars/sam.jpg';
    const data = {
      'type': 'GROUP_CHAT',
      'groupId': 'g1',
      'senderId': '43',
      'senderName': 'Sam',
    };
    final sender = previewIdentity(container, {
      ...data,
      'senderPhotoUrl': photo,
    }, 'Lunch');
    expect(sender, (name: 'Sam', photo: photo));
    expect(container.exists(friendProvider), isFalse);
    for (final bad in [
      'https://res.cloudinary.com/example/image/upload/v1/azaman/proofs/sam.jpg',
      'https://unrelated.invalid/uploads/avatars/sam.jpg',
      '/uploads/avatars/../proofs/sam.jpg',
      'https:/uploads/avatars/sam.jpg',
      'https://lh3.googleusercontent.com.evil.invalid/a/a',
      'https://lh3.googleusercontent.com/a/other?url=photo',
      '',
    ]) {
      expect(
        previewIdentity(container, {
          ...data,
          'senderPhotoUrl': bad,
        }, 'Lunch').photo,
        isNull,
      );
    }
    expect(
      previewIdentity(container, {
        'type': 'GROUP_CHAT',
        'groupId': 'g1',
        'senderPhotoUrl': photo,
      }, 'Lunch'),
      (name: 'Lunch', photo: null),
    );
  });

  testWidgets(
    'a warm inbox fallback must match the sender and the conversation',
    (t) async {
      prepareChat();
      useSecureStorage({});
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          apiClientProvider.overrideWithValue(_Api()),
        ],
      );
      addTearDown(container.dispose);
      const url = 'https://lh3.googleusercontent.com/a-/abc=s96-c';
      container.read(friendProvider).friends = [
        {
          'friendshipId': 'f',
          'friend': {'id': 8, 'profilePictureUrl': url},
        },
      ];
      String? photo(String id, String sender) => previewIdentity(container, {
        'type': 'FRIEND_CHAT',
        'friendshipId': id,
        'senderId': sender,
      }, 'Ama').photo;
      expect(photo('f', '8'), url);
      expect(photo('other', '8'), isNull);
      expect(photo('f', '12'), isNull);
    },
  );

  testWidgets('an open reply disappears when the same member must reconfirm', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    prepareChat();
    useSecureStorage({});
    ChatSounds.debugPlayer = (cue) async {};
    addTearDown(() {
      SocketService.instance.rawSocketForTesting = null;
      ChatPreviews.clear();
      ChatSounds.resetForTesting();
    });
    final member = _PreviewMember();
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => member),
          apiClientProvider.overrideWithValue(_Api()),
        ],
        child: MaterialApp(navigatorKey: nav, home: const Scaffold()),
      ),
    );
    ChatPreviews.show(
      nav.currentContext!,
      intendedFor: '$me',
      title: 'Ama',
      body: 'Hello',
      data: {
        'type': 'FRIEND_CHAT',
        'friendshipId': 'f1',
        'messageId': 'reauth',
      },
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ChatPreviewBanner), const Offset(0, 72));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Private draft');
    member.setPending(true);
    await tester.pumpAndSettle();
    expect(find.byType(ChatPreviewBanner), findsNothing);
    expect(find.text('Private draft'), findsNothing);
    member.setPending(false);
    await tester.pumpAndSettle();
    expect(find.byType(ChatPreviewBanner), findsNothing);
  });

  testWidgets(
    'previews belong to this account and never cover its open conversation',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      prepareChat();
      useSecureStorage({});
      final heard = <ChatCue>[];
      ChatSounds.debugPlayer = (cue) async => heard.add(cue);
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => SignedInMember()),
            apiClientProvider.overrideWithValue(_Api()),
          ],
          child: MaterialApp(
            navigatorKey: nav,
            home: const Scaffold(body: Text('Marketplace')),
          ),
        ),
      );
      final ctx = nav.currentContext!;
      final route = ModalRoute.of(tester.element(find.text('Marketplace')));
      void show(String id, {String? owner, String body = 'New message'}) =>
          ChatPreviews.show(
            ctx,
            intendedFor: owner ?? '$me',
            title: 'Ama',
            body: body,
            data: {
              'type': 'FRIEND_CHAT',
              'friendshipId': 'f1',
              'messageId': id,
              'content': 'private words',
            },
          );
      addTearDown(() {
        SocketService.instance.rawSocketForTesting = null;
        ChatPreviews.clear();
        ChatSounds.resetForTesting();
        OpenConversations.left('friend:f1', route);
      });
      show('a', owner: '8');
      OpenConversations.entered('friend:f1', route);
      show('b');
      await tester.pump();
      expect(find.byType(ChatPreviewBanner), findsNothing);
      expect(heard, isEmpty);
      OpenConversations.left('friend:f1', route);
      show('c');
      show('c', body: 'duplicate');
      await tester.pumpAndSettle();
      expect(find.text('New message'), findsOneWidget);
      final avatar = tester.widget<AzAvatar>(find.byType(AzAvatar));
      expect(avatar.name, 'Ama');
      expect(avatar.imageUrl, isNull);
      expect(find.byTooltip('Dismiss notification'), findsNothing);
      expect(find.byType(IconButton), findsNothing);
      expect(find.text('private words'), findsNothing);
      expect(find.text('duplicate'), findsNothing);
      expect(heard, [ChatCue.incoming]);
      expect(find.text('Reply'), findsNothing);
      await tester.drag(find.byType(ChatPreviewBanner), const Offset(0, 72));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'On my way');
      show('d', body: 'Do not interrupt');
      await tester.pump(const Duration(seconds: 8));
      expect(find.text('On my way'), findsOneWidget);
      expect(find.text('Do not interrupt'), findsNothing);
      expect(find.text('Marketplace'), findsOneWidget);
      await tester.fling(find.text('Ama'), const Offset(0, -100), 950);
      await tester.pumpAndSettle();
      expect(find.byType(ChatPreviewBanner), findsNothing);
      final container = ProviderScope.containerOf(ctx, listen: false);
      final retained = container.read(notificationProvider);
      expect(retained, hasLength(1));
      expect(retained.single.body, 'Do not interrupt');
      await container.read(notificationProvider.notifier).fetchNotifications();
      expect(container.read(notificationProvider).single.title, 'Ama');
      ChatPreviews.show(
        ctx,
        intendedFor: '$me',
        title: 'Sensitive name',
        body: 'Sensitive body',
        data: {
          'type': 'FRIEND_CHAT',
          'friendshipId': 'f1',
          'messageId': 'private',
          'privateDelivery': '1',
          'senderName': 'Sensitive name',
        },
      );
      await tester.pumpAndSettle();
      expect(find.text('Sensitive name'), findsNothing);
      expect(find.text('Sensitive body'), findsNothing);
      final generic = tester.widget<AzAvatar>(find.byType(AzAvatar));
      expect(generic.name, 'Azaman');
      expect(generic.imageUrl, isNull);
      expect(container.read(notificationProvider).single.title, 'Azaman');
      expect(container.read(notificationProvider).single.body, 'New message');
      show('e');
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.byType(ChatPreviewBanner), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    },
  );

  testWidgets(
    'pulling down a private alert opens the chat without a plain reply',
    (tester) async {
      var opened = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            children: [
              ChatPreviewBanner(
                tier: AzTier.still,
                privateDelivery: true,
                title: 'Azaman',
                body: 'New message',
                onDismiss: () {},
                onOpen: () => opened++,
                onEdit: () => fail('Private reply opened a plain editor'),
                reply: (_) async => false,
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ChatPreviewBanner), const Offset(0, 72));
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(find.byType(TextField), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final tier in AzTier.values) {
    testWidgets('$tier previews time out, open on tap and dismiss upward', (
      tester,
    ) async {
      int opened = 0, closed = 0;
      Future<void> mount(int id) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Stack(
              children: [
                ChatPreviewBanner(
                  key: ValueKey(id),
                  tier: tier,
                  title: 'Yaw',
                  body: 'Meet at five?',
                  onOpen: () => opened++,
                  onDismiss: () => closed++,
                  onEdit: () {},
                  reply: (_) async => true,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await mount(1);
      final surface = find.byKey(const ValueKey('preview-surface'));
      final frame =
          tester.widget<DecoratedBox>(surface).decoration as BoxDecoration;
      expect(frame.border, isNull);
      expect(frame.boxShadow, mediaShadow);
      expect(
        tester
            .widget<Material>(
              find
                  .descendant(of: surface, matching: find.byType(Material))
                  .first,
            )
            .elevation,
        0,
      );
      await tester.tap(find.text('Meet at five?'));
      expect(opened, 1);
      await tester.tap(find.byType(AzAvatar));
      expect(opened, 2);
      await mount(2);
      await tester.fling(find.text('Yaw'), const Offset(0, -110), 1000);
      await tester.pumpAndSettle();
      expect(closed, 1);
      await mount(3);
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(closed, 2);
    });
  }
  testWidgets(
    'reply stays in place through refusal and a double tap makes one submission',
    (tester) async {
      final pending = Completer<bool>();
      final sent = <String>[];
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeProvider.getThemeData(AzamanTheme.dark),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              viewInsets: EdgeInsets.only(bottom: 210),
              textScaler: TextScaler.linear(2),
            ),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 320,
                height: 568,
                child: Stack(
                  children: [
                    ChatPreviewBanner(
                      tier: AzTier.still,
                      title: 'A very long name',
                      body: 'Meet me at the park later',
                      onOpen: () {},
                      onDismiss: () => closed = true,
                      onEdit: () {},
                      reply: (text) async {
                        sent.add(text);
                        return pending.future;
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Reply'), findsNothing);
      final face = tester.getRect(find.byType(AzAvatar));
      await tester.drag(find.byType(ChatPreviewBanner), const Offset(0, 72));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(AzAvatar)), face);
      expect(
        tester.widget<Text>(find.text('Meet me at the park later')).maxLines,
        2,
      );
      final field = find.byType(TextField);
      expect(
        tester.widget<TextField>(field).textCapitalization,
        TextCapitalization.sentences,
      );
      expect(find.byType(AzAvatar), findsOneWidget);
      expect(find.byType(IconButton), findsNothing);
      final decoration = tester
          .widget<InputDecorator>(find.byType(InputDecorator))
          .decoration;
      expect(decoration.focusedBorder, InputBorder.none);
      expect(decoration.enabledBorder, InputBorder.none);
      expect(decoration.focusedErrorBorder, InputBorder.none);
      expect(decoration.filled, isFalse);
      await tester.enterText(field, '   ');
      await tester.tap(find.byType(AzamanSendButton));
      expect(sent, isEmpty);
      await tester.enterText(field, ' Hello  ');
      await tester.tap(find.byType(AzamanSendButton));
      await tester.tap(find.byType(AzamanSendButton));
      expect(sent, ['Hello']);
      pending.complete(false);
      await tester.pumpAndSettle();
      expect(closed, isFalse);
      expect(find.text(' Hello  '), findsOneWidget);
      expect(find.textContaining('Couldn’t confirm'), findsOneWidget);
      expect(
        tester
            .widget<InputDecorator>(find.byType(InputDecorator))
            .decoration
            .errorText,
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
