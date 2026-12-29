import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config.dart';
import '../../providers/friend_provider.dart';
import '../../providers/group_chat_provider.dart';

/// Resolve only the sender of this exact conversation. A push can race the
/// foreground socket, so use a warm inbox without starting an inbox fetch.
({String name, String? photo}) previewIdentity(
  ProviderContainer container,
  Map data,
  String title,
) {
  final group = data['type'] == 'GROUP_CHAT';
  final id = data[group ? 'groupId' : 'friendshipId']?.toString();
  final sender = data['senderId']?.toString();
  final label = group ? data['senderName']?.toString().trim() : null;
  final name = label == null || label.isEmpty ? title : label;
  if (id == null || id.isEmpty || sender == null || sender.isEmpty) {
    return (name: title, photo: null);
  }
  final photo = _portrait(data['senderPhotoUrl']);
  if (photo != null) return (name: name, photo: photo);
  if (group && container.exists(groupListProvider)) {
    final groups = container.read(groupListProvider).asData?.value;
    if (groups != null) {
      for (final row in groups) {
        if (row.id != id) continue;
        for (final member in row.members) {
          if (member.removedAt == null && member.userId.toString() == sender) {
            return (name: name, photo: _portrait(member.profilePictureUrl));
          }
        }
        break;
      }
    }
  } else if (!group && container.exists(friendProvider)) {
    for (final row in container.read(friendProvider).friends) {
      if ((row['friendshipId'] ?? row['id'])?.toString() != id) continue;
      final friend = row['friend'];
      if (row['blockedByMe'] != true &&
          friend is Map &&
          friend['id']?.toString() == sender) {
        return (name: name, photo: _portrait(friend['profilePictureUrl']));
      }
      break;
    }
  }
  return (name: name, photo: null);
}

/// A preview may load before the conversation does. Never resolve arbitrary
/// links, attachments or proof uploads as profile pictures.
String? _portrait(Object? value) {
  if (value is! String ||
      value.isEmpty ||
      value.length > 2048 ||
      value.contains(RegExp(r'[\s\\]')) ||
      value.contains('..')) {
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  if (RegExp(r'^/uploads/avatars/[\w.-]+$').hasMatch(uri.path)) {
    final base = Uri.parse(AppConfig.apiUrl);
    if (value.startsWith('/uploads/avatars/')) {
      return base.resolve(value).toString();
    }
    if (uri.scheme == 'https' &&
        uri.hasAuthority &&
        uri.host.isNotEmpty &&
        uri.origin == base.origin) {
      return value;
    }
    return null;
  }
  if (uri.scheme != 'https' || uri.port != 443) return null;
  if (uri.host == 'res.cloudinary.com' &&
      RegExp(
        r'^/[\w-]+/image/upload/(?:[^/]+/)*azaman/(?:users/)?avatars/[\w.-]+$',
      ).hasMatch(uri.path)) {
    return value;
  }
  if (RegExp(r'^lh\d+\.googleusercontent\.com$').hasMatch(uri.host) &&
      RegExp(r'^/a-?/[\w=-]+$').hasMatch(uri.path)) {
    return value;
  }
  return null;
}
