// lib/services/open_conversations.dart
// =============================================================================
// Which chats are on the screen stack right now.
//
// A chat is opened from many places (the list, a contact, a notification), so
// no single caller knows whether one is already showing. Each chat screen
// notes its own route here; a tapped notification then leaves the member in
// the chat they are already reading instead of opening it a second time.
// =============================================================================

import 'package:flutter/widgets.dart';

abstract final class OpenConversations {
  static final Map<String, Set<Route<dynamic>>> _routes = {};

  static String friend(String friendshipId) => 'friend:$friendshipId';
  static String group(String groupId) => 'group:$groupId';
  static String ticket(String ticketId) => 'ticket:$ticketId';

  static void entered(String key, Route<dynamic>? route) {
    if (route != null) (_routes[key] ??= Set.identity()).add(route);
  }

  /// [route] is the one that was noted: a second copy of the same chat that
  /// closes must not hide the first.
  static void left(String key, Route<dynamic>? route) {
    final pages = _routes[key];
    if (pages == null) return;
    pages.remove(route);
    if (pages.isEmpty) _routes.remove(key);
  }

  // In Full motion the reaction still pops above its own chat for 220 ms.
  // A fast confirmation can arrive while that dialog is the current route.
  // This exception is for the member's own reaction only, never read receipts.
  static final _reactionMenus = <Route<dynamic>, Route<dynamic>>{};

  static void reacting(Route<dynamic> page, Route<dynamic> menu) {
    _reactionMenus[menu] = page;
    menu.popped.whenComplete(() => _reactionMenus.remove(menu));
  }

  static bool hasReactionMenu(String key) => _reactionMenus.entries.any(
    (entry) =>
        entry.key.isCurrent && (_routes[key]?.contains(entry.value) ?? false),
  );

  /// Whether [key]'s chat is the page in front.
  static bool isInFront(String key) =>
      _routes[key]?.any((page) => page.isCurrent) ?? false;
}
