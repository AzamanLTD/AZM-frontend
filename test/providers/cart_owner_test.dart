import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/saved_carts_provider.dart';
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
  test('store metadata cannot revive a confirmed basket on restart', () async {
    final cart = CartNotifier(ownerId: 'buyer');
    _add(cart, 'shop');
    final request = cart.beginCheckout()!;
    cart.markTestingStore('shop', true);
    expect(cart.ownsCheckout(request), isTrue);
    expect(cart.finishCheckout(request, confirmed: true), isTrue);
    expect(cart.state.isEmpty, isTrue);
    cart.dispose();
    await Future<void>.delayed(Duration.zero);
    final restored = CartNotifier(ownerId: 'buyer');
    addTearDown(restored.dispose);
    await Future<void>.delayed(Duration.zero);
    expect(restored.state.isEmpty, isTrue);
  });

  for (final confirmed in [false, true]) {
    test(
      'a switched account never sees the previous basket (confirmed $confirmed)',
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
        expect(first.finishCheckout(request, confirmed: confirmed), isFalse);
        expect(container.read(cartProvider).businessProfileId, 'second');
        auth.switchTo(null);
        expect(container.read(cartProvider).isEmpty, isTrue);
        auth.switchTo('a');
        expect(container.read(cartProvider).isEmpty, isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(cartProvider).businessProfileId,
          confirmed ? null : 'first',
        );
      },
    );
  }

  for (final edit in [false, true]) {
    test(
      'a returning member receives an earlier confirmation (edited $edit)',
      () async {
        final auth = _Auth()..switchTo('a');
        final c = ProviderContainer(
          overrides: [authProvider.overrideWith((ref) => auth)],
        );
        addTearDown(c.dispose);
        final original = c.read(cartProvider.notifier);
        _add(original, 'first');
        final request = original.beginCheckout()!;
        auth.switchTo('b');
        expect(c.read(cartProvider).isEmpty, isTrue);
        auth.switchTo('a');
        final current = c.read(cartProvider.notifier);
        await Future<void>.delayed(Duration.zero);
        expect(current.beginCheckout(), isNull);
        if (edit) {
          current.clearCart();
          _add(current, 'new');
        }
        original.finishCheckout(request, confirmed: true);
        expect(c.read(cartProvider).businessProfileId, edit ? 'new' : null);
        expect(c.read(cartProvider).isCheckingOut, isFalse);
      },
    );
  }

  test(
    'saved baskets are private and late Undo cannot restore a removed line',
    () async {
      final auth = _Auth()..switchTo('a');
      final c = ProviderContainer(
        overrides: [authProvider.overrideWith((ref) => auth)],
      );
      addTearDown(c.dispose);
      final cart = c.read(cartProvider.notifier);
      _add(cart, 'first');
      final line = c.read(cartProvider).items.single;
      expect(
        c.read(savedBasketsProvider.notifier).save(c.read(cartProvider)),
        isTrue,
      );
      cart.clearCart();
      await Future<void>.delayed(Duration.zero);
      auth.switchTo('b');
      expect(c.read(cartProvider).isEmpty, isTrue);
      expect(c.read(savedBasketsProvider), isEmpty);
      expect(c.read(savedBasketsProvider.notifier).take('first'), isNull);
      expect(
        cart.restoreLine(
          line,
          0,
          businessProfileId: 'first',
          businessName: 'first',
          experiencePreset: null,
        ),
        isFalse,
      );
      auth.switchTo('a');
      c.read(savedBasketsProvider);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(savedBasketsProvider).single.businessProfileId, 'first');
      expect(c.read(cartProvider).isEmpty, isTrue);
    },
  );

  test('a save during restoration preserves other stores on disk', () async {
    final cart = CartNotifier();
    addTearDown(cart.dispose);
    for (final store in ['first', 'second']) {
      cart.clearCart();
      _add(cart, store);
      final saved = SavedBasketsNotifier(ownerId: 'a');
      expect(saved.save(cart.state), isTrue);
      saved.dispose();
      await Future<void>.delayed(Duration.zero);
    }
    final restored = SavedBasketsNotifier(ownerId: 'a');
    addTearDown(restored.dispose);
    await Future<void>.delayed(Duration.zero);
    expect(restored.state.map((b) => b.businessProfileId), ['second', 'first']);
  });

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
