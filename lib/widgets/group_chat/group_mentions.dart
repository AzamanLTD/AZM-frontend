import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:flutter/widgets.dart';

/// A handle can change hands. Until messages carry immutable mention IDs,
/// emphasise active handles but never navigate to a profile from old text.
class GroupMentions extends InheritedWidget {
  const GroupMentions({
    super.key,
    required this.handles,
    required this.sentAt,
    required super.child,
  });

  final Map<String, DateTime> handles;
  final DateTime sentAt;

  static GroupMentions? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GroupMentions>();

  static Map<String, DateTime> index(Iterable<GroupMember> members) {
    final handles = <String, DateTime>{};
    final seen = <String>{};
    for (final member in members) {
      final handle = PersonName.handle(member.username).toLowerCase();
      if (handle.isEmpty) continue;
      if (!seen.add(handle)) {
        handles.remove(handle);
      } else if (member.removedAt == null && member.userId > 0) {
        handles[handle] = member.joinedAt;
      }
    }
    return handles;
  }

  static final _tag = RegExp(
    r'''(^|[\s(\[{"'])@([A-Za-z0-9_]{3,30})(?=$|[\s,!?;:)"'}\]]|\.(?=\s|$))''',
  );

  /// Only the plain ranges outside the link recognizers enter this method.
  TextSpan span(String source, Color ink) {
    if (handles.isEmpty || !source.contains('@')) return chatGlyphs(source);
    final spans = <InlineSpan>[];
    var offset = 0;
    for (final match in _tag.allMatches(source)) {
      final start = match.start + match[1]!.length;
      final token = source.substring(start, match.end);
      final joined = handles[token.toLowerCase()];
      if (joined == null || joined.isAfter(sentAt)) continue;
      if (offset < start) {
        spans.add(chatGlyphs(source.substring(offset, start)));
      }
      spans.add(
        TextSpan(
          text: token,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            backgroundColor: ink.withValues(alpha: 0.12),
          ),
        ),
      );
      offset = match.end;
    }
    if (offset == 0) return chatGlyphs(source);
    if (offset < source.length) spans.add(chatGlyphs(source.substring(offset)));
    return TextSpan(children: spans);
  }

  @override
  bool updateShouldNotify(GroupMentions oldWidget) =>
      handles != oldWidget.handles || sentAt != oldWidget.sentAt;
}
