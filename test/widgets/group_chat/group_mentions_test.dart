import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/widgets/chat/chat_link_text.dart';
import 'package:azaman/widgets/group_chat/group_mentions.dart';
import 'package:flutter/material.dart';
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
