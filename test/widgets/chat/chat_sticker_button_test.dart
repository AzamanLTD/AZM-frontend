// The composer's sticker button: a 48 dp target inside the field, offered only
// where the chat takes stickers, sending exactly the sticker that was chosen.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:azaman/widgets/sticker_sheet.dart';

final _button = find.byKey(const ValueKey('chat_composer_sticker'));

Widget _composer({
  void Function(String)? onSendSticker,
  ChatMessage? replyTo,
  double width = 390,
}) => ProviderScope(
  child: MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: SizedBox(
          width: width,
          child: PremiumChatInput(
            replyTo: replyTo,
            onSendText: (_) {},
            onSendSticker: onSendSticker,
            onSendFile: (_) {},
            onTypingChanged: (_) {},
          ),
        ),
      ),
    ),
  ),
);

class _FixedAuth extends AuthProvider {
  @override
  User? get user => User(
    id: '7',
    username: 'me',
    email: 'me@example.com',
    token: 'tok',
    role: 'USER',
    availableBalance: 0,
  );
  @override
  Future<void> fetchUserDetails() async {}
}

/// Records what the screen asks to send; nothing leaves the test.
class _RecordingChat extends PremiumChatNotifier {
  _RecordingChat(super.ref, super.params, this.sent);
  final List<String> sent;

  @override
  Future<void> loadMessages({bool loadMore = false}) async {
    if (loadMore) return;
    state = state.copyWith(
      messages: const [],
      isLoading: false,
      hasMore: false,
    );
  }

