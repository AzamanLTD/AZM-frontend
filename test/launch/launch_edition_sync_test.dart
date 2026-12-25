// The launch-edition setting from the server: applied per feature, kept on the
// phone, and never trusted when it is not the contract.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/launch_edition_sync.dart';
import 'package:azaman/launch/money_phase.dart';
import 'package:azaman/services/api_client.dart';

class _Repo implements LaunchEditionRepository {
  _Repo(this.answer);
  final Future<LaunchEditionConfig> Function() answer;
  int calls = 0;

  @override
  Future<LaunchEditionConfig> fetch() {
    calls++;
    return answer();
  }
}

class _Api extends ApiClient {
  _Api(this.answer);
  final Future<http.Response> Function() answer;
  String? path;
  bool? auth;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) {
    path = endpoint;
    auth = requireAuth;
    return answer();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    LaunchEdition.active = LaunchEdition.buildDefault;
    LaunchEdition.serverLocked = null;
  });

  ProviderContainer containerWith(LaunchEditionRepository repo) {
    final c = ProviderContainer(
      overrides: [launchEditionRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 30));

  group('reading the contract', () {
    test('maps server names, drops unknown ones', () {
      final c = LaunchEditionConfig.fromJson({
        'launchEdition': true,
        'lockedFeatures': ['save', 'wallet_tools', 'moon'],
      })!;
      expect(c.locked, {LaunchFeature.save, LaunchFeature.walletTools});
      expect(c.anyLocked, isTrue);
    });

    test('launchEdition false locks nothing whatever the list says', () {
      final c = LaunchEditionConfig.fromJson({
        'launchEdition': false,
        'lockedFeatures': ['save'],
      })!;
      expect(c.locked, isEmpty);
      expect(c.anyLocked, isFalse);
    });

    test('on with an empty list is not locked', () {
      final c = LaunchEditionConfig.fromJson({
        'launchEdition': true,
        'lockedFeatures': <String>[],
      })!;
      expect(c.anyLocked, isFalse);
    });

    test('anything else is not the contract', () {
      expect(LaunchEditionConfig.fromJson(null), isNull);
      expect(LaunchEditionConfig.fromJson({'launchEdition': 'yes'}), isNull);
      expect(LaunchEditionConfig.fromJson({'launchEdition': true}), isNull);
    });
  });

  group('the API repository', () {
    test('GETs the public route without a token', () async {
      final api = _Api(
        () async => http.Response(
          '{"success":true,"launchEdition":true,"lockedFeatures":["bills"]}',
          200,
        ),
      );
      final c = await ApiLaunchEditionRepository(api).fetch();
      expect(api.path, '/config/launch-edition');
      expect(api.auth, isFalse);
      expect(c.locked, {LaunchFeature.bills});
    });

    test('a body that is not the contract throws', () async {
      for (final body in ['', '<html>', '{}', '{"success":false}']) {
        final api = _Api(() async => http.Response(body, 200));
        expect(
          ApiLaunchEditionRepository(api).fetch(),
          throwsA(isA<StateError>()),
          reason: body,
        );
      }
    });
  });

  group('the sync', () {
    test('applies the answer per feature and caches it', () async {
      final c = containerWith(
        _Repo(
          () async => const LaunchEditionConfig(
            launchEdition: true,
            locked: {LaunchFeature.susu},
          ),
        ),
      );
      c.read(launchEditionSyncProvider);
      await settle();
      expect(c.read(launchEditionProvider), isTrue);
      expect(c.read(featureLockedProvider(LaunchFeature.susu)), isTrue);
      expect(c.read(featureLockedProvider(LaunchFeature.save)), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kLaunchEditionCacheKey), contains('susu'));
    });

    test('launchEdition false opens everything', () async {
      final c = containerWith(
        _Repo(
          () async => const LaunchEditionConfig(
            launchEdition: false,
            locked: <LaunchFeature>{},
          ),
        ),
      );
      c.read(launchEditionSyncProvider);
      await settle();
      expect(c.read(launchEditionProvider), isFalse);
      for (final f in LaunchFeature.values) {
        expect(c.read(featureLockedProvider(f)), isFalse, reason: f.id);
      }
    });

    test('an error with no cache keeps the build default', () async {
      final c = containerWith(_Repo(() async => throw StateError('offline')));
      c.read(launchEditionSyncProvider);
      await settle();
      expect(c.read(launchEditionServerProvider), isNull);
      expect(c.read(launchEditionProvider), LaunchEdition.buildDefault);
    });

    test('offline: the last good answer still applies', () async {
      SharedPreferences.setMockInitialValues({
        kLaunchEditionCacheKey:
            '{"launchEdition":true,"lockedFeatures":["send"]}',
      });
      final c = containerWith(_Repo(() async => throw StateError('offline')));
      c.read(launchEditionSyncProvider);
      await settle();
      expect(c.read(featureLockedProvider(LaunchFeature.send)), isTrue);
      expect(c.read(featureLockedProvider(LaunchFeature.bills)), isFalse);
    });

    test('a failed refresh does not wipe a good value', () async {
      var n = 0;
      final repo = _Repo(() async {
        if (n++ == 0) {
          return const LaunchEditionConfig(
            launchEdition: true,
            locked: {LaunchFeature.bills},
          );
        }
        throw StateError('500');
      });
      final c = containerWith(repo);
      c.read(launchEditionSyncProvider);
      await settle();
      await c.read(launchEditionSyncProvider.notifier).refresh();
      expect(repo.calls, 2);
      expect(c.read(featureLockedProvider(LaunchFeature.bills)), isTrue);
    });

    test('a fresher answer replaces the cache', () async {
      SharedPreferences.setMockInitialValues({
        kLaunchEditionCacheKey:
            '{"launchEdition":true,"lockedFeatures":["send"]}',
      });
      final c = containerWith(
        _Repo(
          () async => const LaunchEditionConfig(
            launchEdition: true,
            locked: {LaunchFeature.save},
          ),
        ),
      );
      c.read(launchEditionSyncProvider);
      await settle();
      expect(c.read(featureLockedProvider(LaunchFeature.send)), isFalse);
      expect(c.read(featureLockedProvider(LaunchFeature.save)), isTrue);
    });

    test('a garbled cache is ignored', () async {
      SharedPreferences.setMockInitialValues({kLaunchEditionCacheKey: '{{'});
      final c = containerWith(_Repo(() async => throw StateError('offline')));
      c.read(launchEditionSyncProvider);
      await settle();
      expect(c.read(launchEditionServerProvider), isNull);
    });
  });

  group('the money phase', () {
    LaunchEditionConfig config(Object? phase) => LaunchEditionConfig.fromJson({
      'launchEdition': false,
      'lockedFeatures': <String>[],
      'moneyPhase': ?phase,
    })!;

    test('is the first phase unless the server names a later one', () {
      for (final odd in [null, 0, 1, 4, 99, '3', 'holds', 2.5, true]) {
        expect(config(odd).moneyPhase, MoneyPhase.records, reason: '$odd');
      }
      expect(config(2).moneyPhase, MoneyPhase.provider);
      expect(config(3).moneyPhase, MoneyPhase.holds);
    });

    test('is applied, kept on the phone and used while offline', () async {
      final online = containerWith(_Repo(() async => config(3)));
      online.read(launchEditionSyncProvider);
      await settle();
      expect(online.read(moneyPhaseProvider), MoneyPhase.holds);

      final offline = containerWith(
        _Repo(() async => throw StateError('offline')),
      );
      offline.read(launchEditionSyncProvider);
      await settle();
      expect(offline.read(moneyPhaseProvider), MoneyPhase.holds);
    });

    test('goes back when the server goes back', () async {
      var phase = 3;
      final c = containerWith(_Repo(() async => config(phase)));
      c.read(launchEditionSyncProvider);
      await settle();
      phase = 1;
      await c.read(launchEditionSyncProvider.notifier).refresh();
      expect(c.read(moneyPhaseProvider), MoneyPhase.records);
    });

    test('an answer kept by an older app is the first phase', () async {
      SharedPreferences.setMockInitialValues({
        kLaunchEditionCacheKey:
            '{"launchEdition":true,"lockedFeatures":["send"]}',
      });
      final c = containerWith(_Repo(() async => throw StateError('offline')));
      c.read(launchEditionSyncProvider);
      await settle();
      expect(c.read(moneyPhaseProvider), MoneyPhase.records);
    });
  });

  group('the router mirror', () {
    test('isLocked follows the server list; null covers everything', () {
      LaunchEdition.active = true;
      LaunchEdition.serverLocked = null;
      expect(LaunchEdition.isLocked(LaunchFeature.save), isTrue);
      LaunchEdition.serverLocked = {LaunchFeature.susu};
      expect(LaunchEdition.isLocked(LaunchFeature.susu), isTrue);
      expect(LaunchEdition.isLocked(LaunchFeature.save), isFalse);
      LaunchEdition.active = false;
      expect(LaunchEdition.isLocked(LaunchFeature.susu), isFalse);
    });
  });
}
