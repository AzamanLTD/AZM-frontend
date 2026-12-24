// Demo mode answers every list the Notification Center reads, so the demo
// never shows "couldn't check".
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/screens/notifications/notification_feed.dart';
import 'package:azaman/screens/orders/order_tracking_screen.dart'
    show orderTrackingProvider;
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';

class _DemoApi extends ApiClient {
  final List<String> asked = [];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    asked.add(endpoint.split('?').first);
    return (await DemoServer.get(endpoint))!;
  }
}

class _Auth extends AuthProvider {
  @override
  User? get user => User.fromJson({
    'id': 'me',
    'username': 'me',
    'email': 'me@example.com',
    'token': 'demo',
    'role': 'USER',
  });
}

class _Friends extends FriendProvider {
  _Friends(super.ref) {
    pendingRequestsRead = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every list the center reads is answered', () async {
    SharedPreferences.setMockInitialValues({});
    DemoState.instance.reset();
    final api = _DemoApi();
    final container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        storefrontServiceProvider.overrideWithValue(
          StorefrontService(apiClient: api),
        ),
        orderTrackingProvider.overrideWith((ref, id) async => null),
        authProvider.overrideWith((ref) => _Auth()),
        friendProvider.overrideWith((ref) => _Friends(ref)),
        launchEditionProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(notificationFeedProvider, (_, _) {});
    addTearDown(sub.close);
    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (sub.read().status != FeedStatus.loading) break;
    }
    expect(sub.read().status, FeedStatus.ready, reason: '${api.asked}');
    expect(
      api.asked,
      containsAll([
        '/storefront/me/orders',
        '/transit/bookings',
        '/reservations/me',
        '/dine-in/my-tabs',
        '/payment-requests',
        '/friends/transfer/pending',
      ]),
    );
    expect(sub.read().needs, isNotEmpty);
  });
}