  @override
  bool sendSticker(
    String assetPath, {
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
  }) {
    sent.add(assetPath);
    return true;
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    SocketService.instance.rawSocketForTesting = null;
  });

  testWidgets('a chat that takes no stickers shows no button', (tester) async {
    await tester.pumpWidget(_composer());
    await _settle(tester);
    expect(_button, findsNothing);
    expect(find.byTooltip('Stickers'), findsNothing);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('at $width the button is a full 48 dp target in the field', (
      tester,
    ) async {
      await tester.pumpWidget(_composer(onSendSticker: (_) {}, width: width));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(_button), const Size(48, 48));
      expect(find.byTooltip('Stickers').hitTestable(), findsOneWidget);

      final field = tester.getRect(
        find.byKey(const ValueKey('chat_composer_field')),
      );
      final button = tester.getRect(_button);
      expect(field.height, 48);
      expect(button.left, greaterThan(field.left));
      expect(button.right, lessThanOrEqualTo(field.right));
      expect(
        button.overlaps(
          tester.getRect(find.byKey(const ValueKey('chat_composer_mic'))),
        ),
        isFalse,
      );
    });
  }

  testWidgets('choosing a sticker sends that one, once; closing sends none', (
    tester,
  ) async {
    final sent = <String>[];
    await tester.pumpWidget(_composer(onSendSticker: sent.add));
    await _settle(tester);

    await tester.tap(_button);
    await _settle(tester);
    expect(find.byType(StickerSheet), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await _settle(tester);
    expect(find.byType(StickerSheet), findsNothing);
    expect(sent, isEmpty);

    await tester.tap(_button);
    await _settle(tester);
    await tester.tap(find.byTooltip('Send Having a drink sticker'));
    await _settle(tester);
    expect(find.byType(StickerSheet), findsNothing);
    expect(sent, ['assets/stickers/packs/BoysClub-05.tgs']);
  });

  testWidgets('the tray replaces the keyboard without moving the composer', (
    t,
  ) async {
    addTearDown(t.view.resetViewInsets);
    await t.pumpWidget(_composer(onSendSticker: (_) {}));
    t.view.viewInsets = FakeViewPadding(bottom: 260 * t.view.devicePixelRatio);
    await _settle(t);
    final before = t.getCenter(_button);
    await t.tap(_button);
    await t.pump();
    for (final logical in [175.0, 80.0, 0.0]) {
      t.view.viewInsets = FakeViewPadding(
        bottom: logical * t.view.devicePixelRatio,
      );
      await _settle(t);
      expect(t.getCenter(_button).dy, closeTo(before.dy, 1));
    }
    expect(
      t.getSize(find.byKey(const ValueKey('chat_sticker_keyboard'))).height,
      260,
    );
    expect(find.byTooltip('Keyboard'), findsOneWidget);
    await t.tap(find.byTooltip('Emoji'));
    await t.pump();
    await t.tap(find.text('😂'));
    await t.pump();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '😂');
    await t.tap(find.byTooltip('Backspace'));
    await t.pump();
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await t.tap(find.byTooltip('Search stickers'));
    await _settle(t);
    await t.enterText(find.byType(TextField).last, 'drink');
    await _settle(t);
    expect(find.byTooltip('Send Having a drink sticker'), findsOneWidget);
    expect(find.byTooltip('Send Big kiss sticker'), findsNothing);
    await t.tap(find.byTooltip('Close sticker search'));
    await t.pump();
    await t.tap(_button);
    await _settle(t);
    expect(find.byType(StickerSheet), findsNothing);
  });

  testWidgets('a slow returning keyboard never drops the composer', (t) async {
    addTearDown(t.view.resetViewInsets);
    await t.pumpWidget(_composer(onSendSticker: (_) {}));
    void keyboard(double height) {
      t.view.viewInsets = FakeViewPadding(
        bottom: height * t.view.devicePixelRatio,
      );
    }

    keyboard(270);
    await _settle(t);
    final baseline = t.getCenter(_button).dy;
    await t.tap(_button);
    await t.pump();
    keyboard(0);
    await _settle(t);
    await t.tap(find.byTooltip('Emoji'));
    await t.pump();
    await t.tap(find.byTooltip('Keyboard'));
    await t.pump();
    for (final height in [25.0, 90.0, 135.0, 221.0, 270.0]) {
      keyboard(height);
      await t.pump(const Duration(milliseconds: 210));
      expect(t.getCenter(_button).dy, closeTo(baseline, 1));
    }
    expect(find.byType(StickerSheet), findsNothing);
    expect(
      t.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
  });

  testWidgets('history comes first and only a few docked stickers animate', (
    t,
  ) async {
    await t.pumpWidget(_composer(onSendSticker: (_) {}));
    await _settle(t);
    await t.tap(_button);
    await _settle(t);
    final favourites = find.byTooltip('Favourites');
    final recent = find.byTooltip('Recent');
    expect(t.getCenter(favourites).dx, lessThan(t.getCenter(recent).dx));
    expect(
      t.getCenter(recent).dx,
      lessThan(t.getCenter(find.text('Boys Club')).dx),
    );
    final tiles = t.widgetList<PersonalSticker>(find.byType(PersonalSticker));
    expect(tiles.length, greaterThan(4));
    expect(tiles.where((tile) => !tile.previewOnly), hasLength(4));
    // A static thumbnail must still support the full long-press preview.
    await t.longPress(find.byTooltip('Send Having a drink sticker'));
    await t.pump();
    expect(find.byTooltip('Add to favourites'), findsOneWidget);
    await t.tap(find.byTooltip('Close preview'));
    await _settle(t);
    await t.tap(favourites);
    await _settle(t);
    expect(
      find.text('Hold a sticker to add it to favourites.'),
      findsOneWidget,
    );
  });

  testWidgets('sending a sticker leaves a draft alone', (tester) async {
    final sent = <String>[];
    await tester.pumpWidget(_composer(onSendSticker: sent.add));
    await tester.enterText(find.byType(TextField), 'Half a thought');
    await _settle(tester);
    await tester.tap(_button);
    await _settle(tester);
    await tester.tap(find.byTooltip('Send Thumbs up sticker'));
    await _settle(tester);
    expect(sent, ['assets/stickers/packs/BoysClub-03.tgs']);
    expect(find.text('Half a thought'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('a reply to a sticker names it', (tester) async {
    await tester.pumpWidget(
      _composer(
        replyTo: ChatMessage(
          id: 's1',
          localId: 's1',
          senderId: '2',
          senderUsername: 'ama',
          isMe: false,
          text: '',
          kind: MessageKind.sticker,
          timestamp: DateTime(2025, 12, 20),
          stickerAssetPath: 'assets/stickers/static/wave.png',
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('Sticker'), findsOneWidget);
  });

  for (final (name, screen) in <(String, Widget)>[
    (
      'friend',
      const FriendChatScreen(
        friendshipId: 'fs-1',
        friendUsername: 'ama',
        friendId: 2,
      ),
    ),
    ('group', const GroupChatScreen(groupId: 'g-1')),
  ]) {
    testWidgets('the $name chat offers stickers and sends the chosen one', (
      tester,
    ) async {
      final sent = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => _FixedAuth()),
            premiumChatProvider.overrideWith(
              (ref, p) => _RecordingChat(ref, p, sent),
            ),
            groupDetailProvider.overrideWith(
              (ref, id) async => GroupSummary(
                id: id,
                name: 'Market Mamas',
                status: 'ACTIVE',
                members: const [],
                updatedAt: DateTime(2025, 12, 1),
              ),
            ),
            susuInitiationStatusProvider.overrideWith((ref, id) async => null),
          ],
          child: MaterialApp(home: screen),
        ),
      );
      await _settle(tester);
      await tester.tap(_button);
      await _settle(tester);
      await tester.tap(find.byTooltip('Send Big kiss sticker'));
      await _settle(tester);
      expect(sent, ['assets/stickers/packs/BoysClub-02.tgs']);
      for (final (pack, first) in [
        ('Boys Club', 'Laughing till I cry'),
        ('Resistance Dog', 'Ha ha'),
      ]) {
        await tester.tap(_button);
        await _settle(tester);
        await tester.ensureVisible(find.text(pack));
        await tester.tap(find.text(pack));
        await _settle(tester);
        final choice = find.byTooltip('Send $first sticker');
        await tester.tap(choice);
        await tester.tap(choice, warnIfMissed: false);
        await _settle(tester);
      }
      expect(sent, [
        'assets/stickers/packs/BoysClub-02.tgs',
        'assets/stickers/packs/BoysClub-01.tgs',
        'assets/stickers/packs/ResistanceDog-01.tgs',
      ]);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    });
  }
}
