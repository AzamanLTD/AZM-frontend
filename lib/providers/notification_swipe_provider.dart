import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/friend_service.dart';

/// Declines a pending friend transfer request on the server. Completes only
/// when the server said yes and throws when it did not, so the Notification
/// Center never shows a decline that did not happen. A provider so a test can
/// stand in for the server.
final declineTransferProvider = Provider<Future<void> Function(String)>((ref) {
  return (String transferId) async {
    final token = ref.read(authProvider).user?.token;
    if (token == null || token.isEmpty) {
      throw StateError('Not signed in');
    }
    await FriendService().declineTransfer(transferId, token);
  };
});
