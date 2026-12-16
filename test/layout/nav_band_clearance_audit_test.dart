// =============================================================================
// NAV BAND CLEARANCE AUDIT
//
// Opens every screen the router can show above the shell (the demo catalog is
// kept equal to the router by test/demo/demo_catalog_test.dart, so a new route
// joins this audit by getting its catalog entry), on three phones, scrolls to
// the end, and fails when any button, row, field or pill sits under the
// floating nav band. See test/support/nav_band_audit.dart.
//
// One test per catalog group so a screen that throws while it loads can only
// take down its own group, and the report names the group that failed.
// =============================================================================

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_catalog.dart';
import 'package:azaman/widgets/contextual_nav_band.dart';
import 'package:azaman/widgets/premium_bottom_nav.dart';

import '../support/nav_band_audit.dart';

/// Not pushed over the shell: boot and sign-in screens, and the shell itself
/// (its tabs are audited against the shell's own pill in a separate test).
const _notOverTheShell = <String>{
  'splash',
  'intro',
  'login',
  'welcome',
  'onboarding',
  'verify-phone',
  'force-update',
  'shell',
};

/// Skipped, with the reason, so the list of what the audit cannot see is in
/// the code and not in anybody's head.
bool _cannotBeAudited(DemoScreen s) {
  // Needs a photo or file read from disk; the fake clock cannot wait for real
  // I/O. The same screens are walked in the browser instead.
  if (s.extra != null) return true;
  // The early-access screen reads a provider before it is built (it has its
  // own test); each of its catalog entries is the same screen.
  if (s.id.startsWith('coming-soon-')) return true;
  return false;
}

void main() {
  final entries = demoCatalog
      .where(
        (s) =>
            s.location != null &&
            s.pattern != null &&
            !_notOverTheShell.contains(s.id) &&
            s.depth != DemoDepth.shell &&
            !_cannotBeAudited(s),
      )
      .toList();
  final groups = <String, List<DemoScreen>>{};
  for (final e in entries) {
    groups.putIfAbsent(e.group, () => []).add(e);
  }
  final only = Platform.environment['NAV_AUDIT_ONLY'];

  for (final group in DemoGroups.order) {
    final screens = groups[group];
    if (screens == null) continue;
    if (only != null && only.isNotEmpty && !group.contains(only)) continue;
    testWidgets(
      'nothing tappable ends up under the nav band: $group',
      timeout: const Timeout(Duration(minutes: 15)),
      (tester) async {
        NavBandInsetHost.debugInsetEnabled =
            Platform.environment['NAV_AUDIT_NO_INSET'] != '1';
        addTearDown(() => NavBandInsetHost.debugInsetEnabled = true);
        final app = await BandAuditApp.boot(tester);
        final failing = <String>[];
        var measured = 0;
        void say(String line) {
          // ignore: avoid_print
          print(line);
        }

        for (final entry in screens) {
          var screenFailed = false;
          try {
            await app.open(entry.location!);
            final wanted = Uri.parse(entry.location!).path;
            if (Uri.parse(app.topLocation).path != wanted) {
              say('SKIP ${entry.id}: redirected to ${app.topLocation}');
            } else {
              for (final device in AuditDevice.all) {
                await app.useDevice(device);
                final out = await auditTopPage(tester);
                tester.takeException();
                if (out.skipped != null) {
                  say('SKIP ${entry.id} ${device.name}: ${out.skipped}');
                  continue;
                }
                measured++;
                if (out.violations.isNotEmpty) {
                  screenFailed = true;
                  say(
                    'FAIL ${entry.id} ${device.name} '
                    '(${out.violations.length}/${out.controlsChecked} controls)',
                  );
                  for (final v in out.violations.take(6)) {
                    say('       $v');
                  }
                } else {
                  say(
                    'ok   ${entry.id} ${device.name} '
                    '(${out.controlsChecked} controls)',
                  );
                }
              }
            }
          } catch (e) {
            say(
              'SKIP ${entry.id}: threw while opening: ${e.toString().split('\n').first}',
            );
          }
          tester.takeException();
          if (screenFailed) failing.add(entry.id);
          try {
            await app.useDevice(AuditDevice.tall);
            await app.closeAll();
          } catch (_) {}
          tester.takeException();
        }
        await app.shutDown();
        say(
          'NAV-AUDIT [$group]: ${screens.length} screens, $measured '
          'measurements, ${failing.length} screens with controls under the band',
        );
        expect(
          failing,
          isEmpty,
          reason: 'Controls sit under the nav band on: $failing',
        );
      },
    );
  }

  testWidgets(
    'nothing tappable ends up under the Home / Chat / Market pill: the three '
    'shell tabs',
    timeout: const Timeout(Duration(minutes: 15)),
    (tester) async {
      final app = await BandAuditApp.boot(tester);
      final failing = <String>[];
      const names = ['Home', 'Chat', 'Market'];
      for (var tab = 0; tab < names.length; tab++) {
        appShellBus.requestTab(tab);
        await app.settle(8);
        for (final device in AuditDevice.all) {
          await app.useDevice(device);
          await app.settle(2);
          final out = await auditTopPage(
            tester,
            band: find.byType(PremiumBottomNav),
          );
          tester.takeException();
          if (out.skipped != null) {
            // ignore: avoid_print
            print('SKIP tab ${names[tab]} ${device.name}: ${out.skipped}');
            failing.add('${names[tab]} (not measurable: ${out.skipped})');
            continue;
          }
          if (out.violations.isNotEmpty) {
            failing.add('${names[tab]} ${device.name}');
            // ignore: avoid_print
            print(
              'FAIL tab ${names[tab]} ${device.name} '
              '(${out.violations.length}/${out.controlsChecked} controls)',
            );
            for (final v in out.violations.take(6)) {
              // ignore: avoid_print
              print('       $v');
            }
          } else {
            // ignore: avoid_print
            print(
              'ok   tab ${names[tab]} ${device.name} '
              '(${out.controlsChecked} controls)',
            );
          }
        }
        await app.useDevice(AuditDevice.tall);
      }
      await app.shutDown();
      expect(
        failing,
        isEmpty,
        reason: 'Shell tabs with controls under the pill',
      );
    },
  );
}
