import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends AuthProvider {
  @override
  User? user;
  void switchTo(String? id) {
    user = id == null
        ? null
        : User.fromJson({
            'id': id,
            'username': id,
            'token': 'token',
            'role': 'USER',
          });
    notifyListeners();
  }
}

void _add(CartNotifier cart, String id) {
  expect(
    cart.addItem(
      businessProfileId: id,
      businessName: id,
      productId: 'one',
      name: 'Soup',
      unitPrice: 10,
    ),
    isTrue,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'a switched account never sees or confirms the previous basket',
    () async {
      final auth = _Auth()..switchTo('a');
      final container = ProviderContainer(
        overrides: [authProvider.overrideWith((ref) => auth)],
      );
      addTearDown(container.dispose);
      final first = container.read(cartProvider.notifier);
      _add(first, 'first');
      final request = first.beginCheckout()!;
      auth.switchTo('b');
      expect(container.read(cartProvider).isEmpty, isTrue);
      _add(container.read(cartProvider.notifier), 'second');
      await Future<void>.delayed(Duration.zero);
      expect(first.finishCheckout(request, confirmed: true), isFalse);
      expect(container.read(cartProvider).businessProfileId, 'second');
      auth.switchTo(null);
      expect(container.read(cartProvider).isEmpty, isTrue);
      auth.switchTo('a');
      expect(container.read(cartProvider).isEmpty, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(cartProvider).businessProfileId, 'first');
    },
  );

  test('a late restore cannot overwrite an immediate edit', () async {
    final old = CartNotifier(ownerId: 'a');
    _add(old, 'old');
    await Future<void>.delayed(Duration.zero);
    old.dispose();
    final fresh = CartNotifier(ownerId: 'a');
    addTearDown(fresh.dispose);
    _add(fresh, 'new');
    await Future<void>.delayed(Duration.zero);
    expect(fresh.state.businessProfileId, 'new');
  });
}
