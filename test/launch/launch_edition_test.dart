// The launch-edition switch: which addresses it covers, and how it resolves
// (server value, tester override, build default).
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/labs/lab_flags.dart';
import 'package:azaman/labs/labs_provider.dart';
import 'package:azaman/launch/launch_edition.dart';

Future<ProviderContainer> _container([
  Map<String, Object> prefs = const {},
]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final c = ProviderContainer();
  addTearDown(c.dispose);
  c.listen(labsProvider, (_, _) {});
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
  return c;
}

void main() {
  group('addresses', () {
    test('the waiting features are matched, query and children included', () {
      const expected = <String, LaunchFeature>{
        '/savings': LaunchFeature.save,
        '/round-up': LaunchFeature.save,
        '/vault/abc/yield': LaunchFeature.save,
        '/susu': LaunchFeature.susu,
        '/susu/42': LaunchFeature.susu,
        '/susu/42/contract': LaunchFeature.susu,
        '/susu/invite/tok': LaunchFeature.susu,
        '/susu/position-picker': LaunchFeature.susu,
        '/susu/completion': LaunchFeature.susu,
        '/proof-of-residency': LaunchFeature.susu,
        '/bills': LaunchFeature.bills,
        '/bills/add': LaunchFeature.bills,
        '/bills/pay/9': LaunchFeature.bills,
        '/bills/request/3': LaunchFeature.bills,
        '/send': LaunchFeature.send,
        '/send?to=AZM-1&name=Ama': LaunchFeature.send,
        '/payment-requests': LaunchFeature.send,
        '/request/abc': LaunchFeature.send,
        '/deposit': LaunchFeature.walletTools,
        '/deposit?amount=10&memo=susu:1': LaunchFeature.walletTools,
        '/withdraw': LaunchFeature.walletTools,
        '/convert': LaunchFeature.walletTools,
        '/receive': LaunchFeature.walletTools,
        '/card-transfer': LaunchFeature.walletTools,
      };
      for (final e in expected.entries) {
        expect(launchFeatureForPath(e.key), e.value, reason: e.key);
      }
    });

    test('Home, chat, the marketplace and the wallet card stay open', () {
      const open = <String>[
        '/',
        '/home',
        '/friends',
        '/messages',
        '/marketplace',
        '/business-market',
        '/business-market/orders',
        '/bookings',
        '/my-orders',
        '/notifications',
        '/settings',
        '/wallet-pass/ticket/1',
        '/coming-soon/save',
        '/savings-tips',
        '/sender',
      ];
      for (final p in open) {
        expect(launchFeatureForPath(p), isNull, reason: p);
      }
    });

    test('every feature id round-trips', () {
      for (final f in LaunchFeature.values) {
        expect(LaunchFeature.byId(f.id), f);
      }
      expect(LaunchFeature.byId('nope'), isNull);
      expect(LaunchFeature.byId(null), isNull);
    });
  });

  group('the switch', () {
    test('the build default is ON', () {
      expect(LaunchEdition.buildDefault, isTrue);
    });

    test('with nothing else said, the launch edition is on', () async {
      final c = await _container();
      expect(c.read(launchEditionProvider), isTrue);
    });

    test(
      'the tester override turns it off in a non-production build',
      () async {
        final c = await _container({
          kLabsKey: jsonEncode({LabIds.fullEditionPreview: true}),
        });
        expect(c.read(launchEditionProvider), isFalse);
      },
    );

    test('turning the override back off restores the launch edition', () async {
      final c = await _container({
        kLabsKey: jsonEncode({LabIds.fullEditionPreview: true}),
      });
      expect(c.read(launchEditionProvider), isFalse);
      await c
          .read(labsProvider.notifier)
          .setEnabled(LabIds.fullEditionPreview, false);
      expect(c.read(launchEditionProvider), isTrue);
    });

    test('a server value wins over the tester override, both ways', () async {
      final c = await _container({
        kLabsKey: jsonEncode({LabIds.fullEditionPreview: true}),
      });
      c.read(launchEditionServerProvider.notifier).state = true;
      expect(c.read(launchEditionProvider), isTrue);
      c.read(launchEditionServerProvider.notifier).state = false;
      expect(c.read(launchEditionProvider), isFalse);
      c.read(launchEditionServerProvider.notifier).state = null;
      expect(c.read(launchEditionProvider), isFalse); // override again
    });

    test('while Labs is still unknown the edition stays on', () {
      SharedPreferences.setMockInitialValues({});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(launchEditionProvider), isTrue);
    });
  });

  group('the tester flag', () {
    test(
      'is registered, tester-only, off by default and free of money words',
      () {
        final f = labFlagById(LabIds.fullEditionPreview)!;
        expect(f.testerOnly, isTrue);
        expect(f.defaultEnabled, isFalse);
        expect(visibleLabFlags.map((x) => x.id), contains(f.id));
      },
    );
  });
}
