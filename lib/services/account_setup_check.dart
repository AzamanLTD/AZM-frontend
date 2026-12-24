import 'dart:convert';

import 'package:azaman/services/api_client.dart';

/// Whether this account still has to go through setup, as the server says.
///
/// Used by the start-up page and by sign-in, so a new person meets setup
/// straight away and not on the second launch. When the server cannot say,
/// the answer is false: setup is asked again at the next start.
Future<bool> accountNeedsSetup(
  ApiClient api, {
  Duration limit = const Duration(seconds: 6),
}) async {
  try {
    final response = await api.get('/users/onboarding').timeout(limit);
    final body = jsonDecode(response.body);
    final data = body is Map ? body['data'] : null;
    return data is Map && data['completed'] == false;
  } catch (_) {
    return false;
  }
}
