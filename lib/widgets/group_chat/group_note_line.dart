// =============================================================================
// GROUP NOTES — who came, who went, who runs the group.
//
// The server stores these as SYSTEM messages with a fixed sentence and the ids
// of the people they are about. They are nobody's words, so they are a quiet
// line in the chat and not a bubble that can be answered or reported.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/disappearing_message_timer_sheet.dart'
    show disappearTimeLabel;

/// What [note] says, with the names this member may see. Someone the group no
/// longer names (an account that was deleted) is "Someone".
String groupNoteText(
  ChatMessage note, {
  required GroupSummary? group,
  required String? myUserId,
}) {
  final meta = note.metadata ?? const {};
  int? idOf(List<String> keys) {
    for (final key in keys) {
      final id = int.tryParse('${meta[key]}');
      if (id != null) return id;
    }
    return null;
  }

  final actor = idOf(['actorId']);
  final target = idOf(['targetUserId', 'inviteeId']);
  final byMe = actor != null && '$actor' == myUserId;
  final aboutMe = target != null && '$target' == myUserId;
  String name(int? id) => (id == null ? null : group?.nameOf(id)) ?? 'Someone';
  final who = byMe ? 'You' : name(actor);
  final whom = aboutMe ? 'you' : name(target);
  final subject = aboutMe ? 'You' : name(target);
  final were = aboutMe ? 'were' : 'was';

  switch (meta['kind']) {
    case 'CHAT_TIMER' when byMe:
      final seconds = int.tryParse('${meta['seconds']}');
      return seconds == null
          ? 'You turned off disappearing messages'
          : 'You set new messages to disappear after ${disappearTimeLabel(seconds)}';
    case 'GROUP_RENAMED' when actor != null:
      final to = meta['name']?.toString() ?? '';
      return to.isEmpty
          ? '$who renamed the group'
          : '$who renamed the group to "$to"';
    case 'GROUP_PICTURE_CHANGED' when actor != null:
      return '$who changed the group picture';
    case 'MEMBER_ADDED' when target != null:
      return actor == null ? '$subject $were added' : '$who added $whom';
    case 'MEMBER_REMOVED' when target != null:
      return actor == null ? '$subject $were removed' : '$who removed $whom';
    case 'MEMBER_LEFT' when target != null:
      return '$subject left';
    case 'ADMIN_ADDED' when target != null:
      return aboutMe ? 'You are now an admin' : '$subject is now an admin';
  }
  return note.text;
}

class GroupNoteLine extends StatelessWidget {
  final String text;
  const GroupNoteLine({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    final tone = ChatToneScope.maybeOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 32),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: tone?.systemFill,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tone?.groundSoftInk,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
