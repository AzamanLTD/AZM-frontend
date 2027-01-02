import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/models/group_mention_bindings.dart';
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
  test('confirmed tags use IDs even when the picker has no unique handle', () {
    final members = [
      GroupMember.fromJson({
        'id': 'one',
        'userId': 1,
        'user': {
          'displayName': 'Esi',
          'profilePictureUrl': 'https://example.org/esi.jpg',
        },
      }),
      _member(2, 'ama'),
      _member(3, 'AMA'),
      _member(4, 'yaw', left: true),
      _member(5, 'kofi'),
      _member(6, 'six'),
      _member(6, 'six2'),
    ];
    final contacts = mentionContacts(
      [
        {'friendId': 1, 'nickname': '  My sister  '},
        {'friendId': 5, 'blockedByMe': true},
        {'friendId': 5, 'nickname': 'Stale contact'},
      ],
      {3: true},
    );
    final idMap = GroupMentions.boundProfiles(members, contacts);
    expect(idMap.keys, [1, 2]);
    expect(idMap[1]?.name, 'My sister');
    expect(idMap[1]?.photo, 'https://example.org/esi.jpg');
    expect(idMap[2]?.name, 'Display');
    expect(GroupMentions.index(members).containsKey('@ama'), isFalse);
    expect(GroupMentions.boundProfiles(members, {})[1]?.name, 'Esi');
  });

  testWidgets(
    'a reassigned handle opens only the bound member and never a replacement',
    (t) async {
      int? opened;
      String? preview;
      Future<void> show(Object? data, {bool removed = false}) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GroupMentions(
                handles: {'@ama': DateTime.utc(2024)},
                people: const {'@ama': (name: 'Replacement', photo: null)},
                bindings: groupMentionBindings(data),
                byId: {
                  if (!removed) 2: (name: 'My sister', photo: null),
                  9: (name: 'Replacement', photo: null),
                },
                sentAt: DateTime.utc(2026),
                onOpen: (id, _) => opened = id,
                onLegacyPreview: (_, token) => preview = token,
                child: const ChatLinkText(
                  'Hello @ama!',
                  style: TextStyle(color: Colors.black),
                ),
              ),
            ),
          ),
        );
      }

      const target = {'userId': 2, 'handle': 'ama'};
      const bound = {
        'mentionsV1': [target],
      };
      await show(bound);
      expect(find.text('Replacement'), findsNothing);
      await t.tap(find.text('My sister'));
      expect(opened, 2);
      opened = null;
      await show(bound, removed: true);
      expect(find.byType(MentionPill), findsNothing);
      for (final invalid in [
        [],
        [target, target],
        ['bad'],
        null,
      ]) {
        await show({'mentionsV1': invalid});
        expect(find.byType(MentionPill), findsNothing);
      }
      expect(preview, isNull);
      await show(null);
      await t.tap(find.byType(MentionPill));
      expect(opened, isNull);
      expect(preview, '@ama');
    },
  );
  TextEditingValue typing(String text) => TextEditingValue(
    text: text.replaceFirst('|', ''),
    selection: TextSelection.collapsed(offset: text.indexOf('|')),
  );

  test('replace the entire handle and keep punctuation and adjacent text', () {
    expect(
      GroupMentions.insert(typing('Hi (@am|anda), @esi'), 'kofi'),
      typing('Hi (@kofi|), @esi'),
    );
    expect(
      GroupMentions.insert(typing('Hi @es|i there'), 'kofi'),
      typing('Hi @kofi |there'),
    );
    expect(GroupMentions.insert(typing('Hi @|'), 'esi'), typing('Hi @esi |'));
    expect(
      GroupMentions.insert(typing('Hi @es|i.'), 'ama'),
      typing('Hi @ama|.'),
    );
  });

  test('no picker for email, links, selections or composing text', () {
    for (final text in [
      'me@es|i',
      'https://example.org/@kofi|',
      '@ama|.org',
      'Hi |@kofi',
    ]) {
      expect(GroupMentions.editing(typing(text)), isNull);
    }
    final input = typing('Hi @ama|');
    expect(
      GroupMentions.editing(
        input.copyWith(
          selection: const TextSelection(baseOffset: 4, extentOffset: 7),
        ),
      ),
      isNull,
    );
    expect(
      GroupMentions.editing(
        input.copyWith(composing: const TextRange(start: 4, end: 7)),
      ),
      isNull,
    );
  });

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
      final photo = t.getRect(find.byType(ChatAvatar));
      final name = t.getRect(find.text('My sister'));
      // The inline widget is drawn at the paragraph's 2x accessibility scale.
      expect(photo.left, closeTo(name.right + 8, .1));
      expect(name.height, lessThan(40));
      expect(photo.center.dy, closeTo(name.center.dy, .1));
      expect(
        photo.right,
        closeTo(t.getRect(find.byType(MentionPill)).right - 6, .1),
      );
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
      final longPill = t.getRect(find.byType(MentionPill).first);
      final trailingPhoto = t.getRect(find.byType(ChatAvatar).first);
      expect(longPill.width, lessThanOrEqualTo(180));
      expect(trailingPhoto.size, const Size.square(38));
      expect(trailingPhoto.right, closeTo(longPill.right - 6, .1));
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
