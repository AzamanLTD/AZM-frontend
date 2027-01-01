import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/utils/person_name.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:flutter/widgets.dart';
import 'package:azaman/widgets/chat_avatar.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/safety/blocked_people.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef MentionPerson = ({String name, String? photo});

/// Resolve nicknames locally by account ID, never by handle or display name.
final mentionContactsProvider = Provider.autoDispose((ref) {
  final rows = ref.watch(friendProvider).friends;
  final blocked = ref.watch(blockedPeopleProvider).known;
  return mentionContacts(rows, blocked);
});

Map<int, String?> mentionContacts(
  Iterable<Map<String, dynamic>> rows,
  Map<int, bool> blocked,
) {
  final result = <int, String?>{
    for (final entry in blocked.entries)
      if (entry.value) entry.key: null,
  };
  for (final row in rows) {
    final person = row['friend'];
    final id = int.tryParse(
      ((person is Map ? person['id'] : null) ?? row['friendId']).toString(),
    );
    if (id == null || id <= 0) continue;
    if (row['blockedByMe'] == true || blocked[id] == true) {
      result[id] = null;
    } else if (row['nickname'] is String) {
      final nickname = (row['nickname'] as String).trim();
      if (nickname.isNotEmpty) result[id] = nickname;
    }
  }
  return result;
}

class MentionPill extends StatelessWidget {
  const MentionPill({
    super.key,
    required this.person,
    required this.token,
    required this.ink,
  });
  final MentionPerson person;
  final String token;
  final Color ink;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${person.name}, $token',
    excludeSemantics: true,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 196),
      padding: const EdgeInsets.fromLTRB(3, 2, 8, 2),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ChatAvatar(name: person.name, imageUrl: person.photo, size: 19),
          const SizedBox(width: 4),
          Flexible(
            child: personLabel(
              person.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ink,
                fontWeight: FontWeight.w700,
                fontSize: 14,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A handle can change hands. Until messages carry immutable mention IDs,
/// emphasise active handles but never navigate to a profile from old text.
class GroupMentions extends InheritedWidget {
  const GroupMentions({
    super.key,
    required this.handles,
    required this.sentAt,
    this.people = const {},
    required super.child,
  });

  final Map<String, DateTime> handles;
  final DateTime sentAt;
  final Map<String, MentionPerson> people;

  static Map<String, MentionPerson> profiles(
    Iterable<GroupMember> members,
    Map<String, DateTime> handles,
    Map<int, String?> contacts,
  ) {
    final result = <String, MentionPerson>{};
    for (final member in members) {
      final key = PersonName.handle(member.username).toLowerCase();
      if (!handles.containsKey(key) ||
          member.removedAt != null ||
          member.userId <= 0) {
        continue;
      }
      if (contacts.containsKey(member.userId) &&
          contacts[member.userId] == null) {
        continue;
      }
      result[key] = (
        name: contacts[member.userId] ?? member.name ?? key,
        photo: member.profilePictureUrl,
      );
    }
    return result;
  }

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
      final person = people[token.toLowerCase()];
      spans.add(
        person != null
            ? WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: MentionPill(person: person, token: token, ink: ink),
              )
            : TextSpan(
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
      people != oldWidget.people ||
      handles != oldWidget.handles ||
      sentAt != oldWidget.sentAt;
}
