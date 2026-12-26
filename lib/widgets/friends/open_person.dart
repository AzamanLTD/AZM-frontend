import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/screens/chat_profile_screen.dart';
import 'package:azaman/screens/friends/friend_chat_screen.dart';
import 'package:azaman/screens/person_profile_screen.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';

/// Opens the page of whoever was tapped: a friend's full profile, and for
/// anyone else the public one, which offers the right next step itself.
Future<void> openPerson(
  BuildContext context, {
  required int userId,
  required String name,
}) async {
  final people = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(friendProvider);
  InboxEntry? friend;
  for (final row in people.friends) {
    final e = InboxEntry.fromFriend(row);
    if (e.friendId == userId) friend = e;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (page) => friend == null
          ? PersonProfileScreen(userId: userId, username: name)
          : ChatProfileScreen(
              friendshipId: friend.id,
              fallbackUsername: friend.title,
              onMessage: () => openChatWith(
                page,
                friendshipId: friend!.id,
                userId: userId,
                name: friend.title,
              ),
            ),
    ),
  );
}

/// Opens the conversation in place of the profile it was asked from. A page the
/// router made (a shared link) cannot be replaced by hand and stays under it.
void openChatWith(
  BuildContext profile, {
  required String friendshipId,
  required int userId,
  required String name,
}) {
  final chat = MaterialPageRoute<void>(
    builder: (_) => FriendChatScreen(
      friendshipId: friendshipId,
      friendUsername: name,
      friendId: userId,
    ),
  );
  final navigator = Navigator.of(profile);
  if (ModalRoute.of(profile)?.settings is Page) {
    navigator.push(chat);
  } else {
    navigator.pushReplacement(chat);
  }
}
