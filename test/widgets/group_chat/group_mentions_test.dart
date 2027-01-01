import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/widgets/chat/chat_link_text.dart';
import 'package:azaman/widgets/group_chat/group_mentions.dart';
import 'package:flutter/material.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:flutter_test/flutter_test.dart';

GroupMember _member(
  int id,
  String handle, {
  bool left = false,
  int joined = 1,
}) => GroupMember(
  id: 'member-$id',
  userId: id,
  username: handle,
  displayName: 'Display',
  role: 'MEMBER',
  joinedAt: DateTime(2026, 2, joined),
  removedAt: left ? DateTime(2026, 2, 2) : null,
);

List<String> _tags(InlineSpan span) {
  final tags = <String>[];
  span.visitChildren((item) {
    if (item is TextSpan && item.style?.backgroundColor != null) {
      tags.add(item.text!);
      expect(item.recognizer, isNull);
    }
    return true;
  });
  return tags;
}

void main() {
  testWidgets(
    'each reader sees their own saved name or the public name, never a rewritten message',
    (t) async {
      const source = 'Hi @ESI, @ama. x@esi.org https://example.org/@esi';
      const body = ChatLinkText(source, style: TextStyle(color: Colors.black));
      final members = [_member(1, 'esi'), _member(2, 'ama')];
      final handles = GroupMentions.index(members);
      Future<void> show(Map<int, String?> contacts) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 180,
                  child: MediaQuery(
                    data: const MediaQueryData(
                      textScaler: TextScaler.linear(2),
                    ),
                    child: GroupMentions(
                      handles: handles,
                      people: GroupMentions.profiles(
                        members,
                        handles,
                        contacts,
                      ),
                      sentAt: DateTime(2026, 2, 3),
                      child: body,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
      }

      await show(
        mentionContacts([
          {
            'friend': {'id': 1},
            'nickname': ' My sister ',
          },
          {'friendId': 2, 'blockedByMe': true, 'nickname': 'Hidden'},
        ], {}),
      );
      expect(find.byType(MentionPill), findsOneWidget);
      expect(find.text('My sister'), findsOneWidget);
      expect(find.text('Hidden'), findsNothing);
      expect(t.widget<ChatAvatar>(find.byType(ChatAvatar)).name, 'My sister');
      expect(t.widget<MentionPill>(find.byType(MentionPill)).token, '@ESI');
      await show({});
      expect(find.byType(MentionPill), findsNWidgets(2));
      expect(find.text('My sister'), findsNothing);
      expect(find.text('Display'), findsNWidgets(2));
      expect(t.widget<ChatLinkText>(find.byType(ChatLinkText)).text, source);
      await show({
        1: 'A very long private name with more than a line of text',
        2: '\u{1f60a} Kofi',
      });
      expect(t.takeException(), isNull);
    },
  );
  test('member picture is only resolved for a unique current member', () {
    final person = GroupMember.fromJson({
      'id': 'a',
      'userId': 14,
      'joinedAt': '2026-01-01',
      'user': {
        'username': 'kofi',
        'profilePictureUrl': 'https://example.org/kofi.jpg',
      },
    });
    final members = [
      person,
      _member(2, 'ama'),
      _member(3, 'AMA'),
      _member(4, 'yaw', left: true),
    ];
    final handles = GroupMentions.index(members);
    final profiles = GroupMentions.profiles(members, handles, {});
    expect(profiles.keys, ['@kofi']);
    expect(profiles['@kofi']?.photo, 'https://example.org/kofi.jpg');
    expect(profiles['@kofi']?.name, 'kofi');
    expect(
      GroupMentions.profiles(members, handles, mentionContacts([], {14: true})),
      isEmpty,
    );
  });

  test(
    'only unique current handles in the group when written are accented',
    () {
      final scope = GroupMentions(
        sentAt: DateTime(2026, 2, 3),
        handles: GroupMentions.index([
          _member(1, 'esi'),
          _member(2, 'ama'),
          _member(3, 'AMA'),
          _member(4, 'yaw', left: true),
          _member(5, 'kwame', joined: 4),
          _member(0, 'unknown'),
        ]),
        child: const SizedBox(),
      );
      const source =
          'Hi @ESI, @ama @yaw @kwame @unknown @display @esio @esi.xyz (@esi)!';
      final span = scope.span(source, Colors.black);
      expect(span.toPlainText(), source);
      expect(_tags(span), ['@ESI', '@esi']);
    },
  );

  testWidgets(
    'links and emails remain intact and unscoped messages stay plain',
    (tester) async {
      const source = 'x@esi.org https://example.org/@esi @esi.';
      const body = ChatLinkText(source, style: TextStyle(color: Colors.white));
      await tester.pumpWidget(
        MaterialApp(
          home: GroupMentions(
            sentAt: DateTime(2026, 2, 3),
            handles: GroupMentions.index([_member(1, 'esi')]),
            child: body,
          ),
        ),
      );
      InlineSpan text() => tester
          .widget<RichText>(
            find.descendant(
              of: find.byType(ChatLinkText),
              matching: find.byType(RichText),
            ),
          )
          .text;
      expect(text().toPlainText(), source);
      expect(_tags(text()), ['@esi']);
      await tester.pumpWidget(const MaterialApp(home: body));
      expect(_tags(text()), isEmpty);
    },
  );
}
