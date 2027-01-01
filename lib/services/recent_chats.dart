import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/widgets/team_badge.dart';

/// The person on the other side of a friend chat, as the chat itself says.
class ChatPeer {
  const ChatPeer({this.pictureUrl, this.badge, this.isOnline = false});

  static ChatPeer? parse(Object? json) => json is Map
      ? ChatPeer(
          pictureUrl: json['profilePictureUrl']?.toString(),
          badge: TeamBadge.parse(json['teamBadge']),
          isOnline: json['isOnline'] == true,
        )
      : null;

  final String? pictureUrl;
  final TeamBadge? badge;
  final bool isOnline;
}

/// What a chat showed when it was left.
class KeptChat {
  const KeptChat({required this.messages, required this.hasMore, this.peer});

  /// The newest page only, newest first, all known to the server.
  final List<ChatMessage> messages;
  final bool hasMore;
  final ChatPeer? peer;
}

/// The last few chats that were open, kept in memory while the app runs, so
/// opening one again shows it at once. The server's answer then takes its
/// place. Nothing is written to the phone.
class RecentChats {
  static const most = 10;
  static const page = 50;

  final _chats = <Object, KeptChat>{};
  final _revoked = <Object>{};

  // A route closing after a confirmed removal may still try to restore its
  // last page from dispose. Only a confirmed active row permits keeping it.
  void setRevoked(Object chat, bool revoked) {
    if (revoked) {
      _revoked.add(chat);
      forget(chat);
    } else {
      _revoked.remove(chat);
    }
  }

  KeptChat? of(Object chat) => _chats[chat];

  void keep(Object chat, KeptChat kept) {
    _chats.remove(chat);
    if (kept.messages.isEmpty || _revoked.contains(chat)) return;
    _chats[chat] = kept;
    if (_chats.length > most) _chats.remove(_chats.keys.first);
  }

  void forget(Object chat) => _chats.remove(chat);

  void forgetMessage(String? id) {
    _chats.removeWhere(
      (_, kept) => id == null || kept.messages.any((m) => m.id == id),
    );
  }

  void forgetPerson(String userId) {
    _chats.removeWhere(
      (_, kept) => kept.messages.any((m) => m.senderId == userId),
    );
  }
}

/// One store for each person: a sign-out or another account starts empty.
final recentChatsProvider = Provider<RecentChats>((ref) {
  ref.watch(authProvider.select((auth) => auth.user?.id));
  return RecentChats();
});
