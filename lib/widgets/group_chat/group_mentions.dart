import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/models/group_mention_bindings.dart';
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
    if (row['blockedByMe'] == true ||
        (result.containsKey(id) && result[id] == null)) {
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
      padding: const EdgeInsetsDirectional.fromSTEB(8, 2, 3, 2),
      decoration: BoxDecoration(
        color: ink.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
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
          const SizedBox(width: 4),
          ChatAvatar(name: person.name, imageUrl: person.photo, size: 19),
        ],
      ),
    ),
  );
}

/// A handle can change hands. Only navigate on a server-bound user ID.
class GroupMentions extends InheritedWidget {
  const GroupMentions({
    super.key,
    required this.handles,
    required this.sentAt,
    this.people = const {},
    this.bindings,
    this.byId = const {},
    this.onOpen,
    this.onLegacyPreview,
    required super.child,
  });

  final Map<String, DateTime> handles;
  final DateTime sentAt;
  final Map<String, MentionPerson> people;
  final Map<String, int>? bindings;
  final Map<int, MentionPerson> byId;
  final void Function(int, String)? onOpen;
  // Older messages have no immutable account binding. Show only the name
  // and picture already in the pill, never route to a new handle owner.
  final void Function(MentionPerson, String)? onLegacyPreview;

  /// An existing, server-bound mention survives a handle change. The picker
  /// still requires a unique handle, but a confirmed tag needs only one
  /// active member with that ID and a safe name for this reader.
  static Map<int, MentionPerson> boundProfiles(
    Iterable<GroupMember> members,
    Map<int, String?> contacts,
  ) {
    final result = <int, MentionPerson>{};
    final seen = <int>{};
    for (final member in members) {
      final id = member.userId;
      if (id <= 0 || member.removedAt != null) continue;
      if (!seen.add(id)) {
        result.remove(id);
        continue;
      }
      final name = contacts.containsKey(id) ? contacts[id] : member.name;
      if (name == null || name.trim().isEmpty) continue;
      result[id] = (name: name, photo: member.profilePictureUrl);
    }
    return result;
  }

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

  /// The picker and the rendered message agree on token boundaries. Only
  /// inspect the neighbourhood of the caret, even for a long pasted message.
  static TextRange? editing(TextEditingValue value) {
    final selection = value.selection;
    if (!selection.isValid ||
        !selection.isCollapsed ||
        selection.end > value.text.length ||
        !value.composing.isCollapsed) {
      return null;
    }
    final caret = selection.end;
    final start = caret > 32 ? caret - 32 : 0;
    for (final match in groupDraftToken.allMatches(value.text, start)) {
      if (match.start >= caret) break;
      final at = match.start + match[1]!.length;
      if (at < caret && caret <= match.end) {
        return TextRange(start: at, end: match.end);
      }
    }
    return null;
  }

  static TextEditingValue insert(TextEditingValue value, String username) {
    final range = editing(value);
    final handle = PersonName.handle(username);
    if (range == null || handle.isEmpty) return value;
    final after = range.textAfter(value.text);
    final replacement = after.isEmpty ? '$handle ' : handle;
    return TextEditingValue(
      text: '${range.textBefore(value.text)}$replacement$after',
      selection: TextSelection.collapsed(
        offset:
            range.start + replacement.length + (after.startsWith(' ') ? 1 : 0),
      ),
    );
  }

  /// Only the plain ranges outside the link recognizers enter this method.
  TextSpan span(String source, Color ink) {
    if ((bindings ?? handles).isEmpty || !source.contains('@')) {
      return chatGlyphs(source);
    }
    final spans = <InlineSpan>[];
    var offset = 0;
    for (final match in groupMentionToken.allMatches(source)) {
      final start = match.start + match[1]!.length;
      final token = source.substring(start, match.end);
      final key = token.toLowerCase();
      final userId = bindings?[key];
      final joined = handles[key];
      if (bindings == null && (joined == null || joined.isAfter(sentAt))) {
        continue;
      }
      final person = bindings == null ? people[key] : byId[userId];
      if (bindings != null && person == null) continue;
      if (offset < start) {
        spans.add(chatGlyphs(source.substring(offset, start)));
      }
      Widget? pill;
      if (person != null) {
        pill = MentionPill(person: person, token: token, ink: ink);
        final VoidCallback? tap = userId != null && onOpen != null
            ? () => onOpen!(userId, person.name)
            : bindings == null && onLegacyPreview != null
            ? () => onLegacyPreview!(person, token)
            : null;
        if (tap != null) {
          pill = Semantics(
            link: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: tap,
              child: pill,
            ),
          );
        }
      }
      spans.add(
        pill != null
            ? WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                // WidgetSpan scales its entire child with the paragraph.
                // Applying it again inside the name would scale text twice.
                child: MediaQuery.withNoTextScaling(child: pill),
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
      bindings != oldWidget.bindings ||
      byId != oldWidget.byId ||
      onOpen != oldWidget.onOpen ||
      onLegacyPreview != oldWidget.onLegacyPreview ||
      people != oldWidget.people ||
      handles != oldWidget.handles ||
      sentAt != oldWidget.sentAt;
}
