import 'package:azaman/providers/auth_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef ChatDraftKey = ({String room, int? friend});
typedef ChatDraftSlot = ({ChatDrafts store, ChatDraftKey key});

/// Only ordinary unsent text and the caret survive leaving a chat. Never
/// persist quotes, edits, composing ranges, attachments or private text.
class ChatDrafts {
  ChatDrafts(this.owner);

  final String? owner;
  final _values = <ChatDraftKey, TextEditingValue>{};
  bool _closed = false;

  TextEditingValue? read(ChatDraftKey key) => _values[key];

  void save(ChatDraftKey key, TextEditingValue value) {
    if (_closed || owner == null) return;
    _values.remove(key);
    if (value.text.isEmpty || value.text.length > 8192) return;
    _values[key] = value.copyWith(composing: TextRange.empty);
    if (_values.length > 20) _values.remove(_values.keys.first);
  }

  void forgetRoom(String room, {required bool group}) {
    _values.removeWhere(
      (key, _) => key.room == room && (key.friend == null) == group,
    );
  }

  void forgetFriend(int id) =>
      _values.removeWhere((key, _) => key.friend == id);

  void close() {
    _closed = true;
    _values.clear();
  }
}

final chatDraftsProvider = Provider<ChatDrafts>((ref) {
  final owner = ref.watch(
    authProvider.select(
      (a) => a.isAuthenticated && !a.sessionUnconfirmed ? a.user?.id : null,
    ),
  );
  final drafts = ChatDrafts(owner);
  ref.onDispose(drafts.close);
  return drafts;
});
