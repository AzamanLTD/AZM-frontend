import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/saved_businesses_provider.dart';
import 'package:azaman/providers/marketplace_search_provider.dart';
import 'package:azaman/providers/recently_viewed_products_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Account extends AuthProvider {
  @override
  User? user;
  void switchTo(String id) {
    user = User.fromJson({
      'id': id,
      'username': id,
      'token': 'token',
      'role': 'USER',
    });
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer c;
  late _Account auth;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    auth = _Account()..switchTo('first');
    c = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => auth)],
    );
  });
  tearDown(() => c.dispose());
  test(
    'orders, invoices, merchant state and search sessions change with the account',
    () {
      final providers = [
        myBusinessProvider.notifier,
        myOrdersProvider.notifier,
        myInvoicesProvider.notifier,
        businessSearchProvider.notifier,
        nearbySearchProvider.notifier,
      ];
      final first = providers.map((provider) => c.read(provider)).toList();
      c.read(bizUnreadCountProvider.notifier).state = 8;
      auth.switchTo('first');
      expect(providers.map((provider) => c.read(provider)), first);
      auth.switchTo('second');
      for (var i = 0; i < providers.length; i++) {
        expect(c.read(providers[i]), isNot(same(first[i])));
      }
      expect(c.read(bizUnreadCountProvider), 0);
    },
  );

  test(
    'saved stores and queries return only for the original member',
    () async {
      final search = c.read(marketplaceSearchProvider.notifier);
      search.changed('first query');
      await search.submit(fetch: false);
      await c.read(savedBusinessesProvider.notifier).toggle('first-store');
      c.read(recentlyViewedProductsProvider.notifier).record('product');
      auth.switchTo('second');
      expect(c.read(recentlyViewedProductsProvider), isEmpty);
      expect(c.read(marketplaceSearchProvider).text, isEmpty);
      expect(c.read(savedBusinessesProvider), isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(marketplaceSearchProvider).recent, isEmpty);
      expect(c.read(savedBusinessesProvider), isEmpty);
      await c.read(savedBusinessesProvider.notifier).toggle('second-store');
      auth.switchTo('first');
      c.read(savedBusinessesProvider);
      c.read(marketplaceSearchProvider);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(savedBusinessesProvider), {'first-store'});
      expect(c.read(marketplaceSearchProvider).recent, ['first query']);
      expect(c.read(recentlyViewedProductsProvider), isEmpty);
    },
  );
}
