import 'dart:async';
import 'dart:convert';

import 'package:azaman/config.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How long an answer stands before the server is asked again. Somebody who
/// belongs to no team is asked about far less often: most people never will.
const Duration _workUnreadFresh = Duration(minutes: 1);
const Duration _workUnreadNoTeam = Duration(minutes: 15);

final workUnreadProvider = FutureProvider.autoDispose<int?>((ref) async {
  if (AppConfig.demoMode ||
      ref.watch(authProvider.select((a) => a.user?.id)) == null) {
    return null;
  }
  // One request and expiry per account, even when two tab labels overlap
  // during a transition. Losing the last listener should not cancel an
  // in-flight count and start another when the next page mounts.
  ref.keepAlive();
  Timer? expiry;
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    expiry?.cancel();
  });
  var ttl = _workUnreadFresh;
  try {
    final response = await ref
        .watch(apiClientProvider)
        .get('/business-os/employees/team/unread');
    final data = jsonDecode(response.body);
    if (response.statusCode != 200 || data is! Map || data['success'] != true) {
      return null;
    }
    if (data['canChat'] == false) {
      ttl = _workUnreadNoTeam;
      return null;
    }
    final count = data['unreadCount'];
    return data['canChat'] == true && count is int && count >= 0 ? count : null;
  } finally {
    if (!disposed) {
      expiry = Timer(ttl, () {
        // An active label needs a new result even if its old count was null.
        // With no listeners Riverpod defers the read until the next visit.
        ref.invalidateSelf();
      });
    }
  }
});
