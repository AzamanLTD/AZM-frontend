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
  static final Map<String, Route<dynamic>> _routes = {};

  static String friend(String friendshipId) => 'friend:$friendshipId';
  static String group(String groupId) => 'group:$groupId';
  static String ticket(String ticketId) => 'ticket:$ticketId';

  static void entered(String key, Route<dynamic>? route) {
    if (route != null) _routes[key] = route;
  }

  /// [route] is the one that was noted: a second copy of the same chat that
  /// closes must not hide the first.
  static void left(String key, Route<dynamic>? route) {
    if (identical(_routes[key], route)) _routes.remove(key);
  }

  /// Whether [key]'s chat is the page in front.
  static bool isInFront(String key) => _routes[key]?.isCurrent ?? false;
}
