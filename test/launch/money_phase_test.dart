// How a payment is made follows the money phase, not the launch edition: the
// edition only says what is shown.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/launch/money_phase.dart';

void main() {
  ProviderContainer at(MoneyPhase phase, {required bool edition}) {
    final c = ProviderContainer(
      overrides: [
        moneyPhaseProvider.overrideWith((_) => phase),
        launchEditionProvider.overrideWithValue(edition),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('bills are paid to the business until Azaman holds money', () {
    for (final phase in [MoneyPhase.records, MoneyPhase.provider]) {
      expect(
        at(phase, edition: true).read(payDirectOnlyProvider),
        isTrue,
        reason: phase.name,
      );
    }
    expect(
      at(MoneyPhase.holds, edition: true).read(payDirectOnlyProvider),
      isFalse,
    );
  });

  test('cedi stays the only currency in every phase', () {
    for (final phase in MoneyPhase.values) {
      expect(at(phase, edition: true).read(cediOnlyProvider), isTrue);
    }
  });

  test('a test build with the edition off still shows the waiting pages', () {
    final c = at(MoneyPhase.records, edition: false);
    expect(c.read(payDirectOnlyProvider), isFalse);
    expect(c.read(cediOnlyProvider), isFalse);
  });

  test('Send, Request and Records are records until money is held', () {
    addTearDown(() {
      MoneyPhase.current = MoneyPhase.records;
      LaunchEdition.active = LaunchEdition.buildDefault;
    });
    LaunchEdition.active = true;
    expect(LaunchEdition.externalRecords, isTrue);
    MoneyPhase.current = MoneyPhase.provider;
    expect(LaunchEdition.externalRecords, isTrue);
    MoneyPhase.current = MoneyPhase.holds;
    expect(LaunchEdition.externalRecords, isFalse);
  });

  test('a released app never lets the edition decide a payment', () {
    // kReleaseMode is false in a test, so the rule itself is read.
    final rule = File('lib/launch/money_phase.dart').readAsStringSync();
    expect(
      'kReleaseMode || ref.watch(launchEditionProvider)'.allMatches(rule),
      hasLength(2),
    );
    // No page may keep a rule of its own beside it.
    final own = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final path = f.path.replaceAll(r'\', '/');
      if (path == 'lib/launch/money_phase.dart') continue;
      if (RegExp(
        r'kReleaseMode\s*\|\|\s*ref\.(watch|read)\(launchEditionProvider\)',
      ).hasMatch(f.readAsStringSync())) {
        own.add(path);
      }
    }
    expect(own, isEmpty);
  });
}
